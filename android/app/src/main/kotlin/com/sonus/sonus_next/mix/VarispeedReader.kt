package com.sonus.sonus_next.mix

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Sonus 1.7 Fusion beat matching: a deck's playback rate over the bus
 * timeline. 1 until [rampStartFrame], then a linear glide (in bus time) to
 * [rate] at [rampEndFrame], then [rate]. The outgoing deck of a
 * beat-matched blend uses it: it glides to the incoming song's tempo before
 * the overlap and keeps it until it is released, so it never returns.
 */
data class RateSchedule(val rampStartFrame: Long, val rampEndFrame: Long, val rate: Double) {
    init {
        require(rate in MIN_RATE..MAX_RATE) { "rate" }
        require(rampEndFrame >= rampStartFrame) { "rate ramp" }
    }

    fun rateAt(frame: Long): Double = when {
        frame <= rampStartFrame -> 1.0
        frame >= rampEndFrame -> rate
        else -> 1.0 + (rate - 1.0) * (frame - rampStartFrame).toDouble() / (rampEndFrame - rampStartFrame)
    }

    companion object {
        /**
         * Varispeed changes pitch with tempo, and the reader's fixed
         * anti-aliasing cutoff covers rates up to 1.08. Fusion plans far
         * less (its own limit is the tempo deviation it may match).
         */
        const val MIN_RATE = 0.92
        const val MAX_RATE = 1.08

        /** Plays at the native rate (cancelling a beat-matched blend). */
        val NATIVE = RateSchedule(0, 0, 1.0)
    }
}

/**
 * Sonus 1.7 Fusion: reads one deck's ring at a variable rate with a
 * windowed-sinc (Kaiser) interpolator. Once engaged, the deck reads only
 * through it until it is reset, so its read position stays continuous
 * (fractional) across rate changes; at rate 1 it is a 0.85-Nyquist
 * low-pass, inaudible on the fading deck it is used for.
 *
 * Position: the ring's read index leads the true (fractional) position by
 * at most [halfTaps] + 1 frames (under 1 ms), so the deck's reported media
 * time stays exact to well within a millisecond.
 *
 * Render thread only; no allocation per block.
 */
class VarispeedReader(
    private val halfTaps: Int = 16,
    private val phases: Int = 512,
    beta: Double = 8.0,
) {
    private val taps = halfTaps * 2
    private val table = FloatArray((phases + 1) * taps)

    init {
        val i0 = besselI0(beta)
        for (p in 0..phases) {
            val frac = p.toDouble() / phases
            for (k in 0 until taps) {
                val x = (k - halfTaps + 1) - frac
                val w = abs(x) / halfTaps
                val window = if (w >= 1.0) 0.0 else besselI0(beta * sqrt(1 - w * w)) / i0
                table[p * taps + k] = (CUTOFF * sinc(CUTOFF * x) * window).toFloat()
            }
        }
    }

    // Source frames [bufStart, bufStart + bufFrames), stereo interleaved.
    private var buf = FloatArray(BUFFER_FRAMES * CH)
    private var bufStart = 0L
    private var bufFrames = 0

    /** Fractional source position of the next output frame. */
    private var pos = 0.0

    var engaged = false
        private set

    /** Source frames passed so far (the integer part of the position). */
    val sourceFramesRead: Long get() = floor(pos).toLong()

    /**
     * Starts reading through the interpolator. [history] holds the last
     * [historyFrames] frames the deck played directly (zeros before its
     * start), so the first output frames are continuous.
     */
    fun engage(history: FloatArray, historyFrames: Int) {
        java.util.Arrays.fill(buf, 0f)
        val keep = minOf(historyFrames, halfTaps)
        System.arraycopy(history, (historyFrames - keep) * CH, buf, (halfTaps - keep) * CH, keep * CH)
        bufStart = -halfTaps.toLong()
        bufFrames = halfTaps
        pos = 0.0
        engaged = true
    }

    fun reset() {
        engaged = false
        bufFrames = 0
        pos = 0.0
    }

    /**
     * Writes [frames] output frames into [out] from [outOffset], reading
     * [ring] at [schedule]'s rate for bus frames [firstFrame]...; returns
     * how many were produced before the ring ran dry (the rest is the
     * caller's to treat as an underrun or the end of the stream).
     */
    fun read(ring: PcmRing, schedule: RateSchedule, firstFrame: Long, out: FloatArray, outOffset: Int, frames: Int): Int {
        for (n in 0 until frames) {
            val i = floor(pos).toLong()
            if (!ensure(ring, i + halfTaps)) return n
            val frac = (pos - i) * phases
            val p = frac.toInt()
            val mix = (frac - p).toFloat()
            val base = ((i - halfTaps + 1) - bufStart).toInt() * CH
            var l = 0.0
            var r = 0.0
            val row0 = p * taps
            val row1 = row0 + taps
            for (k in 0 until taps) {
                val h = table[row0 + k] + (table[row1 + k] - table[row0 + k]) * mix
                l += h * buf[base + k * CH]
                r += h * buf[base + k * CH + 1]
            }
            out[(outOffset + n) * CH] = l.toFloat()
            out[(outOffset + n) * CH + 1] = r.toFloat()
            pos += schedule.rateAt(firstFrame + n)
            dropBefore(floor(pos).toLong() - halfTaps + 1)
        }
        return frames
    }

    /** Whether source frame [last] is in the buffer, reading the ring if not. */
    private fun ensure(ring: PcmRing, last: Long): Boolean {
        val end = bufStart + bufFrames
        if (last < end) return true
        val want = (last - end + 1).toInt().coerceAtLeast(READ_CHUNK)
        if ((bufFrames + want) * CH > buf.size) {
            // Only reached if a caller asks for far more than one block.
            buf = buf.copyOf(maxOf(buf.size * 2, (bufFrames + want) * CH))
        }
        val got = ring.read(buf, bufFrames, minOf(want, (buf.size / CH) - bufFrames))
        bufFrames += got
        return last < bufStart + bufFrames
    }

    private fun dropBefore(index: Long) {
        val drop = (index - bufStart).toInt()
        if (drop < DROP_BATCH) return
        System.arraycopy(buf, drop * CH, buf, 0, (bufFrames - drop) * CH)
        bufFrames -= drop
        bufStart += drop
    }

    private companion object {
        const val CH = 2
        const val CUTOFF = 0.85
        const val BUFFER_FRAMES = 4096
        const val READ_CHUNK = 256
        const val DROP_BATCH = 1024

        fun sinc(x: Double): Double = if (abs(x) < 1e-12) 1.0 else sin(PI * x) / (PI * x)

        fun besselI0(x: Double): Double {
            var sum = 1.0
            var term = 1.0
            val q = x * x / 4
            var k = 1
            while (term > 1e-12 * sum) {
                term *= q / (k.toDouble() * k)
                sum += term
                k++
            }
            return sum
        }
    }
}
