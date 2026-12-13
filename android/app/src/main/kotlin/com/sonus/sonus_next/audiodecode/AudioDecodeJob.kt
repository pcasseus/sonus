package com.sonus.sonus_next.audiodecode

import java.util.concurrent.atomic.AtomicLong

/**
 * Decodes one source into chunks of mono PCM at [targetSampleRate].
 *
 * Runs on the thread that calls [run] (a background executor in the app).
 * [cancel] may be called from any thread; the job stops before its next
 * block. Whatever happens, the source is closed before the single terminal
 * event, so Dart only hears "done" once every decoder resource is released.
 */
class AudioDecodeJob(
    val jobId: String,
    private val sourceFactory: () -> PcmFrameSource,
    private val targetSampleRate: Int,
    private val chunkFrames: Int,
    private val events: DecodeEventSink,
    private val clock: () -> Long = System::nanoTime,
    private val memoryProbe: () -> Long = { 0L },
    private val maxIdleReads: Int = DEFAULT_MAX_IDLE_READS,
) : Runnable {
    init {
        require(targetSampleRate > 0) { "targetSampleRate must be positive" }
        require(chunkFrames > 0) { "chunkFrames must be positive" }
    }

    private val cancelRequestedAt = AtomicLong(0L)

    val isCancelled: Boolean get() = cancelRequestedAt.get() != 0L

    /** Requests cancellation. Safe to call more than once, from any thread. */
    fun cancel() {
        cancelRequestedAt.compareAndSet(0L, clock().coerceAtLeast(1L))
    }

    private sealed class Outcome {
        object Completed : Outcome()

        object Cancelled : Outcome()

        class Failed(val code: DecodeErrorCode, val message: String) : Outcome()
    }

    override fun run() {
        val startNanos = clock()
        val startMemory = memoryProbe()
        var peakMemory = startMemory
        var source: PcmFrameSource? = null
        var inputFrames = 0L
        var inputRate = 0
        val chunker = PcmChunker(chunkFrames) { index, startFrame, samples ->
            events.onChunk(jobId, index, startFrame, samples)
        }

        val outcome: Outcome = try {
            if (isCancelled) {
                Outcome.Cancelled
            } else {
                val opened = sourceFactory()
                source = opened
                val info = opened.open()
                if (info.sampleRate <= 0 || info.channelCount <= 0) {
                    throw AudioDecodeException(
                        DecodeErrorCode.MALFORMED_STREAM,
                        "The source reports no usable sample rate or channel count.",
                    )
                }
                inputRate = info.sampleRate
                if (isCancelled) {
                    Outcome.Cancelled
                } else {
                    events.onInfo(jobId, info, targetSampleRate)
                    var resampler = MonoResampler(inputRate, targetSampleRate)
                    var idleReads = 0
                    var blocks = 0
                    var cancelled = false

                    while (true) {
                        if (isCancelled) {
                            cancelled = true
                            break
                        }
                        val block = opened.read() ?: break
                        if (block.frameCount == 0) {
                            if (++idleReads > maxIdleReads) {
                                throw AudioDecodeException(
                                    DecodeErrorCode.MALFORMED_STREAM,
                                    "The decoder stopped producing audio.",
                                )
                            }
                            continue
                        }
                        idleReads = 0
                        if (block.channels <= 0) {
                            throw AudioDecodeException(
                                DecodeErrorCode.MALFORMED_STREAM,
                                "The decoder reported no channels.",
                            )
                        }
                        if (block.sampleRate != inputRate) {
                            // Some decoders (HE-AAC) only reveal their real
                            // output rate with the first output format.
                            if (inputFrames != 0L) {
                                throw AudioDecodeException(
                                    DecodeErrorCode.MALFORMED_STREAM,
                                    "The sample rate changed during decoding.",
                                )
                            }
                            inputRate = block.sampleRate
                            resampler = MonoResampler(inputRate, targetSampleRate)
                        }
                        inputFrames += block.frameCount
                        chunker.add(resampler.process(block.samples, block.frameCount, block.channels))
                        if (++blocks % MEMORY_SAMPLE_EVERY_BLOCKS == 0) {
                            peakMemory = maxOf(peakMemory, memoryProbe())
                        }
                    }

                    if (cancelled || isCancelled) {
                        Outcome.Cancelled
                    } else {
                        chunker.add(resampler.flush())
                        chunker.finish()
                        Outcome.Completed
                    }
                }
            }
        } catch (error: AudioDecodeException) {
            Outcome.Failed(error.code, error.message ?: error.code.wireName)
        } catch (error: OutOfMemoryError) {
            Outcome.Failed(DecodeErrorCode.INTERNAL, "Decoding ran out of memory.")
        } catch (error: Exception) {
            Outcome.Failed(
                DecodeErrorCode.INTERNAL,
                "Decoding failed unexpectedly (${error.javaClass.simpleName}).",
            )
        }

        try {
            source?.close()
        } catch (ignored: Exception) {
            // Closing is best effort; the outcome is already decided.
        }

        peakMemory = maxOf(peakMemory, memoryProbe())
        val endNanos = clock()
        val cancelAt = cancelRequestedAt.get()
        val stats = DecodeStats(
            inputFrames = inputFrames,
            inputSampleRate = inputRate,
            outputFrames = chunker.totalFrames,
            outputSampleRate = targetSampleRate,
            elapsedNanos = endNanos - startNanos,
            startMemoryBytes = startMemory,
            peakMemoryBytes = peakMemory,
            cancelLatencyNanos = if (outcome is Outcome.Cancelled && cancelAt != 0L) {
                (endNanos - cancelAt).coerceAtLeast(0L)
            } else {
                null
            },
        )

        when (outcome) {
            is Outcome.Completed -> events.onCompleted(jobId, stats)
            is Outcome.Cancelled -> events.onCancelled(jobId, stats)
            is Outcome.Failed -> events.onFailed(jobId, outcome.code, outcome.message)
        }
    }

    companion object {
        const val DEFAULT_MAX_IDLE_READS = 2000
        private const val MEMORY_SAMPLE_EVERY_BLOCKS = 16
    }
}
