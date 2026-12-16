package com.sonus.sonus_next.mix

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The primary deck's restart after a flush (a seek, a new item, the first
 * play). Phone captures showed the deck stuttering for ~500 ms after every
 * seek: the mixer read the ring as soon as the deck restarted, while the
 * decoder was still refilling it, so the restart came out as 3-5 short
 * underruns instead of one gap. The restart now waits for a pre-roll.
 *
 * The decoder is simulated per render block (1024 frames, as on the
 * phone): nothing for three blocks after the flush, then bursts that
 * average below real time for ~500 ms, then fast until the ring is full.
 */
class PrimaryRestartPreRollTest {
    private val fs = 48_000
    private val block = 1024
    private val seekUs = 18_540_000L

    private val preRollFrames = TransitionTimeline.msToFrames(SonusMixPlayer.RESTART_PRE_ROLL_MS, fs)
    private val maxWaitFrames = TransitionTimeline.msToFrames(SonusMixPlayer.RESTART_MAX_WAIT_MS, fs)

    /** Frames the decoder delivers before render block [i] after the flush. */
    private fun slowRefill(i: Int): Int = when {
        i < 3 -> 0
        i < 27 -> intArrayOf(2048, 0, 0, 1536)[(i - 3) % 4]
        else -> 4096
    }

    /** One deck playing, then a seek: the sink's flush and the deck's restart. */
    private inner class Deck(
        private val restart: (startFrame: Long) -> List<MixCommand>,
    ) {
        val bus = MixerBus(fs, ringFrames = fs).apply { limiterEnabled = false }
        val deck = bus.decks[0]
        val ingest = DeckPcmIngest(deck.ring, fs).apply { configure(fs, 2, PcmEncoding.FLOAT, 0, 0) }
        private var pts = 0L
        private val buf = FloatArray(block * 2)
        var restartFrame = -1L
            private set

        /** The deck's output (left channel) from the restart on. */
        val out = ArrayList<Float>()

        /** The deck's media position (as the sink reports it, latency aside) after each block. */
        val positionsUs = ArrayList<Long>()

        val gatedStarts = ArrayList<List<Any>>()

        init {
            bus.onGatedStart = { d, frame, waited, ring, reason -> gatedStarts.add(listOf(d, frame, waited, ring, reason)) }
            // The old position plays for a while.
            restart(0).forEach { bus.post(it) }
            produce(fs / 2, 0.25f)
            repeat(10) { bus.render(buf, block) }
            gatedStarts.clear()
            // Seek: the sink flushes, the player restarts the deck at the
            // current bus frame (onSinkFlush).
            ingest.flush()
            pts = seekUs
            restartFrame = bus.framesRendered
            restart(restartFrame).forEach { bus.post(it) }
        }

        fun produce(frames: Int, value: Float = 0.5f) {
            val n = minOf(frames, deck.ring.freeFrames)
            if (n <= 0) return
            assertTrue(ingest.handleBuffer(MixTestSignals.floatBuffer(MixTestSignals.constant(n, value)), pts))
            pts += n * 1_000_000L / fs
        }

        fun run(blocks: Int, refill: (Int) -> Int = ::slowRefill): Deck {
            for (i in 0 until blocks) {
                produce(refill(i))
                bus.render(buf, block)
                for (n in 0 until block) out.add(buf[n * 2])
                positionsUs.add(ingest.positionUsAt(deck.ring.nextReadIndex()) ?: -1)
            }
            return this
        }

        fun stats() = bus.snapshot()[0]
    }

    private fun ungated(start: Long) = listOf(MixCommand.Reset(0), MixCommand.Start(0, start))

    private fun gated(start: Long, window: PlaybackWindowSpec? = null) = TransitionTimeline.restart(
        0,
        start,
        window,
        fs,
        SonusMixPlayer.RESTART_PRE_ROLL_MS,
        SonusMixPlayer.RESTART_MAX_WAIT_MS,
    )

    /** Runs of silence (true) and audio (false), as (silent, frames). */
    private fun runs(out: List<Float>): List<Pair<Boolean, Int>> {
        val runs = ArrayList<Pair<Boolean, Int>>()
        for (v in out) {
            val silent = v == 0f
            val last = runs.lastOrNull()
            if (last != null && last.first == silent) runs[runs.size - 1] = silent to last.second + 1 else runs.add(silent to 1)
        }
        return runs
    }

    @Test
    fun `without the pre-roll a slow refill after a seek stutters (the phone's defect)`() {
        val d = Deck(::ungated).run(60)
        val r = runs(d.out)
        val gapsAfterMusic = r.drop(1).count { it.first }
        assertTrue("runs $r", gapsAfterMusic >= 2)
        assertTrue(d.stats().underrunEvents >= 3)
    }

    @Test
    fun `after a seek the deck waits for its pre-roll, then plays without a gap`() {
        val d = Deck({ gated(it) }).run(60)
        val r = runs(d.out)
        assertEquals("runs $r", 2, r.size)
        assertTrue(r[0].first)
        assertFalse(r[1].first)
        val s = d.stats()
        assertEquals(0, s.underrunEvents)
        assertEquals(0L, s.underrunFrames)
        // The deck's timeline begins where its audio does.
        val waited = r[0].second.toLong()
        assertEquals(d.restartFrame + waited, s.startedAtFrame)
        assertEquals(s.startedAtFrame, s.startAtFrame)
        assertEquals(s.startedAtFrame, s.firstAudibleFrame)
        assertEquals(0L, s.startErrorFrames)
        assertEquals(waited, s.preRollWaitFrames)
        assertTrue(waited in 1..maxWaitFrames)
        assertEquals(
            listOf<Any>(0, s.startedAtFrame, waited, d.gatedStarts.single()[3], PreRollGate.PRE_ROLLED),
            d.gatedStarts.single(),
        )
        assertTrue((d.gatedStarts.single()[3] as Int) >= preRollFrames)
    }

    @Test
    fun `the position stands still during the wait and then follows the audio exactly`() {
        val d = Deck({ gated(it) }).run(60)
        val s = d.stats()
        val waitBlocks = ((s.startedAtFrame - d.restartFrame) / block).toInt()
        // Before the first buffer arrives the sink has no position (-1 here:
        // ExoPlayer keeps the seek target); after it, the seek target.
        val waiting = d.positionsUs.subList(0, waitBlocks)
        assertTrue("$waiting", waiting.all { it == -1L || it == seekUs })
        assertEquals(seekUs, waiting.last())
        val end = d.restartFrame + 60L * block
        assertEquals(seekUs + (end - s.startedAtFrame) * 1_000_000L / fs, d.positionsUs.last())
        assertEquals(end - s.startedAtFrame, s.framesConsumed)
    }

    @Test
    fun `a window's opening ramp starts on the deck's first real frame`() {
        val window = PlaybackWindowSpec(startMs = 18_540, fadeInMs = 20)
        val d = Deck({ gated(it, window) }).run(60)
        val s = d.stats()
        val first = (s.startedAtFrame - d.restartFrame).toInt()
        val fade = TransitionTimeline.msToFrames(20, fs).toInt()
        assertTrue(d.out.subList(0, first).all { it == 0f })
        assertEquals(0.25f, d.out[first + fade / 2], 1e-4f)
        assertEquals(0.5f, d.out[first + fade], 1e-6f)
        assertTrue(d.out[first + 1] in 0f..0.01f)
    }

    @Test
    fun `a short file that ends before the pre-roll plays at once and finishes`() {
        val d = Deck({ gated(it) })
        d.produce(3000)
        d.ingest.playToEndOfStream()
        d.deck.endOfStream = true
        d.run(10) { 0 }
        val s = d.stats()
        assertEquals(d.restartFrame, s.startedAtFrame)
        assertEquals(0L, s.preRollWaitFrames)
        assertTrue(s.finished)
        assertEquals(d.restartFrame + 3000, s.finishedAtFrame)
        assertEquals(0, s.underrunEvents)
        assertEquals(PreRollGate.END_OF_STREAM, d.gatedStarts.single()[4])
        assertFalse(d.deck.awaitingPreRoll)
    }

    @Test
    fun `a stream that ends while the deck waits opens the gate`() {
        val d = Deck({ gated(it) })
        d.run(4) { 0 }
        assertTrue(d.deck.awaitingPreRoll)
        d.produce(500)
        d.ingest.playToEndOfStream()
        d.deck.endOfStream = true
        d.run(4) { 0 }
        val s = d.stats()
        assertEquals(d.restartFrame + 4L * block, s.startedAtFrame)
        assertTrue(s.finished)
        assertEquals(500L, s.framesConsumed)
        assertFalse(d.deck.awaitingPreRoll)
    }

    @Test
    fun `a source that stays starved starts after the timeout instead of waiting forever`() {
        val d = Deck({ gated(it) }).run(60) { if (it % 8 == 0) 256 else 0 }
        val s = d.stats()
        val waited = s.startedAtFrame - d.restartFrame
        assertTrue("waited $waited", waited >= maxWaitFrames && waited < maxWaitFrames + block)
        assertEquals(waited, s.preRollWaitFrames)
        assertEquals(PreRollGate.TIMEOUT, d.gatedStarts.single()[4])
        // From there it plays what it gets, as an ungated start would.
        assertTrue(s.underrunEvents > 0)
        assertFalse(d.deck.awaitingPreRoll)
    }

    @Test
    fun `a gated start counts as waiting from the moment it is posted`() {
        val bus = MixerBus(fs, ringFrames = fs)
        val deck = bus.decks[0]
        assertFalse(deck.awaitingPreRoll)
        gated(0).forEach { bus.post(it) }
        assertTrue(deck.awaitingPreRoll) // posted, not yet applied
        val buf = FloatArray(block * 2)
        bus.render(buf, block)
        assertTrue(deck.awaitingPreRoll) // applied, ring empty
        deck.ring.write(MixTestSignals.constant(preRollFrames.toInt(), 0.5f), 0, preRollFrames.toInt())
        bus.render(buf, block)
        assertFalse(deck.awaitingPreRoll)
        assertEquals(block.toLong(), bus.snapshot()[0].startedAtFrame)
    }

    @Test
    fun `an ungated start never waits (transitions keep their own pre-roll)`() {
        val bus = MixerBus(fs, ringFrames = fs)
        bus.post(MixCommand.Start(0, 0))
        assertFalse(bus.decks[0].awaitingPreRoll)
        bus.render(FloatArray(block * 2), block)
        assertFalse(bus.decks[0].awaitingPreRoll)
        assertEquals(0L, bus.snapshot()[0].startedAtFrame)
    }

    @Test
    fun `a pre-roll larger than the ring waits only for a full ring`() {
        val bus = MixerBus(fs, ringFrames = 2000)
        bus.post(MixCommand.Start(0, 0, PreRollGate(minFrames = 5000, maxWaitFrames = fs.toLong())))
        bus.decks[0].ring.write(MixTestSignals.constant(2000, 0.5f), 0, 2000)
        bus.render(FloatArray(block * 2), block)
        assertEquals(0L, bus.snapshot()[0].startedAtFrame)
    }

    @Test
    fun `shifting a gain schedule moves only the ramps from the given frame`() {
        val g = GainSchedule(1f)
        g.add(GainRamp(100, 100, 1f, 0.5f, GainCurve.LINEAR))
        g.add(GainRamp(1000, 100, 0.5f, 0f, GainCurve.LINEAR))
        g.shift(1000, 500)
        assertEquals(0.5f, g.gainAt(1400), 0f)
        assertEquals(0.25f, g.gainAt(1550), 1e-6f)
        assertEquals(0.75f, g.gainAt(150), 1e-6f)
    }
}
