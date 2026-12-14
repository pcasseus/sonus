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
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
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
 * play order and repeat (it re-sends "next" whenever they change). Deck 1
 * is reserved for Fusion transitions (F4/F5) and is silent here. Android
 * Auto, the media session and the notification are unchanged: they sit
 * above the Dart engine and never see the decks.
 *
 * The engine owns audio focus and "becoming noisy" (F3-2, see
 * [InterruptionPolicy]); the decks never request focus. The output runs
 * only while ExoPlayer plays the deck (its sink's play/pause), and is
 * flushed whenever the deck is (a seek or a new item), so the old item is
 * never heard after the new one is asked for.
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
    private val sink = DeckAudioSink(
        bus.decks[DECK],
        sampleRate,
        outputLatencyFrames = { output.latencyFrames() + bus.latencyFrames },
        onPlayingChanged = { playing -> onSinkPlaying(playing) },
        onFlush = { onSinkFlush() },
    )
    private val exo: ExoPlayer = buildPlayer()
    private val policy = InterruptionPolicy()

    private var pendingLoad: (() -> Unit)? = null

    /** F4-4: loudness gains by token, applied when the item plays. */
    private val gains = HashMap<Int, Double>()
    private var appliedGainDb = Double.NaN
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
            if (exo.isPlaying) main.postDelayed(this, POSITION_INTERVAL_MS)
        }
    }

    init {
        bus.post(MixCommand.SetGain(DECK, 1f))
        bus.post(MixCommand.Start(DECK, 0))
    }

    private fun buildPlayer(): ExoPlayer {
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
            .also { it.addListener(listener) }
    }

    private val listener = object : Player.Listener {
        override fun onPlaybackStateChanged(state: Int) {
            when (state) {
                Player.STATE_BUFFERING -> emit(mapOf("type" to "buffering", "value" to true))
                Player.STATE_READY -> {
                    emitDuration()
                    emit(mapOf("type" to "buffering", "value" to false))
                    finishLoad()
                }
                Player.STATE_ENDED -> {
                    finishLoad()
                    emitPosition()
                    emit(mapOf("type" to "ended"))
                }
            }
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            main.removeCallbacks(ticker)
            if (isPlaying) main.post(ticker) else emitPosition()
        }

        override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
            val token = item?.mediaId?.toIntOrNull() ?: return
            when (reason) {
                Player.MEDIA_ITEM_TRANSITION_REASON_AUTO -> {
                    // Gapless advance: drop the finished item, keep the
                    // playlist [current, next].
                    if (exo.currentMediaItemIndex > 0) exo.removeMediaItems(0, exo.currentMediaItemIndex)
                    applyGain(token)
                    gains.keys.retainAll(setOf(token))
                    emit(mapOf("type" to "advanced", "token" to token))
                    emitDuration()
                }
                Player.MEDIA_ITEM_TRANSITION_REASON_REPEAT ->
                    emit(mapOf("type" to "position", "token" to token, "ms" to 0L))
            }
        }

        override fun onPlayerError(error: PlaybackException) {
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
        pendingLoad = done
        // A source that never becomes ready (a stalled provider) must not
        // hold Dart's command queue: answer anyway, still buffering.
        main.postDelayed(loadTimeout, LOAD_TIMEOUT_MS)
        lastDurationToken = -1
        gains.clear()
        current.gainDb?.let { gains[current.token] = it }
        next?.gainDb?.let { gains[next.token] = it }
        applyGain(current.token)
        val items = listOfNotNull(current, next).map { it.toMediaItem() }
        exo.setMediaItems(items, 0, positionMs.coerceAtLeast(0))
        exo.prepare()
        if (playWhenReady) play() else exo.playWhenReady = false
    }

    fun setNext(next: Item?) {
        val index = exo.currentMediaItemIndex
        val count = exo.mediaItemCount
        if (count == 0) return
        if (index + 1 < count) exo.removeMediaItems(index + 1, count)
        if (next != null) {
            next.gainDb?.let { gains[next.token] = it }
            exo.addMediaItem(next.toMediaItem())
        }
    }

    /** F4-4: [token]'s loudness gain; applied now if it is playing. */
    fun setItemGain(token: Int, gainDb: Double) {
        require(gainDb.isFinite() && gainDb in -24.0..12.0) { "gainDb" }
        gains[token] = gainDb
        if (currentToken() == token) applyGain(token)
    }

    /** F4-5: the deck's EQ, smoothed by the mixer. */
    fun setEq(lowDb: Double, midDb: Double, highDb: Double) {
        for (db in listOf(lowDb, midDb, highDb)) require(db.isFinite() && db in -12.0..12.0) { "eq" }
        bus.post(MixCommand.SetEq(DECK, lowDb, midDb, highDb))
    }

    private fun applyGain(token: Int) {
        val gain = gains[token] ?: 0.0
        if (gain == appliedGainDb) return
        appliedGainDb = gain
        bus.post(MixCommand.SetLoudness(DECK, gain))
    }

    fun play() {
        if (!requestFocus()) {
            emit(mapOf("type" to "interrupted", "reason" to "focusLoss"))
            return
        }
        policy.onPlay()
        registerNoisy()
        // As in just_audio, play at the end does nothing until Dart seeks.
        exo.playWhenReady = true
    }

    fun pause() {
        policy.onPause()
        exo.playWhenReady = false
    }

    fun seek(positionMs: Long) {
        exo.seekTo(positionMs.coerceAtLeast(0))
    }

    fun setRepeatOne(enabled: Boolean) {
        exo.repeatMode = if (enabled) Player.REPEAT_MODE_ONE else Player.REPEAT_MODE_OFF
    }

    fun stop() {
        policy.onPause()
        exo.stop()
        unregisterNoisy()
        abandonFocus()
        finishLoad()
    }

    fun release() {
        if (released) return
        released = true
        stop()
        main.removeCallbacks(ticker)
        exo.removeListener(listener)
        exo.release()
        render.shutdown()
        output.release()
    }

    // ---- Interruptions --------------------------------------------------------

    private fun apply(actions: List<InterruptionPolicy.Action>) {
        for (action in actions) {
            when (action) {
                is InterruptionPolicy.Action.Pause -> {
                    exo.playWhenReady = false
                    if (action.reason == "becomingNoisy") unregisterNoisy()
                    emit(mapOf("type" to "interrupted", "reason" to action.reason))
                }
                // Dart decides: it resumes only what the interruption paused.
                InterruptionPolicy.Action.Resume -> emit(mapOf("type" to "resumable"))
                InterruptionPolicy.Action.Duck -> rampGain(DUCK_GAIN)
                InterruptionPolicy.Action.Unduck -> rampGain(1f)
            }
        }
    }

    private fun rampGain(to: Float) {
        val now = bus.framesRendered
        bus.post(MixCommand.Ramp(DECK, GainRamp(now, sampleRate / 4L, currentGain, to, GainCurve.LINEAR)))
        currentGain = to
    }

    private var currentGain = 1f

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

    // ---- Sink callbacks (ExoPlayer's playback thread) ---------------------------

    private fun onSinkPlaying(playing: Boolean) {
        render.setPaused(!playing)
    }

    private fun onSinkFlush() {
        // Nothing of the old position may be heard after the new one, and
        // a deck that finished must take audio again.
        render.pauseAndFlush()
        bus.post(MixCommand.Reset(DECK))
        bus.post(MixCommand.Start(DECK, bus.framesRendered))
        if (sink.isPlaying) render.setPaused(false)
    }

    // ---- Events -----------------------------------------------------------------

    private val loadTimeout = Runnable { finishLoad() }

    private fun finishLoad() {
        main.removeCallbacks(loadTimeout)
        val done = pendingLoad ?: return
        pendingLoad = null
        done()
    }

    private fun currentToken(): Int? = exo.currentMediaItem?.mediaId?.toIntOrNull()

    private fun emitPosition() {
        val token = currentToken() ?: return
        emit(mapOf("type" to "position", "token" to token, "ms" to exo.currentPosition))
    }

    private fun emitDuration() {
        val token = currentToken() ?: return
        if (token == lastDurationToken) return
        val duration = exo.duration
        if (duration == C.TIME_UNSET) return
        lastDurationToken = token
        emit(mapOf("type" to "duration", "token" to token, "ms" to duration))
    }

    /**
     * One queue entry: [token] stays with it in Dart, [source] is a path or
     * `content://` URI, [gainDb] its loudness gain when Dart knows it.
     */
    data class Item(val token: Int, val source: String, val gainDb: Double? = null) {
        fun toMediaItem(): MediaItem {
            val uri = if (source.startsWith("content://")) Uri.parse(source) else Uri.fromFile(File(source))
            return MediaItem.Builder().setUri(uri).setMediaId(token.toString()).build()
        }
    }

    companion object {
        const val DECK = 0
        const val POSITION_INTERVAL_MS = 200L
        const val DUCK_GAIN = 0.2f
        const val LOAD_TIMEOUT_MS = 10_000L
    }
}
