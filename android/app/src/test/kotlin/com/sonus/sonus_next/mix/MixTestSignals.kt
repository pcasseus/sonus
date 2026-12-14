package com.sonus.sonus_next.mix

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.sin
import kotlin.math.sqrt

/** Generated stereo fixtures for the mixer tests: no recorded audio. */
object MixTestSignals {
    fun stereoSine(frequency: Double, sampleRate: Int, frames: Int, amplitude: Double = 0.5, phase: Double = 0.0): FloatArray {
        val out = FloatArray(frames * 2)
        for (i in 0 until frames) {
            val v = (amplitude * sin(2 * PI * frequency * i / sampleRate + phase)).toFloat()
            out[i * 2] = v
            out[i * 2 + 1] = v
        }
        return out
    }

    /** Deterministic white noise, independent per channel. */
    fun stereoNoise(frames: Int, amplitude: Double = 0.25, seed: Long = 1): FloatArray {
        val rnd = java.util.Random(seed)
        return FloatArray(frames * 2) { ((rnd.nextDouble() * 2 - 1) * amplitude).toFloat() }
    }

    fun constant(frames: Int, value: Float): FloatArray = FloatArray(frames * 2) { value }

    fun left(stereo: FloatArray): FloatArray = FloatArray(stereo.size / 2) { stereo[it * 2] }

    fun rms(x: FloatArray, from: Int = 0, to: Int = x.size): Double {
        var s = 0.0
        for (i in from until to) s += x[i].toDouble() * x[i]
        return sqrt(s / (to - from))
    }

    fun db(v: Double): Double = 20 * log10(v)

    fun peak(x: FloatArray): Double = x.maxOf { abs(it.toDouble()) }

    /** Interleaved stereo float frames as a little-endian 16-bit PCM buffer. */
    fun int16Buffer(stereo: FloatArray, channels: Int = 2): ByteBuffer {
        val frames = stereo.size / 2
        val b = ByteBuffer.allocate(frames * channels * 2).order(ByteOrder.nativeOrder())
        for (f in 0 until frames) {
            for (c in 0 until channels) {
                val v = stereo[f * 2 + minOf(c, 1)]
                b.putShort((v * 32767f).toInt().coerceIn(-32768, 32767).toShort())
            }
        }
        b.flip()
        return b
    }

    fun floatBuffer(stereo: FloatArray): ByteBuffer {
        val b = ByteBuffer.allocate(stereo.size * 4).order(ByteOrder.nativeOrder())
        for (v in stereo) b.putFloat(v)
        b.flip()
        return b
    }

    /**
     * Amplitude of the [frequency] component (single-bin DFT) and the RMS
     * of everything else, for a THD+N-style measurement.
     */
    fun toneAndResidual(x: FloatArray, frequency: Double, sampleRate: Int): Pair<Double, Double> {
        val n = x.size
        var re = 0.0
        var im = 0.0
        for (i in 0 until n) {
            val a = 2 * PI * frequency * i / sampleRate
            re += x[i] * kotlin.math.cos(a)
            im += x[i] * sin(a)
        }
        val amp = 2 * sqrt(re * re + im * im) / n
        val phase = kotlin.math.atan2(-im, re)
        var res = 0.0
        for (i in 0 until n) {
            val fit = amp * kotlin.math.cos(2 * PI * frequency * i / sampleRate + phase)
            val d = x[i] - fit
            res += d * d
        }
        return amp to sqrt(res / n)
    }

    /** Writes a 32-bit float stereo WAV (offline evidence for listening). */
    fun writeWav(file: File, stereo: FloatArray, sampleRate: Int) {
        file.parentFile?.mkdirs()
        val data = ByteBuffer.allocate(stereo.size * 4).order(ByteOrder.LITTLE_ENDIAN)
        for (v in stereo) data.putFloat(v)
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray()).putInt(36 + data.capacity()).put("WAVE".toByteArray())
        header.put("fmt ".toByteArray()).putInt(16).putShort(3).putShort(2)
            .putInt(sampleRate).putInt(sampleRate * 8).putShort(8).putShort(32)
        header.put("data".toByteArray()).putInt(data.capacity())
        RandomAccessFile(file, "rw").use {
            it.setLength(0)
            it.write(header.array())
            it.write(data.array())
        }
    }

    /** Where offline renders go: `-Dsonus.mixEvidenceDir=...`, else nowhere. */
    fun evidenceDir(): File? = System.getProperty("sonus.mixEvidenceDir")?.let { File(it) }
}
