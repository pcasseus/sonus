package com.sonus.sonus_next.autolyrics

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.Process
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import com.sonus.sonus_next.audiodecode.AudioSourceRef
import com.sonus.sonus_next.audiodecode.MediaCodecPcmSource
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Sonus 1.7 AutoLyrics: automatic recognition that survives Sonus going to
 * the background or being closed (SONUS_1_7_AUTOLYRICS_AL5.md §11).
 *
 * A plain WorkManager job (JobScheduler underneath): no foreground service,
 * no notification, no new permission prompt. One song per run, then the
 * next run is scheduled after the O6 cool-down. Only the recognition runs
 * here; its result is kept in app-private no-backup storage, and the app
 * gates, aligns and stores it the next time it runs, exactly as it does
 * its own runs. Nothing is uploaded; the work needs no network.
 */
class AutoLyricsBackgroundWorker(context: Context, params: WorkerParameters) :
    Worker(context, params) {

    override fun doWork(): Result {
        val context = applicationContext
        val step = BackgroundWorkStep(
            plans = { BackgroundFiles.plans(context).read() },
            results = BackgroundFiles.results(context),
            conditions = { AndroidBackgroundConditions.read(context) },
            recognise = { song, plan -> recognitionOf(context, song, plan) },
            engineLabel = { WhisperNative.label },
        )
        val priority = Process.getThreadPriority(Process.myTid())
        val outcome = try {
            // Lowest priority: whisper.cpp's threads inherit it.
            Process.setThreadPriority(Process.THREAD_PRIORITY_LOWEST)
            step.execute { isStopped }
        } finally {
            Process.setThreadPriority(priority)
        }
        // The app's own queue may have been refused (`busy`) while this run
        // held the gate, or a result is new: tell it either way.
        if (outcome.heldTheGate) BackgroundProcessState.notifyResults()
        return when (val next = BackgroundNext.after(outcome)) {
            is BackgroundNext.Chain -> {
                // Only while AutoLyrics is still on with a runnable plan,
                // decided under the same lock as "off" (BackgroundLock).
                if (!isStopped) {
                    step.continueIfPlanned { AutoLyricsBackgroundScheduler.chain(context, next.delayMs) }
                }
                Result.success()
            }
            BackgroundNext.Retry -> Result.retry()
            BackgroundNext.Done -> Result.success()
        }
    }

    private fun recognitionOf(
        context: Context,
        song: BackgroundPlanSong,
        plan: BackgroundPlan,
    ): BackgroundRecognition {
        val run = AsrTranscriptionRun(
            jobId = "background-${song.songId.hashCode()}",
            model = plan.model!!,
            options = plan.options,
            engine = WhisperNative,
            verifier = verifier,
            sourceFactory = { MediaCodecPcmSource(context, AudioSourceRef.parse(song.audioPath)) },
        )
        return object : BackgroundRecognition {
            override fun run(): AsrRunOutcome = run.run()

            override fun cancel() = run.cancel()
        }
    }

    companion object {
        /** One verifier per process, so a verified model is hashed once. */
        private val verifier = AsrModelVerifier()
    }
}

/** Where the plan and the results live: app-private, never backed up. */
object BackgroundFiles {
    fun directory(context: Context): File =
        File(context.noBackupFilesDir, "auto_lyrics/background")

    fun plans(context: Context) = BackgroundPlanStore(directory(context))

    fun results(context: Context) = BackgroundResultStore(File(directory(context), "results"))
}

/**
 * The process-wide facts the worker needs from the app: whether a Sonus
 * activity is resumed (MainActivity), whether Sonus plays (reported by the
 * app while its engine runs), and who to tell when a result is stored.
 */
object BackgroundProcessState {
    @Volatile
    var sonusResumed: Boolean = false

    @Volatile
    var sonusPlaying: Boolean = false

    @Volatile
    var onResults: (() -> Unit)? = null

    fun notifyResults() {
        onResults?.invoke()
    }
}

/** Reads the O6 conditions from Android. */
object AndroidBackgroundConditions {
    fun read(context: Context): BackgroundConditions {
        val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager?
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager?
        // ACTION_BATTERY_CHANGED is sticky: no receiver is registered.
        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val plugged = battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val thermal = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            power?.currentThermalStatus ?: 0
        } else {
            0
        }
        return BackgroundConditions(
            charging = plugged != 0,
            // Unknown counts as "not allowed".
            powerSave = power?.isPowerSaveMode ?: true,
            thermalStatus = thermal,
            sonusResumed = BackgroundProcessState.sonusResumed,
            musicActive = audio?.isMusicActive ?: true,
            sonusPlaying = BackgroundProcessState.sonusPlaying,
        )
    }
}

/** Schedules and cancels the background work (one unique chain). */
object AutoLyricsBackgroundScheduler {
    const val UNIQUE_NAME = "sonus.autolyrics.background"
    private const val BACKOFF_MINUTES = 15L

    /**
     * Charging, battery not low, storage not low; never a network
     * constraint (the work uses no network). Not expedited and never a
     * foreground service. Idle (no Sonus activity resumed, O6) and the
     * other O6 conditions are checked by the worker itself
     * ([BackgroundGate]), before and during every run. Visible for tests.
     */
    internal fun request(delayMs: Long): OneTimeWorkRequest =
        OneTimeWorkRequest.Builder(AutoLyricsBackgroundWorker::class.java)
            .setConstraints(
                Constraints.Builder()
                    .setRequiresCharging(true)
                    .setRequiresBatteryNotLow(true)
                    .setRequiresStorageNotLow(true)
                    .build(),
            )
            .setInitialDelay(delayMs.coerceAtLeast(0L), TimeUnit.MILLISECONDS)
            .setBackoffCriteria(BackoffPolicy.LINEAR, BACKOFF_MINUTES, TimeUnit.MINUTES)
            .build()

    /** Starts the chain unless one is already waiting or running. */
    fun ensureScheduled(context: Context) {
        WorkManager.getInstance(context)
            .enqueueUniqueWork(UNIQUE_NAME, ExistingWorkPolicy.KEEP, request(0L))
    }

    /** From inside a run: the next run, after this one ends and [delayMs]. */
    fun chain(context: Context, delayMs: Long) {
        WorkManager.getInstance(context)
            .enqueueUniqueWork(UNIQUE_NAME, ExistingWorkPolicy.APPEND_OR_REPLACE, request(delayMs))
    }

    fun cancel(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(UNIQUE_NAME)
    }
}
