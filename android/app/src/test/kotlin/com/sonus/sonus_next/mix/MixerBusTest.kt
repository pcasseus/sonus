package com.sonus.sonus_next.mix

import com.sonus.sonus_next.mix.MixTestSignals.left
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.abs

/** F2-1: the mixer bus, the deck ingest and offline crossfade evidence. */
class MixerBusTest {
    private val fs = 48_000

    private fun fill(deck: MixDeck, stereo: FloatArray) {
        val frames = stereo.size / 2
        assertEquals(frames, deck.ring.write(stereo, 0, frames))
    }

    private fun renderAll(bus: MixerBus, frames: Int, block: Int): FloatArray {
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

    /** A 4 s A→B equal-power crossfade starting at 2 s, on a 6 s timeline. */
    private fun crossfadeBus(block: Int, limiter: Boolean = false): Pair<MixerBus, FloatArray> {
        val bus = MixerBus(fs, ringFrames = fs * 7)
        bus.limiterEnabled = limiter
        fill(bus.decks[0], MixTestSignals.stereoSine(440.0, fs, fs * 6, amplitude = 0.4))
        fill(bus.decks[1], MixTestSignals.stereoSine(660.0, fs, fs * 6, amplitude = 0.4))
        val at = 2L * fs
        val len = 4L * fs
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.Ramp(0, GainRamp(at, len, 1f, 0f, GainCurve.EQUAL_POWER)))
        bus.post(MixCommand.Stop(0, at + len))
        bus.post(MixCommand.SetGain(1, 0f))
        bus.post(MixCommand.Start(1, at))
        bus.post(MixCommand.Ramp(1, GainRamp(at, len, 0f, 1f, GainCurve.EQUAL_POWER)))
        return bus to renderAll(bus, fs * 6, block)
    }

    @Test
    fun `a scripted crossfade is sample-accurate whatever the block size`() {
        val (busA, a) = crossfadeBus(block = 1024)
        val (_, b) = crossfadeBus(block = 333)
        val (_, c) = crossfadeBus(block = 1)
        assertTrue("block 333 differs", a.contentEquals(b))
        assertTrue("block 1 differs", a.contentEquals(c))
        val stats = busA.snapshot()
        assertEquals(2L * fs, stats[1].startedAtFrame)
        assertEquals(0L, stats[1].startErrorFrames)
        assertEquals(2L * fs, stats[1].firstAudibleFrame)
        assertEquals(0, stats[0].underrunEvents)
        assertEquals(0, stats[1].underrunEvents)
    }

    @Test
    fun `the crossfade's gains are applied per sample on the exact frames`() {
        val (_, out) = crossfadeBus(block = 1024)
        val l = left(out)
        val at = 2 * fs
        val len = 4 * fs
        val a = MixTestSignals.left(MixTestSignals.stereoSine(440.0, fs, fs * 6, amplitude = 0.4))
        val b = MixTestSignals.left(MixTestSignals.stereoSine(660.0, fs, fs * 6, amplitude = 0.4))
        val outRamp = GainRamp(at.toLong(), len.toLong(), 1f, 0f, GainCurve.EQUAL_POWER)
        val inRamp = GainRamp(at.toLong(), len.toLong(), 0f, 1f, GainCurve.EQUAL_POWER)
        for (f in 0 until fs * 6) {
            // Deck B's frame 0 plays at bus frame `at`.
            val expectedA = if (f < at + len) a[f] * outRamp.gainAt(f.toLong()) else 0f
            val expectedB = if (f >= at) b[f - at] * inRamp.gainAt(f.toLong()) else 0f
            assertEquals("frame $f", expectedA + expectedB, l[f], 1e-6f)
        }
    }

    @Test
    fun `the limiter keeps a hot overlap under the ceiling`() {
        val bus = MixerBus(fs, ringFrames = fs * 3)
        fill(bus.decks[0], MixTestSignals.stereoNoise(fs * 2, amplitude = 0.95, seed = 3))
        fill(bus.decks[1], MixTestSignals.stereoNoise(fs * 2, amplitude = 0.95, seed = 4))
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.Start(1, 0))
        val out = renderAll(bus, fs * 2, 512)
        val peak = MixTestSignals.peak(out.copyOfRange(fs / 2, fs * 4))
        assertTrue("peak ${MixTestSignals.db(peak)}", MixTestSignals.db(peak) <= -0.95)
        assertTrue(bus.takeLimiterReductionDb() > 3.0)
    }

    @Test
    fun `a deck that is not pre-rolled starts late and the lateness is measured`() {
        val bus = MixerBus(fs, ringFrames = fs)
        bus.limiterEnabled = false
        bus.post(MixCommand.Start(1, 1000))
        renderAll(bus, 2000, 500) // nothing in the ring yet
        fill(bus.decks[1], MixTestSignals.constant(1000, 0.5f))
        renderAll(bus, 1000, 500)
        val s = bus.snapshot()[1]
        assertEquals(1000L, s.startedAtFrame)
        assertEquals(2000L, s.firstAudibleFrame) // 1000 frames late
        assertTrue(s.underrunEvents > 0)
    }

    @Test
    fun `an ended deck finishes without counting an underrun`() {
        val bus = MixerBus(fs, ringFrames = fs)
        fill(bus.decks[0], MixTestSignals.constant(700, 0.25f))
        bus.decks[0].endOfStream = true
        bus.post(MixCommand.Start(0, 0))
        renderAll(bus, 2000, 256)
        val s = bus.snapshot()[0]
        assertTrue(s.finished)
        assertEquals(700L, s.finishedAtFrame)
        assertEquals(0, s.underrunEvents)
        assertEquals(700L, s.framesConsumed)
    }

    @Test
    fun `starved mid-stream, a deck counts underruns and silence`() {
        val bus = MixerBus(fs, ringFrames = fs)
        bus.limiterEnabled = false
        fill(bus.decks[0], MixTestSignals.constant(500, 0.25f))
        bus.post(MixCommand.Start(0, 0))
        val out = renderAll(bus, 1000, 1000)
        val s = bus.snapshot()[0]
        assertEquals(1, s.underrunEvents)
        assertEquals(500L, s.underrunFrames)
        assertTrue(out.copyOfRange(1000, 2000).all { it == 0f })
    }

    @Test
    fun `loudness gain settles exactly and moves without a step`() {
        val bus = MixerBus(fs, ringFrames = fs * 2)
        bus.limiterEnabled = false
        fill(bus.decks[0], MixTestSignals.constant(fs, 0.5f))
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetLoudness(0, -6.0))
        val out = left(renderAll(bus, fs, 480))
        val maxStep = (1 until out.size).maxOf { abs(out[it] - out[it - 1]) }
        assertTrue("step $maxStep", maxStep < 0.01f)
        assertEquals(0.5 * MixerBus.dbToGain(-6.0), out.last().toDouble(), 1e-6)
    }

    // ---- Ingest --------------------------------------------------------------

    @Test
    fun `16-bit mono becomes stereo float in the ring`() {
        val ring = PcmRing(fs)
        val ingest = DeckPcmIngest(ring, fs)
        ingest.configure(fs, 1, PcmEncoding.INT16, 0, 0)
        val stereo = MixTestSignals.stereoSine(1000.0, fs, 480)
        assertTrue(ingest.handleBuffer(MixTestSignals.int16Buffer(stereo, channels = 1), 0))
        val dst = FloatArray(960)
        assertEquals(480, ring.read(dst, 0, 480))
        for (i in 0 until 480) {
            assertEquals(stereo[i * 2], dst[i * 2], 1f / 16384)
            assertEquals(dst[i * 2], dst[i * 2 + 1])
        }
    }

    @Test
    fun `encoder delay and padding are trimmed exactly (gapless)`() {
        val ring = PcmRing(fs)
        val ingest = DeckPcmIngest(ring, fs)
        ingest.configure(fs, 2, PcmEncoding.FLOAT, encoderDelay = 576, encoderPadding = 1000)
        // Frame values are their index, so the trim is visible.
        val frames = 10_000
        val src = FloatArray(frames * 2) { (it / 2).toFloat() / frames }
        var pos = 0
        while (pos < frames) {
            val n = minOf(1152, frames - pos)
            val buf = MixTestSignals.floatBuffer(src.copyOfRange(pos * 2, (pos + n) * 2))
            assertTrue(ingest.handleBuffer(buf, pos * 1_000_000L / fs))
            pos += n
        }
        ingest.playToEndOfStream()
        assertTrue(ingest.endOfStreamWritten)
        val dst = FloatArray(frames * 2)
        val got = ring.read(dst, 0, frames)
        assertEquals(frames - 576 - 1000, got)
        assertEquals(576f / frames, dst[0])
        assertEquals((frames - 1001).toFloat() / frames, dst[(got - 1) * 2])
    }

    @Test
    fun `a full ring pushes back and nothing is lost`() {
        val ring = PcmRing(1000)
        val ingest = DeckPcmIngest(ring, fs)
        ingest.configure(fs, 2, PcmEncoding.FLOAT, 0, 0)
        val first = MixTestSignals.constant(800, 0.1f)
        assertTrue(ingest.handleBuffer(MixTestSignals.floatBuffer(first), 0))
        val second = MixTestSignals.floatBuffer(MixTestSignals.constant(800, 0.2f))
        assertTrue(ingest.handleBuffer(second, 16_666)) // 200 fit, 600 pending
        val third = MixTestSignals.floatBuffer(MixTestSignals.constant(800, 0.3f))
        assertFalse(ingest.handleBuffer(third, 33_333)) // refused: pending
        assertEquals(800 * 8, third.remaining()) // untouched
        val dst = FloatArray(2000)
        ring.read(dst, 0, 1000)
        assertTrue(ingest.handleBuffer(third, 33_333)) // room again
        assertEquals(1000L + 600 + 800, ring.writtenFrames + 400) // 400 of third still pending
        assertTrue(ingest.hasPending())
    }

    @Test
    fun `positions map ring frames back to media time across a seek`() {
        val ring = PcmRing(fs * 2)
        val ingest = DeckPcmIngest(ring, fs)
        ingest.configure(fs, 2, PcmEncoding.FLOAT, 0, 0)
        assertEquals(null, ingest.positionUsAt(0))
        ingest.handleBuffer(MixTestSignals.floatBuffer(MixTestSignals.constant(4800, 0f)), 10_000_000)
        assertEquals(10_000_000L, ingest.positionUsAt(0))
        assertEquals(10_050_000L, ingest.positionUsAt(2400))
        ingest.flush() // seek to 60 s
        ingest.handleBuffer(MixTestSignals.floatBuffer(MixTestSignals.constant(4800, 0f)), 60_000_000)
        val next = ring.nextReadIndex()
        assertEquals(4800L, next)
        assertEquals(60_000_000L, ingest.positionUsAt(next))
        assertEquals(60_100_000L, ingest.positionUsAt(next + 4800))
    }

    @Test
    fun `a 44_1 kHz deck is resampled to the 48 kHz bus with exact timing`() {
        val ring = PcmRing(fs * 2)
        val ingest = DeckPcmIngest(ring, fs)
        ingest.configure(44_100, 2, PcmEncoding.FLOAT, 0, 0)
        val src = MixTestSignals.stereoSine(1000.0, 44_100, 44_100, amplitude = 0.5)
        var pos = 0
        while (pos < 44_100) {
            val n = minOf(4410, 44_100 - pos)
            assertTrue(ingest.handleBuffer(MixTestSignals.floatBuffer(src.copyOfRange(pos * 2, (pos + n) * 2)), pos * 1_000_000L / 44_100))
            pos += n
        }
        ingest.playToEndOfStream()
        assertEquals(48_000.0, ring.writtenFrames.toDouble(), 2.0)
        assertEquals(500_000L, ingest.positionUsAt(24_000))
    }

    // ---- Real-time pacing and offline evidence --------------------------------

    /**
     * Two producers push decoded-size buffers through the ingest as an
     * ExoPlayer deck would (with random decode stalls up to 60 ms), while
     * the render thread consumes in real time like a blocking AudioTrack.
     * With one-second rings there must be no deck underrun. Host timing
     * only: the phone measurement is in the device QA backlog.
     */
    @Test
    fun `real-time pacing with decode stalls produces no underruns`() {
        val bus = MixerBus(fs, ringFrames = fs)
        val seconds = 3
        val producers = (0..1).map { d ->
            val ingest = DeckPcmIngest(bus.decks[d].ring, fs)
            ingest.configure(44_100, 2, PcmEncoding.INT16, 0, 0)
            Thread {
                val rnd = java.util.Random(d.toLong())
                val chunk = MixTestSignals.int16Buffer(MixTestSignals.stereoNoise(4096, seed = d + 10L))
                var pts = 0L
                val end = System.nanoTime() + (seconds + 1) * 1_000_000_000L
                while (System.nanoTime() < end) {
                    chunk.rewind()
                    while (!ingest.handleBuffer(chunk, pts)) Thread.sleep(5)
                    pts += 4096 * 1_000_000L / 44_100
                    if (rnd.nextInt(20) == 0) Thread.sleep(rnd.nextInt(60).toLong())
                }
            }.apply { isDaemon = true }
        }
        producers.forEach { it.start() }
        Thread.sleep(300) // pre-roll, as the engine waits for both decks to be ready
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.Start(1, fs.toLong()))
        val block = 1024
        val out = FloatArray(block * 2)
        val startNs = System.nanoTime()
        var rendered = 0L
        while (rendered < seconds * fs) {
            bus.render(out, block)
            rendered += block
            val due = startNs + rendered * 1_000_000_000L / fs
            val wait = due - System.nanoTime()
            if (wait > 0) Thread.sleep(wait / 1_000_000, (wait % 1_000_000).toInt())
        }
        val stats = bus.snapshot()
        assertEquals("deck 0 underruns", 0, stats[0].underrunEvents)
        assertEquals("deck 1 underruns", 0, stats[1].underrunEvents)
        assertEquals(0L, stats[1].startErrorFrames)
    }

    /**
     * Host CPU cost of the full chain: two resampled decks with EQ moving,
     * gain automation and the limiter. Recorded as evidence; the assertion
     * only guards against a pathological regression (it must run at least
     * 20× faster than real time on the host).
     */
    @Test
    fun `the full mixing chain runs far faster than real time on the host`() {
        val seconds = 20
        val bus = MixerBus(fs, ringFrames = fs * (seconds + 1))
        val ingests = (0..1).map { DeckPcmIngest(bus.decks[it].ring, fs).apply { configure(44_100, 2, PcmEncoding.INT16, 0, 0) } }
        val decodeStart = System.nanoTime()
        for ((d, ingest) in ingests.withIndex()) {
            val src = MixTestSignals.stereoNoise(44_100 * seconds, seed = d + 20L)
            var pos = 0
            while (pos < 44_100 * seconds) {
                val n = minOf(4096, 44_100 * seconds - pos)
                ingest.handleBuffer(MixTestSignals.int16Buffer(src.copyOfRange(pos * 2, (pos + n) * 2)), 0)
                pos += n
            }
        }
        val ingestNs = System.nanoTime() - decodeStart
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.Start(1, 0))
        bus.post(MixCommand.Ramp(0, GainRamp(0, fs * seconds.toLong(), 1f, 0f, GainCurve.EQUAL_POWER)))
        bus.post(MixCommand.SetEq(1, -30.0, 0.0, 3.0))
        val renderStart = System.nanoTime()
        renderAll(bus, fs * seconds, 1024)
        val renderNs = System.nanoTime() - renderStart
        val realtimeFactor = seconds * 1e9 / (ingestNs + renderNs)
        val report = "host mixing chain: ${seconds}s of 2-deck audio, ingest+resample ${ingestNs / 1_000_000} ms, " +
            "render ${renderNs / 1_000_000} ms, ${"%.1f".format(realtimeFactor)}x real time " +
            "(${"%.2f".format(100.0 / realtimeFactor)}% of one host core)"
        println(report)
        MixTestSignals.evidenceDir()?.let { File(it, "host_cpu.txt").apply { parentFile.mkdirs() }.writeText(report + "\n") }
        assertTrue(report, realtimeFactor > 20)
    }

    /**
     * Writes listening evidence (32-bit float WAVs) when run with
     * -Dsonus.mixEvidenceDir: an equal-power crossfade between two
     * generated "songs", a bass-swap variant and a hot overlap through the
     * limiter. Always checks the renders are click-free.
     */
    @Test
    fun `offline renders are click-free and can be written as evidence`() {
        val (_, xfade) = crossfadeBus(block = 1024, limiter = true)
        assertClickFree(xfade, "crossfade")

        val bus = MixerBus(fs, ringFrames = fs * 9)
        fill(bus.decks[0], songLike(fs * 8, 110.0, seed = 5))
        fill(bus.decks[1], songLike(fs * 8, 146.83, seed = 6))
        val at = 3L * fs
        val len = 4L * fs
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.Ramp(0, GainRamp(at, len, 1f, 0f, GainCurve.EQUAL_POWER)))
        bus.post(MixCommand.Stop(0, at + len))
        bus.post(MixCommand.SetGain(1, 0f))
        bus.post(MixCommand.SetEq(1, -40.0, 0.0, 0.0))
        bus.post(MixCommand.Start(1, at))
        bus.post(MixCommand.Ramp(1, GainRamp(at, len, 0f, 1f, GainCurve.EQUAL_POWER)))
        val swap = FloatArray(fs * 8 * 2)
        val buf = FloatArray(1024 * 2)
        var pos = 0
        while (pos < fs * 8) {
            // Bass swap at the overlap's midpoint: outgoing loses its bass,
            // incoming gets it back (moved smoothly by the EQ).
            if (pos >= at + len / 2 && pos - 1024 < at + len / 2) {
                bus.post(MixCommand.SetEq(0, -40.0, 0.0, 0.0))
                bus.post(MixCommand.SetEq(1, 0.0, 0.0, 0.0))
            }
            val n = minOf(1024, fs * 8 - pos)
            bus.render(buf, n)
            System.arraycopy(buf, 0, swap, pos * 2, n * 2)
            pos += n
        }
        assertClickFree(swap, "bass swap")

        MixTestSignals.evidenceDir()?.let { dir ->
            MixTestSignals.writeWav(File(dir, "f2_equal_power_crossfade.wav"), xfade, fs)
            MixTestSignals.writeWav(File(dir, "f2_bass_swap_crossfade.wav"), swap, fs)
        }
        assertNotNull(swap)
    }

    /** A bass note, a pad and light noise with a 120 BPM pulse: song-like. */
    private fun songLike(frames: Int, bass: Double, seed: Long): FloatArray {
        val rnd = java.util.Random(seed)
        val out = FloatArray(frames * 2)
        for (i in 0 until frames) {
            val t = i.toDouble() / fs
            val beat = (t * 2) % 1.0
            // A 20 ms attack, so the material itself has no clicks.
            val env = minOf(beat * 50, 1.0) * kotlin.math.exp(-beat * 6)
            val v = 0.3 * env * kotlin.math.sin(2 * Math.PI * bass * t) +
                0.1 * kotlin.math.sin(2 * Math.PI * bass * 4 * t) +
                0.004 * (rnd.nextDouble() * 2 - 1)
            out[i * 2] = v.toFloat()
            out[i * 2 + 1] = v.toFloat()
        }
        return out
    }

    /** No sample-to-sample jump beyond what the material itself contains. */
    private fun assertClickFree(stereo: FloatArray, label: String) {
        val l = left(stereo)
        // Second difference: smooth audio has a small one; a click a large one.
        var worst = 0.0
        for (i in 2 until l.size) {
            val d2 = abs(l[i] - 2 * l[i - 1] + l[i - 2]).toDouble()
            if (d2 > worst) worst = d2
        }
        assertTrue("$label: second difference $worst", worst < 0.08)
    }

    /** Loud audio through the limiter, then the deck is reset as after a flush. */
    private fun busAfterFlush(vararg flush: MixCommand): FloatArray {
        val bus = MixerBus(fs, ringFrames = fs)
        fill(bus.decks[0], MixTestSignals.stereoSine(440.0, fs, fs / 2, amplitude = 0.9))
        bus.post(MixCommand.Start(0, 0))
        renderAll(bus, fs / 4, 1024)
        bus.post(MixCommand.Reset(0))
        flush.forEach { bus.post(it) }
        return renderAll(bus, 1024, 1024)
    }

    @Test
    fun `without a limiter reset the old audio in its lookahead plays after a flush (the phone's defect)`() {
        val out = busAfterFlush()
        val heard = (0 until 1024).count { out[it * 2] != 0f }
        assertTrue("old frames heard $heard", heard in 1..MixerBus(fs).latencyFrames)
    }

    @Test
    fun `after a limiter reset nothing of the old audio is heard`() {
        val out = busAfterFlush(MixCommand.ResetLimiter)
        assertTrue(out.all { it == 0f })
    }

    @Test
    fun `a primary restart empties the limiter before the deck starts again`() {
        val commands = TransitionTimeline.restart(1, 4096, null, fs, 250, 750) // deck 1: its ring is empty, as after a flush
        assertEquals(MixCommand.ResetLimiter, commands.first())
        val out = busAfterFlush(*commands.toTypedArray())
        assertTrue(out.all { it == 0f })
    }
}
