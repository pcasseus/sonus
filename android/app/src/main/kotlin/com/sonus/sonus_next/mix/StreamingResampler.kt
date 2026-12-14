package com.sonus.sonus_next.mix

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * App Update 1.7 Audio Lab, F2-1: converts one deck's stereo PCM to the
 * mixer's output rate with a windowed-sinc (Kaiser) polyphase filter.
 *
 * Used only when a deck's rate differs from the bus rate (most often a
 * 44.1 kHz file while the bus runs at 48 kHz); a deck at the bus rate is
 * passed through untouched. The output timeline is exact: output frame m
 * corresponds to input time m × inRate / outRate (zero-phase kernel), so
 * positions computed through it do not drift. Output is delayed by
 * [halfTaps] input frames, which [finish] releases at the end of a stream.
 */
class StreamingResampler(
    val inRate: Int,
    val outRate: Int,
    private val halfTaps: Int = 32,
    private val phases: Int = 256,
    beta: Double = 8.0,
) {
    init {
        require(inRate > 0 && outRate > 0) { "rates must be positive" }
        require(halfTaps in 4..128) { "halfTaps out of range" }
    }

    private val num: Long
    private val den: Long

    init {
        val g = gcd(inRate.toLong(), outRate.toLong())
        num = inRate / g // input frames per output frame = num / den
        den = outRate / g
    }

    /** Cutoff relative to the input Nyquist: below both rates' Nyquist. */
    private val cutoff = min(1.0, outRate.toDouble() / inRate) * 0.91

    /** table[p * taps + k]: kernel for fractional phase p / phases. */
    private val taps = halfTaps * 2
    private val table = FloatArray((phases + 1) * taps)

    init {
        val i0Beta = besselI0(beta)
        for (p in 0..phases) {
            val frac = p.toDouble() / phases
            for (k in 0 until taps) {
                // Tap k reads input (i - halfTaps + 1 + k); distance from t.
                val x = (k - halfTaps + 1) - frac
                val w = abs(x) / halfTaps
                val window = if (w >= 1.0) 0.0 else besselI0(beta * sqrt(1 - w * w)) / i0Beta
                table[p * taps + k] = (cutoff * sinc(cutoff * x) * window).toFloat()
            }
        }
    }

    // Input history, stereo interleaved; history[0] is absolute index histStart.
    private var history = FloatArray(4096 * CH)
    private var histFrames = 0
    private var histStart = -(halfTaps.toLong()) // leading zeros
    private var outCount = 0L

    init {
        histFrames = halfTaps // zeros already in place
    }

    /** Output frames [process] may produce for [inFrames] input frames. */
    fun maxOutputFrames(inFrames: Int): Int =
        ((inFrames.toLong() + halfTaps * 2 + 2) * den / num + 2).toInt()

    /**
     * Consumes [inFrames] stereo frames from [input] (from [inOffsetFrames])
     * and writes the output frames now computable into [output]; returns
     * how many. [output] must hold [maxOutputFrames] frames.
     */
    fun process(input: FloatArray, inOffsetFrames: Int, inFrames: Int, output: FloatArray): Int {
        append(input, inOffsetFrames, inFrames)
        return drain(output)
    }

    /** Releases the frames still held back, as if followed by silence. */
    fun finish(output: FloatArray): Int {
        val zeros = FloatArray(halfTaps * CH)
        append(zeros, 0, halfTaps)
        return drain(output)
    }

    /** Forgets all state (after a seek). */
    fun reset() {
        java.util.Arrays.fill(history, 0f)
        histStart = -(halfTaps.toLong())
        histFrames = halfTaps
        outCount = 0
    }

    private fun append(input: FloatArray, offset: Int, frames: Int) {
        if ((histFrames + frames) * CH > history.size) {
            history = history.copyOf(maxOf(history.size * 2, (histFrames + frames) * CH))
        }
        System.arraycopy(input, offset * CH, history, histFrames * CH, frames * CH)
        histFrames += frames
    }

    private fun drain(output: FloatArray): Int {
        var produced = 0
        val histEnd = histStart + histFrames
        while (true) {
            val pos = outCount * num // input position × den
            val i = pos / den
            if (i + halfTaps >= histEnd) break
            val fracScaled = (pos % den).toDouble() / den * phases
            val p = fracScaled.toInt()
            val mix = (fracScaled - p).toFloat()
            val base = ((i - halfTaps + 1) - histStart).toInt()
            var l = 0.0
            var r = 0.0
            val row0 = p * taps
            val row1 = row0 + taps
            for (k in 0 until taps) {
                val h = table[row0 + k] + (table[row1 + k] - table[row0 + k]) * mix
                val idx = (base + k) * CH
                l += h * history[idx]
                r += h * history[idx + 1]
            }
            output[produced * CH] = l.toFloat()
            output[produced * CH + 1] = r.toFloat()
            produced++
            outCount++
        }
        // Drop history no future output needs.
        val nextI = outCount * num / den
        val keepFrom = nextI - halfTaps + 1
        val drop = (keepFrom - histStart).toInt()
        if (drop > 0) {
            System.arraycopy(history, drop * CH, history, 0, (histFrames - drop) * CH)
            histFrames -= drop
            histStart += drop
        }
        return produced
    }

    private companion object {
        const val CH = 2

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

        fun gcd(a: Long, b: Long): Long = if (b == 0L) a else gcd(b, a % b)
    }
}
