package com.sonus.sonus_next.mix

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

/**
 * Sonus 1.7 audio QA: does the engine itself add silence (or lose audio)
 * where one item follows another gaplessly on the primary deck?
 *
 * [GaplessFeeder] plays ExoPlayer's part at a gapless stream change: the
 * MP3 codec is drained and flushed (that is the decoder's business, not a
 * sink call), the sink gets handleDiscontinuity() and a configure() with
 * the new stream's format and gapless trims, and the new stream's buffers
 * follow, all paced by the ring's back-pressure while the bus renders.
 * Each "file" is one continuous synthetic signal cut in two, wrapped in
 * loud junk where the encoder delay and padding are, so a missing frame,
 * an extra frame or untrimmed junk shows up as a large error.
 */
class GaplessBoundaryTest {
    private val fs = 48_000
    private val tone = 997.0

    @Test
    fun `a same-rate gapless advance adds no frame of silence`() {
        val a = GaplessFeeder.Stream(fs, tone, 0.0, 72_000, delay = 576, padding = 1_000)
        val b = GaplessFeeder.Stream(fs, tone, 72_000.0 / fs, 48_000, delay = 1_105, padding = 431)
        val result = GaplessFeeder.render(fs, listOf(a, b))
        assertEquals("frames out", 120_000, result.frames)
        val err = result.maxError(fs, tone, from = 0, to = result.frames)
        assertTrue("max error $err", err < 1e-4)
        assertEquals("deck underruns", 0, result.underrunEvents)
        result.writeEvidence("gapless_same_rate_48k.wav", fs)
    }

    @Test
    fun `a gapless advance between two 44_1 kHz streams stays continuous through the resampler`() {
        val a = GaplessFeeder.Stream(44_100, tone, 0.0, 66_150, delay = 1_105, padding = 1_000)
        val b = GaplessFeeder.Stream(44_100, tone, 66_150.0 / 44_100, 44_100, delay = 576, padding = 700)
        val result = GaplessFeeder.render(fs, listOf(a, b))
        assertEquals("frames out", 120_000.0, result.frames.toDouble(), 1.0)
        // Skip the resampler's start (the signal begins abruptly at t = 0) and its end.
        val err = result.maxError(fs, tone, from = 100, to = result.frames - 100)
        assertTrue("max error $err", err < 2e-3)
        assertEquals("deck underruns", 0, result.underrunEvents)
        result.writeEvidence("gapless_same_rate_44k1.wav", fs)
    }

    /**
     * A 44.1 kHz item followed by a 48 kHz one: the resampler is replaced at
     * the new format. Its last [StreamingResampler] half-filter of input
     * (about 0.7 ms) must still be played, or the boundary loses audio and
     * everything after it starts early.
     */
    @Test
    fun `a gapless advance that changes the sample rate loses no audio`() {
        val a = GaplessFeeder.Stream(44_100, tone, 0.0, 44_100, delay = 576, padding = 1_000)
        val b = GaplessFeeder.Stream(fs, tone, 1.0, 48_000, delay = 576, padding = 1_000)
        val result = GaplessFeeder.render(fs, listOf(a, b))
        assertEquals("frames out", 96_000.0, result.frames.toDouble(), 1.0)
        // Away from the boundary (where the rate changes, the resampler's
        // band-limited edge differs from the ideal tone) everything is in place.
        val boundary = 48_000
        assertTrue("before", result.maxError(fs, tone, from = 100, to = boundary - 64) < 2e-3)
        assertTrue("after", result.maxError(fs, tone, from = boundary + 64, to = result.frames) < 2e-3)
        assertEquals("deck underruns", 0, result.underrunEvents)
        result.writeEvidence("gapless_rate_change.wav", fs)
    }
}

/** Feeds streams through [DeckPcmIngest] into a [MixerBus] as ExoPlayer would. */
object GaplessFeeder {
    /**
     * One synthetic "file": [frames] frames of a [tone] sine starting at
     * time [startSeconds] of the continuous signal, preceded by [delay]
     * and followed by [padding] frames of junk (0.9) that must be trimmed.
     */
    class Stream(
        val rate: Int,
        val tone: Double,
        val startSeconds: Double,
        val frames: Int,
        val delay: Int,
        val padding: Int,
    ) {
        fun samples(): FloatArray {
            val total = delay + frames + padding
            val out = FloatArray(total * 2) { JUNK }
            for (i in 0 until frames) {
                val v = (AMPLITUDE * sin(2 * PI * tone * (startSeconds + i.toDouble() / rate))).toFloat()
                out[(delay + i) * 2] = v
                out[(delay + i) * 2 + 1] = v
            }
            return out
        }
    }

    class Result(val out: FloatArray, val frames: Int, val underrunEvents: Int) {
        /** Largest difference from the continuous tone over [from, to). */
        fun maxError(rate: Int, tone: Double, from: Int, to: Int): Double {
            var worst = 0.0
            for (n in from until to) {
                val want = AMPLITUDE * sin(2 * PI * tone * n / rate)
                worst = maxOf(worst, abs(out[n * 2] - want), abs(out[n * 2 + 1] - want))
            }
            return worst
        }

        fun writeEvidence(name: String, rate: Int) {
            MixTestSignals.evidenceDir()?.let { MixTestSignals.writeWav(File(it, name), out.copyOf(frames * 2), rate) }
        }
    }

    const val AMPLITUDE = 0.5
    const val JUNK = 0.9f
    const val DECODER_BUFFER = 1_152

    /**
     * Renders [streams] back to back on deck 0 of a fresh bus (limiter off,
     * so the output is the deck's audio) and returns the audio up to the
     * deck's end. [tap] sees the render blocks; [onSink] the sink calls,
     * with the ring index they apply at; [afterBlock] runs after each block.
     */
    fun render(
        busRate: Int,
        streams: List<Stream>,
        block: Int = 1_024,
        tap: PcmTap? = null,
        onSink: (kind: String, ringIndex: Long, stream: Int) -> Unit = { _, _, _ -> },
        configure: (bus: MixerBus) -> Unit = {},
        afterBlock: () -> Unit = {},
    ): Result {
        val bus = MixerBus(busRate)
        bus.limiterEnabled = false
        bus.tap = tap
        configure(bus)
        val deck = bus.decks[0]
        val ingest = DeckPcmIngest(deck.ring, busRate)
        bus.post(MixCommand.Start(0, 0))

        val actions = ArrayList<() -> Boolean>()
        var rendererTimeUs = 0L
        streams.forEachIndexed { s, stream ->
            actions.add {
                if (s > 0) {
                    ingest.markDiscontinuity()
                    onSink("sinkDiscontinuity", ingest.producerIndex, s)
                }
                ingest.configure(stream.rate, 2, PcmEncoding.FLOAT, stream.delay, stream.padding)
                deck.endOfStream = false
                onSink("sinkConfigure", ingest.producerIndex, s)
                true
            }
            val samples = stream.samples()
            val total = samples.size / 2
            var pos = 0
            val baseUs = rendererTimeUs
            while (pos < total) {
                val n = minOf(DECODER_BUFFER, total - pos)
                val buffer = MixTestSignals.floatBuffer(samples.copyOfRange(pos * 2, (pos + n) * 2))
                val pts = baseUs + pos * 1_000_000L / stream.rate
                actions.add { ingest.handleBuffer(buffer, pts) }
                pos += n
            }
            rendererTimeUs = baseUs + total * 1_000_000L / stream.rate
        }
        actions.add {
            ingest.playToEndOfStream()
            if (ingest.endOfStreamWritten) {
                deck.endOfStream = true
                onSink("sinkEndOfStream", ingest.producerIndex, streams.size - 1)
            }
            ingest.endOfStreamWritten
        }

        val expectedMax = streams.sumOf { it.frames.toLong() * busRate / it.rate + 2 }.toInt() + busRate
        val out = FloatArray(expectedMax * 2 + block * 2)
        val buf = FloatArray(block * 2)
        var rendered = 0
        var next = 0
        while (true) {
            // The producer runs until the ring pushes back, as ExoPlayer's playback thread does.
            while (next < actions.size && actions[next]()) next++
            bus.render(buf, block)
            afterBlock()
            val stats = bus.snapshot()[0]
            val n = minOf(block, (out.size / 2) - rendered)
            System.arraycopy(buf, 0, out, rendered * 2, n * 2)
            rendered += n
            if (stats.finished) {
                return Result(out, stats.finishedAtFrame.toInt(), stats.underrunEvents)
            }
            check(rendered < expectedMax) { "the deck never finished" }
        }
    }
}
