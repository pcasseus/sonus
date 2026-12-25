package com.sonus.sonus_next.mix

/**
 * Sonus 1.7 F4-3: the part of a file that is played (S-A6), in the file's
 * own time. [endMs] null means the file's end. [fadeInMs] and [fadeOutMs]
 * are the short ramps at a trimmed edge that was not digital silence.
 */
data class PlaybackWindowSpec(
    val startMs: Long,
    val endMs: Long? = null,
    val fadeInMs: Long = 0,
    val fadeOutMs: Long = 0,
) {
    init {
        require(startMs >= 0) { "window startMs" }
        require(endMs == null || endMs > startMs) { "window endMs" }
        require(fadeInMs in 0..MAX_EDGE_FADE_MS && fadeOutMs in 0..MAX_EDGE_FADE_MS) { "window fades" }
    }

    companion object {
        /** Edge ramps are milliseconds (5 ms in, 20 ms out); anything long is not an edge ramp. */
        const val MAX_EDGE_FADE_MS = 1_000L

        /** From Dart's `MixDeckItem.windowMap`; null for the whole file. */
        fun fromMap(raw: Map<*, *>?): PlaybackWindowSpec? {
            if (raw == null) return null
            return PlaybackWindowSpec(
                startMs = (raw["startMs"] as? Number)?.toLong() ?: throw IllegalArgumentException("window startMs"),
                endMs = (raw["endMs"] as? Number)?.toLong(),
                fadeInMs = (raw["fadeInMs"] as? Number)?.toLong() ?: 0,
                fadeOutMs = (raw["fadeOutMs"] as? Number)?.toLong() ?: 0,
            )
        }
    }
}

/**
 * Sonus 1.7 F4-2 / F5: an overlapping transition from the current item
 * (outgoing) to the next (incoming), as Dart's planner made it. Times are
 * each file's own time. Only overlapping kinds ([KIND_FADE], [KIND_BLEND])
 * reach the engine: gapless and cut need no second deck.
 */
data class TransitionPlanSpec(
    val kind: String,
    val origin: String,
    val outgoingFadeStartMs: Long,
    val outgoingExitMs: Long,
    val incomingEntryMs: Long,
    val crossoverOffsetMs: Long,
    val outCurve: GainCurve,
    val inCurve: GainCurve,
    /**
     * Sonus 1.7 Fusion beat matching: the outgoing song plays at this rate
     * from [outgoingFadeStartMs] to its exit, after gliding to it from 1
     * over the [rateGlideMs] of its file before the fade start. 1 and 0
     * for every other transition.
     */
    val outgoingRate: Double = 1.0,
    val rateGlideMs: Long = 0,
    /**
     * Sonus 1.7 Fusion bass swap: heard offset from the overlap start at
     * which the low band moves from the outgoing song to the incoming one;
     * null for none (the incoming song plays its low band throughout).
     */
    val bassSwapOffsetMs: Long? = null,
) {
    init {
        require(kind == KIND_FADE || kind == KIND_BLEND) { "plan kind" }
        require(origin == "crossfade" || origin == "fusion") { "plan origin" }
        require(outgoingFadeStartMs >= 0 && incomingEntryMs >= 0) { "plan times" }
        require(outgoingExitMs > outgoingFadeStartMs) { "plan overlap" }
        require(outgoingRate in RateSchedule.MIN_RATE..RateSchedule.MAX_RATE) { "plan rate" }
        require(rateGlideMs in 0..outgoingFadeStartMs && (outgoingRate != 1.0 || rateGlideMs == 0L)) { "plan glide" }
        require(crossoverOffsetMs in 0..overlapMs) { "plan crossover" }
        require(bassSwapOffsetMs == null || bassSwapOffsetMs in 0..overlapMs) { "plan bass swap" }
    }

    /** Both songs audible together, in heard (bus) time. */
    val overlapMs: Long get() = Math.round((outgoingExitMs - outgoingFadeStartMs) / outgoingRate)

    /** Outgoing-file time where the rate glide starts (the fade start without one). */
    val rateStartMs: Long get() = outgoingFadeStartMs - rateGlideMs

    /** Heard length of the glide: its file span at the mean of 1 and the rate. */
    val rateGlideHeardMs: Long get() = Math.round(rateGlideMs * 2 / (1 + outgoingRate))

    companion object {
        const val KIND_FADE = "fade"
        const val KIND_BLEND = "blend"

        /** From Dart's `MixDeckItem.planMap`; null when there is none. */
        fun fromMap(raw: Map<*, *>?): TransitionPlanSpec? {
            if (raw == null) return null
            fun ms(key: String) = (raw[key] as? Number)?.toLong() ?: throw IllegalArgumentException("plan $key")
            return TransitionPlanSpec(
                kind = raw["kind"] as? String ?: throw IllegalArgumentException("plan kind"),
                origin = raw["origin"] as? String ?: throw IllegalArgumentException("plan origin"),
                outgoingFadeStartMs = ms("outgoingFadeStartMs"),
                outgoingExitMs = ms("outgoingExitMs"),
                incomingEntryMs = ms("incomingEntryMs"),
                crossoverOffsetMs = ms("crossoverOffsetMs"),
                outCurve = GainCurve.fromKey(raw["outCurve"] as? String) ?: throw IllegalArgumentException("plan outCurve"),
                inCurve = GainCurve.fromKey(raw["inCurve"] as? String) ?: throw IllegalArgumentException("plan inCurve"),
                outgoingRate = (raw["outgoingRate"] as? Number)?.toDouble() ?: 1.0,
                rateGlideMs = (raw["rateGlideMs"] as? Number)?.toLong() ?: 0,
                bassSwapOffsetMs = (raw["bassSwapOffsetMs"] as? Number)?.toLong(),
            )
        }
    }
}

/**
 * Sonus 1.7 F4-2 / F5: one scheduled overlap on the bus timeline. The
 * incoming deck starts at [startFrame] (the outgoing fade start) with its
 * ring already pre-rolled; both ramps run for the whole overlap; credit and
 * the current item flip at [crossoverFrame] (C); the outgoing deck stops at
 * [exitFrame] and is released.
 */
data class ScheduledTransition(
    val outDeck: Int,
    val inDeck: Int,
    val startFrame: Long,
    val crossoverFrame: Long,
    val exitFrame: Long,
    val outRamp: GainRamp,
    val inRamp: GainRamp,
    /** The outgoing deck's rate (beat matching); null at the native rate. */
    val outRate: RateSchedule? = null,
    /** Bus frame of the bass swap; null for none. */
    val bassSwapFrame: Long? = null,
    /** The user's EQ, which a bass swap's low cut is relative to. */
    val eq: EqGains = EqGains.FLAT,
) {
    /** The commands that play it, all at exact bus frames. */
    fun commands(): List<MixCommand> = buildList {
        add(MixCommand.SetGain(inDeck, 0f))
        outRate?.let { add(MixCommand.SetRate(outDeck, it)) }
        if (bassSwapFrame != null) add(eq.withLowCut().command(inDeck))
        add(MixCommand.Ramp(outDeck, outRamp))
        add(MixCommand.Ramp(inDeck, inRamp))
        add(MixCommand.Start(inDeck, startFrame))
        add(MixCommand.Stop(outDeck, exitFrame))
        if (bassSwapFrame != null) {
            add(MixCommand.At(bassSwapFrame, eq.withLowCut().command(outDeck)))
            add(MixCommand.At(bassSwapFrame, eq.command(inDeck)))
        }
    }
}

/** A deck's three EQ gains (dB): the user's preset, or it with the bass swap's cut. */
data class EqGains(val lowDb: Double, val midDb: Double, val highDb: Double) {
    fun command(deck: Int): MixCommand = MixCommand.SetEq(deck, lowDb, midDb, highDb)

    /** The low band killed (a bass swap), whatever the user's low gain. */
    fun withLowCut(): EqGains = copy(lowDb = -DeckEq.MAX_CUT_DB)

    companion object {
        val FLAT = EqGains(0.0, 0.0, 0.0)
    }
}

/**
 * Sonus 1.7 F4-2, F4-3, F5: the pure timing of transitions and windows
 * (no Android types, so the JVM tests cover it). [SonusMixPlayer] applies
 * what it returns.
 */
object TransitionTimeline {
    /** Next before C: the outgoing deck fades out over this (decision §1.3). */
    const val PROMOTE_FADE_MS = 300L

    /** The engine's own copy of R-13: no overlap into or out of a song under 30 s. */
    const val SHORT_SONG_MS = 30_000L

    fun msToFrames(ms: Long, sampleRate: Int): Long = ms * sampleRate / 1000

    /**
     * The bus (mix) frame at which media time [targetMs] of the playing
     * item is mixed, from its heard position [positionMs] now: the bus is
     * [latencyFrames] ahead of what is heard.
     */
    fun frameAt(
        targetMs: Long,
        positionMs: Long,
        framesRendered: Long,
        latencyFrames: Long,
        sampleRate: Int,
    ): Long = framesRendered - latencyFrames + msToFrames(targetMs - positionMs, sampleRate)

    /** Whether bus frame [frame] has been heard. */
    fun heard(frame: Long, framesRendered: Long, latencyFrames: Long): Boolean =
        framesRendered - latencyFrames >= frame

    /** The overlap of [plan], starting at bus frame [startFrame]. */
    fun schedule(
        plan: TransitionPlanSpec,
        startFrame: Long,
        outDeck: Int,
        inDeck: Int,
        sampleRate: Int,
        eq: EqGains = EqGains.FLAT,
    ): ScheduledTransition {
        val length = msToFrames(plan.overlapMs, sampleRate)
        val glide = msToFrames(plan.rateGlideHeardMs, sampleRate)
        return ScheduledTransition(
            outDeck = outDeck,
            inDeck = inDeck,
            startFrame = startFrame,
            crossoverFrame = startFrame + msToFrames(plan.crossoverOffsetMs, sampleRate),
            exitFrame = startFrame + length,
            outRamp = GainRamp(startFrame, length, 1f, 0f, plan.outCurve),
            inRamp = GainRamp(startFrame, length, 0f, 1f, plan.inCurve),
            outRate = if (plan.outgoingRate == 1.0) null else RateSchedule(startFrame - glide, startFrame, plan.outgoingRate),
            bassSwapFrame = plan.bassSwapOffsetMs?.let { startFrame + msToFrames(it, sampleRate) },
            eq = eq,
        )
    }

    /**
     * The bus frame at which the overlap of [plan] starts, from the
     * outgoing item's heard position [positionMs] now. Before the rate
     * glide (if any) the outgoing deck plays at its native rate, so its
     * glide starts at [frameAt] of [TransitionPlanSpec.rateStartMs], and the
     * overlap the glide's heard length after that. Returns the glide start
     * and the overlap start (equal without a glide).
     */
    fun startFrames(
        plan: TransitionPlanSpec,
        positionMs: Long,
        framesRendered: Long,
        latencyFrames: Long,
        sampleRate: Int,
    ): Pair<Long, Long> {
        val glideStart = frameAt(plan.rateStartMs, positionMs, framesRendered, latencyFrames, sampleRate)
        return glideStart to glideStart + msToFrames(plan.rateGlideHeardMs, sampleRate)
    }

    /**
     * Next before C (§7.1): from [nowFrame] the incoming deck is primary at
     * full gain and the outgoing one fades out over [PROMOTE_FADE_MS] and
     * stops. Returns the commands and the outgoing deck's stop frame.
     */
    fun promote(transition: ScheduledTransition, nowFrame: Long, sampleRate: Int): Pair<List<MixCommand>, Long> {
        val fade = msToFrames(PROMOTE_FADE_MS, sampleRate)
        val stop = nowFrame + fade
        return buildList {
            add(MixCommand.Ramp(transition.outDeck, GainRamp(nowFrame, fade, 1f, 0f, GainCurve.LINEAR)))
            add(MixCommand.Stop(transition.outDeck, stop))
            add(MixCommand.Ramp(transition.inDeck, GainRamp(nowFrame, fade, 0f, 1f, GainCurve.LINEAR)))
            // The incoming song is now the only one: its own low band back.
            if (transition.bassSwapFrame != null) add(transition.eq.command(transition.inDeck))
        } to stop
    }

    /**
     * Cancelling (Previous, a seek, a failure): the incoming deck is reset
     * and silent; the outgoing deck is back at full gain with no stop.
     */
    fun cancel(outDeck: Int, inDeck: Int, eq: EqGains = EqGains.FLAT): List<MixCommand> = listOf(
        MixCommand.Reset(inDeck),
        MixCommand.SetGain(inDeck, 1f),
        MixCommand.SetGain(outDeck, 1f),
        MixCommand.Stop(outDeck, MixerBus.NEVER),
        // A beat-matched outgoing song returns to its own speed, and a
        // bass swap's cut is undone (the user's EQ on both decks).
        MixCommand.SetRate(outDeck, RateSchedule.NATIVE),
        eq.command(outDeck),
        eq.command(inDeck),
    )

    /**
     * The primary deck after a flush (a seek, a new item, the first play):
     * reset, the window's opening ramp, and a start at [startFrame] that
     * waits for the ring to hold [preRollMs] (see [PreRollGate]) or at most
     * [maxWaitMs] of rendering. Without the wait the mixer would read the
     * ring while the decoder is still refilling it after the flush, and
     * the restart would stutter instead of beginning once, cleanly. The
     * output was flushed, so the limiter's lookahead (old audio) is emptied
     * too ([MixCommand.ResetLimiter]).
     */
    fun restart(
        deck: Int,
        startFrame: Long,
        window: PlaybackWindowSpec?,
        sampleRate: Int,
        preRollMs: Long,
        maxWaitMs: Long,
    ): List<MixCommand> =
        listOf(MixCommand.ResetLimiter, MixCommand.Reset(deck)) +
            edgeIn(deck, startFrame, window, sampleRate) +
            MixCommand.Start(
                deck,
                startFrame,
                PreRollGate(msToFrames(preRollMs, sampleRate).toInt(), msToFrames(maxWaitMs, sampleRate)),
            )

    /** A window's opening ramp, for a deck that starts at [startFrame]. */
    fun edgeIn(deck: Int, startFrame: Long, window: PlaybackWindowSpec?, sampleRate: Int): List<MixCommand> {
        val fade = window?.fadeInMs ?: 0
        if (fade <= 0) return emptyList()
        return listOf(
            MixCommand.SetGain(deck, 0f),
            MixCommand.Ramp(deck, GainRamp(startFrame, msToFrames(fade, sampleRate), 0f, 1f, GainCurve.LINEAR)),
        )
    }

    /**
     * A window's closing ramp ending at the effective end [endFrame], and
     * the next item's opening at the same frame (gapless).
     */
    fun edgeOut(
        deck: Int,
        endFrame: Long,
        window: PlaybackWindowSpec,
        next: PlaybackWindowSpec?,
        sampleRate: Int,
    ): List<MixCommand> {
        val out = msToFrames(window.fadeOutMs, sampleRate)
        val into = msToFrames(next?.fadeInMs ?: 0, sampleRate)
        if (out <= 0 && into <= 0) return emptyList()
        return listOf(
            MixCommand.Ramp(deck, GainRamp(endFrame - out, out, 1f, 0f, GainCurve.LINEAR)),
            MixCommand.Ramp(deck, GainRamp(endFrame, into, 0f, 1f, GainCurve.LINEAR)),
        )
    }

    /**
     * Where an item ends in its file's own time: a windowed item is clipped,
     * so the decoder's duration counts from the window start ([windowStartMs]).
     * Plans are in file time, so the check below must compare against this,
     * not the clip's length (device QA 2026-12-17: every Skip Silence trim
     * with a leading window was refused as "exit after the end").
     */
    fun fileEndMs(itemDurationMs: Long?, windowStartMs: Long): Long? =
        itemDurationMs?.let { it + windowStartMs }

    /**
     * The engine's own check of a plan against the songs as the decoder
     * found them (R-13; decision §7.2): null when it may play, otherwise
     * why not. Durations are where each item ends in file time
     * ([fileEndMs]). Unknown durations are not refused here (Dart checked them).
     */
    fun rejection(plan: TransitionPlanSpec, outgoingDurationMs: Long?, incomingDurationMs: Long?): String? {
        for (duration in listOfNotNull(outgoingDurationMs, incomingDurationMs)) {
            if (duration < SHORT_SONG_MS) return "short song overlapped"
            if (plan.overlapMs * 3 > duration) return "overlap above a third"
        }
        if (outgoingDurationMs != null && plan.outgoingExitMs > outgoingDurationMs + END_TOLERANCE_MS) {
            return "exit after the end"
        }
        if (incomingDurationMs != null && plan.incomingEntryMs + plan.overlapMs > incomingDurationMs) {
            return "incoming too short"
        }
        return null
    }

    /** Decoders report durations to the millisecond or so. */
    private const val END_TOLERANCE_MS = 50L
}
