package com.sonus.sonus_next.mix

import com.sonus.sonus_next.mix.MixTestSignals.db
import com.sonus.sonus_next.mix.MixTestSignals.left
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/** F2-1/F2-2: gain automation, ring, resampler, EQ and limiter. */
class MixDspTest {
    // ---- Gain automation --------------------------------------------------

    @Test
    fun `equal-power fade-out and fade-in keep constant power`() {
        val out = GainRamp(100, 1000, 1f, 0f, GainCurve.EQUAL_POWER)
        val inn = GainRamp(100, 1000, 0f, 1f, GainCurve.EQUAL_POWER)
        for (f in 0L..1200L step 7) {
            val p = out.gainAt(f).toDouble().let { it * it } + inn.gainAt(f).toDouble().let { it * it }
            assertEquals("power at $f", 1.0, p, 1e-5)
        }
        assertEquals(1f, out.gainAt(100))
        assertEquals(0f, out.gainAt(1100))
        assertEquals(0f, inn.gainAt(100))
        assertEquals(1f, inn.gainAt(1100))
    }

    @Test
    fun `every curve is continuous at its ends and monotonic`() {
        for (curve in GainCurve.entries) {
            val r = GainRamp(0, 4800, 1f, 0f, curve)
            var prev = r.gainAt(-1)
            for (f in 0L..4801L) {
                val g = r.gainAt(f)
                assertTrue("$curve rises at $f", g <= prev + 1e-6f)
                // No step larger than the ramp's average slope can explain.
                assertTrue("$curve jumps at $f", abs(g - prev) < 0.002f)
                prev = g
            }
            assertEquals(0f, r.gainAt(4800))
        }
    }

    @Test
    fun `curve keys are permanent`() {
        assertEquals(listOf("linear", "equalPower", "exponential"), GainCurve.entries.map { it.key })
        assertEquals(GainCurve.EQUAL_POWER, GainCurve.fromKey("equalPower"))
    }

    @Test
    fun `a new ramp takes over from the current gain without a jump`() {
        val s = GainSchedule(1f)
        s.add(GainRamp(0, 1000, 1f, 0f, GainCurve.LINEAR))
        val at500 = s.gainAt(500)
        s.add(GainRamp(500, 500, 0f, 1f, GainCurve.LINEAR)) // fromGain is replaced
        assertEquals(at500, s.gainAt(500), 1e-6f)
        assertEquals(1f, s.gainAt(1000), 1e-6f)
        assertEquals(1f, s.settledGain)
    }

    @Test
    fun `fill renders ramps per sample across block boundaries`() {
        val s = GainSchedule(0f)
        s.add(GainRamp(30, 64, 0f, 1f, GainCurve.LINEAR))
        val block = FloatArray(50)
        val all = ArrayList<Float>()
        for (b in 0 until 4) {
            s.fill(b * 50L, 50, block)
            all.addAll(block.toList())
        }
        for (f in 0 until 200) {
            val expected = when {
                f <= 30 -> 0f
                f >= 94 -> 1f
                else -> (f - 30) / 64f
            }
            assertEquals("frame $f", expected, all[f], 1e-6f)
        }
    }

    // ---- Ring --------------------------------------------------------------

    @Test
    fun `ring preserves order across wraparound and reports back-pressure`() {
        val ring = PcmRing(100)
        val src = FloatArray(160) { it.toFloat() } // 80 frames
        assertEquals(80, ring.write(src, 0, 80))
        assertEquals(20, ring.write(src, 0, 80)) // only 20 fit
        val dst = FloatArray(200)
        assertEquals(100, ring.read(dst, 0, 100))
        for (i in 0 until 160) assertEquals(i.toFloat(), dst[i])
        for (i in 0 until 40) assertEquals(i.toFloat(), dst[160 + i])
        // Wrap: write again past the end of the array.
        assertEquals(80, ring.write(src, 0, 80))
        assertEquals(80, ring.read(dst, 0, 100))
        for (i in 0 until 160) assertEquals(i.toFloat(), dst[i])
        assertEquals(180L, ring.readFrames)
    }

    @Test
    fun `flush discards old frames and keeps frames written after it`() {
        val ring = PcmRing(64)
        ring.write(MixTestSignals.constant(40, 1f), 0, 40)
        ring.flush()
        assertEquals(0, ring.availableFrames)
        assertEquals(64, ring.freeFrames)
        ring.write(MixTestSignals.constant(10, 2f), 0, 10)
        val dst = FloatArray(40)
        assertEquals(10, ring.read(dst, 0, 20))
        assertTrue(dst.take(20).all { it == 2f })
    }

    @Test
    fun `ring survives a concurrent producer and consumer with no loss or reordering`() {
        val ring = PcmRing(257)
        val total = 200_000
        val producer = Thread {
            var next = 0
            val buf = FloatArray(2 * 97)
            while (next < total) {
                val n = minOf(97, total - next)
                for (i in 0 until n) { buf[i * 2] = (next + i).toFloat(); buf[i * 2 + 1] = -(next + i).toFloat() }
                var done = 0
                while (done < n) done += ring.write(buf, done, n - done)
                next += n
            }
        }
        producer.start()
        val dst = FloatArray(2 * 61)
        var expected = 0
        while (expected < total) {
            val n = ring.read(dst, 0, 61)
            for (i in 0 until n) {
                assertEquals(expected.toFloat(), dst[i * 2])
                assertEquals(-expected.toFloat(), dst[i * 2 + 1])
                expected++
            }
        }
        producer.join()
    }

    // ---- Resampler ---------------------------------------------------------

    private fun resample(input: FloatArray, inRate: Int, outRate: Int): FloatArray {
        val r = StreamingResampler(inRate, outRate)
        val frames = input.size / 2
        val out = ArrayList<Float>()
        val chunk = 1000
        var pos = 0
        while (pos < frames) {
            val n = minOf(chunk, frames - pos)
            val buf = FloatArray(r.maxOutputFrames(n) * 2)
            val got = r.process(input, pos, n, buf)
            for (i in 0 until got * 2) out.add(buf[i])
            pos += n
        }
        val tail = FloatArray(r.maxOutputFrames(0) * 2)
        val got = r.finish(tail)
        for (i in 0 until got * 2) out.add(tail[i])
        return out.toFloatArray()
    }

    @Test
    fun `44_1 to 48 kHz keeps a 1 kHz tone clean, in time and at level`() {
        val inFrames = 44_100
        val out = resample(MixTestSignals.stereoSine(1000.0, 44_100, inFrames), 44_100, 48_000)
        val expectedFrames = inFrames * 48_000L / 44_100
        assertTrue("length ${out.size / 2} vs $expectedFrames", abs(out.size / 2 - expectedFrames) <= 2)
        // Steady-state section, away from the start and end transients.
        val mid = left(out).copyOfRange(4_800, 43_200)
        val (amp, residual) = MixTestSignals.toneAndResidual(mid, 1000.0, 48_000)
        assertEquals(0.5, amp, 0.0005)
        val thdN = db(residual / (amp / kotlin.math.sqrt(2.0)))
        assertTrue("THD+N $thdN dB", thdN < -80)
        // Timing: output frame m is input time m * 44100/48000 (no drift).
        val l = left(out)
        for (m in listOf(6_000, 24_000, 40_000)) {
            val expected = 0.5 * sin(2 * PI * 1000.0 * m / 48_000)
            assertEquals("frame $m", expected, l[m].toDouble(), 0.002)
        }
    }

    @Test
    fun `48 to 44_1 kHz removes content above the new Nyquist`() {
        // 23 kHz is above 22.05 kHz: it must not alias into the audio band.
        val out = resample(MixTestSignals.stereoSine(23_000.0, 48_000, 48_000), 48_000, 44_100)
        val mid = left(out).copyOfRange(4_410, 39_690)
        val level = db(MixTestSignals.rms(mid) * kotlin.math.sqrt(2.0) / 0.5)
        assertTrue("alias level $level dB", level < -60)
    }

    @Test
    fun `passband stays flat to 18 kHz`() {
        for (f in listOf(100.0, 5_000.0, 12_000.0, 18_000.0)) {
            val out = resample(MixTestSignals.stereoSine(f, 44_100, 44_100), 44_100, 48_000)
            val mid = left(out).copyOfRange(4_800, 43_200)
            val (amp, _) = MixTestSignals.toneAndResidual(mid, f, 48_000)
            assertEquals("gain at $f Hz", 0.0, db(amp / 0.5), 0.1)
        }
    }

    // ---- EQ ----------------------------------------------------------------

    @Test
    fun `RBJ designs have the requested gains`() {
        val fs = 48_000
        val ls = BiquadCoefficients.lowShelf(fs, 200.0, -12.0)
        assertEquals(-12.0, ls.magnitudeDb(20.0, fs), 0.3)
        assertEquals(0.0, ls.magnitudeDb(10_000.0, fs), 0.1)
        val hs = BiquadCoefficients.highShelf(fs, 4000.0, 6.0)
        assertEquals(6.0, hs.magnitudeDb(18_000.0, fs), 0.3)
        assertEquals(0.0, hs.magnitudeDb(100.0, fs), 0.1)
        val pk = BiquadCoefficients.peaking(fs, 1000.0, 9.0, 1.0)
        assertEquals(9.0, pk.magnitudeDb(1000.0, fs), 0.01)
        assertEquals(-3.0, BiquadCoefficients.lowPass(fs, 2000.0).magnitudeDb(2000.0, fs), 0.05)
        assertEquals(-3.0, BiquadCoefficients.highPass(fs, 2000.0).magnitudeDb(2000.0, fs), 0.05)
    }

    @Test
    fun `the filter's measured response matches its design`() {
        val fs = 48_000
        val f = BiquadCoefficients.lowShelf(fs, 200.0, -12.0)
        for (freq in listOf(50.0, 1000.0, 8000.0)) {
            val x = MixTestSignals.stereoSine(freq, fs, fs)
            val q = StereoBiquad().apply { setTarget(f); reset() }
            q.process(x, 0, fs)
            val (amp, _) = MixTestSignals.toneAndResidual(left(x).copyOfRange(fs / 2, fs), freq, fs)
            assertEquals("at $freq Hz", f.magnitudeDb(freq, fs), db(amp / 0.5), 0.05)
        }
    }

    @Test
    fun `flat EQ is an exact pass-through`() {
        val x = MixTestSignals.stereoNoise(4800)
        val copy = x.copyOf()
        DeckEq(48_000).process(x, 0, 4800)
        assertTrue(x.contentEquals(copy))
    }

    @Test
    fun `a bass kill moves smoothly with no clicks`() {
        val fs = 48_000
        val x = MixTestSignals.stereoSine(60.0, fs, fs)
        val eq = DeckEq(fs)
        val block = 512
        var pos = 0
        var cut = false
        while (pos < fs) {
            if (!cut && pos >= fs / 4) {
                eq.setGains(-40.0, 0.0, 0.0)
                cut = true
            }
            val n = minOf(block, fs - pos)
            eq.process(x, pos, n)
            pos += n
        }
        val l = left(x)
        // A 60 Hz sine changes by at most 2*pi*60/48000*0.5 per sample;
        // allow a small margin, but no discontinuity.
        val maxStep = (1 until l.size).maxOf { abs(l[it] - l[it - 1]).toDouble() }
        assertTrue("max step $maxStep", maxStep < 0.006)
        // Settled at the shelf's designed attenuation for 60 Hz.
        val designed = BiquadCoefficients.lowShelf(fs, 200.0, -40.0).magnitudeDb(60.0, fs)
        val measured = db(MixTestSignals.rms(l, fs * 3 / 4, fs) * kotlin.math.sqrt(2.0) / 0.5)
        assertTrue("designed $designed dB", designed < -20)
        assertEquals("settled cut", designed, measured, 0.5)
    }

    // ---- Limiter -----------------------------------------------------------

    /** True peak by 16x sinc interpolation, independent of the limiter's. */
    private fun truePeak(x: FloatArray): Double {
        var peak = 0.0
        val half = 24
        for (i in half until x.size - half) {
            for (p in 0 until 16) {
                val t = p / 16.0
                var acc = 0.0
                for (k in -half + 1..half) {
                    val d = k - t
                    val s = if (abs(d) < 1e-12) 1.0 else sin(PI * d) / (PI * d)
                    val w = 0.5 + 0.5 * cos(PI * d / half)
                    acc += x[i + k] * s * w
                }
                peak = maxOf(peak, abs(acc))
            }
        }
        return peak
    }

    @Test
    fun `quiet material passes the limiter unchanged, only delayed`() {
        val fs = 48_000
        val x = MixTestSignals.stereoNoise(fs, amplitude = 0.1)
        val y = x.copyOf()
        val lim = TruePeakLimiter(fs)
        lim.process(y, 0, fs)
        val d = lim.latencyFrames
        for (i in d until fs) {
            assertEquals(x[(i - d) * 2], y[i * 2])
            assertEquals(x[(i - d) * 2 + 1], y[i * 2 + 1])
        }
        assertEquals(0.0, lim.takeMaxReductionDb(), 0.0)
    }

    @Test
    fun `inter-sample peaks are held under the ceiling`() {
        val fs = 48_000
        // fs/4 sine at 45 degrees: samples peak at 0.707 * A, the
        // reconstructed wave at A. With A = 1.2 the samples (0.85) are
        // under a -1 dBTP ceiling (0.891) but the true peak is not.
        val x = MixTestSignals.stereoSine(fs / 4.0, fs, fs / 2, amplitude = 1.2, phase = PI / 4)
        val y = x.copyOf()
        TruePeakLimiter(fs).process(y, 0, fs / 2)
        val tp = truePeak(left(y).copyOfRange(4800, 20_000))
        assertTrue("true peak ${db(tp)} dBTP", db(tp) <= -1.0 + 0.3)
    }

    @Test
    fun `a hot two-deck sum is limited without hard clipping`() {
        val fs = 48_000
        val a = MixTestSignals.stereoNoise(fs, amplitude = 0.9, seed = 2)
        val b = MixTestSignals.stereoSine(80.0, fs, fs, amplitude = 0.9)
        val y = FloatArray(fs * 2) { a[it] + b[it] }
        TruePeakLimiter(fs).process(y, 0, fs)
        val samplePeak = MixTestSignals.peak(y.copyOfRange(9600, fs * 2))
        assertTrue("sample peak ${db(samplePeak)}", db(samplePeak) <= -1.0 + 0.05)
    }
}
