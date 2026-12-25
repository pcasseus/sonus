package com.sonus.sonus_next.autolyrics

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Sonus 1.7 AutoLyrics: `sonus/autolyrics_background`, the app's side of
 * the background work (Dart: PlatformAutoLyricsBackgroundScheduler).
 *
 * - `resultsDirectory` → the folder of background results (no-backup).
 * - `updatePlan {plan}` → stores the plan and starts the work when it has
 *   songs, or cancels it; a running song that left the plan stops.
 * - `cancelSong {songId}` stops the background run of that song.
 * - `stopAll` cancels the work and deletes the plan and every result
 *   (AutoLyrics turned off).
 * - `reportPlaying {playing}` mirrors Sonus's playback (playing or loading).
 * - Calls Dart `resultsChanged` when the worker stored a result while the
 *   app runs.
 *
 * File work runs on one background thread; replies on the main thread.
 */
class AutoLyricsBackgroundChannel(
    context: Context,
    messenger: BinaryMessenger,
    private val gate: AsrRunGate = AsrRunGate.process,
) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val io: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "sonus-autolyrics-background-io").apply { isDaemon = true }
    }

    init {
        channel.setMethodCallHandler(this)
        BackgroundProcessState.onResults = {
            main.post { channel.invokeMethod("resultsChanged", null) }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "resultsDirectory" -> background(result) {
                BackgroundFiles.results(appContext).directory.apply { mkdirs() }.absolutePath
            }
            "updatePlan" -> {
                val plan = BackgroundPlan.fromChannel(call.arguments as? Map<*, *>)
                    ?: return result.error("INVALID_PLAN", "The background plan is not valid.", null)
                background(result) { update(plan) }
            }
            "cancelSong" -> {
                val songId = call.argument<String>("songId")
                result.success(songId != null && gate.cancelBackground { it == songId })
            }
            "stopAll" -> background(result) {
                synchronized(BackgroundLock) {
                    BackgroundFiles.plans(appContext).delete()
                    BackgroundFiles.results(appContext).clear()
                    AutoLyricsBackgroundScheduler.cancel(appContext)
                }
                gate.cancelBackground { true }
                true
            }
            "reportPlaying" -> {
                BackgroundProcessState.sonusPlaying = call.argument<Boolean>("playing") ?: false
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun update(plan: BackgroundPlan): Boolean {
        synchronized(BackgroundLock) {
            BackgroundFiles.plans(appContext).write(plan)
            if (plan.isRunnable) {
                AutoLyricsBackgroundScheduler.ensureScheduled(appContext)
            } else {
                AutoLyricsBackgroundScheduler.cancel(appContext)
            }
        }
        val songs = plan.songs.map { it.songId }.toSet()
        gate.cancelBackground { !plan.isRunnable || it !in songs }
        return plan.isRunnable
    }

    private fun background(result: MethodChannel.Result, action: () -> Any?) {
        try {
            io.execute {
                val reply = try {
                    Result.success(action())
                } catch (error: IOException) {
                    Result.failure(error)
                } catch (error: IllegalStateException) {
                    // WorkManager could not be initialised.
                    Result.failure(error)
                }
                main.post {
                    reply.fold(
                        onSuccess = { result.success(it) },
                        onFailure = { result.error("BACKGROUND_FAILED", "Background work could not be updated.", null) },
                    )
                }
            }
        } catch (error: Exception) {
            result.error("BACKGROUND_FAILED", "Background work could not be updated.", null)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        BackgroundProcessState.onResults = null
        // The engine is gone: nothing of Sonus plays any more.
        BackgroundProcessState.sonusPlaying = false
        io.shutdown()
    }

    companion object {
        const val CHANNEL = "sonus/autolyrics_background"
    }
}
