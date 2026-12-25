package com.sonus.sonus_next.mix

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaItem.ClippingConfiguration
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import java.io.File

/**
 * App Update 1.7 Audio Lab, F3-1: the native mix engine as the app's
 * player (Dart: `NativeMixAudioPlayer` over `sonus/mix_player`).
 *
 * One logical player. Deck 0 of the [MixerBus] plays the queue: an
 * ExoPlayer whose playlist is only the current item and the one after it,
 * so items follow each other gaplessly, while Dart owns the queue, the
 * play order and repeat (it re-sends "next" whenever they change). Android
 * Auto, the media session and the notification are unchanged: they sit
 * above the Dart engine and never see the decks.
 *
 * Sonus 1.7 F4-2, F4-3, F5 (transitions). When "next" comes with a plan,
 * the other deck (an ExoPlayer of its own, created on first use) plays the
 * incoming item: it is prepared ahead at the plan's entry, pre-rolled, and
 * started at the exact bus frame of the outgoing fade start, with both
 * gain curves scheduled on the bus. At the crossover point C the decks
 * swap roles once ("crossover" event: the incoming item is current from
 * then on); the outgoing deck stops at its exit frame and is released.
 * Pause freezes both decks (the bus stops); Next before C makes the
 * incoming deck primary at once and fades the outgoing one out over
 * 300 ms; a seek or a new item cancels the transition; an incoming failure
 * cancels it and the item follows gaplessly. A started transition is
 * frozen (R-14). Items may carry a window (S-A6): they play from its start
 * to its effective end with short edge ramps, and positions stay in the
 * file's own time. Without plans and windows nothing here changes what
 * the engine does.
 *
 * The engine owns audio focus and "becoming noisy" (F3-2, see
 * [InterruptionPolicy]); the decks never request focus. The output runs
 * only while ExoPlayer plays the deck (its sink's play/pause), and is
 * flushed whenever the deck is (a seek or a new item), so the old item is
 * never heard after the new one is asked for. After such a flush the deck
 * restarts only once its ring holds a short pre-roll
 * ([RESTART_PRE_ROLL_MS]), so a seek begins with one clean gap rather
 * than stuttering while the decoder refills.
 *
 * Threads: every method is called on the main thread, which is also
 * ExoPlayer's application looper; events go out on the main thread.
 */
@OptIn(UnstableApi::class)
class SonusMixPlayer(
    context: Context,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val sampleRate = AudioTrackOutput.nativeRate(audioManager)
    private val bus = MixerBus(sampleRate)
    private val output = AudioTrackOutput(sampleRate)
    private val render = MixRenderThread(bus, output).also { it.start() }
    private val policy = InterruptionPolicy()

    /**
     * Sonus 1.7 audio QA: the QA-only PCM capture. Null unless this is a
     * qa build made with the capture flag; the prod flavor has no capture
     * code at all (see `PcmCaptureGate` in src/prod and src/qa).
     */
    private val capture: PcmCaptureHandle? = PcmCaptureGate.install(appContext, bus, output)

    /** Deck 0 always exists; deck 1 only once a transition needs it. */
    private val decks = arrayOfNulls<Deck>(2)

    /** The deck that plays the current item (Dart's "current"). */
    @Volatile
    private var primary: Deck

    private var pendingLoad: (() -> Unit)? = null

    /** F4-4: loudness gains by token, applied when the item plays. */
    private val gains = HashMap<Int, Double>()

    /** F4-3: windows by token (file times). */
    private val windows = HashMap<Int, PlaybackWindowSpec>()

    /** The window whose opening ramp the next flush of the primary deck plays. */
    @Volatile
    private var edgeInOnFlush: PlaybackWindowSpec? = null

    /** The token whose closing edge ramp is scheduled. */
    private var edgeOutToken = -1

    private var transition: Transition? = null

    /** A "next" with a plan held back while a crossed transition's outgoing deck fades out. */
    private val nextGate = NextRequestGate<Item>()

    private var lastDurationToken = -1
    private var focusRequest: AudioFocusRequest? = null
    private var hasFocus = false
    private var noisyRegistered = false
    private var released = false

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                apply(policy.onBecomingNoisy())
            }
        }
    }

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        if (change == AudioManager.AUDIOFOCUS_LOSS) hasFocus = false
        apply(policy.onFocusChange(change))
        if (change == AudioManager.AUDIOFOCUS_LOSS) abandonFocus()
    }

    private val ticker = object : Runnable {
        override fun run() {
            emitPosition()
            if (primary.exo.isPlaying) main.postDelayed(this, POSITION_INTERVAL_MS)
        }
    }

    /** Drives transitions and window edges while they are pending. */
    private val driver = object : Runnable {
        override fun run() {
            main.removeCallbacks(this)
            if (released) return
            drive()
            if (needsDriving()) main.postDelayed(this, DRIVE_INTERVAL_MS)
        }
    }

    init {
        primary = Deck(PRIMARY_DECK).also { decks[PRIMARY_DECK] = it }
        bus.post(MixCommand.SetGain(PRIMARY_DECK, 1f))
        TransitionTimeline.restart(PRIMARY_DECK, 0, null, sampleRate, RESTART_PRE_ROLL_MS, RESTART_MAX_WAIT_MS)
            .forEach { bus.post(it) }
        capture?.let { c ->
            bus.onGatedStart = { deck, frame, waited, ring, reason ->
                c.event(
                    "deckPreRollStart",
                    mapOf(
                        "deck" to deck,
                        "startFrame" to frame,
                        "waitedFrames" to waited,
                        "ringFrames" to ring,
                        "reason" to reason,
                    ),
                )
            }
        }
    }

    /** One ExoPlayer feeding one bus deck. */
    private inner class Deck(val index: Int) {
        val sink = DeckAudioSink(
            bus.decks[index],
            sampleRate,
            outputLatencyFrames = { output.latencyFrames() + bus.latencyFrames },
            onPlayingChanged = { onSinkPlaying() },
            onFlush = { onSinkFlush(this) },
            diagnostics = capture?.let { c ->
                { kind: String, fields: Map<String, Any?> -> c.event(kind, fields + ("deck" to index)) }
            },
        )
        val exo: ExoPlayer = buildPlayer(sink, this)
        var appliedGainDb = Double.NaN

        fun token(): Int? = exo.currentMediaItem?.mediaId?.toIntOrNull()

        /** The current item's window start: item time + offset = file time. */
        fun offsetMs(): Long = token()?.let { windows[it]?.startMs } ?: 0L

        fun positionMs(): Long = exo.currentPosition + offsetMs()
    }

    /** An overlap from the primary deck's item to [incoming] on [deck]. */
    private class Transition(
        val plan: TransitionPlanSpec,
        val outgoing: Deck,
        val outToken: Int,
        val incoming: Item,
        val deck: Deck,
    ) {
        var armed = false
        var scheduled: ScheduledTransition? = null
        var crossed = false

        /** The bus frame after which the outgoing deck is released. */
        var releaseFrame = MixerBus.NEVER
    }

    private fun buildPlayer(sink: AudioSink, deck: Deck): ExoPlayer {
        val factory = object : DefaultRenderersFactory(appContext) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink = sink
        }
        return ExoPlayer.Builder(appContext, factory)
            .setLooper(Looper.getMainLooper())
            // The engine owns focus and noisy handling, once for all decks.
            .setHandleAudioBecomingNoisy(false)
            .build()
            .also { player -> player.addListener(DeckListener(deck)) }
    }

    private fun deckOf(index: Int): Deck =
        decks[index] ?: Deck(index).also { decks[index] = it }

    private fun otherDeck(): Deck = deckOf(1 - primary.index)

    private inner class DeckListener(private val deck: Deck) : Player.Listener {
        private val isPrimary: Boolean get() = deck === primary

        override fun onPlaybackStateChanged(state: Int) {
            capture?.event("playbackState", mapOf("deck" to deck.index, "primary" to isPrimary, "state" to state))
            if (!isPrimary) {
                if (state == Player.STATE_READY) kickDriver()
                return
            }
            val exo = primary.exo
            when (state) {
                Player.STATE_BUFFERING -> emit(mapOf("type" to "buffering", "value" to true))
                Player.STATE_READY -> {
                    emitDuration()
                    emit(mapOf("type" to "buffering", "value" to false))
                    finishLoad()
                    if (exo.isPlaying) kickDriver()
                }
                Player.STATE_ENDED -> {
                    finishLoad()
                    emitPosition()
                    emit(mapOf("type" to "ended"))
                }
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (!isPrimary) return
            main.removeCallbacks(ticker)
            if (isPlaying) {
                main.post(ticker)
                kickDriver()
            } else {
                emitPosition()
            }
        }

        override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
            capture?.event(
                "mediaItemTransition",
                mapOf("deck" to deck.index, "primary" to isPrimary, "reason" to reason, "token" to item?.mediaId),
            )
            if (!isPrimary) return
            val exo = primary.exo
            val token = item?.mediaId?.toIntOrNull() ?: return
            when (reason) {
                Player.MEDIA_ITEM_TRANSITION_REASON_AUTO -> {
                    // Gapless advance: drop the finished item, keep the
                    // playlist [current, next].
                    if (exo.currentMediaItemIndex > 0) exo.removeMediaItems(0, exo.currentMediaItemIndex)
                    applyGain(primary, token)
                    gains.keys.retainAll(setOf(token))
                    windows.keys.retainAll(setOf(token))
                    emit(mapOf("type" to "advanced", "token" to token))
                    emitDuration()
                }
                Player.MEDIA_ITEM_TRANSITION_REASON_REPEAT ->
                    emit(mapOf("type" to "position", "token" to token, "ms" to primary.offsetMs()))
            }
        }

        override fun onPlayerError(error: PlaybackException) {
            if (!isPrimary) {
                // The incoming item failed before C: the transition is
                // cancelled and the item follows gaplessly (its own error,
                // if any, then comes from the primary deck as today).
                val t = transition
                if (t != null && t.deck === deck && !t.crossed) cancel(t, "incomingFailed", appendNext = true)
                return
            }
            emit(
                mapOf(
                    "type" to "error",
                    "token" to currentToken(),
                    "code" to error.errorCode,
                    "message" to error.errorCodeName,
                ),
            )
            finishLoad()
        }
    }

    // ---- Commands from Dart ---------------------------------------------------

    /** Loads [current] (and [next] behind it); [done] runs once it is ready or failed. */
    fun load(current: Item, next: Item?, positionMs: Long, playWhenReady: Boolean, done: () -> Unit) {
        finishLoad() // a newer load answers the one before it
        nextGate.discard()
        capture?.event("load", mapOf("token" to current.token, "next" to next?.token, "positionMs" to positionMs))
        dropTransition()
        pendingLoad = done
        // A source that never becomes ready (a stalled provider) must not
        // hold Dart's command queue: answer anyway, still buffering.
        main.postDelayed(loadTimeout, LOAD_TIMEOUT_MS)
        lastDurationToken = -1
        edgeOutToken = -1
        gains.clear()
        windows.clear()
        remember(current)
        next?.let { remember(it) }
        applyGain(primary, current.token)
        val start = current.window?.startMs ?: 0L
        edgeInOnFlush = current.window?.takeIf { positionMs <= start }
        val items = listOfNotNull(current, next).map { it.toMediaItem() }
        val exo = primary.exo
        exo.setMediaItems(items, 0, (positionMs - start).coerceAtLeast(0))
        exo.prepare()
        if (playWhenReady) play() else exo.playWhenReady = false
    }

    /**
     * What follows the current item, and how (F4-2 / F5): with [plan], the
     * other deck plays [next] as an overlap; without, it follows gaplessly
     * on the primary deck, as before. Ignored while a transition is
     * playing before C (R-14): Dart re-sends it after C. After C, while the
     * outgoing deck still fades out, the item follows gaplessly for now and
     * the plan is applied again once that deck is released ([NextRequestGate]).
     */
    fun setNext(next: Item?, plan: TransitionPlanSpec? = null) {
        capture?.event("setNext", mapOf("token" to next?.token, "plan" to plan?.let { planFields(it) }))
        val t = transition
        val token = primary.token()
        val decision = nextGate.decide(next, plan, token, stateOf(t))
        if (decision == NextRequestGate.Decision.IGNORE) return
        if (t != null && !t.crossed) dropTransition()
        val exo = primary.exo
        val index = exo.currentMediaItemIndex
        val count = exo.mediaItemCount
        if (count == 0) {
            nextGate.discard()
            return
        }
        if (index + 1 < count) exo.removeMediaItems(index + 1, count)
        if (next == null) return
        remember(next)
        if (decision == NextRequestGate.Decision.ARM && plan != null && token != null) {
            transition = Transition(plan, primary, token, next, otherDeck())
            kickDriver()
        } else {
            if (decision == NextRequestGate.Decision.DEFER) {
                Log.i(QA_TAG, "defer reason=outgoingFading kind=${plan?.kind} origin=${plan?.origin}")
                capture?.event("transitionDefer", mapOf("token" to next.token, "plan" to plan?.let { planFields(it) }))
            }
            exo.addMediaItem(next.toMediaItem())
        }
    }

    private fun stateOf(t: Transition?): NextRequestGate.TransitionState = when {
        t == null -> NextRequestGate.TransitionState.NONE
        t.crossed -> NextRequestGate.TransitionState.CROSSED
        t.scheduled != null -> NextRequestGate.TransitionState.PLAYING
        else -> NextRequestGate.TransitionState.PENDING
    }

    /**
     * Next during an overlap, before C (decision §7.1): the incoming item
     * is current at once and the outgoing one fades out over 300 ms.
     * Returns the incoming item's position (file time), or null when no
     * overlap is playing (Dart then loads the next item as usual).
     */
    fun promoteIncoming(): Long? {
        val t = transition ?: return null
        val scheduled = t.scheduled ?: return null
        if (t.crossed) return null
        val now = bus.framesRendered
        val (commands, stop) = TransitionTimeline.promote(scheduled, now, sampleRate)
        if (now < scheduled.startFrame) bus.post(MixCommand.Start(scheduled.inDeck, now))
        commands.forEach { bus.post(it) }
        cross(t, releaseAt = stop)
        return primary.positionMs()
    }

    /** F4-4: [token]'s loudness gain; applied now if it is playing. */
    fun setItemGain(token: Int, gainDb: Double) {
        require(gainDb.isFinite() && gainDb in -24.0..12.0) { "gainDb" }
        gains[token] = gainDb
        for (deck in decks) if (deck != null && deck.token() == token) applyGain(deck, token)
    }

    /** F4-5: the EQ (every deck), smoothed by the mixer. */
    fun setEq(lowDb: Double, midDb: Double, highDb: Double) {
        for (db in listOf(lowDb, midDb, highDb)) require(db.isFinite() && db in -12.0..12.0) { "eq" }
        eq = EqGains(lowDb, midDb, highDb)
        // A change during a bass swap applies to the deck playing its own
        // low band; the cut deck keeps its cut until the swap or the exit.
        val swap = transition?.scheduled?.takeIf { it.bassSwapFrame != null }
        for (deck in bus.decks.indices) {
            val cut = swap != null && deck == (if (bus.framesRendered < swap.bassSwapFrame!!) swap.inDeck else swap.outDeck)
            bus.post((if (cut) eq.withLowCut() else eq).command(deck))
        }
    }

    /** The user's EQ (F4-5), which a bass swap's cut is relative to. */
    private var eq = EqGains.FLAT

    private fun applyGain(deck: Deck, token: Int) {
        val gain = gains[token] ?: 0.0
        if (gain == deck.appliedGainDb) return
        deck.appliedGainDb = gain
        bus.post(MixCommand.SetLoudness(deck.index, gain))
    }

    fun play() {
        capture?.event("play")
        if (!requestFocus()) {
            emit(mapOf("type" to "interrupted", "reason" to "focusLoss"))
            return
        }
        policy.onPlay()
        registerNoisy()
        // As in just_audio, play at the end does nothing until Dart seeks.
        setPlayWhenReady(true)
    }

    fun pause() {
        capture?.event("pause")
        policy.onPause()
        setPlayWhenReady(false)
    }

    /** The primary deck, and the other one while it is part of an overlap. */
    private fun setPlayWhenReady(value: Boolean) {
        primary.exo.playWhenReady = value
        val t = transition ?: return
        if (t.scheduled != null) {
            val other = if (t.crossed) t.outgoing else t.deck
            if (other !== primary) other.exo.playWhenReady = value
        }
    }

    fun seek(positionMs: Long) {
        capture?.event("seek", mapOf("positionMs" to positionMs))
        val t = transition
        if (t != null) {
            if (t.crossed) releaseOutgoing(t) else cancel(t, "seek", appendNext = false)
        }
        edgeOutToken = -1
        val window = primary.token()?.let { windows[it] }
        val start = window?.startMs ?: 0L
        edgeInOnFlush = window?.takeIf { positionMs <= start }
        primary.exo.seekTo((positionMs - start).coerceAtLeast(0))
    }

    fun setRepeatOne(enabled: Boolean) {
        val t = transition
        if (enabled && t != null && t.scheduled == null) dropTransition()
        if (enabled != (primary.exo.repeatMode == Player.REPEAT_MODE_ONE)) nextGate.discard()
        primary.exo.repeatMode = if (enabled) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
    }

    fun stop() {
        policy.onPause()
        nextGate.discard()
        dropTransition()
        primary.exo.stop()
        unregisterNoisy()
        abandonFocus()
        finishLoad()
    }

    fun release() {
        if (released) return
        stop()
        released = true
        main.removeCallbacks(ticker)
        main.removeCallbacks(driver)
        for (deck in decks) deck?.exo?.release()
        capture?.release()
        render.shutdown()
        output.release()
    }

    private fun remember(item: Item) {
        item.gainDb?.let { gains[item.token] = it }
        val window = item.window
        if (window != null) windows[item.token] = window else windows.remove(item.token)
    }

    // ---- Transitions ------------------------------------------------------------

    private fun kickDriver() {
        main.removeCallbacks(driver)
        if (needsDriving()) main.post(driver)
    }

    private fun needsDriving(): Boolean =
        !released && (transition != null || windowEdgePending())

    private fun windowEdgePending(): Boolean {
        val token = primary.token() ?: return false
        val window = windows[token] ?: return false
        return window.endMs != null && edgeOutToken != token && primary.exo.isPlaying
    }

    private fun latencyFrames(): Long = output.latencyFrames() + bus.latencyFrames

    private fun drive() {
        driveWindowEdge()
        val t = transition ?: return
        val now = bus.framesRendered
        val latency = latencyFrames()
        if (t.crossed) {
            if (TransitionTimeline.heard(t.releaseFrame, now, latency)) releaseOutgoing(t)
            return
        }
        val scheduled = t.scheduled
        if (scheduled != null) {
            if (TransitionTimeline.heard(scheduled.crossoverFrame, now, latency)) cross(t, scheduled.exitFrame)
            return
        }
        if (!primary.exo.isPlaying || primaryAwaitingPreRoll()) return
        val position = primary.positionMs()
        val plan = t.plan
        if (!t.armed && position >= plan.rateStartMs - ARM_LEAD_MS) arm(t)
        if (!t.armed) return
        // Beat matching: the outgoing deck glides to its rate before the
        // overlap, so everything is scheduled from the glide's start.
        val (rateStartFrame, startFrame) = TransitionTimeline.startFrames(plan, position, now, latency, sampleRate)
        if (rateStartFrame <= now + TransitionTimeline.msToFrames(MIN_SCHEDULE_LEAD_MS, sampleRate)) {
            cancel(t, if (t.deck.exo.playbackState == Player.STATE_READY) "late" else "notReady", appendNext = true)
            return
        }
        if (t.deck.exo.playbackState != Player.STATE_READY) return
        val rejection = TransitionTimeline.rejection(
            plan,
            TransitionTimeline.fileEndMs(durationMs(t.outgoing), t.outgoing.offsetMs()),
            TransitionTimeline.fileEndMs(durationMs(t.deck), t.deck.offsetMs()),
        )
        if (rejection != null) {
            cancel(t, "rejected", appendNext = true)
            return
        }
        val preRolled = bus.decks[t.deck.index].ring.availableFrames >=
            TransitionTimeline.msToFrames(PRE_ROLL_MS, sampleRate)
        val due = rateStartFrame - now <= TransitionTimeline.msToFrames(SCHEDULE_LEAD_MS, sampleRate)
        if (preRolled && due) start(t, startFrame)
    }

    /**
     * While the primary deck waits for its pre-roll after a restart, its
     * position stands still while bus frames pass, so a frame computed
     * from the two ([TransitionTimeline.frameAt]) would be early by the
     * rest of the wait: transitions and window edges are not scheduled
     * until its audio has begun (the driver polls every 20 ms).
     */
    private fun primaryAwaitingPreRoll(): Boolean = bus.decks[primary.index].awaitingPreRoll

    /** The item's playable length (its window when it has one), or null. */
    private fun durationMs(deck: Deck): Long? {
        val duration = deck.exo.duration
        return if (duration == C.TIME_UNSET || duration <= 0) null else duration
    }

    /** Prepares the incoming item on the other deck, paused, at its entry. */
    private fun arm(t: Transition) {
        t.armed = true
        val deck = t.deck
        bus.post(MixCommand.Reset(deck.index))
        bus.post(MixCommand.SetGain(deck.index, 0f))
        // The deck may carry a bass swap's cut from its last transition.
        bus.post(eq.command(deck.index))
        applyGain(deck, t.incoming.token)
        val start = t.incoming.window?.startMs ?: 0L
        deck.exo.setMediaItem(t.incoming.toMediaItem(), (t.plan.incomingEntryMs - start).coerceAtLeast(0))
        deck.exo.playWhenReady = false
        deck.exo.prepare()
    }

    /** Schedules the overlap at [startFrame]; from here the plan is frozen. */
    private fun start(t: Transition, startFrame: Long) {
        val scheduled = TransitionTimeline.schedule(t.plan, startFrame, t.outgoing.index, t.deck.index, sampleRate, eq)
        t.scheduled = scheduled
        scheduled.commands().forEach { bus.post(it) }
        t.deck.exo.playWhenReady = primary.exo.playWhenReady
        capture?.event(
            "transitionStart",
            planFields(t.plan) + mapOf(
                "outDeck" to scheduled.outDeck,
                "inDeck" to scheduled.inDeck,
                "startFrame" to scheduled.startFrame,
                "crossoverFrame" to scheduled.crossoverFrame,
                "exitFrame" to scheduled.exitFrame,
                "preRollFrames" to bus.decks[t.deck.index].ring.availableFrames,
                "outGainDb" to t.outgoing.appliedGainDb,
                "inGainDb" to t.deck.appliedGainDb,
            ),
        )
        // Device QA diagnostics (times and kinds only, no song data).
        Log.i(
            QA_TAG,
            "start kind=${t.plan.kind} origin=${t.plan.origin} overlapMs=${t.plan.overlapMs} " +
                "crossoverMs=${t.plan.crossoverOffsetMs} leadFrames=${startFrame - bus.framesRendered} " +
                "preRollFrames=${bus.decks[t.deck.index].ring.availableFrames} rate=$sampleRate",
        )
        emit(mapOf("type" to "transitionStarted", "from" to t.outToken, "token" to t.incoming.token))
    }

    /** C (or Next before C): the incoming deck is primary from now on. */
    private fun cross(t: Transition, releaseAt: Long) {
        capture?.event("transitionCrossover", mapOf("releaseFrame" to releaseAt, "inDeck" to t.deck.index))
        t.crossed = true
        t.releaseFrame = releaseAt
        primary = t.deck
        lastDurationToken = -1
        edgeOutToken = -1
        gains.keys.retainAll(setOf(t.incoming.token))
        windows.keys.retainAll(setOf(t.incoming.token))
        main.removeCallbacks(ticker)
        if (primary.exo.isPlaying) main.post(ticker)
        Log.i(QA_TAG, "crossover heardMs=${primary.positionMs()} exitInFrames=${releaseAt - bus.framesRendered}")
        emit(
            mapOf(
                "type" to "crossover",
                "from" to t.outToken,
                "token" to t.incoming.token,
                "ms" to primary.positionMs(),
            ),
        )
        emitDuration()
        kickDriver()
    }

    /**
     * After the exit (or a seek after C): the outgoing deck is stopped and
     * its decoder released. A plan Dart sent meanwhile is applied now, on
     * the deck just freed, if the same item is still current.
     */
    private fun releaseOutgoing(t: Transition) {
        if (transition === t) transition = null
        val deck = t.outgoing
        capture?.event("transitionRelease", mapOf("outDeck" to deck.index))
        deck.exo.playWhenReady = false
        deck.exo.stop()
        deck.exo.clearMediaItems()
        deck.appliedGainDb = Double.NaN
        bus.post(MixCommand.Reset(deck.index))
        bus.post(MixCommand.SetGain(deck.index, 1f))
        if (released) return
        val request = nextGate.onOutgoingReleased(primary.token()) ?: return
        Log.i(QA_TAG, "rearm kind=${request.plan.kind} origin=${request.plan.origin}")
        capture?.event("transitionRearm", mapOf("token" to request.next.token))
        setNext(request.next, request.plan)
    }

    /**
     * Cancels [t] before C. With [appendNext] the incoming item follows the
     * outgoing one gaplessly, as with no plan; Dart is told why.
     */
    private fun cancel(t: Transition, reason: String, appendNext: Boolean) {
        transition = null
        TransitionTimeline.cancel(t.outgoing.index, t.deck.index, eq).forEach { bus.post(it) }
        if (t.armed) {
            t.deck.exo.playWhenReady = false
            t.deck.exo.stop()
            t.deck.exo.clearMediaItems()
            t.deck.appliedGainDb = Double.NaN
        }
        if (appendNext && primary.exo.mediaItemCount > 0) {
            val exo = primary.exo
            val index = exo.currentMediaItemIndex
            if (index + 1 < exo.mediaItemCount) exo.removeMediaItems(index + 1, exo.mediaItemCount)
            exo.addMediaItem(t.incoming.toMediaItem())
        }
        Log.i(QA_TAG, "cancel reason=$reason armed=${t.armed}")
        capture?.event("transitionCancel", mapOf("reason" to reason, "armed" to t.armed, "inDeck" to t.deck.index))
        emit(mapOf("type" to "transitionCancelled", "token" to t.incoming.token, "reason" to reason))
    }

    /** Forgets any transition without an event (Dart asked for something new). */
    private fun dropTransition() {
        val t = transition ?: return
        if (t.crossed) {
            releaseOutgoing(t)
            return
        }
        transition = null
        TransitionTimeline.cancel(t.outgoing.index, t.deck.index, eq).forEach { bus.post(it) }
        if (t.armed) {
            t.deck.exo.playWhenReady = false
            t.deck.exo.stop()
            t.deck.exo.clearMediaItems()
            t.deck.appliedGainDb = Double.NaN
        }
    }

    /** F4-3: the closing ramp at a window's effective end, scheduled ahead. */
    private fun driveWindowEdge() {
        val token = primary.token() ?: return
        if (edgeOutToken == token || !primary.exo.isPlaying || primaryAwaitingPreRoll()) return
        val window = windows[token] ?: return
        val end = window.endMs ?: return
        val position = primary.positionMs()
        if (end - position > EDGE_LEAD_MS) return
        edgeOutToken = token
        val exo = primary.exo
        val nextToken = if (exo.currentMediaItemIndex + 1 < exo.mediaItemCount) {
            exo.getMediaItemAt(exo.currentMediaItemIndex + 1).mediaId.toIntOrNull()
        } else {
            null
        }
        val frame = TransitionTimeline.frameAt(end, position, bus.framesRendered, latencyFrames(), sampleRate)
        TransitionTimeline.edgeOut(primary.index, frame, window, nextToken?.let { windows[it] }, sampleRate)
            .forEach { bus.post(it) }
    }

    // ---- Interruptions --------------------------------------------------------

    private fun apply(actions: List<InterruptionPolicy.Action>) {
        for (action in actions) {
            when (action) {
                is InterruptionPolicy.Action.Pause -> {
                    setPlayWhenReady(false)
                    if (action.reason == "becomingNoisy") unregisterNoisy()
                    emit(mapOf("type" to "interrupted", "reason" to action.reason))
                }
                // Dart decides: it resumes only what the interruption paused.
                InterruptionPolicy.Action.Resume -> emit(mapOf("type" to "resumable"))
                InterruptionPolicy.Action.Duck -> duck(DUCK_GAIN)
                InterruptionPolicy.Action.Unduck -> duck(1f)
            }
        }
    }

    /** Ducking is a master gain, so it never disturbs a transition's ramps. */
    private fun duck(to: Float) {
        capture?.event("duck", mapOf("gain" to to))
        val now = bus.framesRendered
        bus.post(MixCommand.Duck(GainRamp(now, sampleRate / 4L, currentDuck, to, GainCurve.LINEAR)))
        currentDuck = to
    }

    private var currentDuck = 1f

    private fun requestFocus(): Boolean {
        if (hasFocus) return true
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build(),
                )
                // The system ducks media itself on API 26+; pausing on a
                // duck request would cut music under every navigation prompt.
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(focusListener, main)
                .build()
            focusRequest = request
            audioManager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
        hasFocus = granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return hasFocus
    }

    private fun abandonFocus() {
        hasFocus = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusListener)
        }
    }

    private fun registerNoisy() {
        if (noisyRegistered) return
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= 33) {
            appContext.registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            appContext.registerReceiver(noisyReceiver, filter)
        }
        noisyRegistered = true
    }

    private fun unregisterNoisy() {
        if (!noisyRegistered) return
        appContext.unregisterReceiver(noisyReceiver)
        noisyRegistered = false
    }

    // ---- Sink callbacks (ExoPlayer's playback threads) --------------------------

    private fun onSinkPlaying() {
        render.setPaused(decks.none { it != null && it.sink.isPlaying })
    }

    private fun onSinkFlush(deck: Deck) {
        if (deck !== primary) {
            // The other deck pre-rolls or is released: it never touches the
            // output, and it starts only at its scheduled frame.
            bus.post(MixCommand.Reset(deck.index))
            return
        }
        // Nothing of the old position may be heard after the new one, and
        // a deck that finished must take audio again.
        render.pauseAndFlush()
        val start = bus.framesRendered
        capture?.event("primaryRestart", mapOf("deck" to deck.index, "startFrame" to start))
        val edge = edgeInOnFlush
        edgeInOnFlush = null
        TransitionTimeline.restart(deck.index, start, edge, sampleRate, RESTART_PRE_ROLL_MS, RESTART_MAX_WAIT_MS)
            .forEach { bus.post(it) }
        if (decks.any { it != null && it.sink.isPlaying }) render.setPaused(false)
    }

    // ---- Events -----------------------------------------------------------------

    /** Sonus 1.7 audio QA: a plan as the capture's event log records it. */
    private fun planFields(plan: TransitionPlanSpec): Map<String, Any?> = mapOf(
        "planKind" to plan.kind,
        "origin" to plan.origin,
        "outgoingFadeStartMs" to plan.outgoingFadeStartMs,
        "outgoingExitMs" to plan.outgoingExitMs,
        "incomingEntryMs" to plan.incomingEntryMs,
        "crossoverOffsetMs" to plan.crossoverOffsetMs,
        "overlapMs" to plan.overlapMs,
        "outCurve" to plan.outCurve.key,
        "inCurve" to plan.inCurve.key,
        "outgoingRate" to plan.outgoingRate,
        "rateGlideMs" to plan.rateGlideMs,
        "bassSwapOffsetMs" to plan.bassSwapOffsetMs,
    )

    private val loadTimeout = Runnable { finishLoad() }

    private fun finishLoad() {
        main.removeCallbacks(loadTimeout)
        val done = pendingLoad ?: return
        pendingLoad = null
        done()
    }

    private fun currentToken(): Int? = primary.token()

    private fun emitPosition() {
        val token = currentToken() ?: return
        emit(mapOf("type" to "position", "token" to token, "ms" to primary.positionMs()))
    }

    private fun emitDuration() {
        val token = currentToken() ?: return
        if (token == lastDurationToken) return
        // A windowed item's player duration is the window's, not the
        // file's: Dart keeps the recording's own duration.
        if (windows.containsKey(token)) return
        val duration = primary.exo.duration
        if (duration == C.TIME_UNSET) return
        lastDurationToken = token
        emit(mapOf("type" to "duration", "token" to token, "ms" to duration))
    }

    /**
     * One queue entry: [token] stays with it in Dart, [source] is a path or
     * `content://` URI, [gainDb] its loudness gain when Dart knows it, and
     * [window] the part that is played (F4-3), when it is not the whole file.
     */
    data class Item(
        val token: Int,
        val source: String,
        val gainDb: Double? = null,
        val window: PlaybackWindowSpec? = null,
    ) {
        fun toMediaItem(): MediaItem {
            val uri = if (source.startsWith("content://")) Uri.parse(source) else Uri.fromFile(File(source))
            val builder = MediaItem.Builder().setUri(uri).setMediaId(token.toString())
            if (window != null) {
                val clipping = ClippingConfiguration.Builder().setStartPositionMs(window.startMs)
                window.endMs?.let { clipping.setEndPositionMs(it) }
                builder.setClippingConfiguration(clipping.build())
            }
            return builder.build()
        }
    }

    companion object {
        const val PRIMARY_DECK = 0

        /** Logcat tag of the transition diagnostics read in device QA. */
        const val QA_TAG = "SonusTransition"
        const val POSITION_INTERVAL_MS = 200L
        const val DRIVE_INTERVAL_MS = 20L
        const val DUCK_GAIN = 0.2f
        const val LOAD_TIMEOUT_MS = 10_000L

        /** The incoming item is prepared this long before the fade start. */
        const val ARM_LEAD_MS = 8_000L

        /** The overlap is scheduled once its start is this close... */
        const val SCHEDULE_LEAD_MS = 600L

        /** ...but never closer than this (the render block and the queue). */
        const val MIN_SCHEDULE_LEAD_MS = 60L

        /** The incoming ring must hold this much before it is scheduled. */
        const val PRE_ROLL_MS = 250L

        /**
         * After a flush the primary deck starts only once its ring holds
         * this much. Phone captures showed 3-5 deck underruns in the first
         * ~500 ms after every seek and the first play, about 180 ms of
         * missing audio in all, while the decoder refilled the ring; 250 ms
         * (the transitions' own pre-roll) covers that with one short,
         * clean gap instead of chopped audio.
         */
        const val RESTART_PRE_ROLL_MS = PRE_ROLL_MS

        /**
         * ...or once it has waited this long (rendering, not paused): a
         * source that stays slower than real time then plays what it has,
         * as before, rather than staying silent.
         */
        const val RESTART_MAX_WAIT_MS = 750L

        /** A window's closing ramp is scheduled this long ahead. */
        const val EDGE_LEAD_MS = 1_000L
    }
}
