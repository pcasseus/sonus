package com.sonus.sonus_next.audiodecode

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/**
 * Streaming down-mix to mono plus sample-rate conversion, for analysis.
 *
 * Every channel is averaged into one. The result is resampled with a
 * Blackman-windowed sinc low-pass whose cutoff is 90 % of the lower Nyquist
 * frequency, so content above the output's Nyquist is attenuated rather
 * than aliased. Output sample n sits at input position
 * n * inputRate / outputRate, computed exactly in integers from the count,
 * so the timeline never drifts however the input is split into blocks.
 *
 * Polyphase: with the rates reduced to P/Q, every output falls on one of Q
 * fractional phases, and each phase's normalised taps are computed once
 * (F0-1-D: computing the kernel per tap limited decoding to about 20x
 * real time on the device). Rate pairs with more than [MAX_PHASES] phases
 * compute their taps per output instead.
 *
 * Feeding the same audio in different block sizes gives identical output.
 */
class MonoResampler(
    val inputRate: Int,
    val outputRate: Int,
    zeroCrossings: Int = 16,
) {
    init {
        require(inputRate > 0) { "inputRate must be positive" }
        require(outputRate > 0) { "outputRate must be positive" }
        require(zeroCrossings > 0) { "zeroCrossings must be positive" }
    }

    private val passThrough = inputRate == outputRate

    // Cutoff in cycles per input sample.
    private val cutoff = 0.5 * min(1.0, outputRate.toDouble() / inputRate) * 0.9

    /** Kernel half-width, in input samples. */
    val halfWidth: Int = if (passThrough) 0 else ceil(zeroCrossings / (2 * cutoff)).toInt()

    private val table: FloatArray = if (passThrough) FloatArray(0) else buildTable()

    // The rate ratio in lowest terms: output n is at input n * step / phases.
    private val divisor = gcd(inputRate, outputRate)
    private val step = (inputRate / divisor).toLong()
    private val phases = (outputRate / divisor).toLong()

    /** Taps per output: input samples centre - halfWidth + 1 .. centre + halfWidth. */
    private val taps = 2 * halfWidth

    // Normalised taps, phase by phase; null when there are too many phases.
    private val phaseTaps: FloatArray? =
        if (passThrough || phases > MAX_PHASES || phases * taps > MAX_TABLE_TAPS) {
            null
        } else {
            buildPhaseTaps()
        }
    private val scratchTaps = FloatArray(taps)

    private var buffer = FloatArray(maxOf(4096, 4 * halfWidth + 4))
    private var bufferStart = 0L // absolute input index of buffer[0]
    private var bufferLength = 0
    private var inputCount = 0L
    private var outputCount = 0L
    private var flushed = false

    val inputFrames: Long get() = inputCount
    val outputFrames: Long get() = outputCount

    /** Adds [frameCount] interleaved frames; returns the mono output now ready. */
    fun process(interleaved: FloatArray, frameCount: Int, channels: Int): FloatArray {
        check(!flushed) { "process after flush" }
        require(channels > 0) { "channels must be positive" }
        require(frameCount >= 0 && frameCount * channels <= interleaved.size) {
            "frameCount exceeds the samples given"
        }
        if (frameCount == 0) return FloatArray(0)

        if (passThrough) {
            inputCount += frameCount
            outputCount += frameCount
            return downmix(interleaved, frameCount, channels)
        }

        append(interleaved, frameCount, channels)
        return produce(final = false)
    }

    /** Ends the stream; returns the remaining output. */
    fun flush(): FloatArray {
        check(!flushed) { "flush twice" }
        flushed = true
        return if (passThrough) FloatArray(0) else produce(final = true)
    }

    private fun downmix(interleaved: FloatArray, frameCount: Int, channels: Int): FloatArray {
        val out = FloatArray(frameCount)
        if (channels == 1) {
            System.arraycopy(interleaved, 0, out, 0, frameCount)
            return out
        }
        var i = 0
        for (frame in 0 until frameCount) {
            var sum = 0f
            for (c in 0 until channels) sum += interleaved[i++]
            out[frame] = sum / channels
        }
        return out
    }

    private fun append(interleaved: FloatArray, frameCount: Int, channels: Int) {
        // Release history no output can need any more.
        val keepFrom = centreOf(outputCount) - halfWidth
        if (keepFrom > bufferStart) {
            val drop = min((keepFrom - bufferStart).toInt(), bufferLength)
            System.arraycopy(buffer, drop, buffer, 0, bufferLength - drop)
            bufferLength -= drop
            bufferStart += drop
        }
        if (bufferLength + frameCount > buffer.size) {
            buffer = buffer.copyOf(maxOf(buffer.size * 2, bufferLength + frameCount))
        }
        val mono = downmix(interleaved, frameCount, channels)
        System.arraycopy(mono, 0, buffer, bufferLength, frameCount)
        bufferLength += frameCount
        inputCount += frameCount
    }

    /** The input sample at or before output [outputIndex]'s position. */
    private fun centreOf(outputIndex: Long): Long = outputIndex * step / phases

    private fun produce(final: Boolean): FloatArray {
        var out = FloatArray(64)
        var produced = 0

        while (true) {
            val scaled = outputCount * step // position * phases
            val centre = scaled / phases
            if (final) {
                if (scaled >= inputCount * phases) break
            } else if (centre + halfWidth >= inputCount) {
                break
            }
            val phase = (scaled - centre * phases).toInt()

            val coefficients: FloatArray
            val offset: Int
            if (phaseTaps != null) {
                coefficients = phaseTaps
                offset = phase * taps
            } else {
                fillTaps(phase.toDouble() / phases, scratchTaps, 0)
                coefficients = scratchTaps
                offset = 0
            }

            val first = centre - halfWidth + 1
            val start = first - bufferStart
            var acc = 0.0
            if (start >= 0 && first + taps <= inputCount) {
                var index = start.toInt()
                var j = offset
                val end = offset + taps
                while (j < end) {
                    acc += coefficients[j] * buffer[index]
                    j++
                    index++
                }
            } else {
                // The window reaches before the start or past the end of the
                // stream: those samples are silence.
                for (j in 0 until taps) {
                    val k = first + j
                    if (k >= bufferStart && k < inputCount) {
                        acc += coefficients[offset + j] * buffer[(k - bufferStart).toInt()]
                    }
                }
            }

            if (produced == out.size) out = out.copyOf(out.size * 2)
            out[produced++] = acc.toFloat()
            outputCount++
        }
        return out.copyOf(produced)
    }

    private fun buildPhaseTaps(): FloatArray {
        val all = FloatArray((phases * taps).toInt())
        for (phase in 0 until phases.toInt()) {
            fillTaps(phase.toDouble() / phases, all, phase * taps)
        }
        return all
    }

    /**
     * The taps for an output [fraction] of an input sample past its centre,
     * scaled to sum to one so that the level (and DC) is preserved.
     */
    private fun fillTaps(fraction: Double, into: FloatArray, offset: Int) {
        var sum = 0.0
        for (j in 0 until taps) {
            // Distance from the output position to input centre - halfWidth + 1 + j.
            val w = kernel(abs(fraction + (halfWidth - 1 - j)))
            into[offset + j] = w
            sum += w
        }
        if (sum > 1e-9) {
            for (j in 0 until taps) into[offset + j] = (into[offset + j] / sum).toFloat()
        }
    }

    private fun kernel(x: Double): Float {
        if (x >= halfWidth) return 0f
        val position = x * TABLE_RESOLUTION
        val index = position.toInt()
        val fraction = (position - index).toFloat()
        return table[index] * (1f - fraction) + table[index + 1] * fraction
    }

    private fun buildTable(): FloatArray {
        val size = halfWidth * TABLE_RESOLUTION + 2
        val values = FloatArray(size)
        for (j in 0 until size) {
            val x = j.toDouble() / TABLE_RESOLUTION
            if (x >= halfWidth) continue
            val arg = 2.0 * cutoff * x
            val sinc = if (arg == 0.0) 1.0 else sin(PI * arg) / (PI * arg)
            val r = x / halfWidth
            val window = 0.42 + 0.5 * cos(PI * r) + 0.08 * cos(2 * PI * r)
            values[j] = (2.0 * cutoff * sinc * window).toFloat()
        }
        return values
    }

    private companion object {
        const val TABLE_RESOLUTION = 64

        /** Above this many phases the taps are computed per output. */
        const val MAX_PHASES = 4096L

        /** At most 4 MB of precomputed taps. */
        const val MAX_TABLE_TAPS = 1L shl 20

        tailrec fun gcd(a: Int, b: Int): Int = if (b == 0) a else gcd(b, a % b)
    }
}
