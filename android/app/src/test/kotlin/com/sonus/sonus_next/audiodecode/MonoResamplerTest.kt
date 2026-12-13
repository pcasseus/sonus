package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.log10
import kotlin.random.Random

class MonoResamplerTest {
    private fun resampleAll(
        input: FloatArray,
        channels: Int,
        inputRate: Int,
        outputRate: Int,
        blockFrames: Int = 4096,
    ): FloatArray {
        val resampler = MonoResampler(inputRate, outputRate)
        val frames = input.size / channels
        val out = ArrayList<Float>()
        var frame = 0
        while (frame < frames) {
            val n = minOf(blockFrames, frames - frame)
            val block = input.copyOfRange(frame * channels, (frame + n) * channels)
            resampler.process(block, n, channels).forEach { out.add(it) }
            frame += n
        }
        resampler.flush().forEach { out.add(it) }
        return out.toFloatArray()
    }

    private fun expectedFrames(inputFrames: Int, inputRate: Int, outputRate: Int): Int =
        ceil(inputFrames.toDouble() * outputRate / inputRate).toInt()

    @Test
    fun outputLengthFollowsTheRateRatio() {
        for ((inputRate, outputRate) in listOf(
            44100 to 11025,
            48000 to 11025,
            44100 to 22050,
            48000 to 22050,
            96000 to 11025,
            8000 to 11025,
        )) {
            for (inputFrames in listOf(inputRate * 2, inputRate * 2 + 1, 1, 777)) {
                val input = TestSignals.sine(440.0, inputRate, inputFrames)
                val out = resampleAll(input, 1, inputRate, outputRate)
                assertEquals(
                    "$inputRate -> $outputRate, $inputFrames frames",
                    expectedFrames(inputFrames, inputRate, outputRate),
                    out.size,
                )
            }
        }
    }

    @Test
    fun inBandToneKeepsItsLevelAndFrequency() {
        for ((inputRate, outputRate) in listOf(44100 to 11025, 48000 to 11025, 48000 to 22050)) {
            val input = TestSignals.sine(440.0, inputRate, inputRate * 2, amplitude = 0.5)
            val out = resampleAll(input, 1, inputRate, outputRate)
            // Skip the edges, where the filter sees the zero padding.
            val from = outputRate / 4
            val to = out.size - outputRate / 4
            val rms = TestSignals.rms(out, from, to)
            assertEquals("$inputRate -> $outputRate level", 0.5 / Math.sqrt(2.0), rms, 0.005)
            val seconds = (to - from).toDouble() / outputRate
            val frequency = TestSignals.risingCrossings(out, from, to) / seconds
            assertEquals("$inputRate -> $outputRate frequency", 440.0, frequency, 2.0)
        }
    }

    @Test
    fun contentAboveTheOutputNyquistIsAttenuatedNotAliased() {
        // 11025 Hz output: Nyquist 5512.5 Hz. 8 kHz would alias to 3025 Hz.
        for (inputRate in listOf(44100, 48000)) {
            val input = TestSignals.sine(8000.0, inputRate, inputRate * 2, amplitude = 0.5)
            val out = resampleAll(input, 1, inputRate, 11025)
            val rms = TestSignals.rms(out, 2756, out.size - 2756)
            val db = 20 * log10(rms / (0.5 / Math.sqrt(2.0)))
            assertTrue("8 kHz from $inputRate Hz is only $db dB down", db < -40.0)
        }
    }

    @Test
    fun steadyLevelPassesUnchanged() {
        val input = FloatArray(44100) { 0.25f }
        val out = resampleAll(input, 1, 44100, 11025)
        for (i in 200 until out.size - 200) assertEquals(0.25f, out[i], 1e-4f)
    }

    @Test
    fun stereoIsAveragedToMono() {
        val left = TestSignals.sine(440.0, 44100, 44100)
        val inverted = FloatArray(left.size) { -left[it] }
        val cancelled = resampleAll(TestSignals.interleave(left, inverted), 2, 44100, 11025)
        assertTrue(TestSignals.rms(cancelled) < 1e-6)

        val same = resampleAll(TestSignals.interleave(left, left), 2, 44100, 11025)
        val mono = resampleAll(left, 1, 44100, 11025)
        assertArrayEquals(mono, same, 1e-6f)
    }

    @Test
    fun multichannelIsAveraged() {
        val frames = 4410
        val ones = FloatArray(frames) { 0.6f }
        val zeros = FloatArray(frames)
        val out = resampleAll(TestSignals.interleave(ones, zeros, zeros), 3, 44100, 11025)
        for (i in 200 until out.size - 200) assertEquals(0.2f, out[i], 1e-4f)
    }

    @Test
    fun blockSizeNeverChangesTheOutput() {
        val random = Random(7)
        val input = FloatArray(48000 * 2) { random.nextFloat() * 2f - 1f }
        val whole = resampleAll(input, 2, 48000, 11025, blockFrames = Int.MAX_VALUE)
        for (blockFrames in listOf(1, 13, 1024, 4800)) {
            val split = resampleAll(input, 2, 48000, 11025, blockFrames = blockFrames)
            assertArrayEquals("block $blockFrames", whole, split, 0f)
        }
    }

    @Test
    fun timingIsPreservedAcrossRates() {
        // An impulse 0.1 s in stays 0.1 s in at the analysis rate.
        for ((inputRate, outputRate) in listOf(44100 to 11025, 48000 to 11025, 48000 to 22050)) {
            val input = FloatArray(inputRate) { 0f }
            input[inputRate / 10] = 1f
            val out = resampleAll(input, 1, inputRate, outputRate)
            val peak = out.indices.maxByOrNull { abs(out[it]) }!!
            assertEquals("$inputRate -> $outputRate", outputRate / 10.0, peak.toDouble(), 1.0)
        }
    }

    @Test
    fun equalRatesPassThrough() {
        val input = TestSignals.sine(440.0, 11025, 11025)
        val out = resampleAll(input, 1, 11025, 11025)
        assertArrayEquals(input, out, 0f)
    }

    @Test
    fun emptyInputGivesEmptyOutput() {
        val resampler = MonoResampler(44100, 11025)
        assertEquals(0, resampler.process(FloatArray(0), 0, 2).size)
        assertEquals(0, resampler.flush().size)
    }

    @Test(expected = IllegalStateException::class)
    fun processAfterFlushIsRefused() {
        val resampler = MonoResampler(44100, 11025)
        resampler.flush()
        resampler.process(FloatArray(2), 1, 2)
    }

    @Test
    fun ratesWithTooManyPhasesStillResampleCorrectly() {
        // 44101 Hz to 11025 Hz has 11025 phases, above the precomputed limit,
        // so the taps are computed per output.
        val rate = 44101
        val tone = TestSignals.sine(440.0, rate, rate * 2, amplitude = 0.5)
        val out = resampleAll(tone, 1, rate, 11025, blockFrames = 3000)
        assertEquals(expectedFrames(tone.size, rate, 11025), out.size)
        val from = 2000
        val to = out.size - 2000
        assertEquals(0.5 / Math.sqrt(2.0), TestSignals.rms(out, from, to), 0.005)
        val hz = TestSignals.risingCrossings(out, from, to) * 11025.0 / (to - from)
        assertEquals(440.0, hz, 2.0)
    }

    @Test
    fun resamplingIsFastEnoughForDeviceDecoding() {
        // F0-1-D: the earlier per-tap kernel ran 60 s of 48 kHz stereo in
        // about 3 s on a desktop JVM and held phone decoding near 15-20x real
        // time. The polyphase version must be several times faster.
        val rate = 48000
        val block = 1152
        val tone = TestSignals.interleave(
            TestSignals.sine(440.0, rate, block, amplitude = 0.5),
            TestSignals.sine(660.0, rate, block, amplitude = 0.5),
        )
        fun run(seconds: Int): Long {
            val resampler = MonoResampler(rate, 11025)
            val started = System.nanoTime()
            repeat(rate * seconds / block) { resampler.process(tone, block, 2) }
            resampler.flush()
            return System.nanoTime() - started
        }
        run(10) // warm up the JIT
        val elapsedMs = run(60) / 1_000_000.0
        assertTrue("60 s of audio took $elapsedMs ms", elapsedMs < 1000.0)
    }
}
