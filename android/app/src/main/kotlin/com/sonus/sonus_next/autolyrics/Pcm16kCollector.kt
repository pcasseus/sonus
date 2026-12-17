package com.sonus.sonus_next.autolyrics

import com.sonus.sonus_next.audiodecode.DecodeErrorCode
import com.sonus.sonus_next.audiodecode.DecodeEventSink
import com.sonus.sonus_next.audiodecode.DecodeStats
import com.sonus.sonus_next.audiodecode.SourceInfo
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/**
 * Collects a decode job's 16 kHz mono chunks into one direct (off-heap)
 * buffer that the native engine reads in place, so the PCM is never copied
 * to Dart or onto the Java heap twice (AL0 report section 8.1).
 *
 * At most [maxSamples] are kept. Past that, [onOverflow] is called once
 * (the caller cancels the decode) and the outcome is [Outcome.TooLong].
 */
class Pcm16kCollector(
    private val maxSamples: Long,
    private val onOverflow: () -> Unit,
    private val initialSamples: Int = INITIAL_SAMPLES,
    /** The decode's target rate; 16 kHz for AutoLyrics (also used at 22.05 kHz by the beat tracker). */
    private val sampleRate: Int = SAMPLE_RATE,
) : DecodeEventSink {
    sealed class Outcome {
        object Pending : Outcome()

        object Completed : Outcome()

        object Cancelled : Outcome()

        object TooLong : Outcome()

        data class Failed(val code: DecodeErrorCode, val message: String) : Outcome()
    }

    init {
        require(maxSamples > 0) { "maxSamples must be positive" }
    }

    var outcome: Outcome = Outcome.Pending
        private set

    private var buffer: FloatBuffer = allocate(minOf(initialSamples.toLong(), maxSamples).toInt())
    private var overflowed = false

    /** Samples collected so far. */
    val samples: Long get() = buffer.position().toLong()

    /** The collected PCM, from 0 to [samples]. Valid once [outcome] is Completed. */
    fun pcm(): FloatBuffer = buffer.duplicate().apply { flip() }

    override fun onInfo(jobId: String, info: SourceInfo, targetSampleRate: Int) {
        check(targetSampleRate == sampleRate) {
            if (sampleRate == SAMPLE_RATE) "AutoLyrics needs 16 kHz PCM" else "This collector needs $sampleRate Hz PCM"
        }
    }

    override fun onChunk(jobId: String, index: Int, startFrame: Long, samples: FloatArray) {
        if (overflowed) return
        if (this.samples + samples.size > maxSamples) {
            overflowed = true
            onOverflow()
            return
        }
        if (buffer.remaining() < samples.size) grow(this.samples + samples.size)
        buffer.put(samples)
    }

    override fun onCompleted(jobId: String, stats: DecodeStats) {
        outcome = if (overflowed) Outcome.TooLong else Outcome.Completed
    }

    override fun onCancelled(jobId: String, stats: DecodeStats) {
        outcome = if (overflowed) Outcome.TooLong else Outcome.Cancelled
    }

    override fun onFailed(jobId: String, code: DecodeErrorCode, message: String) {
        outcome = Outcome.Failed(code, message)
    }

    private fun grow(needed: Long) {
        var capacity = buffer.capacity().toLong().coerceAtLeast(1)
        while (capacity < needed) capacity *= 2
        val next = allocate(minOf(capacity, maxSamples).toInt())
        buffer.flip()
        next.put(buffer)
        buffer = next
    }

    companion object {
        const val SAMPLE_RATE = 16000
        private const val INITIAL_SAMPLES = SAMPLE_RATE * 60

        private fun allocate(samples: Int): FloatBuffer =
            ByteBuffer.allocateDirect(samples * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
    }
}
