package com.sonus.sonus_next.mix

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Sonus 1.7 Fusion beat matching: the varispeed reader, the outgoing
 * deck's rate schedule on the bus, and the bass swap's EQ commands.
 */
class BeatMatchTest {
    private val fs = 48_000

    private fun render(bus: MixerBus, frames: Int, block: Int = 480): FloatArray {
        val out = FloatArray(frames * 2)
        val buf = FloatArray(block * 2)
        var pos = 0
        while (pos < frames) {
            val n = minOf(block, frames - pos)
            bus.render(buf, n)
            System.arraycopy(buf, 0, out, pos * 2, n * 2)
            pos += n
        }
        return out
    }

    private fun bus(): MixerBus = MixerBus(fs, ringFrames = fs * 12).also { it.limiterEnabled = false }

    /** Upward zero crossings of [x] (fractional frames) from [from]. */
    private fun crossings(x: FloatArray, from: Int, to: Int): List<Double> = buildList {
        for (i in from + 1 until to) {
            if (x[i - 1] < 0 && x[i] >= 0) add(i - 1 + x[i - 1] / (x[i - 1] - x[i]).toDouble())
        }
    }

    private fun frequency(x: FloatArray, from: Int, to: Int): Double {
        val c = crossings(x, from, to)
        return (c.size - 1) * fs / (c.last() - c.first())
    }

    /** Clicks (single-frame impulses) every [periodFrames], from frame [first]. */
    private fun clicks(frames: Int, periodFrames: Double, first: Double = 0.0): FloatArray {
        val out = FloatArray(frames * 2)
        var t = first
        while (t < frames - 1) {
            val i = t.toInt()
            val f = (t - i).toFloat()
            // A click between frames, so its time is fractional and exact.
            out[i * 2] = 1 - f; out[i * 2 + 1] = 1 - f
            out[(i + 1) * 2] = f; out[(i + 1) * 2 + 1] = f
            t += periodFrames
        }
        return out
    }

    /** Centroids of the clicks heard in [x] (a band-limited click spreads). */
    private fun clickTimes(x: FloatArray, threshold: Float = 0.2f): List<Double> = buildList {
        var i = 0
        while (i < x.size) {
            if (abs(x[i]) > threshold) {
                var w = 0.0
                var m = 0.0
                for (j in maxOf(0, i - 24) until minOf(x.size, i + 24)) {
                    val e = x[j].toDouble() * x[j]
                    w += e; m += e * j
                }
                add(m / w)
                i += 48
            } else {
                i++
            }
        }
    }

    @Test
    fun `at the native rate the reader passes a tone through unchanged`() {
        val bus = bus()
        bus.decks[0].ring.write(MixTestSignals.stereoSine(1_000.0, fs, fs * 2, amplitude = 0.5), 0, fs * 2)
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetRate(0, RateSchedule(0, 1, 1.0)))
        val out = MixTestSignals.left(render(bus, fs))
        val (tone, residual) = MixTestSignals.toneAndResidual(out.copyOfRange(4_800, 43_200), 1_000.0, fs)
        assertEquals(0.5, tone, 0.005)
        assertTrue("residual ${MixTestSignals.db(residual)} dB", MixTestSignals.db(residual / tone) < -70)
    }

    @Test
    fun `at 2 percent faster a tone rises 2 percent and the ring is read 2 percent faster`() {
        val bus = bus()
        bus.decks[0].ring.write(MixTestSignals.stereoSine(500.0, fs, fs * 4, amplitude = 0.5), 0, fs * 4)
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetRate(0, RateSchedule(0, 0, 1.02)))
        val out = MixTestSignals.left(render(bus, fs * 2))
        assertEquals(510.0, frequency(out, 2_400, fs * 2 - 2_400), 0.05)
        // Source position: 2 s of bus at 1.02 = 2.04 s of file, to within
        // the reader's lookahead.
        val read = bus.decks[0].ring.readFrames
        assertEquals(fs * 2 * 1.02, read.toDouble(), 300.0)
    }

    @Test
    fun `engaging mid-stream is seamless`() {
        val bus = bus()
        bus.decks[0].ring.write(MixTestSignals.stereoSine(220.0, fs, fs * 4, amplitude = 0.5), 0, fs * 4)
        bus.post(MixCommand.Start(0, 0))
        val before = MixTestSignals.left(render(bus, fs))
        bus.post(MixCommand.SetRate(0, RateSchedule(fs.toLong(), fs * 2L, 1.03)))
        val after = MixTestSignals.left(render(bus, fs))
        // No step at the switch: the sample-to-sample change stays that of a
        // 220 Hz tone at 0.5 (2π·220/48000·0.5 ≈ 0.0144).
        val joined = before.copyOfRange(fs - 100, fs) + after.copyOfRange(0, 100)
        for (i in 1 until joined.size) assertTrue("step at $i", abs(joined[i] - joined[i - 1]) < 0.016f)
    }

    @Test
    fun `an outgoing click track glides to the incoming tempo and lands where the plan says`() {
        // Outgoing at 117.6 BPM (period 0.5102 s), matched to 120 BPM.
        val outPeriod = fs * 60.0 / 117.6
        val rate = outPeriod / (fs * 0.5)
        val glideStart = fs * 2L
        val glideEnd = fs * 6L
        val bus = bus()
        bus.decks[0].ring.write(clicks(fs * 11, outPeriod, first = 1_000.5), 0, fs * 11)
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetRate(0, RateSchedule(glideStart, glideEnd, rate)))
        val heard = clickTimes(MixTestSignals.left(render(bus, fs * 10)))
        // Prediction: file time of bus frame t (exact integral of the rate).
        fun fileFrame(t: Double): Double = when {
            t <= glideStart -> t
            t <= glideEnd -> glideStart + (t - glideStart) + (rate - 1) * (t - glideStart) * (t - glideStart) / (2.0 * (glideEnd - glideStart))
            else -> glideStart + (glideEnd - glideStart) * (1 + rate) / 2 + (t - glideEnd) * rate
        }
        for (t in heard) {
            val k = Math.round((fileFrame(t) - 1_000.5) / outPeriod)
            val predicted = 1_000.5 + k * outPeriod
            assertEquals("click $k at bus $t", predicted, fileFrame(t), 1.5)
        }
        // After the glide the clicks are 0.5 s apart on the bus.
        val late = heard.filter { it > glideEnd + 100 }
        for (i in 1 until late.size) assertEquals(fs * 0.5, late[i] - late[i - 1], 1.0)
    }

    @Test
    fun `a beat-matched plan times its overlap in heard time and glides before it`() {
        val plan = TransitionPlanSpec(
            kind = TransitionPlanSpec.KIND_BLEND,
            origin = "fusion",
            outgoingFadeStartMs = 100_000,
            outgoingExitMs = 108_160, // 8 s heard at 1.02
            incomingEntryMs = 0,
            crossoverOffsetMs = 4_000,
            outCurve = GainCurve.EQUAL_POWER,
            inCurve = GainCurve.EQUAL_POWER,
            outgoingRate = 1.02,
            rateGlideMs = 4_040, // 4 s heard
            bassSwapOffsetMs = 4_000,
        )
        assertEquals(8_000L, plan.overlapMs)
        assertEquals(4_000L, plan.rateGlideHeardMs)
        assertEquals(95_960L, plan.rateStartMs)
        // Heard at 90 s now, no latency: the glide starts 5.96 s from now.
        val (glide, start) = TransitionTimeline.startFrames(plan, 90_000, 0, 0, fs)
        assertEquals(5_960L * fs / 1000, glide)
        assertEquals(glide + 4L * fs, start)
        val s = TransitionTimeline.schedule(plan, start, 0, 1, fs, EqGains(2.0, 0.0, -1.0))
        assertEquals(start + 8L * fs, s.exitFrame)
        assertEquals(RateSchedule(glide, start, 1.02), s.outRate)
        assertEquals(start + 4L * fs, s.bassSwapFrame)
        val c = s.commands()
        val rateCmd = c.filterIsInstance<MixCommand.SetRate>().single()
        assertEquals(0, rateCmd.deck)
        // The incoming deck starts with its low band cut; at the swap the
        // cut moves to the outgoing deck and the incoming gets the user's EQ.
        val eqNow = c.filterIsInstance<MixCommand.SetEq>().single()
        assertEquals(1, eqNow.deck)
        assertEquals(-DeckEq.MAX_CUT_DB, eqNow.lowDb, 0.0)
        assertEquals(-1.0, eqNow.highDb, 0.0)
        val atSwap = c.filterIsInstance<MixCommand.At>()
        assertTrue(atSwap.all { it.atFrame == start + 4L * fs })
        val swapped = atSwap.map { it.command as MixCommand.SetEq }.associateBy { it.deck }
        assertEquals(-DeckEq.MAX_CUT_DB, swapped.getValue(0).lowDb, 0.0)
        assertEquals(2.0, swapped.getValue(1).lowDb, 0.0)
    }

    @Test
    fun `a plain plan has no rate or EQ commands, as before`() {
        val plan = TransitionPlanSpec(
            kind = TransitionPlanSpec.KIND_FADE,
            origin = "crossfade",
            outgoingFadeStartMs = 100_000,
            outgoingExitMs = 106_000,
            incomingEntryMs = 0,
            crossoverOffsetMs = 3_000,
            outCurve = GainCurve.EQUAL_POWER,
            inCurve = GainCurve.EQUAL_POWER,
        )
        val s = TransitionTimeline.schedule(plan, 1_000, 0, 1, fs)
        assertNull(s.outRate)
        assertNull(s.bassSwapFrame)
        assertTrue(s.commands().none { it is MixCommand.SetRate || it is MixCommand.SetEq || it is MixCommand.At })
        assertEquals(TransitionTimeline.startFrames(plan, 90_000, 0, 0, fs).first, TransitionTimeline.startFrames(plan, 90_000, 0, 0, fs).second)
    }

    @Test
    fun `cancelling restores the native rate and the user's EQ on both decks`() {
        val bus = bus()
        bus.decks[0].ring.write(MixTestSignals.stereoSine(500.0, fs, fs * 6, amplitude = 0.5), 0, fs * 6)
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetRate(0, RateSchedule(0, 0, 1.03)))
        render(bus, fs)
        val eq = EqGains(1.0, 0.0, 0.0)
        val c = TransitionTimeline.cancel(0, 1, eq)
        assertEquals(RateSchedule.NATIVE, c.filterIsInstance<MixCommand.SetRate>().single().schedule)
        assertEquals(setOf(0, 1), c.filterIsInstance<MixCommand.SetEq>().map { it.deck }.toSet())
        c.forEach { bus.post(it) }
        val out = MixTestSignals.left(render(bus, fs))
        assertEquals(500.0, frequency(out, 2_400, fs - 2_400), 0.05)
    }

    @Test
    fun `cancelling a plain transition never engages the varispeed reader`() {
        val bus = bus()
        bus.decks[0].ring.write(MixTestSignals.constant(fs * 2, 0.25f), 0, fs * 2)
        bus.post(MixCommand.Start(0, 0))
        render(bus, fs / 2)
        TransitionTimeline.cancel(0, 1).forEach { bus.post(it) }
        val out = MixTestSignals.left(render(bus, fs / 2))
        // Read directly: exactly the input, no interpolation filter.
        for (v in out) assertEquals(0.25f, v, 0f)
        assertTrue(!bus.decks[0].varispeed.engaged)
    }

    @Test
    fun `Next before C gives the incoming deck its own low band back`() {
        val plan = TransitionPlanSpec(
            kind = TransitionPlanSpec.KIND_BLEND, origin = "fusion",
            outgoingFadeStartMs = 100_000, outgoingExitMs = 108_000, incomingEntryMs = 0,
            crossoverOffsetMs = 4_000, outCurve = GainCurve.EQUAL_POWER, inCurve = GainCurve.EQUAL_POWER,
            bassSwapOffsetMs = 4_000,
        )
        val s = TransitionTimeline.schedule(plan, 1_000, 0, 1, fs, EqGains(3.0, 0.0, 0.0))
        val (commands, _) = TransitionTimeline.promote(s, 2_000, fs)
        val eq = commands.filterIsInstance<MixCommand.SetEq>().single()
        assertEquals(1, eq.deck)
        assertEquals(3.0, eq.lowDb, 0.0)
    }

    @Test
    fun `a starved varispeed deck counts underruns and resumes where it stopped`() {
        val bus = bus()
        val sine = MixTestSignals.stereoSine(300.0, fs, fs, amplitude = 0.5)
        bus.decks[0].ring.write(sine, 0, fs / 2)
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetRate(0, RateSchedule(0, 0, 1.01)))
        render(bus, fs / 2)
        assertTrue(bus.snapshot()[0].underrunEvents > 0)
        bus.decks[0].ring.write(sine, fs / 2, fs / 2)
        val out = MixTestSignals.left(render(bus, fs / 4))
        assertEquals(303.0, frequency(out, 1_000, fs / 4 - 1_000), 0.2)
    }

    @Test
    fun `plans parse rate, glide and bass swap from Dart's map, with defaults`() {
        val base = mapOf(
            "kind" to "blend", "origin" to "fusion", "outgoingFadeStartMs" to 100_000,
            "outgoingExitMs" to 108_160, "incomingEntryMs" to 0, "crossoverOffsetMs" to 4_000,
            "outCurve" to "equalPower", "inCurve" to "equalPower",
        )
        val plain = TransitionPlanSpec.fromMap(base)
        assertNotNull(plain)
        assertEquals(1.0, plain!!.outgoingRate, 0.0)
        assertNull(plain.bassSwapOffsetMs)
        val matched = TransitionPlanSpec.fromMap(base + mapOf("outgoingRate" to 1.02, "rateGlideMs" to 4_040, "bassSwapOffsetMs" to 4_000))!!
        assertEquals(1.02, matched.outgoingRate, 0.0)
        assertEquals(4_040L, matched.rateGlideMs)
        assertEquals(4_000L, matched.bassSwapOffsetMs)
        for (bad in listOf(
            mapOf("outgoingRate" to 1.2),
            mapOf("rateGlideMs" to 1_000), // a glide without a rate
            mapOf("outgoingRate" to 1.02, "bassSwapOffsetMs" to 9_000), // after the exit
        )) {
            var refused = false
            try { TransitionPlanSpec.fromMap(base + bad) } catch (e: IllegalArgumentException) { refused = true }
            assertTrue("refused $bad", refused)
        }
    }
}
