package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin
import kotlin.random.Random

class LevelMeterTest {
    private fun measure(
        interleaved: FloatArray,
        rate: Int,
        channels: Int,
        blockFrames: Int = 1024,
    ): List<LevelSegment> {
        val segments = ArrayList<LevelSegment>()
        val meter = LevelMeter(rate, channels) { segments.add(it) }
        val frames = interleaved.size / channels
        var frame = 0
        while (frame < frames) {
            val n = minOf(blockFrames, frames - frame)
            meter.process(interleaved.copyOfRange(frame * channels, (frame + n) * channels), n)
            frame += n
        }
        meter.finish()
        return segments
    }

    private fun lufs(weightedMeanSquare: Double) = -0.691 + 10 * log10(weightedMeanSquare)

    private fun dbfs(amplitude: Double) = 10.0.pow(amplitude / 20)

    private fun sine(hz: Double, rate: Int, frames: Int, amplitude: Double, phase: Double = 0.0) =
        FloatArray(frames) { (amplitude * sin(2 * PI * hz * it / rate + phase)).toFloat() }

    @Test
    fun kWeightingAt48kMatchesTheBs1770Coefficients() {
        // ITU-R BS.1770-4, Tables 1 and 2 (48 kHz).
        val filter = KWeightingFilter(48000)
        val shelfB = doubleArrayOf(1.53512485958697, -2.69169618940638, 1.19839281085285)
        val shelfA = doubleArrayOf(1.0, -1.69065929318241, 0.73248077421585)
        val highPassA = doubleArrayOf(1.0, -1.99004745483398, 0.99007225036621)
        for (i in 0..2) {
            assertEquals(shelfB[i], filter.shelfB[i], 1e-6)
            assertEquals(shelfA[i], filter.shelfA[i], 1e-6)
            assertEquals(highPassA[i], filter.highPassA[i], 1e-6)
        }
        assertEquals(listOf(1.0, -2.0, 1.0), filter.highPassB.toList())
    }

    @Test
    fun aStereo1kHzSineAtMinus23DbfsIsMinus23Lufs() {
        // EBU Tech 3341 calibration: 1 kHz, -23 dBFS in both channels reads -23.0 LUFS.
        for (rate in listOf(44100, 48000)) {
            val tone = sine(1000.0, rate, rate * 3, dbfs(-23.0))
            val segments = measure(TestSignals.interleave(tone, tone), rate, 2)
            assertEquals(30, segments.size)
            // Skip the first segment, where the filters settle.
            for (segment in segments.drop(1)) {
                assertEquals("$rate Hz segment ${segment.index}", -23.0, lufs(segment.weightedMeanSquare), 0.05)
            }
        }
    }

    @Test
    fun kWeightingShapeMatchesAnIndependentImplementationAcrossFrequencyAndRate() {
        // Reference: pyloudnorm 0.1.1, stereo sine at -20 dBFS, 10 s
        // integrated loudness. pyloudnorm rounds its filter constants and
        // reads about 0.04 dB low in absolute terms (BS.1770 gives -20.00
        // LUFS at 1 kHz; see the 48 kHz coefficient test), so the shape is
        // compared: the response relative to 1 kHz.
        val reference = mapOf(
            44100 to listOf(25.0 to -31.089, 100.0 to -21.863, 5000.0 to -16.720, 10000.0 to -16.692, 15000.0 to -16.691),
            48000 to listOf(25.0 to -31.089, 100.0 to -21.863, 5000.0 to -16.721, 10000.0 to -16.692, 15000.0 to -16.691),
            96000 to listOf(25.0 to -31.089, 100.0 to -21.863, 5000.0 to -16.724, 10000.0 to -16.693, 15000.0 to -16.691),
        )
        val reference1k = mapOf(44100 to -20.035, 48000 to -20.035, 96000 to -20.032)
        fun level(rate: Int, hz: Double): Double {
            val tone = sine(hz, rate, rate * 2, 0.1)
            val segments = measure(TestSignals.interleave(tone, tone), rate, 2)
            return lufs(segments.subList(10, 20).map { it.weightedMeanSquare }.average())
        }
        for ((rate, points) in reference) {
            val ours1k = level(rate, 1000.0)
            assertEquals("$rate Hz at 1 kHz (BS.1770 calibration)", -20.0, ours1k, 0.015)
            for ((hz, expected) in points) {
                val relative = level(rate, hz) - ours1k
                assertEquals("$rate Hz, $hz Hz", expected - reference1k.getValue(rate), relative, 0.05)
            }
        }
    }

    @Test
    fun aMono1kHzSineAtMinus20DbfsIsMinus23LufsMonoEquivalent() {
        // Mean square 0.005 is -23.01 dB; the K-filter gain at 1 kHz
        // (+0.691 dB) cancels the -0.691 offset.
        for (rate in listOf(44100, 48000)) {
            val segments = measure(sine(1000.0, rate, rate * 2, dbfs(-20.0)), rate, 1)
            for (segment in segments.drop(1)) {
                assertEquals("$rate Hz", -23.01, lufs(segment.weightedMeanSquare), 0.05)
            }
        }
    }

    @Test
    fun oneChannelOfTwoIsThreeDecibelsLower() {
        val rate = 48000
        val tone = sine(1000.0, rate, rate, dbfs(-20.0))
        val both = measure(TestSignals.interleave(tone, tone), rate, 2)[5].weightedMeanSquare
        val left = measure(TestSignals.interleave(tone, FloatArray(rate)), rate, 2)[5].weightedMeanSquare
        assertEquals(10 * log10(2.0), lufs(both) - lufs(left), 0.01)
    }

    @Test
    fun surroundChannelsUseTheBs1770Weights() {
        val rate = 48000
        val frames = rate
        val tone = sine(1000.0, rate, frames, dbfs(-20.0))
        fun only(channel: Int): Double {
            val buffer = FloatArray(frames * 6)
            for (f in 0 until frames) buffer[f * 6 + channel] = tone[f]
            return measure(buffer, rate, 6)[5].weightedMeanSquare
        }
        val front = only(0)
        assertEquals(0.0, only(3), 0.0) // LFE is excluded
        assertEquals(1.41, only(4) / front, 1e-9)
        assertEquals(1.0, only(2) / front, 1e-9)
        assertTrue(LevelMeter.knownLayout(6))
        assertTrue(!LevelMeter.knownLayout(3))
    }

    @Test
    fun lowFrequenciesAreAttenuatedLikeTheKCurve() {
        // The RLB high pass removes most of 20 Hz; 1 kHz is the reference.
        val rate = 48000
        val low = sine(20.0, rate, rate * 2, 0.5)
        val mid = sine(1000.0, rate, rate * 2, 0.5)
        val lowLevel = lufs(measure(low, rate, 1)[15].weightedMeanSquare)
        val midLevel = lufs(measure(mid, rate, 1)[15].weightedMeanSquare)
        assertTrue("20 Hz is ${midLevel - lowLevel} dB down", midLevel - lowLevel > 10.0)
    }

    @Test
    fun samplePeaksAreNotClampedAndOversAreCounted() {
        val signal = FloatArray(4800) { 0.5f }
        signal[100] = 1.25f
        signal[200] = -1.5f
        signal[300] = 1.0f
        val segment = measure(signal, 48000, 1).single()
        assertEquals(1.5f, segment.samplePeak, 0f)
        assertEquals(2, segment.overs)
        assertTrue(segment.truePeak >= segment.samplePeak)
    }

    @Test
    fun truePeakRecoversTheInterSamplePeakOfASine() {
        // A sine at a quarter of the rate, 45 degrees off the samples, has
        // sample peaks of 0.707 but a true peak of 1.0 (+3 dB).
        val rate = 48000
        val signal = sine(rate / 4.0, rate, rate, 1.0, phase = PI / 4)
        val segments = measure(signal, rate, 1)
        val samplePeak = segments.maxOf { it.samplePeak }
        val truePeak = segments.drop(1).dropLast(1).maxOf { it.truePeak }
        assertEquals(0.7071, samplePeak.toDouble(), 0.001)
        assertEquals(0.0, 20 * log10(truePeak.toDouble()), 0.1)
    }

    @Test
    fun truePeakAccuracyAcrossFrequencies() {
        // Reference: the analytic peak (the amplitude) of a pure sine.
        val random = Random(1770)
        for (rate in listOf(44100, 48000)) {
            for (hz in listOf(100.0, 1000.0, 5000.0, 10000.0, 15000.0, 0.4 * rate)) {
                // Documented limit: up to 0.36 x rate the band is -0.1..+0.15
                // dB; at 0.4 x rate the 49-tap filter under-reads up to 0.5 dB.
                val floor = if (hz > 0.36 * rate) -0.5 else -0.1
                val amplitude = 0.9
                val signal = sine(hz, rate, rate / 2, amplitude, phase = random.nextDouble(0.0, 2 * PI))
                val segments = measure(signal, rate, 1)
                val truePeak = segments.drop(1).dropLast(1).maxOf { it.truePeak }.toDouble()
                val samplePeak = segments.drop(1).dropLast(1).maxOf { it.samplePeak }.toDouble()
                val errorDb = 20 * log10(truePeak / amplitude)
                assertTrue("$rate Hz, $hz Hz: error $errorDb dB", errorDb > floor && errorDb < 0.15)
                assertTrue(truePeak >= samplePeak)
            }
        }
    }

    @Test
    fun truePeakIsAccurateWhereSamplesStraddleTheCrest() {
        // Worst case for sample peaks: commensurate tones whose crest falls
        // between two samples. Reference: the analytic amplitude. Measured
        // band (documented in LevelMeter): -0.04 to +0.11 dB.
        for (rate in listOf(44100, 48000)) {
            for (n in listOf(2.8, 3.0, 4.0, 5.0, 6.0, 8.0, 16.0, 32.0, 100.0)) {
                val phase = PI / 2 - PI / n
                val segments = measure(sine(rate / n, rate, rate / 4, 0.9, phase = phase), rate, 1)
                val inner = segments.drop(1).dropLast(1)
                val errorDb = 20 * log10(inner.maxOf { it.truePeak } / 0.9)
                assertTrue("$rate Hz, fs/$n: error $errorDb dB", errorDb > -0.1 && errorDb < 0.15)
            }
        }
    }

    @Test
    fun oversamplingFollowsTheSampleRate() {
        assertEquals(4, TruePeakEstimator(44100, 1).factor)
        assertEquals(4, TruePeakEstimator(48000, 1).factor)
        assertEquals(2, TruePeakEstimator(96000, 1).factor)
        assertEquals(1, TruePeakEstimator(192000, 1).factor)
    }

    @Test
    fun segmentsHaveExactBoundariesForEveryRate() {
        for (rate in listOf(44100, 48000, 44101, 22050, 8000)) {
            val frames = rate * 2 + 1234
            val segments = measure(FloatArray(frames) { 0.1f }, rate, 1, blockFrames = 777)
            assertEquals(frames.toLong(), segments.sumOf { it.frames.toLong() })
            segments.forEachIndexed { k, segment ->
                assertEquals(k, segment.index)
                val expected = ((k + 1).toLong() * rate / 10 - k.toLong() * rate / 10).toInt()
                if (k < segments.size - 1) assertEquals("$rate segment $k", expected, segment.frames)
            }
            assertTrue(segments.last().frames <= rate / 10 + 1)
        }
    }

    @Test
    fun blockSizeNeverChangesTheSegments() {
        val random = Random(7)
        val signal = FloatArray(48000 * 2) { random.nextFloat() * 2 - 1 }
        val a = measure(signal, 48000, 2, blockFrames = 1152)
        val b = measure(signal, 48000, 2, blockFrames = 4096)
        assertEquals(a, b)
    }

    @Test
    fun digitalSilenceMeasuresZero() {
        val segments = measure(FloatArray(48000 * 2), 48000, 2)
        assertTrue(segments.all { it.weightedMeanSquare == 0.0 && it.samplePeak == 0f && it.truePeak == 0f })
    }

    @Test(expected = IllegalStateException::class)
    fun processAfterFinishIsRefused() {
        val meter = LevelMeter(48000, 1) {}
        meter.finish()
        meter.process(FloatArray(10), 10)
    }

    @Test
    fun theMeterIsFastEnoughForDecoding() {
        // 60 s of 48 kHz stereo: K-weighting plus 4x true peak must stay well
        // above the 15x decoding target on the JVM.
        val rate = 48000
        val block = FloatArray(1152 * 2) { ((it * 31) % 200 - 100) / 100f }
        val meter = LevelMeter(rate, 2) {}
        repeat(rate * 10 / 1152) { meter.process(block, 1152) } // warm up
        val started = System.nanoTime()
        repeat(rate * 60 / 1152) { meter.process(block, 1152) }
        val elapsedMs = (System.nanoTime() - started) / 1e6
        assertTrue("60 s took $elapsedMs ms", elapsedMs < 1500)
    }
}
