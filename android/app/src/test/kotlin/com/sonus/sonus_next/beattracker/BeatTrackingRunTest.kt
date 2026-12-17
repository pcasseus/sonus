package com.sonus.sonus_next.beattracker

import com.sonus.sonus_next.audiodecode.AudioDecodeException
import com.sonus.sonus_next.audiodecode.DecodeErrorCode
import com.sonus.sonus_next.audiodecode.PcmBlock
import com.sonus.sonus_next.audiodecode.PcmFrameSource
import com.sonus.sonus_next.audiodecode.SourceInfo
import com.sonus.sonus_next.autolyrics.AsrModelSpec
import com.sonus.sonus_next.autolyrics.AsrModelVerifier
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.nio.FloatBuffer
import java.security.MessageDigest
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

class BeatTrackingRunTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val events = mutableListOf<String>()

    /** [seconds] of stereo 44.1 kHz sine, in 4096-frame blocks. */
    private inner class FakeSource(
        seconds: Double = 1.0,
        private val openError: AudioDecodeException? = null,
    ) : PcmFrameSource {
        private var frames = (seconds * 44100).toInt()
        private var t = 0

        override fun open(): SourceInfo {
            events += "open"
            openError?.let { throw it }
            return SourceInfo("audio/mpeg", null, 44100, 2, null, null)
        }

        override fun read(): PcmBlock? {
            if (frames == 0) return null
            val n = minOf(4096, frames)
            frames -= n
            val samples = FloatArray(n * 2) { i -> 0.5f * sin(2 * PI * 440 * (t + i / 2) / 44100).toFloat() }
            t += n
            return PcmBlock(samples, n, 2, 44100)
        }

        override fun close() {
            events += "close"
        }
    }

    private inner class FakeEngine(
        override val isAvailable: Boolean = true,
        private val result: BeatEngineResult = BeatEngineResult.Ok(
            TrackedBeats(doubleArrayOf(0.5, 1.0), doubleArrayOf(0.5), 51),
        ),
        private val during: (() -> Unit)? = null,
    ) : BeatTrackerEngine {
        var samples = 0L
        var directBuffer = false
        var closes = 0
        var cancels = 0

        override fun newCancelSignal() = object : BeatCancelSignal {
            override fun cancel() {
                cancels++
            }

            override fun close() {
                closes++
            }
        }

        override fun track(
            weightsPath: String,
            pcm: FloatBuffer,
            samples: Long,
            threads: Int,
            cancel: BeatCancelSignal,
        ): BeatEngineResult {
            events += "engine"
            this.samples = samples
            directBuffer = pcm.isDirect
            during?.invoke()
            return result
        }
    }

    private fun goodWeights(): AsrModelSpec {
        val bytes = "weights".toByteArray()
        val file = folder.newFile().apply { writeBytes(bytes) }
        val sha = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        return AsrModelSpec(file.path, bytes.size.toLong(), sha)
    }

    private fun run(
        engine: BeatTrackerEngine,
        weights: AsrModelSpec = goodWeights(),
        source: () -> PcmFrameSource = { FakeSource() },
        maxSeconds: Int = 60,
    ) = BeatTrackingRun("job", weights, 1, engine, AsrModelVerifier(), source, maxSeconds)

    @Test
    fun verifiesTheWeightsThenDecodesAt22kThenTracks() {
        val engine = FakeEngine()
        val outcome = run(engine).run()
        assertTrue(outcome is BeatTrackingOutcome.Completed)
        val beats = (outcome as BeatTrackingOutcome.Completed).beats
        assertArrayEquals(doubleArrayOf(0.5, 1.0), beats.beats, 0.0)
        assertArrayEquals(doubleArrayOf(0.5), beats.downbeats, 0.0)
        assertEquals(listOf("open", "close", "engine"), events)
        assertTrue("about one second at 22.05 kHz, got ${engine.samples}", abs(engine.samples - 22050) <= 2)
        assertTrue(engine.directBuffer)
        assertEquals(1, engine.closes)
    }

    @Test
    fun weightsThatDoNotMatchAreNeverLoaded() {
        val engine = FakeEngine()
        val wrong = goodWeights().copy(sha256 = "0".repeat(64))
        val outcome = run(engine, weights = wrong).run() as BeatTrackingOutcome.Failed
        assertEquals(BeatTrackingError.WEIGHTS_INTEGRITY, outcome.error)
        assertTrue(events.isEmpty())
    }

    @Test
    fun missingWeightsAndNoEngineFailBeforeDecoding() {
        val missing = run(FakeEngine(), weights = AsrModelSpec(folder.root.path + "/none", 1, "0".repeat(64))).run()
        assertEquals(BeatTrackingError.WEIGHTS_MISSING, (missing as BeatTrackingOutcome.Failed).error)
        val unavailable = run(FakeEngine(isAvailable = false)).run()
        assertEquals(BeatTrackingError.ENGINE_UNAVAILABLE, (unavailable as BeatTrackingOutcome.Failed).error)
        assertTrue(events.isEmpty())
    }

    @Test
    fun tooLongAudioIsRefusedBeforeTracking() {
        val engine = FakeEngine()
        val outcome = run(engine, source = { FakeSource(seconds = 3.0) }, maxSeconds = 1).run()
        assertEquals(BeatTrackingError.AUDIO_TOO_LONG, (outcome as BeatTrackingOutcome.Failed).error)
        assertTrue("engine" !in events)
    }

    @Test
    fun undecodableAudioFails() {
        val outcome = run(
            FakeEngine(),
            source = { FakeSource(openError = AudioDecodeException(DecodeErrorCode.UNSUPPORTED_FORMAT, "no")) },
        ).run()
        assertEquals(BeatTrackingError.AUDIO_UNDECODABLE, (outcome as BeatTrackingOutcome.Failed).error)
    }

    @Test
    fun cancellingDuringTrackingReturnsNoBeats() {
        lateinit var tracking: BeatTrackingRun
        val engine = FakeEngine(during = { tracking.cancel() })
        tracking = run(engine)
        assertEquals(BeatTrackingOutcome.Cancelled, tracking.run())
        assertEquals(1, engine.cancels)
        assertEquals(1, engine.closes)
    }

    @Test
    fun cancelledBeforeStartingDoesNothing() {
        val tracking = run(FakeEngine())
        tracking.cancel()
        assertEquals(BeatTrackingOutcome.Cancelled, tracking.run())
        assertTrue(events.isEmpty())
    }

    @Test
    fun engineResultsMapToOutcomes() {
        val bad = run(FakeEngine(result = BeatEngineResult.BadWeights)).run()
        assertEquals(BeatTrackingError.WEIGHTS_INTEGRITY, (bad as BeatTrackingOutcome.Failed).error)
        val failed = run(FakeEngine(result = BeatEngineResult.Failed)).run()
        assertEquals(BeatTrackingError.ENGINE_ERROR, (failed as BeatTrackingOutcome.Failed).error)
    }

    @Test
    fun nativeResultLayoutIsDecodedStrictly() {
        val ok = BeatTrackerNative.decode(doubleArrayOf(0.0, 100.0, 2.0, 1.0, 0.5, 1.0, 0.5))
        assertTrue(ok is BeatEngineResult.Ok)
        assertEquals(100, (ok as BeatEngineResult.Ok).beats.frames)
        assertEquals(BeatEngineResult.Failed, BeatTrackerNative.decode(doubleArrayOf(0.0, 100.0, 3.0, 1.0, 0.5)))
        assertEquals(BeatEngineResult.Cancelled, BeatTrackerNative.decode(doubleArrayOf(1.0, 0.0, 0.0, 0.0)))
        assertEquals(BeatEngineResult.BadWeights, BeatTrackerNative.decode(doubleArrayOf(2.0, 0.0, 0.0, 0.0)))
        assertEquals(BeatEngineResult.Failed, BeatTrackerNative.decode(doubleArrayOf(0.0)))
    }
}
