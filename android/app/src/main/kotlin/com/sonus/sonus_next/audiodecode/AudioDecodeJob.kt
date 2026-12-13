package com.sonus.sonus_next.audiodecode

import java.util.concurrent.atomic.AtomicLong

/**
 * Decodes one source into chunks of mono PCM at [targetSampleRate].
 *
 * Runs on the thread that calls [run] (a background executor in the app).
 * [cancel] may be called from any thread; the job stops before its next
 * block. Whatever happens, the source is closed before the single terminal
 * event, so Dart only hears "done" once every decoder resource is released.
 *
 * With [measureLevels] (F0-2) the decoder's full-rate, all-channel PCM also
 * goes through a [LevelMeter] before it is reduced to mono, and its
 * segments are sent in batches of [levelBatchSegments], all before the
 * terminal event.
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
    private val measureLevels: Boolean = false,
    private val levelBatchSegments: Int = DEFAULT_LEVEL_BATCH_SEGMENTS,
) : Runnable {
    init {
        require(targetSampleRate > 0) { "targetSampleRate must be positive" }
        require(chunkFrames > 0) { "chunkFrames must be positive" }
        require(levelBatchSegments > 0) { "levelBatchSegments must be positive" }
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
        var meter: LevelMeter? = null
        val pendingSegments = ArrayList<LevelSegment>()
        fun sendLevels() {
            val current = meter ?: return
            if (pendingSegments.isEmpty()) return
            events.onLevels(
                jobId,
                LevelBatch(
                    sampleRate = current.sampleRate,
                    channels = current.channels,
                    channelWeights = current.channelWeights,
                    knownLayout = LevelMeter.knownLayout(current.channels),
                    oversampling = TruePeakEstimator(current.sampleRate, 1).factor,
                    segments = ArrayList(pendingSegments),
                ),
            )
            pendingSegments.clear()
        }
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
                        if (measureLevels) {
                            val current = meter ?: LevelMeter(inputRate, block.channels) { segment ->
                                pendingSegments.add(segment)
                                if (pendingSegments.size >= levelBatchSegments) sendLevels()
                            }.also { meter = it }
                            if (current.channels != block.channels) {
                                throw AudioDecodeException(
                                    DecodeErrorCode.MALFORMED_STREAM,
                                    "The channel count changed during decoding.",
                                )
                            }
                            current.process(block.samples, block.frameCount)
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
                        meter?.finish()
                        sendLevels()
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

        val trace = try {
            source?.trace()
        } catch (ignored: Exception) {
            null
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
            trace = trace,
        )

        when (outcome) {
            is Outcome.Completed -> events.onCompleted(jobId, stats)
            is Outcome.Cancelled -> events.onCancelled(jobId, stats)
            is Outcome.Failed -> events.onFailed(jobId, outcome.code, outcome.message)
        }
    }

    companion object {
        const val DEFAULT_MAX_IDLE_READS = 2000
        const val DEFAULT_LEVEL_BATCH_SEGMENTS = 10
        private const val MEMORY_SAMPLE_EVERY_BLOCKS = 16
    }
}
