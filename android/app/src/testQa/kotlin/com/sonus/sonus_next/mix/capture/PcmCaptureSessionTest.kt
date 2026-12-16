package com.sonus.sonus_next.mix.capture

import com.sonus.sonus_next.BuildConfig
import com.sonus.sonus_next.mix.GainCurve
import com.sonus.sonus_next.mix.GainRamp
import com.sonus.sonus_next.mix.MixCommand
import com.sonus.sonus_next.mix.MixTestSignals
import com.sonus.sonus_next.mix.MixerBus
import com.sonus.sonus_next.mix.PcmCaptureGate
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files

/** Sonus 1.7 audio QA: the QA-only PCM capture (render-thread tap, writer, files). */
class PcmCaptureSessionTest {
    private val fs = 48_000
    private val dir: File = Files.createTempDirectory("sonus-pcm-capture-test").toFile()

    @After
    fun cleanUp() {
        dir.deleteRecursively()
    }

    private fun render(bus: MixerBus, blocks: Int, block: Int = 1024, collect: MutableList<Float>? = null) {
        val buf = FloatArray(block * 2)
        repeat(blocks) {
            bus.render(buf, block)
            collect?.addAll(buf.toList())
        }
    }

    private fun readWav(file: File, channels: Int): Array<FloatArray> {
        val bytes = ByteBuffer.wrap(file.readBytes()).order(ByteOrder.LITTLE_ENDIAN)
        val frames = (bytes.capacity() - PcmCaptureWriter.HEADER_BYTES) / (4 * channels)
        bytes.position(PcmCaptureWriter.HEADER_BYTES)
        val out = Array(channels) { FloatArray(frames) }
        for (f in 0 until frames) for (c in 0 until channels) out[c][f] = bytes.float
        return out
    }

    @Test
    fun `the gate follows the build flag`() {
        assertEquals(BuildConfig.SONUS_PCM_CAPTURE, PcmCaptureGate.COMPILED_IN)
    }

    @Test
    fun `the capture holds the output and each deck's input on the bus timeline`() {
        val bus = MixerBus(fs, ringFrames = fs * 2)
        bus.limiterEnabled = false
        val a = MixTestSignals.stereoSine(440.0, fs, fs, amplitude = 0.4)
        val b = MixTestSignals.stereoNoise(fs, amplitude = 0.2, seed = 3)
        bus.decks[0].ring.write(a, 0, fs)
        bus.decks[1].ring.write(b, 0, fs)
        val start = 10_000L
        bus.post(MixCommand.Start(0, 0))
        bus.post(MixCommand.SetGain(1, 0f))
        bus.post(MixCommand.Start(1, start))
        bus.post(MixCommand.Ramp(0, GainRamp(start, 9_600, 1f, 0f, GainCurve.EQUAL_POWER)))
        bus.post(MixCommand.Ramp(1, GainRamp(start, 9_600, 0f, 1f, GainCurve.EQUAL_POWER)))
        bus.post(MixCommand.Stop(0, start + 9_600))

        val session = PcmCaptureSession(fs, deckCount = 2, maxFrames = fs.toLong())
        val writer = PcmCaptureWriter(dir, "t1", session)
        bus.tap = session
        val rendered = ArrayList<Float>()
        render(bus, blocks = 30, collect = rendered)
        session.event("transitionStart", start, mapOf("startFrame" to start))
        writer.pump()
        val summary = writer.finish("request", mapOf("label" to "t1"))

        val frames = 30 * 1024
        assertEquals(frames.toLong(), writer.framesWritten)
        val ch = readWav(writer.wavFile, 6)
        for (n in 0 until frames) {
            assertEquals(rendered[n * 2], ch[0][n])
            assertEquals(rendered[n * 2 + 1], ch[1][n])
        }
        // Deck 0 from bus frame 0 until its stop; deck 1 from its start.
        for (n in 0 until start.toInt()) assertEquals(a[n * 2], ch[2][n])
        for (n in start.toInt() + 9_600 until frames) assertEquals(0f, ch[2][n])
        for (n in 0 until start.toInt()) assertEquals(0f, ch[4][n])
        for (n in start.toInt() until frames) assertEquals(b[(n - start.toInt()) * 2 + 1], ch[5][n])

        assertEquals(0L, summary["busStartFrame"])
        val json = writer.sidecarFile.readText()
        assertTrue(json.contains("\"schema\": \"sonus.pcmCapture/1\""))
        assertTrue(json.contains("\"kind\": \"transitionStart\""))
        assertTrue(json.contains("\"kind\": \"deckRenderStart\""))
        assertTrue(json.contains("\"kind\": \"deckRenderStop\""))
        assertEquals(31, writer.blocksFile.readLines().size) // header + one line per block
    }

    @Test
    fun `a tap never changes what is rendered`() {
        fun run(withTap: Boolean): FloatArray {
            val bus = MixerBus(fs)
            bus.decks[0].ring.write(MixTestSignals.stereoNoise(fs / 2, amplitude = 0.9), 0, fs / 2)
            bus.post(MixCommand.Start(0, 0))
            if (withTap) bus.tap = PcmCaptureSession(fs, 2, fs.toLong())
            val out = ArrayList<Float>()
            render(bus, blocks = 20, collect = out)
            return out.toFloatArray()
        }
        assertArrayEquals(run(false), run(true), 0f)
    }

    @Test
    fun `a full ring drops whole blocks, counts them and keeps the file aligned`() {
        val bus = MixerBus(fs)
        bus.decks[0].ring.write(MixTestSignals.constant(fs, 0.25f), 0, fs)
        bus.post(MixCommand.Start(0, 0))
        bus.limiterEnabled = false
        val session = PcmCaptureSession(fs, 2, maxFrames = fs.toLong(), ringFrames = 2048)
        val writer = PcmCaptureWriter(dir, "t2", session)
        bus.tap = session
        render(bus, blocks = 4) // two fit, two are dropped: the writer is not draining
        assertEquals(2, session.droppedBlocks)
        assertEquals(2048L, session.droppedFrames)
        writer.pump()
        render(bus, blocks = 2)
        writer.finish("request", emptyMap())
        assertEquals(6L * 1024, writer.framesWritten)
        val ch = readWav(writer.wavFile, 6)
        assertEquals(0.25f, ch[0][100])
        assertEquals(0f, ch[0][2048 + 100]) // the dropped blocks, as zeros
        assertEquals(0.25f, ch[0][4096 + 100])
        val json = writer.sidecarFile.readText()
        assertTrue(json.contains("\"kind\": \"captureGap\""))
        assertTrue(json.contains("\"frames\": 2048"))
    }

    @Test
    fun `the capture stops by itself at its duration cap`() {
        val bus = MixerBus(fs)
        bus.post(MixCommand.Start(0, 0))
        val session = PcmCaptureSession(fs, 2, maxFrames = 2_500)
        val writer = PcmCaptureWriter(dir, "t3", session)
        bus.tap = session
        render(bus, blocks = 5)
        assertTrue(session.limitReached)
        writer.finish("duration", emptyMap())
        assertEquals(2_500L, writer.framesWritten)
        assertEquals(PcmCaptureWriter.HEADER_BYTES + 2_500L * 6 * 4, writer.wavFile.length())
    }

    @Test
    fun `nothing is recorded once stopped`() {
        val bus = MixerBus(fs)
        bus.post(MixCommand.Start(0, 0))
        val session = PcmCaptureSession(fs, 2, maxFrames = fs.toLong())
        val writer = PcmCaptureWriter(dir, "t4", session)
        bus.tap = session
        session.stop()
        render(bus, blocks = 3)
        session.event("load", 0, emptyMap())
        writer.finish("request", emptyMap())
        assertEquals(0L, writer.framesWritten)
        assertFalse(writer.sidecarFile.readText().contains("\"kind\": \"load\""))
    }

    @Test
    fun `underruns, ring jumps and the end become events`() {
        val bus = MixerBus(fs)
        bus.limiterEnabled = false
        val deck = bus.decks[0]
        deck.ring.write(MixTestSignals.constant(3_000, 0.1f), 0, 3_000)
        bus.post(MixCommand.Start(0, 0))
        val session = PcmCaptureSession(fs, 2, maxFrames = fs.toLong())
        val writer = PcmCaptureWriter(dir, "t5", session)
        bus.tap = session
        render(bus, blocks = 3) // 3072 asked, 3000 there: a 72-frame underrun
        deck.ring.write(MixTestSignals.constant(2_000, 0.1f), 0, 2_000)
        render(bus, blocks = 1)
        deck.ring.flush() // a seek: the rest is discarded
        deck.ring.write(MixTestSignals.constant(1_000, 0.2f), 0, 1_000)
        deck.endOfStream = true
        render(bus, blocks = 2)
        writer.finish("request", emptyMap())
        val json = writer.sidecarFile.readText()
        assertTrue(json, Regex("\"kind\": \"deckUnderrun\",\\s+\"busFrame\": 3000,[^}]*\"frames\": 72").containsMatchIn(json))
        assertTrue(json, Regex("\"kind\": \"deckReadJump\",\\s+\"busFrame\": 4096,[^}]*\"from\": 4024,\\s+\"to\": 5000").containsMatchIn(json))
        assertTrue(json, Regex("\"kind\": \"deckFinished\",\\s+\"busFrame\": 5096").containsMatchIn(json))
        val lines = writer.blocksFile.readLines()
        assertEquals("busFrame,frames,uptimeNs,d0_offset,d0_count,d0_got,d0_readStart,d0_state," +
            "d1_offset,d1_count,d1_got,d1_readStart,d1_state", lines[0])
        assertTrue(lines[3], lines[3].startsWith("2048,1024,") && lines[3].endsWith(",0,1024,952,2048,2,0,0,0,-1,0"))
    }

    @Test
    fun `control events carry their bus frame and are bounded`() {
        val session = PcmCaptureSession(fs, 2, maxFrames = fs.toLong(), maxEvents = 3)
        repeat(5) { session.event("e$it", it * 10L, mapOf("i" to it)) }
        assertEquals(2, session.droppedEvents)
        val first = session.pollEvent()!!
        assertEquals("e0", first.kind)
        assertEquals(0L, first.busFrame)
        session.pollEvent()
        assertEquals(20L, session.pollEvent()!!.busFrame)
        assertNull(session.pollEvent())
    }

    @Test
    fun `oversized blocks are dropped and counted, not overrun`() {
        val session = PcmCaptureSession(fs, 2, maxFrames = fs.toLong(), maxBlockFrames = 512)
        val bus = MixerBus(fs)
        bus.tap = session
        render(bus, blocks = 1, block = 1024)
        assertEquals(1, session.oversizeBlocks)
        assertEquals(1, session.droppedBlocks)
    }

    @Test
    fun `the WAV header is IEEE float, extensible, with the right sizes`() {
        val session = PcmCaptureSession(fs, 2, maxFrames = 1_000)
        val writer = PcmCaptureWriter(dir, "t6", session)
        val bus = MixerBus(fs)
        bus.tap = session
        render(bus, blocks = 1)
        writer.finish("duration", emptyMap())
        val h = ByteBuffer.wrap(writer.wavFile.readBytes(), 0, PcmCaptureWriter.HEADER_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        val tag = { at: Int -> String(writer.wavFile.readBytes(), at, 4) }
        assertEquals("RIFF", tag(0))
        assertEquals("WAVE", tag(8))
        assertEquals("fmt ", tag(12))
        assertEquals(0xFFFE, h.getShort(20).toInt() and 0xffff)
        assertEquals(6, h.getShort(22).toInt())
        assertEquals(fs, h.getInt(24))
        assertEquals(24, h.getShort(32).toInt()) // block align
        assertEquals(32, h.getShort(34).toInt())
        assertEquals(3, h.getInt(44)) // IEEE float subformat
        assertEquals("fact", tag(60))
        assertEquals(1_000, h.getInt(68))
        assertEquals("data", tag(72))
        assertEquals(1_000 * 24, h.getInt(76))
        assertEquals(writer.wavFile.length() - 8, h.getInt(4).toLong())
    }

    @Test
    fun `the sidecar JSON escapes text and drops non-finite numbers`() {
        val json = CaptureJson.encode(mapOf("a" to "q\"\\\n\u0001", "n" to Double.NaN, "l" to listOf(1, true, null)))
        assertEquals("{\n  \"a\": \"q\\\"\\\\\\n\\u0001\",\n  \"n\": null,\n  \"l\": [\n    1,\n    true,\n    null\n  ]\n}", json)
    }

    @Test
    fun `requests are clamped, labels sanitised and storage capped`() {
        assertEquals(PcmCapturePolicy.DEFAULT_SECONDS, PcmCapturePolicy.clampSeconds(null))
        assertEquals(PcmCapturePolicy.MAX_SECONDS, PcmCapturePolicy.clampSeconds(100_000))
        assertEquals(1, PcmCapturePolicy.clampSeconds(-5))
        assertEquals("block1-gap_2", PcmCapturePolicy.sanitizeLabel("block1-gap_2"))
        assertEquals("etcpasswd", PcmCapturePolicy.sanitizeLabel("../../etc/passwd"))
        assertEquals("capture", PcmCapturePolicy.sanitizeLabel("/// "))
        assertEquals(PcmCapturePolicy.MAX_LABEL, PcmCapturePolicy.sanitizeLabel("x".repeat(100)).length)
        val planned = PcmCapturePolicy.plannedBytes(PcmCapturePolicy.MAX_SECONDS, 48_000, 6)
        assertTrue(planned < PcmCapturePolicy.MAX_DIR_BYTES)
        assertNull(PcmCapturePolicy.refusal(0, 10L shl 30, planned))
        assertTrue(PcmCapturePolicy.refusal(PcmCapturePolicy.MAX_DIR_BYTES - planned + 1, 10L shl 30, planned)!!.startsWith("storage cap"))
        assertTrue(PcmCapturePolicy.refusal(0, planned, planned)!!.contains("free space"))
        assertEquals("pcm-20261216T181501Z-gap", PcmCapturePolicy.baseName(1_797_444_901_000L, "gap"))
    }
}
