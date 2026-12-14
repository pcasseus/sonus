package com.sonus.sonus_next.mix

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * App Update 1.7 Audio Lab, F2-2: the master bus's true-peak-aware
 * lookahead limiter (stereo-linked).
 *
 * - Peaks are estimated at 4× oversampling (three interpolated points
 *   between each pair of samples, windowed sinc), so inter-sample overs
 *   that a DAC would reconstruct are caught, not only sample peaks.
 * - The gain needed for each sample is held over a lookahead window and
 *   averaged over the same window: the gain reaches its value smoothly
 *   *before* the peak and is never above what the peak needs
 *   (each averaged value is a minimum over a window containing the peak).
 * - Release is exponential, so the gain recovers without pumping.
 * - Below the ceiling it is an exact pass-through, delayed by [latencyFrames].
 */
class TruePeakLimiter(
    sampleRate: Int,
    ceilingDbtp: Double = -1.0,
    lookaheadMs: Double = 1.5,
    releaseMs: Double = 80.0,
) {
    private val ceiling = 10.0.pow(ceilingDbtp / 20)
    private val lookahead = max(1, (lookaheadMs * sampleRate / 1000).toInt())
    private val releaseCoef = 1 - exp(-1.0 / (releaseMs * sampleRate / 1000))

    /** Frames of delay between input and output. */
    val latencyFrames: Int = INTERP_HALF + lookahead

    // Input history for interpolation (stereo), a ring of HISTORY frames.
    private val history = FloatArray(HISTORY * 2)
    private var written = 0L

    // Sliding minimum of the required gain over lookahead + 1 values.
    private val window = lookahead + 1
    private val minIndex = LongArray(window + 1)
    private val minValue = DoubleArray(window + 1)
    private var minHead = 0
    private var minSize = 0

    // Running mean of the held minimum (as a sum of 1 - m, exact at unity).
    private val heldRing = DoubleArray(window)
    private var heldSum = 0.0

    private var gain = 1.0

    /** The lowest gain applied since the last [takeMinGain]. */
    private var minGainSeen = 1.0

    /** Gain reduction in dB applied at the deepest point since the last call. */
    fun takeMaxReductionDb(): Double {
        val g = minGainSeen
        minGainSeen = 1.0
        return if (g >= 1.0) 0.0 else -20 * kotlin.math.log10(g)
    }

    /** Limits [frames] interleaved stereo frames of [buf] in place. */
    fun process(buf: FloatArray, offsetFrames: Int, frames: Int) {
        for (f in 0 until frames) {
            val i = (offsetFrames + f) * 2
            val n = written
            val slot = (n % HISTORY).toInt() * 2
            history[slot] = buf[i]
            history[slot + 1] = buf[i + 1]
            written++

            // Peak estimate centred INTERP_HALF frames back.
            val c = n - INTERP_HALF
            val need = if (c < 0) 1.0 else min(1.0, ceiling / max(peakAround(c), 1e-12))
            pushMin(n, need)
            val held = minValue[minHead]
            val r = n % window
            heldSum += (1 - held) - heldRing[r.toInt()]
            heldRing[r.toInt()] = 1 - held
            if (heldSum < 0) heldSum = 0.0
            val smoothed = 1 - heldSum / window
            gain = min(smoothed, gain + (1 - gain) * releaseCoef)
            if (gain < minGainSeen) minGainSeen = gain

            // Output the frame delayed by latencyFrames.
            val out = n - latencyFrames
            if (out < 0) {
                buf[i] = 0f
                buf[i + 1] = 0f
            } else {
                val o = (out % HISTORY).toInt() * 2
                if (gain >= 1.0) {
                    buf[i] = history[o]
                    buf[i + 1] = history[o + 1]
                } else {
                    buf[i] = (history[o] * gain).toFloat()
                    buf[i + 1] = (history[o + 1] * gain).toFloat()
                }
            }
        }
    }

    fun reset() {
        java.util.Arrays.fill(history, 0f)
        written = 0
        minSize = 0
        minHead = 0
        java.util.Arrays.fill(heldRing, 0.0)
        heldSum = 0.0
        gain = 1.0
    }

    /** Max |sample| at frame c and the three 4× points after it, both channels. */
    private fun peakAround(c: Long): Double {
        var peak = 0.0
        for (ch in 0..1) {
            peak = max(peak, abs(sample(c, ch).toDouble()))
            for (p in 1..3) {
                var acc = 0.0
                val row = (p - 1) * INTERP_TAPS
                for (k in 0 until INTERP_TAPS) {
                    acc += INTERP[row + k] * sample(c - INTERP_HALF + 1 + k, ch)
                }
                peak = max(peak, abs(acc))
            }
        }
        return peak
    }

    private fun sample(index: Long, ch: Int): Float =
        if (index < 0 || index >= written) 0f else history[(index % HISTORY).toInt() * 2 + ch]

    private fun pushMin(index: Long, value: Double) {
        val cap = minIndex.size
        // Drop values no smaller than the new one from the back.
        while (minSize > 0) {
            val back = (minHead + minSize - 1) % cap
            if (minValue[back] >= value) minSize-- else break
        }
        val slot = (minHead + minSize) % cap
        minIndex[slot] = index
        minValue[slot] = value
        minSize++
        // Drop the front once it leaves the window.
        while (minIndex[minHead] <= index - window) {
            minHead = (minHead + 1) % cap
            minSize--
        }
    }

    private companion object {
        const val INTERP_HALF = 16
        const val INTERP_TAPS = INTERP_HALF * 2
        const val HISTORY = 1024

        /** Rows for fractions 1/4, 2/4, 3/4; tap k reads frame c - 15 + k. */
        val INTERP = FloatArray(3 * INTERP_TAPS).also { table ->
            val beta = 7.0
            val i0b = i0(beta)
            for (p in 1..3) {
                val frac = p / 4.0
                for (k in 0 until INTERP_TAPS) {
                    val x = (k - INTERP_HALF + 1) - frac
                    val w = abs(x) / INTERP_HALF
                    val win = if (w >= 1) 0.0 else i0(beta * sqrt(1 - w * w)) / i0b
                    val s = if (abs(x) < 1e-12) 1.0 else sin(PI * x) / (PI * x)
                    table[(p - 1) * INTERP_TAPS + k] = (s * win).toFloat()
                }
            }
        }

        fun i0(x: Double): Double {
            var sum = 1.0
            var term = 1.0
            val q = x * x / 4
            var k = 1
            while (term > 1e-12 * sum) {
                term *= q / (k.toDouble() * k); sum += term; k++
            }
            return sum
        }
    }
}
