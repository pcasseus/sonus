package com.sonus.sonus_next.autolyrics

import java.io.IOException
import java.util.concurrent.atomic.AtomicReference

// Sonus 1.7 AutoLyrics: one background run, for one song
// (SONUS_1_7_AUTOLYRICS_AL5.md §11). Plain JVM, unit-tested; the Android
// worker only supplies the device's conditions and the recogniser.

/** What the device reports, read before and during a background run. */
data class BackgroundConditions(
    val charging: Boolean,
    val powerSave: Boolean,
    /** PowerManager thermal status; 0 (none) before Android 10. */
    val thermalStatus: Int,
    /** A Sonus activity is resumed (in the foreground). */
    val sonusResumed: Boolean,
    /** Any app plays music (AudioManager.isMusicActive). */
    val musicActive: Boolean,
    /** Sonus's own playback, playing or loading, as the app reports it. */
    val sonusPlaying: Boolean,
)

enum class BackgroundBlock { NOT_CHARGING, NOT_IDLE, POWER_SAVE, PLAYING, THERMAL }

/**
 * The O6 conditions for automatic work (AutoLyricsWorkPolicy.decide), in
 * the same order: charging, idle (Sonus not in the foreground), battery
 * saver off, nothing playing, not too warm (Android's "moderate" or worse,
 * as DevicePowerReport). "Playing" is stricter than in the app: music from
 * any app blocks, so the worker never competes with playback at all.
 */
object BackgroundGate {
    fun blockOf(c: BackgroundConditions): BackgroundBlock? = when {
        !c.charging -> BackgroundBlock.NOT_CHARGING
        c.sonusResumed -> BackgroundBlock.NOT_IDLE
        c.powerSave -> BackgroundBlock.POWER_SAVE
        c.sonusPlaying || c.musicActive -> BackgroundBlock.PLAYING
        c.thermalStatus >= DevicePowerReport.THERMAL_STATUS_MODERATE -> BackgroundBlock.THERMAL
        else -> null
    }
}

/** A recognition that can be stopped from another thread (AsrTranscriptionRun). */
interface BackgroundRecognition {
    fun run(): AsrRunOutcome

    fun cancel()
}

/** Why a background run was asked to stop. */
enum class BackgroundStop {
    /** WorkManager stopped the work (constraints lost, window over, cancelled). */
    SYSTEM,

    /** An O6 condition no longer holds. */
    CONDITIONS,

    /** The per-song budget is used up. */
    TIME_LIMIT,

    /** The app cancelled this song, or it left the plan. */
    CANCELLED,
}

sealed class BackgroundStepOutcome {
    /** Whether a recognition ran (or was started) for this outcome. */
    val heldTheGate: Boolean
        get() = this is Stored || this is Dropped || this is Interrupted || this == EngineUnavailable

    /** Nothing to do: AutoLyrics off, no model, or every song has a result. */
    object NothingToDo : BackgroundStepOutcome()

    /** The conditions do not allow work now. */
    data class Blocked(val block: BackgroundBlock) : BackgroundStepOutcome()

    /** Another recognition holds the process's gate. */
    object Busy : BackgroundStepOutcome()

    /** A result was stored for [songId]; rest for [restMs] before the next. */
    data class Stored(val songId: String, val restMs: Long) : BackgroundStepOutcome()

    /** Stopped before it finished; nothing stored, the song runs again first. */
    data class Interrupted(val stop: BackgroundStop) : BackgroundStepOutcome()

    /** The app took the song away; nothing stored. Rest, then the next song. */
    data class Dropped(val songId: String, val restMs: Long) : BackgroundStepOutcome()

    /** The engine or its model, not the song: nothing stored, no song blamed. */
    object EngineUnavailable : BackgroundStepOutcome()
}

/**
 * Picks the first song of the plan that has no result yet, checks the
 * conditions, holds the process's [AsrRunGate], and recognises it, watching
 * every [monitorMs] for a stop: the worker's, the conditions', the per-song
 * budget, or the app's cancel. Only a finished recognition, or a failure of
 * the song itself, is stored; a stopped run stores nothing.
 */
class BackgroundWorkStep(
    private val plans: () -> BackgroundPlan?,
    private val results: BackgroundResultStore,
    private val conditions: () -> BackgroundConditions,
    private val recognise: (BackgroundPlanSong, BackgroundPlan) -> BackgroundRecognition,
    private val engineLabel: () -> String,
    private val gate: AsrRunGate = AsrRunGate.process,
    private val clock: () -> Long = System::currentTimeMillis,
    private val monitorMs: Long = 1_000L,
    private val lock: Any = BackgroundLock,
) {
    /**
     * Whether [song] may still be recognised under [plan]: the stored plan
     * is still runnable, with the same model and settings, and still holds
     * the song (same file and signature). Read again before the run, every
     * [monitorMs] during it, and before storing; so AutoLyrics turned off,
     * the model removed or replaced, the song cancelled or taken out of the
     * plan (for example the existing library no longer included) all stop
     * a run, also one WorkManager restored after a reboot.
     */
    private fun stillPlanned(song: BackgroundPlanSong, plan: BackgroundPlan): Boolean {
        val current = plans() ?: return false
        return current.isRunnable && current.model == plan.model &&
            current.optionsKey == plan.optionsKey && song in current.songs
    }

    /**
     * Runs [chain] (scheduling the next run) only while the stored plan is
     * still runnable, under [lock]. True when it ran.
     */
    fun continueIfPlanned(chain: () -> Unit): Boolean = synchronized(lock) {
        val current = plans()
        if (current == null || !current.isRunnable) return false
        chain()
        true
    }

    fun execute(isStopped: () -> Boolean): BackgroundStepOutcome {
        val plan = plans() ?: return BackgroundStepOutcome.NothingToDo
        if (!plan.isRunnable) return BackgroundStepOutcome.NothingToDo
        val model = plan.model ?: return BackgroundStepOutcome.NothingToDo
        val song = plan.songs.firstOrNull { !results.has(BackgroundResult.keyOf(it, plan)) }
            ?: return BackgroundStepOutcome.NothingToDo
        BackgroundGate.blockOf(conditions())?.let { return BackgroundStepOutcome.Blocked(it) }
        if (isStopped()) return BackgroundStepOutcome.Interrupted(BackgroundStop.SYSTEM)

        val recognition = recognise(song, plan)
        val stop = AtomicReference<BackgroundStop?>(null)
        fun stopWith(reason: BackgroundStop) {
            if (stop.compareAndSet(null, reason)) recognition.cancel()
        }
        val lease = gate.tryAcquire(AsrRunGate.Owner.BACKGROUND, song.songId) {
            stopWith(BackgroundStop.CANCELLED)
        } ?: return BackgroundStepOutcome.Busy

        if (!stillPlanned(song, plan)) {
            lease.release()
            return BackgroundStepOutcome.Dropped(song.songId, 0L)
        }
        val startedAt = clock()
        val outcome: AsrRunOutcome
        val monitor = Thread({
            try {
                while (!Thread.currentThread().isInterrupted && stop.get() == null) {
                    val reason = when {
                        isStopped() -> BackgroundStop.SYSTEM
                        !stillPlanned(song, plan) -> BackgroundStop.CANCELLED
                        BackgroundGate.blockOf(conditions()) != null -> BackgroundStop.CONDITIONS
                        clock() - startedAt >= plan.perSongMs -> BackgroundStop.TIME_LIMIT
                        else -> null
                    }
                    if (reason != null) stopWith(reason) else Thread.sleep(monitorMs)
                }
            } catch (interrupted: InterruptedException) {
                // The run ended.
            }
        }, "sonus-autolyrics-background-watch").apply { isDaemon = true }
        try {
            monitor.start()
            outcome = try {
                recognition.run()
            } catch (error: OutOfMemoryError) {
                return BackgroundStepOutcome.EngineUnavailable
            } catch (error: Exception) {
                return BackgroundStepOutcome.EngineUnavailable
            }
        } finally {
            monitor.interrupt()
            lease.release()
        }

        val reason = stop.get()
        if (reason != null || outcome is AsrRunOutcome.Cancelled) {
            return when (reason) {
                BackgroundStop.TIME_LIMIT -> store(
                    song,
                    plan,
                    model,
                    BackgroundResultOutcome.Failure(BackgroundResultOutcome.TIME_LIMIT),
                    plan.cooldownAfterTimeLimitMs,
                )
                BackgroundStop.CANCELLED -> BackgroundStepOutcome.Dropped(song.songId, plan.cooldownMs)
                null -> BackgroundStepOutcome.Interrupted(BackgroundStop.SYSTEM)
                else -> BackgroundStepOutcome.Interrupted(reason)
            }
        }
        return when (outcome) {
            is AsrRunOutcome.Completed -> store(
                song,
                plan,
                model,
                BackgroundResultOutcome.Transcript(outcome.transcriptJson),
                plan.cooldownMs,
            )
            is AsrRunOutcome.Failed -> when (outcome.code) {
                AsrErrorCode.ENGINE_UNAVAILABLE, AsrErrorCode.MODEL_MISSING,
                AsrErrorCode.MODEL_INTEGRITY, AsrErrorCode.MODEL_ERROR ->
                    BackgroundStepOutcome.EngineUnavailable
                AsrErrorCode.BUSY -> BackgroundStepOutcome.Busy
                else -> store(
                    song,
                    plan,
                    model,
                    BackgroundResultOutcome.Failure(outcome.code.wireName),
                    plan.cooldownMs,
                )
            }
            AsrRunOutcome.Cancelled -> BackgroundStepOutcome.Interrupted(BackgroundStop.SYSTEM)
        }
    }

    private fun store(
        song: BackgroundPlanSong,
        plan: BackgroundPlan,
        model: AsrModelSpec,
        outcome: BackgroundResultOutcome,
        restMs: Long,
    ): BackgroundStepOutcome {
        val result = BackgroundResult(
            song = song,
            modelSha256 = model.sha256,
            optionsKey = plan.optionsKey,
            engine = listOf(engineLabel(), plan.modelLabel).filter { it.isNotBlank() }.joinToString(" "),
            outcome = outcome,
            createdAtMs = clock(),
        )
        return synchronized(lock) {
            // AutoLyrics may have been turned off, or the song taken away,
            // while the engine ran: then nothing is kept.
            if (!stillPlanned(song, plan)) return BackgroundStepOutcome.Dropped(song.songId, restMs)
            try {
                results.write(BackgroundResult.keyOf(song, plan), result)
                BackgroundStepOutcome.Stored(song.songId, restMs)
            } catch (error: IOException) {
                // No room or no folder: nothing stored, nothing blamed on the song.
                BackgroundStepOutcome.EngineUnavailable
            }
        }
    }
}

/** What the worker does after a step. */
sealed class BackgroundNext {
    /** Schedule the next run after [delayMs] (a fresh request, so no backoff builds up). */
    data class Chain(val delayMs: Long) : BackgroundNext()

    /** Let WorkManager run this request again (it was stopped by the system). */
    object Retry : BackgroundNext()

    /** Nothing more until the app publishes a new plan. */
    object Done : BackgroundNext()

    companion object {
        /** While charging, the conditions are checked again this often. */
        const val POLL_MS = 15 * 60 * 1000L

        fun after(outcome: BackgroundStepOutcome): BackgroundNext = when (outcome) {
            BackgroundStepOutcome.NothingToDo, BackgroundStepOutcome.EngineUnavailable -> Done
            is BackgroundStepOutcome.Blocked, BackgroundStepOutcome.Busy -> Chain(POLL_MS)
            is BackgroundStepOutcome.Stored -> Chain(outcome.restMs)
            is BackgroundStepOutcome.Dropped -> Chain(outcome.restMs)
            is BackgroundStepOutcome.Interrupted -> when (outcome.stop) {
                BackgroundStop.SYSTEM -> Retry
                else -> Chain(POLL_MS)
            }
        }
    }
}
