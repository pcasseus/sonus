package com.sonus.sonus_next.mix

import android.content.Context
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import java.io.File

/**
 * App Update 1.7 Audio Lab, F2-1: the two-deck mixing proof of concept
 * (D4: investigation and prototyping only).
 *
 * Two Media3 ExoPlayer decks, each with a [DeckAudioSink], feed one
 * [MixerBus] that plays through one [AudioTrackOutput]. It plays two
 * chosen local files with a scripted crossfade at a chosen point and
 * measures it. It is reachable only from the debug harness, is not wired
 * to the queue, the media session or analytics, and plays nothing on its
 * own. All calls are on the main thread (ExoPlayer's application looper).
 *
 * The engine owns audio focus once (the decks never request it); losing
 * focus pauses the whole engine, not one deck.
 */
@OptIn(UnstableApi::class)
class SonusMixEngine(context: Context) {
    data class Plan(
        val sourceA: String,
        val sourceB: String,
        val startAMs: Long,
        /** Position in A at which the transition starts. */
        val transitionAtMs: Long,
        val durationMs: Long,
        val startBMs: Long,
        val curve: GainCurve,
        val bassSwap: Boolean,
        /** Repeat the whole plan until this many minutes have passed (soak). */
        val soakMinutes: Int = 0,
    )

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val sampleRate = AudioTrackOutput.nativeRate(audioManager)
    val bus = MixerBus(sampleRate)
    private val output = AudioTrackOutput(sampleRate)
    private val render = MixRenderThread(bus, output).also { it.start() }
    private val sinks = bus.decks.map { DeckAudioSink(it, sampleRate, outputLatencyFrames = { output.latencyFrames() + bus.latencyFrames }) }
    private val players = sinks.map { sink -> buildDeck(sink) }

    private var plan: Plan? = null
    private var runStartedMs = 0L
    private var iterations = 0
    private var transitionFrame = -1L
    private var planStartFrame = -1L
    private var lastError: String? = null
    private var batteryStartPercent = -1
    private var focusRequest: AudioFocusRequest? = null
    private var running = false
    private val log = ArrayList<String>()

    private fun buildDeck(sink: DeckAudioSink): ExoPlayer {
        val factory = object : DefaultRenderersFactory(appContext) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink = sink
        }
        return ExoPlayer.Builder(appContext, factory)
            .setLooper(Looper.getMainLooper())
            .setHandleAudioBecomingNoisy(false)
            .build()
            .also { player ->
                player.addListener(object : Player.Listener {
                    override fun onPlayerError(error: PlaybackException) {
                        lastError = "deck ${players.indexOf(player)}: ${error.errorCodeName}"
                        log("error $lastError")
                        stop()
                    }
                })
            }
    }

    fun start(plan: Plan) {
        stop()
        this.plan = plan
        lastError = null
        iterations = 0
        runStartedMs = android.os.SystemClock.elapsedRealtime()
        batteryStartPercent = batteryPercent()
        if (!requestFocus()) {
            lastError = "audio focus refused"
            return
        }
        running = true
        runIteration()
    }

    private fun runIteration() {
        val p = plan ?: return
        render.setPaused(true)
        for (d in 0..1) {
            bus.post(MixCommand.Reset(d))
            players[d].stop()
            players[d].clearMediaItems()
        }
        load(0, p.sourceA, p.startAMs)
        load(1, p.sourceB, p.startBMs)
        waitForPreRoll(p, attempts = 0)
    }

    private fun load(deck: Int, source: String, startMs: Long) {
        val uri = if (source.startsWith("content://")) Uri.parse(source) else Uri.fromFile(File(source))
        val player = players[deck]
        player.setMediaItem(MediaItem.fromUri(uri), startMs)
        player.prepare()
        player.playWhenReady = true // decodes into its ring until full
    }

    /** Starts once both decks are ready and hold at least 250 ms of audio. */
    private fun waitForPreRoll(p: Plan, attempts: Int) {
        if (!running) return
        val ready = players.all { it.playbackState == Player.STATE_READY } &&
            bus.decks.all { it.ring.availableFrames >= sampleRate / 4 }
        if (!ready) {
            if (attempts > 100) {
                lastError = "decks not ready after 10 s"
                stop()
                return
            }
            main.postDelayed({ waitForPreRoll(p, attempts + 1) }, 100)
            return
        }
        val now = bus.framesRendered
        val rate = sampleRate.toLong()
        val t = now + (p.transitionAtMs - p.startAMs) * rate / 1000
        val len = p.durationMs * rate / 1000
        planStartFrame = now
        transitionFrame = t
        bus.post(MixCommand.SetGain(0, 1f))
        bus.post(MixCommand.SetEq(0, 0.0, 0.0, 0.0))
        bus.post(MixCommand.Start(0, now))
        bus.post(MixCommand.Ramp(0, GainRamp(t, len, 1f, 0f, p.curve)))
        bus.post(MixCommand.Stop(0, t + len))
        bus.post(MixCommand.SetGain(1, 0f))
        bus.post(MixCommand.Start(1, t))
        bus.post(MixCommand.Ramp(1, GainRamp(t, len, 0f, 1f, p.curve)))
        if (p.bassSwap) {
            // Incoming bass held back until the midpoint, then swapped.
            bus.post(MixCommand.SetEq(1, -40.0, 0.0, 0.0))
            bus.post(MixCommand.At(t + len / 2, MixCommand.SetEq(0, -40.0, 0.0, 0.0)))
            bus.post(MixCommand.At(t + len / 2, MixCommand.SetEq(1, 0.0, 0.0, 0.0)))
        } else {
            bus.post(MixCommand.SetEq(1, 0.0, 0.0, 0.0))
        }
        iterations++
        log("iteration $iterations: start frame $now, transition frame $t, length $len")
        render.setPaused(false)
        main.postDelayed({ afterTransition(p) }, p.transitionAtMs - p.startAMs + p.durationMs + 5_000)
    }

    private fun afterTransition(p: Plan) {
        if (!running) return
        players[0].stop() // the outgoing deck is done
        val elapsedMin = (android.os.SystemClock.elapsedRealtime() - runStartedMs) / 60_000
        if (elapsedMin < p.soakMinutes) runIteration() else log("finished after $iterations iteration(s)")
    }

    fun stop() {
        running = false
        main.removeCallbacksAndMessages(null)
        render.setPaused(true)
        players.forEach { it.stop() }
        abandonFocus()
    }

    fun release() {
        stop()
        players.forEach { it.release() }
        render.shutdown()
        output.release()
    }

    /** Everything measured so far, for the debug harness. */
    fun stats(): Map<String, Any?> {
        val decks = bus.snapshot()
        val b = decks[1]
        val startErrorMs = if (b.firstAudibleFrame >= 0 && transitionFrame >= 0) {
            (b.firstAudibleFrame - transitionFrame) * 1000.0 / sampleRate
        } else {
            null
        }
        val runtime = Runtime.getRuntime()
        return mapOf(
            "running" to running,
            "sampleRate" to sampleRate,
            "outputBufferFrames" to output.bufferFrames,
            "iterations" to iterations,
            "busFrames" to bus.framesRendered,
            "planStartFrame" to planStartFrame,
            "transitionFrame" to transitionFrame,
            "deckBStartErrorMs" to startErrorMs,
            "outputUnderruns" to output.underrunCount(),
            "deckUnderrunEvents" to decks.map { it.underrunEvents },
            "deckUnderrunFrames" to decks.map { it.underrunFrames },
            "deckPositionsMs" to players.map { it.currentPosition },
            "limiterMaxReductionDb" to bus.takeLimiterReductionDb(),
            "renderCpuMs" to render.renderCpuNanos / 1_000_000,
            "renderFailure" to render.failure?.toString(),
            "heapUsedKb" to (runtime.totalMemory() - runtime.freeMemory()) / 1024,
            "batteryStartPercent" to batteryStartPercent,
            "batteryNowPercent" to batteryPercent(),
            "elapsedMs" to if (runStartedMs > 0) android.os.SystemClock.elapsedRealtime() - runStartedMs else 0L,
            "error" to lastError,
            "log" to log.takeLast(20),
        )
    }

    private fun requestFocus(): Boolean {
        // The proof of concept targets current phones (API 26+ focus
        // requests); on older ones it plays without requesting focus.
        if (android.os.Build.VERSION.SDK_INT < 26) return true
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(
                android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setOnAudioFocusChangeListener({ change ->
                if (change <= 0) {
                    log("focus lost ($change): engine paused")
                    render.setPaused(true)
                    players.forEach { it.playWhenReady = false }
                }
            }, main)
            .build()
        focusRequest = request
        return audioManager.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    private fun abandonFocus() {
        if (android.os.Build.VERSION.SDK_INT < 26) return
        focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        focusRequest = null
    }

    private fun batteryPercent(): Int =
        (appContext.getSystemService(Context.BATTERY_SERVICE) as BatteryManager)
            .getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)

    private fun log(line: String) {
        log.add(line)
        if (log.size > 200) log.removeAt(0)
    }
}
