package com.sonus.sonus_next.mix

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * App Update 1.7 Audio Lab, F2-2: normalised biquad coefficients
 * (a0 = 1), designed with the RBJ Audio EQ Cookbook formulas.
 */
data class BiquadCoefficients(
    val b0: Double,
    val b1: Double,
    val b2: Double,
    val a1: Double,
    val a2: Double,
) {
    /** Magnitude response in dB at [frequency] for [sampleRate]. */
    fun magnitudeDb(frequency: Double, sampleRate: Int): Double {
        val w = 2 * PI * frequency / sampleRate
        val c1 = cos(w)
        val s1 = sin(w)
        val c2 = cos(2 * w)
        val s2 = sin(2 * w)
        val nr = b0 + b1 * c1 + b2 * c2
        val ni = -(b1 * s1 + b2 * s2)
        val dr = 1 + a1 * c1 + a2 * c2
        val di = -(a1 * s1 + a2 * s2)
        val mag = sqrt((nr * nr + ni * ni) / (dr * dr + di * di))
        return 20 * kotlin.math.log10(mag)
    }

    companion object {
        val IDENTITY = BiquadCoefficients(1.0, 0.0, 0.0, 0.0, 0.0)

        fun lowShelf(sampleRate: Int, frequency: Double, gainDb: Double, slope: Double = 1.0) =
            shelf(sampleRate, frequency, gainDb, slope, low = true)

        fun highShelf(sampleRate: Int, frequency: Double, gainDb: Double, slope: Double = 1.0) =
            shelf(sampleRate, frequency, gainDb, slope, low = false)

        fun peaking(sampleRate: Int, frequency: Double, gainDb: Double, q: Double): BiquadCoefficients {
            if (gainDb == 0.0) return IDENTITY
            val a = 10.0.pow(gainDb / 40)
            val w0 = 2 * PI * frequency / sampleRate
            val alpha = sin(w0) / (2 * q)
            val cw = cos(w0)
            return normalise(
                1 + alpha * a, -2 * cw, 1 - alpha * a,
                1 + alpha / a, -2 * cw, 1 - alpha / a,
            )
        }

        fun lowPass(sampleRate: Int, frequency: Double, q: Double = SQRT_HALF): BiquadCoefficients {
            val w0 = 2 * PI * frequency / sampleRate
            val alpha = sin(w0) / (2 * q)
            val cw = cos(w0)
            return normalise(
                (1 - cw) / 2, 1 - cw, (1 - cw) / 2,
                1 + alpha, -2 * cw, 1 - alpha,
            )
        }

        fun highPass(sampleRate: Int, frequency: Double, q: Double = SQRT_HALF): BiquadCoefficients {
            val w0 = 2 * PI * frequency / sampleRate
            val alpha = sin(w0) / (2 * q)
            val cw = cos(w0)
            return normalise(
                (1 + cw) / 2, -(1 + cw), (1 + cw) / 2,
                1 + alpha, -2 * cw, 1 - alpha,
            )
        }

        private fun shelf(
            sampleRate: Int,
            frequency: Double,
            gainDb: Double,
            slope: Double,
            low: Boolean,
        ): BiquadCoefficients {
            if (gainDb == 0.0) return IDENTITY
            val a = 10.0.pow(gainDb / 40)
            val w0 = 2 * PI * frequency / sampleRate
            val cw = cos(w0)
            val alpha = sin(w0) / 2 * sqrt((a + 1 / a) * (1 / slope - 1) + 2)
            val sa = 2 * sqrt(a) * alpha
            return if (low) {
                normalise(
                    a * ((a + 1) - (a - 1) * cw + sa),
                    2 * a * ((a - 1) - (a + 1) * cw),
                    a * ((a + 1) - (a - 1) * cw - sa),
                    (a + 1) + (a - 1) * cw + sa,
                    -2 * ((a - 1) + (a + 1) * cw),
                    (a + 1) + (a - 1) * cw - sa,
                )
            } else {
                normalise(
                    a * ((a + 1) + (a - 1) * cw + sa),
                    -2 * a * ((a - 1) + (a + 1) * cw),
                    a * ((a + 1) + (a - 1) * cw - sa),
                    (a + 1) - (a - 1) * cw + sa,
                    2 * ((a - 1) - (a + 1) * cw),
                    (a + 1) - (a - 1) * cw - sa,
                )
            }
        }

        private fun normalise(
            b0: Double, b1: Double, b2: Double,
            a0: Double, a1: Double, a2: Double,
        ) = BiquadCoefficients(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)

        private val SQRT_HALF = sqrt(0.5)
    }
}

/**
 * One stereo biquad in transposed direct form II, in double precision.
 * New coefficients are reached by interpolating over a block, so a moving
 * EQ (for example a bass swap) has no zipper noise.
 */
class StereoBiquad {
    private var c = BiquadCoefficients.IDENTITY
    private var target = BiquadCoefficients.IDENTITY
    private var zl1 = 0.0
    private var zl2 = 0.0
    private var zr1 = 0.0
    private var zr2 = 0.0

    /** Whether the filter is exactly a pass-through right now. */
    val isIdentity: Boolean get() = c == BiquadCoefficients.IDENTITY && target == BiquadCoefficients.IDENTITY

    fun setTarget(coefficients: BiquadCoefficients) {
        target = coefficients
    }

    fun reset() {
        zl1 = 0.0; zl2 = 0.0; zr1 = 0.0; zr2 = 0.0
        c = target
    }

    /** Filters [frames] interleaved stereo frames of [buf] in place. */
    fun process(buf: FloatArray, offsetFrames: Int, frames: Int) {
        if (frames <= 0) return
        if (isIdentity) return
        val from = c
        val to = target
        val moving = from != to
        var b0 = from.b0; var b1 = from.b1; var b2 = from.b2; var a1 = from.a1; var a2 = from.a2
        val step = 1.0 / frames
        for (n in 0 until frames) {
            if (moving) {
                val t = (n + 1) * step
                b0 = from.b0 + (to.b0 - from.b0) * t
                b1 = from.b1 + (to.b1 - from.b1) * t
                b2 = from.b2 + (to.b2 - from.b2) * t
                a1 = from.a1 + (to.a1 - from.a1) * t
                a2 = from.a2 + (to.a2 - from.a2) * t
            }
            val i = (offsetFrames + n) * 2
            val xl = buf[i].toDouble()
            val yl = b0 * xl + zl1
            zl1 = b1 * xl - a1 * yl + zl2
            zl2 = b2 * xl - a2 * yl
            val xr = buf[i + 1].toDouble()
            val yr = b0 * xr + zr1
            zr1 = b1 * xr - a1 * yr + zr2
            zr2 = b2 * xr - a2 * yr
            buf[i] = yl.toFloat()
            buf[i + 1] = yr.toFloat()
        }
        c = to
        if (c == BiquadCoefficients.IDENTITY && abs(zl1) + abs(zl2) + abs(zr1) + abs(zr2) < 1e-20) reset()
    }

    private fun abs(v: Double) = kotlin.math.abs(v)
}

/**
 * A deck's three-band EQ: low shelf, mid peak and high shelf. Gains move
 * towards their targets in small steps per block, so changes are smooth.
 * At 0 dB everywhere it is an exact pass-through (no processing at all).
 */
class DeckEq(private val sampleRate: Int) {
    var lowFrequency = 200.0
    var midFrequency = 1000.0
    var midQ = 0.8
    var highFrequency = 4000.0

    private val low = StereoBiquad()
    private val mid = StereoBiquad()
    private val high = StereoBiquad()

    private var lowDb = 0.0
    private var midDb = 0.0
    private var highDb = 0.0
    private var lowTarget = 0.0
    private var midTarget = 0.0
    private var highTarget = 0.0

    /** Gains in dB; reached smoothly at up to [MAX_DB_PER_BLOCK] per block. */
    fun setGains(lowDb: Double, midDb: Double, highDb: Double) {
        lowTarget = lowDb.coerceIn(-MAX_CUT_DB, MAX_BOOST_DB)
        midTarget = midDb.coerceIn(-MAX_CUT_DB, MAX_BOOST_DB)
        highTarget = highDb.coerceIn(-MAX_CUT_DB, MAX_BOOST_DB)
    }

    /** Jumps to the targets (for a deck that is not sounding). */
    fun settle() {
        lowDb = lowTarget; midDb = midTarget; highDb = highTarget
        low.setTarget(BiquadCoefficients.lowShelf(sampleRate, lowFrequency, lowDb)); low.reset()
        mid.setTarget(BiquadCoefficients.peaking(sampleRate, midFrequency, midDb, midQ)); mid.reset()
        high.setTarget(BiquadCoefficients.highShelf(sampleRate, highFrequency, highDb)); high.reset()
    }

    fun process(buf: FloatArray, offsetFrames: Int, frames: Int) {
        var done = 0
        while (done < frames) {
            val n = minOf(SUB_BLOCK, frames - done)
            lowDb = approach(lowDb, lowTarget)
            midDb = approach(midDb, midTarget)
            highDb = approach(highDb, highTarget)
            low.setTarget(BiquadCoefficients.lowShelf(sampleRate, lowFrequency, lowDb))
            mid.setTarget(BiquadCoefficients.peaking(sampleRate, midFrequency, midDb, midQ))
            high.setTarget(BiquadCoefficients.highShelf(sampleRate, highFrequency, highDb))
            low.process(buf, offsetFrames + done, n)
            mid.process(buf, offsetFrames + done, n)
            high.process(buf, offsetFrames + done, n)
            done += n
        }
    }

    private fun approach(current: Double, target: Double): Double {
        val d = target - current
        return if (kotlin.math.abs(d) <= MAX_DB_PER_BLOCK) target else current + MAX_DB_PER_BLOCK * kotlin.math.sign(d)
    }

    companion object {
        const val SUB_BLOCK = 32
        const val MAX_DB_PER_BLOCK = 0.25
        const val MAX_BOOST_DB = 12.0

        /** Deep enough for a bass kill in a swap. */
        const val MAX_CUT_DB = 40.0
    }
}
