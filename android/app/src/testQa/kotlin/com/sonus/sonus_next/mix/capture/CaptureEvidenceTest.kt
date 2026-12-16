package com.sonus.sonus_next.mix.capture

import com.sonus.sonus_next.mix.GainCurve
import com.sonus.sonus_next.mix.GaplessFeeder
import com.sonus.sonus_next.mix.MixCommand
import com.sonus.sonus_next.mix.MixTestSignals
import com.sonus.sonus_next.mix.MixerBus
import com.sonus.sonus_next.mix.TransitionPlanSpec
import com.sonus.sonus_next.mix.TransitionTimeline
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

/**
 * Sonus 1.7 audio QA: offline renders captured exactly as the device
 * capture records them (same tap, writer and sidecar), for the host
 * analyser (tool/audio_qa). Written to `<sonus.mixEvidenceDir>/capture`
 * when that is set; otherwise to a temporary folder that is deleted.
 * Synthetic signals only.
 */
class CaptureEvidenceTest {
    private val fs = 48_000
    private val evidence = MixTestSignals.evidenceDir()?.let { File(it, "capture") }
    private val dir: File = evidence ?: Files.createTempDirectory("sonus-capture-evidence").toFile()

    @After
    fun cleanUp() {
        if (evidence == null) dir.deleteRecursively()
    }

    private fun meta(label: String, bus: MixerBus) = mapOf(
        "label" to label,
        "package" to "offline-test",
        "synthetic" to true,
        "mixLatencyFrames" to (if (bus.limiterEnabled) bus.latencyFrames else 0),
        "limiterEnabled" to bus.limiterEnabled,
    )

    private fun gapless(label: String, streams: List<GaplessFeeder.Stream>): String {
        val session = PcmCaptureSession(fs, 2, maxFrames = 20L * fs)
        val writer = PcmCaptureWriter(dir, label, session)
        var bus: MixerBus? = null
        GaplessFeeder.render(
            fs,
            streams,
            tap = session,
            configure = { bus = it },
            afterBlock = { writer.pump() },
            onSink = { kind, ringIndex, stream ->
                val fields = mapOf("deck" to 0, "ringIndex" to ringIndex, "stream" to stream)
                session.event(kind, bus!!.framesRendered, fields)
                if (kind == "sinkConfigure" && stream > 0) {
                    session.event("mediaItemTransition", bus!!.framesRendered, mapOf("deck" to 0, "primary" to true, "reason" to 1))
                }
            },
        )
        writer.finish("request", meta(label, bus!!))
        assertEquals("capture drops", 0, session.droppedBlocks)
        return writer.sidecarFile.readText()
    }

    @Test
    fun `a captured gapless advance has no underrun and a mapped boundary`() {
        val json = gapless(
            "offline-gapless-44k1",
            listOf(
                GaplessFeeder.Stream(44_100, 997.0, 0.0, 66_150, delay = 1_105, padding = 1_000),
                GaplessFeeder.Stream(44_100, 997.0, 66_150.0 / 44_100, 44_100, delay = 576, padding = 700),
            ),
        )
        assertFalse(json.contains("\"kind\": \"deckUnderrun\""))
        assertTrue(json.contains("\"kind\": \"sinkConfigure\""))
        assertTrue(json.contains("\"kind\": \"deckFinished\""))
    }

    @Test
    fun `a captured gapless advance with a rate change`() {
        val json = gapless(
            "offline-gapless-rate-change",
            listOf(
                GaplessFeeder.Stream(44_100, 997.0, 0.0, 44_100, delay = 576, padding = 1_000),
                GaplessFeeder.Stream(fs, 997.0, 1.0, 48_000, delay = 576, padding = 1_000),
            ),
        )
        assertFalse(json.contains("\"kind\": \"deckUnderrun\""))
    }

    /** A beat-like test "song": noise bursts at [bpm], decaying, on a quiet bed. */
    private fun pulses(frames: Int, bpm: Double, seed: Long, tone: Double): FloatArray {
        val noise = MixTestSignals.stereoNoise(frames, amplitude = 0.3, seed = seed)
        val period = fs * 60.0 / bpm
        return FloatArray(frames * 2) { i ->
            val n = i / 2
            val phase = (n % period) / fs
            val env = 0.15 + 0.85 * exp(-phase * 18)
            (noise[i] * env + 0.1 * sin(2 * PI * tone * n / fs)).toFloat()
        }
    }

    @Test
    fun `a captured equal-power blend follows its plan`() {
        val bus = MixerBus(fs, ringFrames = fs * 10)
        val songA = pulses(7 * fs, 120.0, seed = 5, tone = 220.0)
        val songB = pulses(8 * fs, 120.0, seed = 9, tone = 330.0)
        bus.decks[0].ring.write(songA, 0, 7 * fs)
        bus.decks[1].ring.write(songB, 0, 8 * fs)
        bus.decks[0].endOfStream = true
        bus.decks[1].endOfStream = true
        val plan = TransitionPlanSpec(
            kind = TransitionPlanSpec.KIND_BLEND,
            origin = "fusion",
            outgoingFadeStartMs = 3_000,
            outgoingExitMs = 7_000,
            incomingEntryMs = 0,
            crossoverOffsetMs = 2_000,
            outCurve = GainCurve.EQUAL_POWER,
            inCurve = GainCurve.EQUAL_POWER,
        )
        val session = PcmCaptureSession(fs, 2, maxFrames = 12L * fs)
        val writer = PcmCaptureWriter(dir, "offline-blend-equal-power", session)
        bus.tap = session
        bus.post(MixCommand.Start(0, 0))
        val scheduled = TransitionTimeline.schedule(plan, 3L * fs, 0, 1, fs)
        scheduled.commands().forEach { bus.post(it) }
        session.event(
            "transitionStart",
            0,
            mapOf(
                "planKind" to plan.kind, "origin" to plan.origin,
                "outgoingFadeStartMs" to plan.outgoingFadeStartMs, "outgoingExitMs" to plan.outgoingExitMs,
                "incomingEntryMs" to plan.incomingEntryMs, "crossoverOffsetMs" to plan.crossoverOffsetMs,
                "overlapMs" to plan.overlapMs, "outCurve" to plan.outCurve.key, "inCurve" to plan.inCurve.key,
                "outDeck" to 0, "inDeck" to 1, "startFrame" to scheduled.startFrame,
                "crossoverFrame" to scheduled.crossoverFrame, "exitFrame" to scheduled.exitFrame,
            ),
        )
        val buf = FloatArray(1024 * 2)
        repeat(11 * fs / 1024) {
            bus.render(buf, 1024)
            writer.pump() // the writer thread's job on the device
        }
        writer.finish("request", meta("offline-blend-equal-power", bus))
        assertEquals("capture drops", 0, session.droppedBlocks)
        val json = writer.sidecarFile.readText()
        assertEquals(0L, bus.snapshot()[1].startErrorFrames)
        assertFalse(json.contains("\"kind\": \"deckUnderrun\""))
        assertTrue(json.contains("\"exitFrame\": ${7L * fs}"))
    }
}
