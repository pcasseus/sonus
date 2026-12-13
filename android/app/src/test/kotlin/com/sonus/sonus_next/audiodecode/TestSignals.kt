package com.sonus.sonus_next.audiodecode

import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.sqrt

/** Generated audio fixtures: no recorded or copyrighted audio is used. */
object TestSignals {
    fun sine(frequency: Double, sampleRate: Int, frames: Int, amplitude: Double = 0.5): FloatArray =
        FloatArray(frames) { i -> (amplitude * sin(2 * PI * frequency * i / sampleRate)).toFloat() }

    /** Interleaves per-channel arrays of equal length. */
    fun interleave(vararg channels: FloatArray): FloatArray {
        val frames = channels.first().size
        val out = FloatArray(frames * channels.size)
        for (f in 0 until frames) {
            for (c in channels.indices) out[f * channels.size + c] = channels[c][f]
        }
        return out
    }

    fun rms(samples: FloatArray, from: Int = 0, to: Int = samples.size): Double {
        var sum = 0.0
        for (i in from until to) sum += samples[i].toDouble() * samples[i]
        return sqrt(sum / (to - from))
    }

    /** Rising zero crossings between [from] and [to]. */
    fun risingCrossings(samples: FloatArray, from: Int, to: Int): Int {
        var count = 0
        for (i in from + 1 until to) if (samples[i - 1] < 0f && samples[i] >= 0f) count++
        return count
    }
}
