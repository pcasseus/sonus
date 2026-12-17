package com.sonus.sonus_next.mix

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Sonus 1.7 F4-2, F4-3, F5: transition scheduling on the bus, the
 * crossover frame, cancellation, Next before C and the outgoing deck's
 * release, plus windows and plans from Dart's maps.
 */
class MixTransitionTest {
    private val fs = 48_000

    /** A 6 s overlap with C after 3 s: fade start 100 s, exit 106 s. */
    private fun plan(
        crossoverMs: Long = 3_000,
        outCurve: GainCurve = GainCurve.EQUAL_POWER,
        inCurve: GainCurve = GainCurve.EQUAL_POWER,
    ) = TransitionPlanSpec(
        kind = TransitionPlanSpec.KIND_BLEND,
        origin = "fusion",
        outgoingFadeStartMs = 100_000,
        outgoingExitMs = 106_000,
        incomingEntryMs = 0,
        crossoverOffsetMs = crossoverMs,
        outCurve = outCurve,
        inCurve = inCurve,
    )

    private fun bus(seconds: Int): MixerBus {
        val bus = MixerBus(fs, ringFrames = fs * (seconds + 1))
        bus.limiterEnabled = false
        bus.decks[0].ring.write(MixTestSignals.constant(fs * seconds, 0.25f), 0, fs * seconds)
        bus.decks[1].ring.write(MixTestSignals.constant(fs * seconds, 0.5f), 0, fs * seconds)
        bus.post(MixCommand.Start(0, 0))
        return bus
    }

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

    @Test
    fun `the overlap is scheduled at exact frames, C inside it, exit at its end`() {
        val s = TransitionTimeline.schedule(plan(), startFrame = 1_000, outDeck = 0, inDeck = 1, sampleRate = fs)
        assertEquals(1_000L, s.startFrame)
        assertEquals(1_000L + 3L * fs, s.crossoverFrame)
        assertEquals(1_000L + 6L * fs, s.exitFrame)
        assertEquals(s.startFrame, s.outRamp.startFrame)
        assertEquals(s.exitFrame, s.outRamp.endFrame)
        assertEquals(s.exitFrame, s.inRamp.endFrame)
        assertEquals(1f, s.outRamp.fromGain)
        assertEquals(0f, s.outRamp.toGain)
        assertEquals(0f, s.inRamp.fromGain)
        assertEquals(1f, s.inRamp.toGain)
    }

    @Test
    fun `on the bus the incoming deck is silent before the start, the gains cross at C, and the outgoing deck is released at the exit`() {
        val bus = bus(seconds = 4)
        val start = fs / 2L
        val s = TransitionTimeline.schedule(
            plan().copy(outgoingExitMs = 102_000, crossoverOffsetMs = 1_000),
            start,
            0,
            1,
            fs,
        )
        s.commands().forEach { bus.post(it) }
        val out = MixTestSignals.left(render(bus, fs * 3))

        // Before the start: only the outgoing deck (0.25).
        assertEquals(0.25f, out[(start - 1).toInt()], 1e-6f)
        // At C equal-power curves are equal: 0.25*g + 0.5*g with g = cos(pi/4).
        val g = Math.cos(Math.PI / 4).toFloat()
        assertEquals(0.75f * g, out[s.crossoverFrame.toInt()], 1e-3f)
        // After the exit: only the incoming deck at full gain.
        assertEquals(0.5f, out[(s.exitFrame + 10).toInt()], 1e-6f)
        val stats = bus.snapshot()
        assertEquals(start, stats[1].startedAtFrame)
        assertEquals(0L, stats[1].startErrorFrames)
        assertEquals("outgoing consumed up to its exit only", s.exitFrame, stats[0].framesConsumed)
    }

    @Test
    fun `the schedule is identical whatever the render block size`() {
        fun run(block: Int): FloatArray {
            val bus = bus(seconds = 3)
            TransitionTimeline.schedule(
                plan().copy(outgoingExitMs = 101_500, crossoverOffsetMs = 700),
                fs / 3L,
                0,
                1,
                fs,
            ).commands().forEach { bus.post(it) }
            return render(bus, fs * 2, block)
        }
        val a = run(1024)
        assertTrue(a.contentEquals(run(333)))
        assertTrue(a.contentEquals(run(1)))
    }

    @Test
    fun `cancelling before C leaves the outgoing deck alone at full gain`() {
        val bus = bus(seconds = 3)
        val s = TransitionTimeline.schedule(plan(crossoverMs = 1_000).copy(outgoingExitMs = 102_000), fs / 2L, 0, 1, fs)
        s.commands().forEach { bus.post(it) }
        render(bus, fs) // half a second into the overlap
        TransitionTimeline.cancel(0, 1).forEach { bus.post(it) }
        val out = MixTestSignals.left(render(bus, fs))
        for (v in out) assertEquals(0.25f, v, 1e-6f)
        assertEquals(MixerBus.NEVER, bus.snapshot()[1].startAtFrame)
    }

    @Test
    fun `Next before C makes the incoming deck primary and fades the outgoing one out over 300 ms`() {
        val bus = bus(seconds = 3)
        val s = TransitionTimeline.schedule(plan().copy(outgoingExitMs = 104_000), fs / 2L, 0, 1, fs)
        s.commands().forEach { bus.post(it) }
        render(bus, fs) // now = 1 s, before C (2.5 s)
        val now = bus.framesRendered
        val (commands, stop) = TransitionTimeline.promote(s, now, fs)
        assertEquals(now + fs * 300L / 1000, stop)
        commands.forEach { bus.post(it) }
        val out = MixTestSignals.left(render(bus, fs))
        val fade = (stop - now).toInt()
        // After the fade: the incoming deck alone at full gain.
        assertEquals(0.5f, out[fade + 10], 1e-6f)
        assertEquals("outgoing stopped at the end of the fade", stop, bus.snapshot()[0].framesConsumed)
        // Halfway through the fade each deck is halfway from where the
        // overlap had it (no jump) to its new gain.
        val t0 = (now - s.startFrame).toDouble() / (s.exitFrame - s.startFrame)
        val outFrom = Math.cos(t0 * Math.PI / 2)
        val inFrom = Math.sin(t0 * Math.PI / 2)
        val expected = 0.25 * outFrom * 0.5 + 0.5 * (inFrom + (1 - inFrom) * 0.5)
        assertEquals(expected.toFloat(), out[fade / 2], 1e-3f)
    }

    @Test
    fun `heard is measured after the output latency`() {
        assertTrue(TransitionTimeline.heard(1_000, framesRendered = 1_500, latencyFrames = 500))
        assertTrue(!TransitionTimeline.heard(1_001, framesRendered = 1_500, latencyFrames = 500))
    }

    @Test
    fun `a media time maps to the bus frame it is mixed at`() {
        // Heard at 10.000 s now; the bus is 0.1 s ahead of what is heard.
        val frame = TransitionTimeline.frameAt(
            targetMs = 10_500,
            positionMs = 10_000,
            framesRendered = 1_000_000,
            latencyFrames = fs / 10L,
            sampleRate = fs,
        )
        assertEquals(1_000_000L - fs / 10 + fs / 2, frame)
    }

    @Test
    fun `the engine refuses overlaps into short songs or above a third (R-13)`() {
        val p = plan()
        assertNull(TransitionTimeline.rejection(p, 200_000, 200_000))
        assertNull(TransitionTimeline.rejection(p, null, null))
        assertEquals("short song overlapped", TransitionTimeline.rejection(p, 200_000, 29_000))
        assertEquals("overlap above a third", TransitionTimeline.rejection(p.copy(outgoingExitMs = 115_000), 200_000, 40_000))
        assertEquals("exit after the end", TransitionTimeline.rejection(p, 105_000, 200_000))
    }

    @Test
    fun `a windowed song is checked in file time, not by its clipped length`() {
        // Device case: The Beginning (59 898 ms) played from 1 459 ms to 58 758 ms
        // (leading and trailing silence trimmed); its fade ends at the window end.
        val p = plan().copy(outgoingFadeStartMs = 52_758, outgoingExitMs = 58_758, incomingEntryMs = 880)
        val clipLength = 58_758L - 1_459L
        val incomingClip = 141_610L - 880L
        // The clip's length alone would refuse it (the defect).
        assertEquals("exit after the end", TransitionTimeline.rejection(p, clipLength, incomingClip))
        assertEquals(58_758L, TransitionTimeline.fileEndMs(clipLength, 1_459))
        assertNull(
            TransitionTimeline.rejection(
                p,
                TransitionTimeline.fileEndMs(clipLength, 1_459),
                TransitionTimeline.fileEndMs(incomingClip, 880),
            ),
        )
        // A plan past the window's end is still refused.
        assertEquals(
            "exit after the end",
            TransitionTimeline.rejection(p.copy(outgoingExitMs = 59_898), TransitionTimeline.fileEndMs(clipLength, 1_459), null),
        )
        assertNull(TransitionTimeline.fileEndMs(null, 1_459))
    }

    @Test
    fun `window edges ramp at the effective end and into the next item`() {
        val bus = bus(seconds = 2)
        val end = fs.toLong()
        TransitionTimeline.edgeOut(
            0,
            end,
            PlaybackWindowSpec(startMs = 0, endMs = 1_000, fadeOutMs = 20),
            PlaybackWindowSpec(startMs = 500, fadeInMs = 5),
            fs,
        ).forEach { bus.post(it) }
        val out = MixTestSignals.left(render(bus, fs * 2))
        assertEquals(0.25f, out[(end - fs * 20 / 1000 - 1).toInt()], 1e-6f)
        assertEquals(0f, out[end.toInt()], 1e-6f)
        assertEquals(0.25f, out[(end + fs * 5 / 1000 + 1).toInt()], 1e-6f)
        assertTrue(abs(out[(end - fs * 10 / 1000).toInt()] - 0.125f) < 0.01f)
    }

    @Test
    fun `a window's opening ramp starts from silence`() {
        val commands = TransitionTimeline.edgeIn(0, 100, PlaybackWindowSpec(startMs = 2_000, fadeInMs = 5), fs)
        assertEquals(2, commands.size)
        assertTrue(TransitionTimeline.edgeIn(0, 100, PlaybackWindowSpec(startMs = 2_000), fs).isEmpty())
        assertTrue(TransitionTimeline.edgeIn(0, 100, null, fs).isEmpty())
    }

    @Test
    fun `ducking is a master gain that leaves the decks' ramps alone`() {
        val bus = bus(seconds = 2)
        val s = TransitionTimeline.schedule(plan().copy(outgoingExitMs = 101_000, crossoverOffsetMs = 500), 0, 0, 1, fs)
        s.commands().forEach { bus.post(it) }
        bus.post(MixCommand.Duck(GainRamp(0, 0, 1f, 0.2f, GainCurve.LINEAR)))
        val out = MixTestSignals.left(render(bus, fs * 2))
        // After the overlap: the incoming deck at full gain, ducked.
        assertEquals(0.5f * 0.2f, out[fs + 100], 1e-6f)
    }

    @Test
    fun `plans and windows parse from Dart's maps`() {
        val parsed = TransitionPlanSpec.fromMap(
            mapOf(
                "kind" to "blend",
                "origin" to "fusion",
                "outgoingFadeStartMs" to 172_000,
                "outgoingExitMs" to 180_000,
                "incomingEntryMs" to 0,
                "crossoverOffsetMs" to 4_000,
                "outCurve" to "equalPower",
                "inCurve" to "linear",
            ),
        )
        assertNotNull(parsed)
        assertEquals(8_000L, parsed!!.overlapMs)
        assertEquals(GainCurve.LINEAR, parsed.inCurve)
        assertNull(TransitionPlanSpec.fromMap(null))
        assertEquals(
            PlaybackWindowSpec(startMs = 1_200, endMs = 170_000, fadeInMs = 5, fadeOutMs = 20),
            PlaybackWindowSpec.fromMap(mapOf("startMs" to 1_200, "endMs" to 170_000, "fadeInMs" to 5, "fadeOutMs" to 20)),
        )
        assertEquals(
            SonusMixPlayer.Item(3, "/a.mp3", null, PlaybackWindowSpec(startMs = 400)),
            MixPlayerChannel.item(mapOf("token" to 3, "source" to "/a.mp3", "window" to mapOf("startMs" to 400))),
        )
    }

    @Test(expected = IllegalArgumentException::class)
    fun `a plan with C outside its overlap is refused`() {
        plan(crossoverMs = 7_000)
    }

    @Test(expected = IllegalArgumentException::class)
    fun `gapless and cut never reach the engine as plans`() {
        plan().copy(kind = "gapless")
    }

    @Test(expected = IllegalArgumentException::class)
    fun `an unknown curve is refused`() {
        TransitionPlanSpec.fromMap(
            mapOf(
                "kind" to "fade", "origin" to "crossfade", "outgoingFadeStartMs" to 1, "outgoingExitMs" to 2,
                "incomingEntryMs" to 0, "crossoverOffsetMs" to 0, "outCurve" to "sCurve", "inCurve" to "linear",
            ),
        )
    }

    @Test(expected = IllegalArgumentException::class)
    fun `a window that ends before it starts is refused`() {
        PlaybackWindowSpec.fromMap(mapOf("startMs" to 5_000, "endMs" to 4_000))
    }
}
