package com.sonus.sonus_next.autolyrics

import com.sonus.sonus_next.audiodecode.AudioDecodeException
import com.sonus.sonus_next.audiodecode.DecodeErrorCode
import com.sonus.sonus_next.audiodecode.MonoResampler
import com.sonus.sonus_next.audiodecode.PcmBlock
import com.sonus.sonus_next.audiodecode.PcmFrameSource
import com.sonus.sonus_next.audiodecode.SourceInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.nio.FloatBuffer
import java.security.MessageDigest
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin

class AsrTranscriptionRunTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val events = mutableListOf<String>()

    /** [seconds] of stereo 44.1 kHz sine, in 4096-frame blocks. */
    private inner class FakeSource(
        private val seconds: Double = 1.0,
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
        private val status: Int = AsrEngineResult.OK,
        private val during: (() -> Unit)? = null,
    ) : AsrEngine {
        var calls = 0
        var samples = 0L
        var directBuffer = false
        var closes = 0
        var cancels = 0
        override val label = "fake"

        override fun newCancelSignal() = object : AsrCancelSignal {
            override fun cancel() {
                cancels++
            }

            override fun close() {
                closes++
            }
        }

        override fun transcribe(
            model: AsrModelSpec,
            pcm: FloatBuffer,
            samples: Long,
            options: AsrOptions,
            cancel: AsrCancelSignal,
        ): AsrEngineResult {
            events += "engine"
            calls++
            this.samples = samples
            directBuffer = pcm.isDirect
            during?.invoke()
            return AsrEngineResult(status, if (status == AsrEngineResult.OK) "{\"segments\":[]}" else "reason")
        }
    }

    private fun goodModel(): AsrModelSpec {
        val bytes = "model".toByteArray()
        val file = folder.newFile().apply { writeBytes(bytes) }
        val sha = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        return AsrModelSpec(file.path, bytes.size.toLong(), sha)
    }

    private fun run(
        engine: AsrEngine,
        model: AsrModelSpec = goodModel(),
        source: () -> PcmFrameSource = { FakeSource() },
        maxSeconds: Int = 60,
    ) = AsrTranscriptionRun("job", model, AsrOptions(), engine, AsrModelVerifier(), source, maxSeconds)

    @Test
    fun verifiesTheModelThenDecodesAt16kThenRecognises() {
        val engine = FakeEngine()
        val outcome = run(engine).run()
        assertEquals(AsrRunOutcome.Completed("{\"segments\":[]}"), outcome)
        assertEquals(listOf("open", "close", "engine"), events)
        assertTrue(engine.directBuffer)
        assertTrue("about one second at 16 kHz, got ${engine.samples}", abs(engine.samples - 16000) <= 2)
        assertEquals(1, engine.closes)
    }

    @Test
    fun aModelThatFailsItsChecksumIsNeverLoaded() {
        val engine = FakeEngine()
        val model = goodModel().copy(sha256 = "0".repeat(64))
        val outcome = run(engine, model).run()
        assertEquals(AsrErrorCode.MODEL_INTEGRITY, (outcome as AsrRunOutcome.Failed).code)
        assertEquals(0, engine.calls)
        assertEquals(emptyList<String>(), events)
    }

    @Test
    fun aMissingModelIsReportedAsMissing() {
        val model = AsrModelSpec(folder.root.resolve("none.bin").path, 5, "0".repeat(64))
        val outcome = run(FakeEngine(), model).run()
        assertEquals(AsrErrorCode.MODEL_MISSING, (outcome as AsrRunOutcome.Failed).code)
    }

    @Test
    fun noEngineMeansNothingIsRead() {
        val outcome = run(FakeEngine(isAvailable = false)).run()
        assertEquals(AsrErrorCode.ENGINE_UNAVAILABLE, (outcome as AsrRunOutcome.Failed).code)
        assertEquals(emptyList<String>(), events)
    }

    @Test
    fun cancelledBeforeItStartsReadsNothing() {
        val engine = FakeEngine()
        val run = run(engine)
        run.cancel()
        assertEquals(AsrRunOutcome.Cancelled, run.run())
        assertEquals(0, engine.calls)
        assertFalse("open" in events)
    }

    @Test
    fun aRunCancelledWhileTheEngineWorksReturnsNoTranscript() {
        lateinit var job: AsrTranscriptionRun
        val engine = FakeEngine(during = { job.cancel() })
        job = run(engine)
        // The engine "finished" (status OK), but the run was cancelled first.
        assertEquals(AsrRunOutcome.Cancelled, job.run())
        assertEquals(1, engine.cancels)
        assertEquals(1, engine.closes)
    }

    @Test
    fun theEnginesOwnCancelledStatusIsCancelled() {
        val outcome = run(FakeEngine(status = AsrEngineResult.CANCELLED)).run()
        assertEquals(AsrRunOutcome.Cancelled, outcome)
    }

    @Test
    fun engineStatusesMapToErrorCodes() {
        assertEquals(
            AsrErrorCode.MODEL_ERROR,
            (run(FakeEngine(status = AsrEngineResult.MODEL_ERROR)).run() as AsrRunOutcome.Failed).code,
        )
        assertEquals(
            AsrErrorCode.ENGINE_ERROR,
            (run(FakeEngine(status = AsrEngineResult.ENGINE_ERROR)).run() as AsrRunOutcome.Failed).code,
        )
    }

    @Test
    fun aRecordingOverTheLimitIsRefusedBeforeTheEngine() {
        val engine = FakeEngine()
        val outcome = run(engine, source = { FakeSource(seconds = 3.0) }, maxSeconds = 2).run()
        assertEquals(AsrErrorCode.AUDIO_TOO_LONG, (outcome as AsrRunOutcome.Failed).code)
        assertEquals(0, engine.calls)
        assertTrue("close" in events)
    }

    @Test
    fun anUnreadableFileIsAudioUnavailable() {
        val engine = FakeEngine()
        val error = AudioDecodeException(DecodeErrorCode.NOT_FOUND, "gone")
        val outcome = run(engine, source = { FakeSource(openError = error) }).run()
        assertEquals(AsrErrorCode.AUDIO_UNAVAILABLE, (outcome as AsrRunOutcome.Failed).code)
        assertEquals(0, engine.calls)
    }

    @Test
    fun anEmptyRecordingIsUndecodable() {
        val engine = FakeEngine()
        val outcome = run(engine, source = { FakeSource(seconds = 0.0) }).run()
        assertEquals(AsrErrorCode.AUDIO_UNDECODABLE, (outcome as AsrRunOutcome.Failed).code)
        assertEquals(0, engine.calls)
    }

    @Test
    fun resamplingFrom44100To16000KeepsPitchAndLength() {
        // AL0 report section 8.1: 44.1 -> 16 kHz is 441:160, within the
        // resampler's polyphase limits.
        val inputRate = 44100
        val frames = inputRate * 2
        val tone = FloatArray(frames) { 0.5f * sin(2 * PI * 1000 * it / inputRate).toFloat() }
        val resampler = MonoResampler(inputRate, 16000)
        val out = resampler.process(tone, frames, 1) + resampler.flush()
        assertTrue("length ${out.size}", abs(out.size - 32000) <= 2)
        // Count rising zero crossings in the steady middle second: ~1000.
        var crossings = 0
        for (i in 8001 until 24000) if (out[i - 1] < 0f && out[i] >= 0f) crossings++
        assertTrue("crossings $crossings", crossings in 998..1002)
    }
}
