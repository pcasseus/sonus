package com.sonus.sonus_next.autolyrics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

class BackgroundWorkStepTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val allowed = BackgroundConditions(
        charging = true,
        powerSave = false,
        thermalStatus = 0,
        sonusResumed = false,
        musicActive = false,
        sonusPlaying = false,
    )

    private val songA = BackgroundPlanSong("a", "/music/a.mp3", "sig-a")
    private val songB = BackgroundPlanSong("b", "/music/b.mp3", null)
    private val plan = BackgroundPlan.DISABLED.copy(
        enabled = true,
        model = AsrModelSpec("/m.bin", 10, "d".repeat(64)),
        modelLabel = "small.en q5_1",
        songs = listOf(songA, songB),
    )

    private val results by lazy { BackgroundResultStore(folder.root.resolve("results")) }

    /** Ends with [outcome], or blocks until cancelled when [blocking]. */
    private inner class FakeRecognition(
        private val outcome: AsrRunOutcome = AsrRunOutcome.Completed("""{"segments":[]}"""),
        private val blocking: Boolean = false,
    ) : BackgroundRecognition {
        val started = CountDownLatch(1)
        private val cancelled = CountDownLatch(1)
        val wasCancelled = AtomicBoolean(false)

        override fun run(): AsrRunOutcome {
            started.countDown()
            if (blocking) {
                assertTrue("never cancelled", cancelled.await(10, TimeUnit.SECONDS))
                return AsrRunOutcome.Cancelled
            }
            return outcome
        }

        override fun cancel() {
            wasCancelled.set(true)
            cancelled.countDown()
        }
    }

    @Volatile
    private var conditions = allowed
    private val recognised = mutableListOf<String>()

    private fun step(
        recognition: () -> FakeRecognition = { FakeRecognition() },
        currentPlan: () -> BackgroundPlan? = { plan },
        gate: AsrRunGate = AsrRunGate(),
        clock: () -> Long = System::currentTimeMillis,
    ) = BackgroundWorkStep(
        plans = currentPlan,
        results = results,
        conditions = { conditions },
        recognise = { song, _ ->
            recognised += song.songId
            recognition()
        },
        engineLabel = { "whisper.cpp v1.9.6" },
        gate = gate,
        clock = clock,
        monitorMs = 5,
    )

    private fun resultJson(song: BackgroundPlanSong) =
        results.directory.resolve("${BackgroundResult.keyOf(song, plan)}.json").readText()

    @Test
    fun storesTheFirstSongWithoutAResultThenTheNext() {
        val first = step().execute { false }
        assertEquals(BackgroundStepOutcome.Stored("a", plan.cooldownMs), first)
        assertTrue(resultJson(songA).contains("\"engine\":\"whisper.cpp v1.9.6 small.en q5_1\""))
        assertTrue(resultJson(songA).contains("\"status\":\"ok\""))
        val second = step().execute { false }
        assertEquals(BackgroundStepOutcome.Stored("b", plan.cooldownMs), second)
        // Both done: an already finished song is never recognised again.
        assertEquals(BackgroundStepOutcome.NothingToDo, step().execute { false })
        assertEquals(listOf("a", "b"), recognised)
    }

    @Test
    fun nothingRunsWithoutARunnablePlan() {
        assertEquals(BackgroundStepOutcome.NothingToDo, step(currentPlan = { null }).execute { false })
        assertEquals(BackgroundStepOutcome.NothingToDo, step(currentPlan = { plan.copy(enabled = false) }).execute { false })
        assertEquals(BackgroundStepOutcome.NothingToDo, step(currentPlan = { plan.copy(model = null) }).execute { false })
        assertTrue(recognised.isEmpty())
    }

    @Test
    fun followsTheO6ConditionsBeforeStarting() {
        val cases = mapOf(
            allowed.copy(charging = false) to BackgroundBlock.NOT_CHARGING,
            allowed.copy(sonusResumed = true) to BackgroundBlock.NOT_IDLE,
            allowed.copy(powerSave = true) to BackgroundBlock.POWER_SAVE,
            allowed.copy(sonusPlaying = true) to BackgroundBlock.PLAYING,
            allowed.copy(musicActive = true) to BackgroundBlock.PLAYING,
            allowed.copy(thermalStatus = DevicePowerReport.THERMAL_STATUS_MODERATE) to BackgroundBlock.THERMAL,
        )
        for ((given, block) in cases) {
            conditions = given
            assertEquals(BackgroundStepOutcome.Blocked(block), step().execute { false })
        }
        conditions = allowed.copy(thermalStatus = 1)
        assertNull(BackgroundGate.blockOf(conditions))
        assertTrue(recognised.isEmpty())
    }

    @Test
    fun stopsWhenAConditionIsLostAndStoresNothing() {
        val run = FakeRecognition(blocking = true)
        val step = step(recognition = { run })
        val thread = Thread {
            run.started.await()
            conditions = allowed.copy(sonusResumed = true)
        }.apply { start() }
        assertEquals(BackgroundStepOutcome.Interrupted(BackgroundStop.CONDITIONS), step.execute { false })
        thread.join()
        assertTrue(run.wasCancelled.get())
        assertFalse(results.has(BackgroundResult.keyOf(songA, plan)))
        // The same song runs again first.
        conditions = allowed
        assertEquals(BackgroundStepOutcome.Stored("a", plan.cooldownMs), step().execute { false })
    }

    @Test
    fun stopsWhenTheSystemStopsTheWork() {
        val run = FakeRecognition(blocking = true)
        val stopped = AtomicBoolean(false)
        val thread = Thread {
            run.started.await()
            stopped.set(true)
        }.apply { start() }
        val outcome = step(recognition = { run }).execute { stopped.get() }
        thread.join()
        assertEquals(BackgroundStepOutcome.Interrupted(BackgroundStop.SYSTEM), outcome)
        assertEquals(BackgroundNext.Retry, BackgroundNext.after(outcome))
        assertFalse(results.has(BackgroundResult.keyOf(songA, plan)))
    }

    @Test
    fun aUsedUpBudgetIsStoredAsATimeLimit() {
        val now = AtomicLong(0)
        val run = FakeRecognition(blocking = true)
        val thread = Thread {
            run.started.await()
            now.set(plan.perSongMs)
        }.apply { start() }
        val outcome = step(recognition = { run }, clock = { now.get() }).execute { false }
        thread.join()
        assertEquals(BackgroundStepOutcome.Stored("a", plan.cooldownAfterTimeLimitMs), outcome)
        assertTrue(resultJson(songA).endsWith("\"status\":\"failed\",\"code\":\"time_limit\"}"))
        assertEquals(BackgroundNext.Chain(plan.cooldownAfterTimeLimitMs), BackgroundNext.after(outcome))
    }

    @Test
    fun theAppCancelsTheRunningSong() {
        val gate = AsrRunGate()
        val run = FakeRecognition(blocking = true)
        val thread = Thread {
            run.started.await()
            // As the channel does for cancelSong, or a plan without the song.
            while (!gate.cancelBackground { it == "a" }) Thread.sleep(1)
        }.apply { start() }
        val outcome = step(recognition = { run }, gate = gate).execute { false }
        thread.join()
        assertEquals(BackgroundStepOutcome.Dropped("a", plan.cooldownMs), outcome)
        assertFalse(results.has(BackgroundResult.keyOf(songA, plan)))
        assertNull(gate.heldBy)
    }

    @Test
    fun yieldsToARunOfTheApp() {
        val gate = AsrRunGate()
        val lease = gate.tryAcquire(AsrRunGate.Owner.FOREGROUND, null) {}!!
        assertEquals(BackgroundStepOutcome.Busy, step(gate = gate).execute { false })
        assertFalse(gate.cancelBackground { true })
        lease.release()
        assertEquals(BackgroundStepOutcome.Stored("a", plan.cooldownMs), step(gate = gate).execute { false })
        assertNull(gate.heldBy)
    }

    @Test
    fun aSongFailureIsStoredForTheAppToRecord() {
        val outcome = step(
            recognition = { FakeRecognition(AsrRunOutcome.Failed(AsrErrorCode.AUDIO_UNDECODABLE, "x")) },
        ).execute { false }
        assertEquals(BackgroundStepOutcome.Stored("a", plan.cooldownMs), outcome)
        assertTrue(resultJson(songA).endsWith("\"code\":\"audio_undecodable\"}"))
    }

    @Test
    fun anEngineOrModelProblemBlamesNoSong() {
        for (code in listOf(
            AsrErrorCode.ENGINE_UNAVAILABLE,
            AsrErrorCode.MODEL_MISSING,
            AsrErrorCode.MODEL_INTEGRITY,
            AsrErrorCode.MODEL_ERROR,
        )) {
            val outcome = step(recognition = { FakeRecognition(AsrRunOutcome.Failed(code, "x")) }).execute { false }
            assertEquals(BackgroundStepOutcome.EngineUnavailable, outcome)
            assertEquals(BackgroundNext.Done, BackgroundNext.after(outcome))
        }
        assertFalse(results.directory.exists() && results.directory.list()!!.isNotEmpty())
    }

    @Test
    fun aCrashIsNotBlamedOnTheSongAndReleasesTheGate() {
        val gate = AsrRunGate()
        val crashing = object : BackgroundRecognition {
            override fun run(): AsrRunOutcome = throw IllegalStateException("boom")

            override fun cancel() = Unit
        }
        val outcome = BackgroundWorkStep(
            plans = { plan },
            results = results,
            conditions = { allowed },
            recognise = { _, _ -> crashing },
            engineLabel = { "e" },
            gate = gate,
            monitorMs = 5,
        ).execute { false }
        assertEquals(BackgroundStepOutcome.EngineUnavailable, outcome)
        assertNull(gate.heldBy)
    }

    @Test
    fun nextStepsKeepTheChainAliveWithoutBackoff() {
        assertEquals(BackgroundNext.Done, BackgroundNext.after(BackgroundStepOutcome.NothingToDo))
        assertEquals(
            BackgroundNext.Chain(BackgroundNext.POLL_MS),
            BackgroundNext.after(BackgroundStepOutcome.Blocked(BackgroundBlock.NOT_IDLE)),
        )
        assertEquals(BackgroundNext.Chain(BackgroundNext.POLL_MS), BackgroundNext.after(BackgroundStepOutcome.Busy))
        assertEquals(
            BackgroundNext.Chain(BackgroundNext.POLL_MS),
            BackgroundNext.after(BackgroundStepOutcome.Interrupted(BackgroundStop.CONDITIONS)),
        )
        assertEquals(BackgroundNext.Chain(7), BackgroundNext.after(BackgroundStepOutcome.Dropped("a", 7)))
    }

    // Owner safeguards (2026-12-24): AutoLyrics off, a removed model, a song
    // taken out of the plan, or a stale plan restored after a reboot never
    // lead to a run or a kept result.

    @Test
    fun autoLyricsTurnedOffMidRunStopsAndKeepsNothing() {
        val current = AtomicReference<BackgroundPlan?>(plan)
        val run = FakeRecognition(blocking = true)
        val thread = Thread {
            run.started.await()
            current.set(null) // stopAll deleted the plan
        }.apply { start() }
        val outcome = step(recognition = { run }, currentPlan = { current.get() }).execute { false }
        thread.join()
        assertTrue(outcome is BackgroundStepOutcome.Dropped)
        assertTrue(run.wasCancelled.get())
        assertFalse(results.has(BackgroundResult.keyOf(songA, plan)))
    }

    @Test
    fun aSongTakenOutOfThePlanOrAChangedModelStopsTheRun() {
        for (next in listOf(
            plan.copy(songs = listOf(songB)),
            plan.copy(model = plan.model!!.copy(sha256 = "e".repeat(64))),
            plan.copy(enabled = false),
        )) {
            val current = AtomicReference(plan)
            val run = FakeRecognition(blocking = true)
            val thread = Thread {
                run.started.await()
                current.set(next)
            }.apply { start() }
            val outcome = step(recognition = { run }, currentPlan = { current.get() }).execute { false }
            thread.join()
            assertEquals(BackgroundStepOutcome.Dropped("a", plan.cooldownMs), outcome)
            assertFalse(results.has(BackgroundResult.keyOf(songA, plan)))
        }
    }

    @Test
    fun turnedOffAsTheEngineFinishesKeepsNothing() {
        var current: BackgroundPlan? = plan
        val finishing = object : BackgroundRecognition {
            override fun run(): AsrRunOutcome {
                current = null
                return AsrRunOutcome.Completed("""{"segments":[]}""")
            }

            override fun cancel() = Unit
        }
        val outcome = BackgroundWorkStep(
            plans = { current },
            results = results,
            conditions = { allowed },
            recognise = { _, _ -> finishing },
            engineLabel = { "e" },
            gate = AsrRunGate(),
            monitorMs = 60_000,
        ).execute { false }
        assertTrue(outcome is BackgroundStepOutcome.Dropped)
        assertFalse(results.directory.exists() && results.directory.list()!!.isNotEmpty())
    }

    @Test
    fun aPlanThatChangedBeforeTheRunStartsRunsNothing() {
        // As a job restored after a reboot that finds AutoLyrics now off:
        // the first read still saw the old plan.
        var reads = 0
        val run = FakeRecognition()
        val outcome = step(
            recognition = { run },
            currentPlan = { if (reads++ == 0) plan else plan.copy(enabled = false) },
        ).execute { false }
        assertEquals(BackgroundStepOutcome.Dropped("a", 0L), outcome)
        assertEquals(1L, run.started.count)
        assertFalse(results.has(BackgroundResult.keyOf(songA, plan)))
    }

    @Test
    fun theNextRunIsScheduledOnlyWhileThePlanIsRunnable() {
        var current: BackgroundPlan? = plan
        var chained = 0
        val step = step(currentPlan = { current })
        assertTrue(step.continueIfPlanned { chained++ })
        current = plan.copy(enabled = false)
        assertFalse(step.continueIfPlanned { chained++ })
        current = null
        assertFalse(step.continueIfPlanned { chained++ })
        assertEquals(1, chained)
    }
}
