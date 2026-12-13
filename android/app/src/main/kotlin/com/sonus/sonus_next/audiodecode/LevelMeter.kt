package com.sonus.sonus_next.audiodecode

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.tan

/**
 * F0-2: full-fidelity level measurement during a decode.
 *
 * It sees the decoder's own PCM (original rate, every channel) before the
 * mono analysis stream is made, because loudness and true peak cannot be
 * measured correctly from reduced mono PCM. Per 100 ms segment it reports:
 *
 * - the ITU-R BS.1770-4 K-weighted, channel-weighted mean square
 *   (sum over channels of G_c * mean(y_c^2)); gating and LUFS are computed
 *   from these segments in Dart;
 * - the sample peak (largest |x| over all channels, never clamped) and how
 *   many samples exceeded full scale (|x| > 1);
 * - the true peak, estimated by [TruePeakEstimator].
 *
 * Segment k covers input frames floor(k * rate / 10) up to
 * floor((k + 1) * rate / 10), so boundaries are exact for every rate and
 * never drift. The last segment may be shorter.
 */
class LevelMeter(
    val sampleRate: Int,
    val channels: Int,
    private val emit: (LevelSegment) -> Unit,
) {
    init {
        require(sampleRate > 0) { "sampleRate must be positive" }
        require(channels > 0) { "channels must be positive" }
    }

    /** BS.1770-4 channel weights for this channel count (see [weightsFor]). */
    val channelWeights: DoubleArray = weightsFor(channels)

    private val filters = Array(channels) { KWeightingFilter(sampleRate) }
    private val truePeak = TruePeakEstimator(sampleRate, channels)

    private var segmentIndex = 0
    private var segmentStart = 0L
    private var segmentEnd = boundary(1)
    private var position = 0L
    private var energy = 0.0
    private var peak = 0f
    private var overs = 0
    private var finished = false

    /** Adds [frameCount] interleaved frames. */
    fun process(interleaved: FloatArray, frameCount: Int) {
        check(!finished) { "process after finish" }
        require(frameCount >= 0 && frameCount * channels <= interleaved.size) {
            "frameCount exceeds the samples given"
        }
        var i = 0
        for (frame in 0 until frameCount) {
            var weighted = 0.0
            for (c in 0 until channels) {
                val x = interleaved[i++]
                val magnitude = abs(x)
                if (magnitude > peak) peak = magnitude
                if (magnitude > 1f) overs++
                val y = filters[c].process(x.toDouble())
                weighted += channelWeights[c] * y * y
            }
            energy += weighted
            truePeak.push(interleaved, i - channels)
            position++
            if (position == segmentEnd) closeSegment()
        }
    }

    /** Emits the final, possibly shorter, segment. */
    fun finish() {
        check(!finished) { "finish twice" }
        finished = true
        truePeak.flush()
        if (position > segmentStart) closeSegment()
    }

    private fun closeSegment() {
        val frames = (position - segmentStart).toInt()
        emit(
            LevelSegment(
                index = segmentIndex,
                frames = frames,
                weightedMeanSquare = energy / frames,
                samplePeak = peak,
                truePeak = maxOf(truePeak.takePeak(), peak),
                overs = overs,
            ),
        )
        segmentIndex++
        segmentStart = position
        segmentEnd = boundary(segmentIndex + 1)
        energy = 0.0
        peak = 0f
        overs = 0
    }

    private fun boundary(segment: Int): Long = segment.toLong() * sampleRate / SEGMENTS_PER_SECOND

    companion object {
        const val SEGMENTS_PER_SECOND = 10

        /**
         * BS.1770-4 weights: 1.0 for left, right and centre, 1.41 for the
         * surrounds, and the LFE channel excluded. Android delivers decoded
         * channels in its canonical order (FL, FR, FC, LFE, BL, BR, SL, SR),
         * so 6 channels are read as 5.1 and 8 as 7.1. Other layouts weight
         * every channel 1.0; that is an assumption the result reports.
         */
        fun weightsFor(channels: Int): DoubleArray = when (channels) {
            6 -> doubleArrayOf(1.0, 1.0, 1.0, 0.0, 1.41, 1.41)
            8 -> doubleArrayOf(1.0, 1.0, 1.0, 0.0, 1.41, 1.41, 1.41, 1.41)
            else -> DoubleArray(channels) { 1.0 }
        }

        /** Whether [weightsFor] knows this layout rather than assuming one. */
        fun knownLayout(channels: Int): Boolean = channels in setOf(1, 2, 6, 8)
    }
}

/** One 100 ms measurement segment of [LevelMeter]. */
data class LevelSegment(
    val index: Int,
    val frames: Int,
    val weightedMeanSquare: Double,
    val samplePeak: Float,
    val truePeak: Float,
    val overs: Int,
)

/**
 * The BS.1770-4 K-weighting pre-filter: a high shelf (+4 dB above about
 * 1.5 kHz) followed by the RLB high pass, as two biquads in direct form I
 * with double state. The coefficients are derived for any sample rate from
 * the analogue prototypes (the formulation used by libebur128); at 48 kHz
 * they reproduce the coefficients published in BS.1770-4 Table 1 and 2.
 */
class KWeightingFilter(sampleRate: Int) {
    val shelfB: DoubleArray
    val shelfA: DoubleArray
    val highPassB: DoubleArray = doubleArrayOf(1.0, -2.0, 1.0)
    val highPassA: DoubleArray

    init {
        val rate = sampleRate.toDouble()
        val shelfK = tan(PI * SHELF_F0 / rate)
        val vh = 10.0.pow(SHELF_GAIN_DB / 20.0)
        val vb = vh.pow(SHELF_VB_EXPONENT)
        val shelfA0 = 1.0 + shelfK / SHELF_Q + shelfK * shelfK
        shelfB = doubleArrayOf(
            (vh + vb * shelfK / SHELF_Q + shelfK * shelfK) / shelfA0,
            2.0 * (shelfK * shelfK - vh) / shelfA0,
            (vh - vb * shelfK / SHELF_Q + shelfK * shelfK) / shelfA0,
        )
        shelfA = doubleArrayOf(
            1.0,
            2.0 * (shelfK * shelfK - 1.0) / shelfA0,
            (1.0 - shelfK / SHELF_Q + shelfK * shelfK) / shelfA0,
        )
        val passK = tan(PI * HIGH_PASS_F0 / rate)
        val passA0 = 1.0 + passK / HIGH_PASS_Q + passK * passK
        highPassA = doubleArrayOf(
            1.0,
            2.0 * (passK * passK - 1.0) / passA0,
            (1.0 - passK / HIGH_PASS_Q + passK * passK) / passA0,
        )
    }

    private var x1 = 0.0
    private var x2 = 0.0
    private var m1 = 0.0
    private var m2 = 0.0
    private var y1 = 0.0
    private var y2 = 0.0

    fun process(x: Double): Double {
        val m = shelfB[0] * x + shelfB[1] * x1 + shelfB[2] * x2 - shelfA[1] * m1 - shelfA[2] * m2
        x2 = x1
        x1 = x
        val y = highPassB[0] * m + highPassB[1] * m1 + highPassB[2] * m2 - highPassA[1] * y1 - highPassA[2] * y2
        m2 = m1
        m1 = m
        y2 = y1
        y1 = y
        return y
    }

    private companion object {
        const val SHELF_F0 = 1681.974450955533
        const val SHELF_GAIN_DB = 3.999843853973347
        const val SHELF_Q = 0.7071752369554196
        const val SHELF_VB_EXPONENT = 0.4996667741545416
        const val HIGH_PASS_F0 = 38.13547087602444
        const val HIGH_PASS_Q = 0.5003270373238773
    }
}

/**
 * True-peak estimation in the manner of ITU-R BS.1770-4 Annex 2: the signal
 * is oversampled (4x below 96 kHz, 2x below 192 kHz, otherwise not) with a
 * 49-tap Hann-windowed sinc interpolator, and the largest absolute
 * oversampled value is the true peak. Values are never clamped.
 *
 * Accuracy, measured in LevelMeterTest against analytic sine peaks at
 * 44.1 and 48 kHz, including the worst case where the crest falls halfway
 * between samples (a sample peak up to 3.01 dB low): -0.04 to +0.11 dB for
 * tones up to 0.36 x the sample rate. The small over-read near 15 kHz is
 * passband ripple of the short interpolator, which errs on the safe side
 * for clipping checks. Above that it under-reads: up to 0.31 dB measured
 * at 0.4 x the rate (17.6 kHz at 44.1 kHz), more towards Nyquist, as any
 * short 4x interpolator does. The result is never lower than the sample
 * peak.
 */
class TruePeakEstimator(sampleRate: Int, private val channels: Int) {
    val factor: Int = when {
        sampleRate < 96_000 -> 4
        sampleRate < 192_000 -> 2
        else -> 1
    }

    // Phase p uses taps h[p], h[p + factor], ... against x[n], x[n-1], ...
    private val phaseTaps: Array<DoubleArray>
    private val history: Int
    private val delay: Array<DoubleArray>
    private var writeIndex = 0
    private var peak = 0.0

    init {
        val taps = TAPS
        val coefficients = DoubleArray(taps) { j ->
            val m = j - (taps - 1) / 2.0
            val sinc = if (abs(m) < 1e-9) 1.0 else sin(m * PI / factor) / (m * PI / factor)
            val window = 0.5 * (1.0 - cos(2.0 * PI * j / (taps - 1)))
            sinc * window
        }
        history = (taps + factor - 1) / factor
        phaseTaps = Array(factor) { p ->
            DoubleArray(history) { k -> if (p + k * factor < taps) coefficients[p + k * factor] else 0.0 }
        }
        delay = Array(channels) { DoubleArray(2 * history) }
    }

    /** Adds the frame starting at [offset] in [interleaved]. */
    fun push(interleaved: FloatArray, offset: Int) {
        // Each channel's line holds its history twice, newest first from
        // writeIndex, so the taps read one contiguous run without wrapping.
        writeIndex = if (writeIndex == 0) history - 1 else writeIndex - 1
        for (c in 0 until channels) {
            val x = interleaved[offset + c].toDouble()
            delay[c][writeIndex] = x
            delay[c][writeIndex + history] = x
        }
        if (factor == 1) {
            for (c in 0 until channels) {
                val v = abs(delay[c][writeIndex])
                if (v > peak) peak = v
            }
            return
        }
        for (c in 0 until channels) {
            val line = delay[c]
            for (p in 0 until factor) {
                val taps = phaseTaps[p]
                var acc = 0.0
                var idx = writeIndex
                for (k in 0 until history) {
                    acc += taps[k] * line[idx]
                    idx++
                }
                val v = abs(acc)
                if (v > peak) peak = v
            }
        }
    }

    /** Pushes silence so the last real samples pass the filter's centre. */
    fun flush() {
        val zeros = FloatArray(channels)
        repeat(history) { push(zeros, 0) }
    }

    /** The peak since the last call; resets it. */
    fun takePeak(): Float {
        val value = peak
        peak = 0.0
        return value.toFloat()
    }

    companion object {
        const val TAPS = 49
    }
}
