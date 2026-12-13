package com.sonus.sonus_next.audiodecode

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.sin

/**
 * Streaming down-mix to mono plus sample-rate conversion, for analysis.
 *
 * Every channel is averaged into one. The result is resampled with a
 * Blackman-windowed sinc low-pass whose cutoff is 90 % of the lower Nyquist
 * frequency, so content above the output's Nyquist is attenuated rather
 * than aliased. Output sample n sits at input position
 * n * inputRate / outputRate, computed from the count each time, so the
 * timeline never drifts however the input is split into blocks.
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
        val keepFrom = floor(positionOf(outputCount)).toLong() - halfWidth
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

    private fun positionOf(outputIndex: Long): Double =
        outputIndex.toDouble() * inputRate / outputRate

    private fun produce(final: Boolean): FloatArray {
        var out = FloatArray(64)
        var produced = 0

        while (true) {
            val t = positionOf(outputCount)
            if (final) {
                if (t >= inputCount) break
            } else if (floor(t).toLong() + halfWidth >= inputCount) {
                break
            }

            val centre = floor(t).toLong()
            var acc = 0.0
            var weightSum = 0.0
            var k = centre - halfWidth + 1
            val last = centre + halfWidth
            while (k <= last) {
                val w = kernel(abs(t - k))
                if (w != 0f) {
                    val sample = if (k < bufferStart || k >= inputCount) {
                        0f
                    } else {
                        buffer[(k - bufferStart).toInt()]
                    }
                    acc += w * sample
                    weightSum += w
                }
                k++
            }

            if (produced == out.size) out = out.copyOf(out.size * 2)
            out[produced++] = if (weightSum > 1e-9) (acc / weightSum).toFloat() else 0f
            outputCount++
        }
        return out.copyOf(produced)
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
    }
}
