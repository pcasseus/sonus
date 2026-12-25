package com.sonus.sonus_next.mix

import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.math.exp
import kotlin.math.pow

/**
 * App Update 1.7 Audio Lab, F2-1: the mixer. Sums the decks' PCM into one
 * stereo float stream with sample-accurate gain automation, per-deck EQ
 * and loudness gain, and a true-peak limiter on the master.
 *
 * Timing: the bus has one timeline, [framesRendered] (frames handed to
 * the output so far; it does not advance while the output is paused).
 * Every scheduled action names a bus frame, and [render] applies it at
 * exactly that frame inside the block, independent of block boundaries.
 * A deck scheduled to start at frame S takes its first frame at S if its
 * ring already holds audio (pre-roll), so deck alignment is exact in the
 * bus timeline; anything else is measured ([DeckStats.startErrorFrames]).
 * A start with a [PreRollGate] instead waits, silent, until the ring holds
 * its pre-roll, and then begins at the block where it opened.
 *
 * Threads: [render] runs on the render thread only. Control threads talk
 * to it through [post]; commands are applied at the start of the next
 * render call. Stats are read with [snapshot].
 */
class MixerBus(
    val sampleRate: Int,
    deckCount: Int = 2,
    ringFrames: Int = sampleRate, // one second per deck
    limiterCeilingDbtp: Double = -1.0,
) {
    val decks: List<MixDeck> = List(deckCount) { MixDeck(it, sampleRate, ringFrames) }
    private val commands = ConcurrentLinkedQueue<MixCommand>()

    /** [MixCommand.At] commands waiting for their frame, in arrival order. */
    private val timed = ArrayList<MixCommand.At>()
    private val limiter = TruePeakLimiter(sampleRate, limiterCeilingDbtp)

    @Volatile
    var framesRendered: Long = 0
        private set

    /** The limiter's delay, in frames, between the mix and the output. */
    val latencyFrames: Int get() = limiter.latencyFrames

    @Volatile
    var limiterEnabled: Boolean = true

    /**
     * Sonus 1.7 audio QA: the QA-only capture's tap while a capture runs.
     * Always null in production (see [PcmTap]).
     */
    @Volatile
    var tap: PcmTap? = null

    private var scratch = FloatArray(0)
    private var gains = FloatArray(0)

    /**
     * Sonus 1.7: ducking for audio focus, on the master so it never
     * competes with a deck's transition ramps. At rest (1) it is skipped.
     */
    private val master = GainSchedule(1f)

    /**
     * Told on the render thread when a gated start opens: deck, the bus
     * frame its audio begins at, frames waited, ring frames held then and
     * why ([PreRollGate.PRE_ROLLED], [PreRollGate.END_OF_STREAM] or
     * [PreRollGate.TIMEOUT]). Null in production (only the QA capture
     * listens); it runs once per gated start, never per block.
     */
    @Volatile
    var onGatedStart: ((deck: Int, frame: Long, waitedFrames: Long, ringFrames: Int, reason: String) -> Unit)? = null

    fun post(command: MixCommand) {
        if (command is MixCommand.Start && command.preRoll != null) decks[command.deck].gatesPosted.incrementAndGet()
        commands.add(command)
    }

    /** Renders [frames] interleaved stereo frames into [out]. */
    fun render(out: FloatArray, frames: Int) {
        ensureCapacity(frames)
        val first = framesRendered
        while (true) {
            val c = commands.poll() ?: break
            if (c is MixCommand.At) timed.add(c) else apply(c)
        }
        // Timed commands apply at the start of the block containing their
        // frame (EQ moves are smoothed over blocks anyway; ramps and starts
        // carry their own exact frames).
        if (timed.isNotEmpty()) {
            val due = timed.filter { it.atFrame < first + frames }
            timed.removeAll(due)
            due.forEach { apply(it.command) }
        }
        val tap = this.tap
        tap?.beginBlock(first, frames)
        java.util.Arrays.fill(out, 0, frames * 2, 0f)
        for (deck in decks) renderDeck(deck, first, frames, out, tap)
        applyMaster(first, frames, out)
        if (limiterEnabled) limiter.process(out, 0, frames)
        tap?.endBlock(out, frames)
        framesRendered = first + frames
    }

    private fun applyMaster(first: Long, frames: Int, out: FloatArray) {
        if (master.isConstant(first, frames) && master.gainAt(first) == 1f) return
        master.fill(first, frames, gains)
        for (n in 0 until frames) {
            out[n * 2] *= gains[n]
            out[n * 2 + 1] *= gains[n]
        }
    }

    /** A consistent-enough copy of every deck's stats, for any thread. */
    fun snapshot(): List<DeckStats> = decks.map { it.stats() }

    /** The deepest limiter gain reduction since the last call, in dB. */
    fun takeLimiterReductionDb(): Double = limiter.takeMaxReductionDb()

    private fun apply(c: MixCommand) {
        if (c is MixCommand.Duck) {
            master.add(c.ramp)
            return
        }
        if (c is MixCommand.ResetLimiter) {
            limiter.reset()
            return
        }
        val deck = decks[c.deck]
        when (c) {
            is MixCommand.Duck, MixCommand.ResetLimiter -> Unit
            is MixCommand.At -> apply(c.command)
            is MixCommand.Start -> {
                deck.scheduleStart(c.atFrame, c.preRoll)
                if (c.preRoll != null) deck.gatesPosted.decrementAndGet()
            }
            is MixCommand.Stop -> deck.stopAtFrame = c.atFrame
            is MixCommand.Ramp -> deck.gain.add(c.ramp)
            is MixCommand.SetGain -> deck.gain.set(c.gain)
            is MixCommand.SetEq -> deck.eq.setGains(c.lowDb, c.midDb, c.highDb)
            is MixCommand.SetRate -> when {
                // Native rate on a deck reading directly: nothing to do.
                c.schedule == RateSchedule.NATIVE && !deck.varispeed.engaged -> deck.rate = null
                else -> {
                    deck.rate = c.schedule
                    if (deck.started && !deck.varispeed.engaged) deck.varispeed.engage(deck.history, MixDeck.HISTORY_FRAMES)
                }
            }
            is MixCommand.SetLoudness -> deck.loudnessTarget = dbToGain(c.gainDb)
            is MixCommand.Reset -> deck.reset()
        }
    }

    private fun renderDeck(deck: MixDeck, first: Long, frames: Int, out: FloatArray, tap: PcmTap?) {
        val end = first + frames
        val from = maxOf(first, deck.startAtFrame)
        val to = minOf(end, deck.stopAtFrame)
        if (deck.startAtFrame == NEVER || from >= to || deck.finished) return
        if (!deck.started && !openPreRollGate(deck, from)) return
        val count = (to - from).toInt()
        val offset = (from - first).toInt()

        if (!deck.started) {
            deck.started = true
            deck.firstReadIndex = deck.ring.nextReadIndex()
            deck.startedAtFrame = from
            deck.startErrorFrames = from - deck.startAtFrame
            // A deck begins at its EQ targets (a bass swap's cut included),
            // not on a ramp from whatever it last played with.
            deck.eq.settle()
            if (deck.rate != null && !deck.varispeed.engaged) deck.varispeed.engage(deck.history, 0)
        }
        val got = if (deck.varispeed.engaged) {
            deck.varispeed.read(deck.ring, deck.rate ?: RateSchedule.NATIVE, from, scratch, 0, count)
        } else {
            deck.ring.read(scratch, 0, count).also { deck.remember(scratch, it) }
        }
        if (got < count) {
            if (deck.endOfStream && deck.ring.availableFrames == 0) {
                deck.finished = true
                deck.finishedAtFrame = from + got
            } else {
                deck.underrunEvents++
                deck.underrunFrames += count - got
            }
            java.util.Arrays.fill(scratch, got * 2, count * 2, 0f)
        }
        tap?.deckBlock(deck.index, offset, count, scratch, got, deck.ring.readFrames - got, deck.finished)
        if (got == 0 && deck.finished) return
        if (!deck.audible && got > 0) {
            deck.audible = true
            // The deck's first real frame: lateness against the plan.
            deck.firstAudibleFrame = from
        }
        deck.framesConsumed += got

        deck.eq.process(scratch, 0, count)
        deck.gain.fill(from, count, gains)
        val loud = deck.loudnessTarget
        var lg = deck.loudnessGain
        val coef = deck.loudnessCoef
        for (n in 0 until count) {
            lg += (loud - lg) * coef
            val g = gains[n] * lg
            val o = (offset + n) * 2
            out[o] += (scratch[n * 2] * g).toFloat()
            out[o + 1] += (scratch[n * 2 + 1] * g).toFloat()
        }
        // Snap when close, so a settled loudness gain is exact.
        deck.loudnessGain = if (kotlin.math.abs(lg - loud) < 1e-7) loud else lg
    }

    /**
     * A start with a [PreRollGate]: whether the deck may take its first
     * frame at [from]. Until its ring holds the pre-roll (or its stream has
     * ended, or the wait times out) the deck renders nothing: silence, not
     * an underrun, and its ring is not read. When the gate opens later than
     * planned, the start and every gain ramp from the planned start move to
     * [from], so the deck's timeline begins where its audio does.
     */
    private fun openPreRollGate(deck: MixDeck, from: Long): Boolean {
        val gate = deck.preRoll ?: return true
        val waited = from - deck.startAtFrame
        val reason = when {
            deck.ring.availableFrames >= minOf(gate.minFrames, deck.ring.capacityFrames) -> PreRollGate.PRE_ROLLED
            deck.endOfStream -> PreRollGate.END_OF_STREAM
            waited >= gate.maxWaitFrames -> PreRollGate.TIMEOUT
            else -> return false
        }
        if (waited > 0) deck.gain.shift(deck.startAtFrame, waited)
        deck.startAtFrame = from
        deck.preRollWaitFrames = waited
        deck.preRoll = null
        onGatedStart?.invoke(deck.index, from, waited, deck.ring.availableFrames, reason)
        return true
    }

    private fun ensureCapacity(frames: Int) {
        if (scratch.size < frames * 2) scratch = FloatArray(frames * 2)
        if (gains.size < frames) gains = FloatArray(frames)
    }

    companion object {
        const val NEVER = Long.MAX_VALUE

        fun dbToGain(db: Double): Double = 10.0.pow(db / 20)
    }
}

/** Commands to the render thread; frames are bus frames. */
sealed class MixCommand(val deck: Int) {
    /** Starts the deck at [atFrame]; with [preRoll], not before its ring is pre-rolled. */
    class Start(deck: Int, val atFrame: Long, val preRoll: PreRollGate? = null) : MixCommand(deck)
    class Stop(deck: Int, val atFrame: Long) : MixCommand(deck)
    class Ramp(deck: Int, val ramp: GainRamp) : MixCommand(deck)
    class SetGain(deck: Int, val gain: Float) : MixCommand(deck)
    class SetEq(deck: Int, val lowDb: Double, val midDb: Double, val highDb: Double) : MixCommand(deck)
    class SetLoudness(deck: Int, val gainDb: Double) : MixCommand(deck)
    /**
     * Sonus 1.7 Fusion: the deck's playback rate (varispeed) from now on;
     * cleared by [Reset]. Once set, the deck reads through its
     * [VarispeedReader] until it is reset.
     */
    class SetRate(deck: Int, val schedule: RateSchedule) : MixCommand(deck)

    /** Unschedules the deck and clears its stats (its ring is the producer's). */
    class Reset(deck: Int) : MixCommand(deck)

    /** Sonus 1.7: a master gain ramp (focus ducking), for every deck at once. */
    class Duck(val ramp: GainRamp) : MixCommand(0)

    /**
     * Sonus 1.7: empties the master limiter's lookahead. After the output is
     * flushed (a seek, a new item) the limiter still holds the last few
     * milliseconds of the old audio; without this they play first, a click
     * of the old song before the new one (device QA, build 504116).
     */
    object ResetLimiter : MixCommand(0)

    /** Applies [command] in the render block that contains [atFrame]. */
    class At(val atFrame: Long, val command: MixCommand) : MixCommand(command.deck)
}

/**
 * A start that waits for its deck's ring: the deck takes its first frame
 * only once the ring holds [minFrames] (capped at the ring's capacity), its
 * stream has ended (a short file), or [maxWaitFrames] bus frames have been
 * rendered since the planned start (a source that stays slow; it then
 * starts with what it has, as an ungated start would).
 */
data class PreRollGate(val minFrames: Int, val maxWaitFrames: Long) {
    init {
        require(minFrames >= 0 && maxWaitFrames >= 0) { "pre-roll gate" }
    }

    companion object {
        const val PRE_ROLLED = "preRolled"
        const val END_OF_STREAM = "endOfStream"
        const val TIMEOUT = "timeout"
    }
}

/** What one deck has done on the bus. */
data class DeckStats(
    val deck: Int,
    val startAtFrame: Long,
    val startedAtFrame: Long,
    val startErrorFrames: Long,
    val firstAudibleFrame: Long,
    val framesConsumed: Long,
    val underrunEvents: Int,
    val underrunFrames: Long,
    val finished: Boolean,
    val finishedAtFrame: Long,
    val ringFrames: Int,
    /** Frames a gated start waited for its pre-roll (0 when it did not wait). */
    val preRollWaitFrames: Long = 0,
)

/** One deck's state on the bus. Mutated on the render thread only. */
class MixDeck(val index: Int, sampleRate: Int, ringFrames: Int) {
    val ring = PcmRing(ringFrames)
    val gain = GainSchedule(1f)
    val eq = DeckEq(sampleRate)
    /** Sonus 1.7 Fusion beat matching; null plays at the native rate. */
    internal var rate: RateSchedule? = null
    internal val varispeed = VarispeedReader()
    /** The last [HISTORY_FRAMES] frames read directly, for engaging [varispeed]. */
    internal val history = FloatArray(HISTORY_FRAMES * 2)
    internal fun remember(frames: FloatArray, count: Int) {
        if (count >= HISTORY_FRAMES) {
            System.arraycopy(frames, (count - HISTORY_FRAMES) * 2, history, 0, HISTORY_FRAMES * 2)
        } else if (count > 0) {
            System.arraycopy(history, count * 2, history, 0, (HISTORY_FRAMES - count) * 2)
            System.arraycopy(frames, 0, history, (HISTORY_FRAMES - count) * 2, count * 2)
        }
    }

    /** Set by the producer when its stream has ended (all frames written). */
    @Volatile
    var endOfStream = false

    internal var loudnessTarget = 1.0
    internal var loudnessGain = 1.0

    /** A one-pole time constant of 20 ms for loudness changes. */
    internal val loudnessCoef = 1 - exp(-1.0 / (0.02 * sampleRate))

    @Volatile internal var startAtFrame = MixerBus.NEVER
    @Volatile internal var stopAtFrame = MixerBus.NEVER
    @Volatile internal var started = false
    @Volatile internal var startedAtFrame = -1L
    @Volatile internal var startErrorFrames = 0L
    @Volatile internal var audible = false
    @Volatile internal var firstAudibleFrame = -1L
    @Volatile internal var framesConsumed = 0L
    @Volatile internal var underrunEvents = 0
    @Volatile internal var underrunFrames = 0L
    @Volatile internal var finished = false
    @Volatile internal var finishedAtFrame = -1L
    internal var firstReadIndex = 0L

    /** The gate of a start that waits for its pre-roll; null once it opened. */
    @Volatile internal var preRoll: PreRollGate? = null
    @Volatile internal var preRollWaitFrames = 0L

    /** Gated starts posted but not yet applied by the render thread. */
    internal val gatesPosted = java.util.concurrent.atomic.AtomicInteger(0)

    /**
     * Whether a gated start is posted or waiting for its pre-roll, so no
     * frame of the deck has been taken yet: its position does not move and
     * bus frames computed from it would be early. Any thread.
     */
    val awaitingPreRoll: Boolean
        get() = gatesPosted.get() > 0 || (preRoll != null && !started && startAtFrame != MixerBus.NEVER)

    internal fun scheduleStart(atFrame: Long, gate: PreRollGate? = null) {
        reset()
        startAtFrame = atFrame
        preRoll = gate
    }

    internal fun reset() {
        startAtFrame = MixerBus.NEVER
        stopAtFrame = MixerBus.NEVER
        started = false
        startedAtFrame = -1
        startErrorFrames = 0
        audible = false
        firstAudibleFrame = -1
        framesConsumed = 0
        underrunEvents = 0
        underrunFrames = 0
        finished = false
        finishedAtFrame = -1
        preRoll = null
        preRollWaitFrames = 0
        loudnessGain = loudnessTarget
        rate = null
        varispeed.reset()
        java.util.Arrays.fill(history, 0f)
    }

    fun stats() = DeckStats(
        deck = index,
        startAtFrame = startAtFrame,
        startedAtFrame = startedAtFrame,
        startErrorFrames = startErrorFrames,
        firstAudibleFrame = firstAudibleFrame,
        framesConsumed = framesConsumed,
        underrunEvents = underrunEvents,
        underrunFrames = underrunFrames,
        finished = finished,
        finishedAtFrame = finishedAtFrame,
        ringFrames = ring.availableFrames,
        preRollWaitFrames = preRollWaitFrames,
    )

    companion object {
        const val HISTORY_FRAMES = 16
    }
}
