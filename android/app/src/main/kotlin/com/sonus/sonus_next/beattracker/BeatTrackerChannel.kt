package com.sonus.sonus_next.beattracker

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.sonus.sonus_next.audiodecode.AudioDecodeException
import com.sonus.sonus_next.audiodecode.AudioSourceRef
import com.sonus.sonus_next.audiodecode.MediaCodecPcmSource
import com.sonus.sonus_next.autolyrics.AsrModelVerifier
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Sonus 1.7 Fusion: `sonus/beat_tracker`, the on-device beat and downbeat
 * tracker for Dart.
 *
 * - `available` -> bool.
 * - `track {jobId, audioPath, threads}` -> `{status: ok, beats, downbeats,
 *   frames}` (seconds), `{status: cancelled}` or `{status: failed, code,
 *   message}`, when the run ends. One run at a time, on one low-priority
 *   background thread.
 * - `cancel {jobId}` stops that run.
 *
 * Audio and weights are read on the device; nothing is uploaded. The only
 * file written is the verified copy of the bundled weights.
 */
class BeatTrackerChannel(
    context: Context,
    messenger: BinaryMessenger,
    private val engine: BeatTrackerEngine = BeatTrackerNative,
) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "sonus-beat-tracker").apply {
            isDaemon = true
            priority = Thread.MIN_PRIORITY
        }
    }
    private val verifier = AsrModelVerifier()
    private var current: Pair<String, BeatTrackingRun>? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(engine.isAvailable)
            "track" -> start(call, result)
            "cancel" -> {
                val jobId = call.argument<String>("jobId")
                synchronized(this) { current?.takeIf { it.first == jobId }?.second?.cancel() }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        synchronized(this) { current?.second?.cancel() }
        executor.shutdown()
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        val threads = call.argument<Int>("threads") ?: 1
        val source = try {
            AudioSourceRef.parse(call.argument<String>("audioPath"))
        } catch (error: AudioDecodeException) {
            return reply(result, failed(BeatTrackingError.INVALID_ARGUMENT, "The audio source is not valid."))
        }
        if (jobId.isNullOrBlank() || threads !in 1..MAX_THREADS) {
            return reply(result, failed(BeatTrackingError.INVALID_ARGUMENT, "Invalid beat-tracking arguments."))
        }
        val run = BeatTrackingRun(
            jobId = jobId,
            weights = BeatTrackerWeights.spec(appContext),
            threads = threads,
            engine = engine,
            verifier = verifier,
            sourceFactory = { MediaCodecPcmSource(appContext, source) },
        )
        synchronized(this) {
            if (current != null) return reply(result, failed(BeatTrackingError.BUSY, "A beat tracking is already running."))
            current = jobId to run
        }
        try {
            executor.execute {
                val outcome = try {
                    BeatTrackerWeights.install(appContext)
                    run.run().also {
                        if (it is BeatTrackingOutcome.Failed && it.error == BeatTrackingError.WEIGHTS_INTEGRITY) {
                            BeatTrackerWeights.discard(appContext)
                        }
                    }
                } catch (error: IOException) {
                    failed(BeatTrackingError.WEIGHTS_MISSING, "The beat-tracker weights could not be installed.")
                } catch (error: OutOfMemoryError) {
                    failed(BeatTrackingError.INTERNAL, "Beat tracking ran out of memory.")
                } catch (error: Exception) {
                    failed(BeatTrackingError.INTERNAL, "Beat tracking failed unexpectedly (${error.javaClass.simpleName}).")
                } finally {
                    synchronized(this) { current = null }
                }
                main.post { reply(result, outcome) }
            }
        } catch (error: Exception) {
            synchronized(this) { current = null }
            reply(result, failed(BeatTrackingError.INTERNAL, "The beat tracking could not be started."))
        }
    }

    private fun reply(result: MethodChannel.Result, outcome: BeatTrackingOutcome) {
        result.success(
            when (outcome) {
                is BeatTrackingOutcome.Completed -> mapOf(
                    "status" to "ok",
                    "beats" to outcome.beats.beats,
                    "downbeats" to outcome.beats.downbeats,
                    "frames" to outcome.beats.frames,
                )
                BeatTrackingOutcome.Cancelled -> mapOf("status" to "cancelled")
                is BeatTrackingOutcome.Failed -> mapOf(
                    "status" to "failed",
                    "code" to outcome.error.wireName,
                    "message" to outcome.message,
                )
            },
        )
    }

    private fun failed(error: BeatTrackingError, message: String) = BeatTrackingOutcome.Failed(error, message)

    companion object {
        const val CHANNEL = "sonus/beat_tracker"
        private const val MAX_THREADS = 4
    }
}
