package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.ceil

class AudioDecodeJobTest {
    /** A scripted decoder: [script] items are blocks, "idle" (empty) or errors. */
    private class FakeSource(
        private val info: SourceInfo = info(),
        private val script: MutableList<Any> = mutableListOf(),
        private val openError: Exception? = null,
        private val closeError: Exception? = null,
        private val readDelayMs: Long = 0,
        private val endless: (() -> PcmBlock)? = null,
    ) : PcmFrameSource {
        var opened = false
        var closeCount = 0
        var reads = 0

        override fun open(): SourceInfo {
            opened = true
            openError?.let { throw it }
            return info
        }

        override fun read(): PcmBlock? {
            check(closeCount == 0) { "read after close" }
            reads++
            if (readDelayMs > 0) Thread.sleep(readDelayMs)
            endless?.let { return it() }
            if (script.isEmpty()) return null
            return when (val next = script.removeAt(0)) {
                is PcmBlock -> next
                is Exception -> throw next
                "idle" -> PcmBlock(FloatArray(0), 0, info.channelCount, info.sampleRate)
                else -> error("bad script item $next")
            }
        }

        override fun close() {
            closeCount++
            closeError?.let { throw it }
        }

        companion object {
            fun info(rate: Int = 44100, channels: Int = 2) =
                SourceInfo("audio/mpeg", "c2.android.mp3.decoder", rate, channels, 2_000_000L, 320_000)
        }
    }

    private class RecordingSink(val source: () -> FakeSource?) : DecodeEventSink {
        val events = mutableListOf<String>()
        val chunks = mutableListOf<Triple<Int, Long, Int>>()
        var stats: DecodeStats? = null
        var failure: DecodeErrorCode? = null
        var closedAtTerminal: Boolean? = null
        var onChunkHook: (Int) -> Unit = {}

        override fun onInfo(jobId: String, info: SourceInfo, targetSampleRate: Int) {
            events.add("info")
        }

        override fun onChunk(jobId: String, index: Int, startFrame: Long, samples: FloatArray) {
            events.add("chunk")
            chunks.add(Triple(index, startFrame, samples.size))
            onChunkHook(index)
        }

        override fun onCompleted(jobId: String, stats: DecodeStats) = terminal("completed", stats)

        override fun onCancelled(jobId: String, stats: DecodeStats) = terminal("cancelled", stats)

        override fun onFailed(jobId: String, code: DecodeErrorCode, message: String) {
            failure = code
            terminal("failed", null)
        }

        private fun terminal(name: String, stats: DecodeStats?) {
            events.add(name)
            this.stats = stats
            closedAtTerminal = source()?.let { it.closeCount > 0 }
        }

        val terminals get() = events.filter { it in setOf("completed", "cancelled", "failed") }
    }

    private fun stereoBlocks(rate: Int, seconds: Double, blockFrames: Int = 1152): MutableList<Any> {
        val frames = (rate * seconds).toInt()
        val tone = TestSignals.sine(440.0, rate, frames)
        val stereo = TestSignals.interleave(tone, tone)
        val blocks = mutableListOf<Any>()
        var frame = 0
        while (frame < frames) {
            val n = minOf(blockFrames, frames - frame)
            blocks.add(PcmBlock(stereo.copyOfRange(frame * 2, (frame + n) * 2), n, 2, rate))
            frame += n
        }
        return blocks
    }

    private fun run(
        source: FakeSource?,
        target: Int = 11025,
        chunkFrames: Int = 11025,
        factory: (() -> PcmFrameSource)? = null,
        configure: (AudioDecodeJob, RecordingSink) -> Unit = { _, _ -> },
    ): Pair<AudioDecodeJob, RecordingSink> {
        val sink = RecordingSink { source }
        val job = AudioDecodeJob(
            jobId = "job-1",
            sourceFactory = factory ?: { source!! },
            targetSampleRate = target,
            chunkFrames = chunkFrames,
            events = sink,
            memoryProbe = { 1000L },
            maxIdleReads = 50,
        )
        configure(job, sink)
        job.run()
        return job to sink
    }

    @Test
    fun completesWithOrderedContiguousChunksAfterClosingTheSource() {
        val source = FakeSource(script = stereoBlocks(44100, 2.0))
        val (_, sink) = run(source)

        assertEquals("info", sink.events.first())
        assertEquals(listOf("completed"), sink.terminals)
        assertEquals("completed", sink.events.last())
        assertEquals(true, sink.closedAtTerminal)
        assertEquals(1, source.closeCount)

        var expectedStart = 0L
        sink.chunks.forEachIndexed { i, (index, start, size) ->
            assertEquals(i, index)
            assertEquals(expectedStart, start)
            expectedStart += size
        }
        val stats = sink.stats!!
        assertEquals(88200L, stats.inputFrames)
        assertEquals(44100, stats.inputSampleRate)
        assertEquals(22050L, stats.outputFrames)
        assertEquals(expectedStart, stats.outputFrames)
        assertEquals(11025, stats.outputSampleRate)
        assertNull(stats.cancelLatencyNanos)
        assertTrue(stats.peakMemoryBytes >= stats.startMemoryBytes)
    }

    @Test
    fun decodes48kStereoTo22050Mono() {
        val source = FakeSource(info = FakeSource.info(rate = 48000), script = stereoBlocks(48000, 1.5, 1024))
        val (_, sink) = run(source, target = 22050, chunkFrames = 4096)
        val stats = sink.stats!!
        assertEquals(72000L, stats.inputFrames)
        assertEquals(ceil(72000.0 * 22050 / 48000).toLong(), stats.outputFrames)
        assertTrue(sink.chunks.dropLast(1).all { it.third == 4096 })
    }

    @Test
    fun anEmptySourceCompletesWithNoChunks() {
        val (_, sink) = run(FakeSource())
        assertEquals(listOf("info", "completed"), sink.events)
        assertEquals(0L, sink.stats!!.outputFrames)
    }

    @Test
    fun idleReadsAreToleratedButAStalledDecoderFails() {
        val script = stereoBlocks(44100, 0.2)
        script.add(1, "idle")
        script.add(0, "idle")
        val (_, ok) = run(FakeSource(script = script))
        assertEquals(listOf("completed"), ok.terminals)

        val stalled = FakeSource(script = MutableList(200) { "idle" })
        val (_, sink) = run(stalled)
        assertEquals(DecodeErrorCode.MALFORMED_STREAM, sink.failure)
        assertEquals(true, sink.closedAtTerminal)
    }

    @Test
    fun cancellingMidStreamStopsBeforeTheNextBlockAndReportsLatency() {
        val source = FakeSource(script = stereoBlocks(44100, 10.0))
        lateinit var job: AudioDecodeJob
        val (_, sink) = run(source, chunkFrames = 2048) { j, s ->
            job = j
            s.onChunkHook = { index -> if (index == 1) job.cancel() }
        }
        assertEquals(listOf("cancelled"), sink.terminals)
        assertEquals(true, sink.closedAtTerminal)
        // Only chunks finished by the block in progress when cancel came.
        assertTrue(sink.chunks.size <= 3)
        assertNotNull(sink.stats!!.cancelLatencyNanos)
        assertTrue(source.reads < 50)
    }

    @Test
    fun cancellingBeforeStartNeverOpensASource() {
        var created = false
        val (_, sink) = run(null, factory = { created = true; FakeSource() }) { job, _ -> job.cancel() }
        assertFalse(created)
        assertEquals(listOf("cancelled"), sink.events)
    }

    @Test
    fun cancellationFromAnotherThreadIsPromptWithSlowReads() {
        // Each read takes 5 ms, standing in for one decoder buffer.
        val source = FakeSource(endless = {
            PcmBlock(FloatArray(2304), 1152, 2, 44100)
        }, readDelayMs = 5)
        val sink = RecordingSink { source }
        val started = CountDownLatch(1)
        sink.onChunkHook = { started.countDown() }
        val job = AudioDecodeJob("job-2", { source }, 11025, 1024, sink, maxIdleReads = 10)
        val thread = Thread(job)
        thread.start()
        assertTrue(started.await(5, TimeUnit.SECONDS))
        job.cancel()
        thread.join(5000)
        assertFalse(thread.isAlive)
        assertEquals(listOf("cancelled"), sink.terminals)
        val latencyMs = sink.stats!!.cancelLatencyNanos!! / 1_000_000.0
        assertTrue("latency $latencyMs ms", latencyMs < 100.0)
        assertEquals(1, source.closeCount)
    }

    @Test
    fun structuredOpenErrorsAreReportedAndTheSourceIsClosed() {
        for (code in listOf(
            DecodeErrorCode.NOT_FOUND,
            DecodeErrorCode.PERMISSION_DENIED,
            DecodeErrorCode.UNREADABLE,
            DecodeErrorCode.NO_AUDIO_TRACK,
            DecodeErrorCode.UNSUPPORTED_FORMAT,
        )) {
            val source = FakeSource(openError = AudioDecodeException(code, "x"))
            val (_, sink) = run(source)
            assertEquals(listOf("failed"), sink.events)
            assertEquals(code, sink.failure)
            assertEquals(1, source.closeCount)
        }
    }

    @Test
    fun aFailingFactoryIsReportedWithoutAnythingToClose() {
        val (_, sink) = run(null, factory = { throw AudioDecodeException(DecodeErrorCode.INVALID_ARGUMENT, "bad") })
        assertEquals(listOf("failed"), sink.events)
        assertEquals(DecodeErrorCode.INVALID_ARGUMENT, sink.failure)
    }

    @Test
    fun aMalformedStreamMidwayFailsAfterEarlierChunksAndCloses() {
        val script = stereoBlocks(44100, 2.0)
        script.add(40, AudioDecodeException(DecodeErrorCode.MALFORMED_STREAM, "corrupt frame"))
        val source = FakeSource(script = script)
        val (_, sink) = run(source, chunkFrames = 1024)
        assertTrue(sink.chunks.isNotEmpty())
        assertEquals(DecodeErrorCode.MALFORMED_STREAM, sink.failure)
        assertEquals(listOf("failed"), sink.terminals)
        assertEquals(true, sink.closedAtTerminal)
    }

    @Test
    fun unexpectedExceptionsBecomeInternalErrors() {
        val source = FakeSource(script = mutableListOf(IllegalStateException("boom")))
        val (_, sink) = run(source)
        assertEquals(DecodeErrorCode.INTERNAL, sink.failure)
        assertEquals(1, source.closeCount)
    }

    @Test
    fun aFailingCloseDoesNotChangeTheOutcome() {
        val source = FakeSource(script = stereoBlocks(44100, 0.5), closeError = RuntimeException("close"))
        val (_, sink) = run(source)
        assertEquals(listOf("completed"), sink.terminals)
    }

    @Test
    fun sourceInfoWithoutChannelsIsMalformed() {
        val source = FakeSource(info = FakeSource.info(channels = 0))
        val (_, sink) = run(source)
        assertEquals(listOf("failed"), sink.events)
        assertEquals(DecodeErrorCode.MALFORMED_STREAM, sink.failure)
        assertEquals(1, source.closeCount)
    }

    @Test
    fun theFirstOutputMayRevealTheRealRateButLaterChangesFail() {
        // HE-AAC: the container says 22050 Hz, the decoder outputs 44100 Hz.
        val revealed = FakeSource(info = FakeSource.info(rate = 22050), script = stereoBlocks(44100, 1.0))
        val (_, ok) = run(revealed)
        assertEquals(listOf("completed"), ok.terminals)
        assertEquals(44100, ok.stats!!.inputSampleRate)
        assertEquals(11025L, ok.stats!!.outputFrames)

        val script = stereoBlocks(44100, 0.5)
        script.addAll(stereoBlocks(48000, 0.5))
        val (_, changed) = run(FakeSource(script = script))
        assertEquals(DecodeErrorCode.MALFORMED_STREAM, changed.failure)
    }

    @Test
    fun everyPathEndsWithExactlyOneTerminalEvent() {
        val cases = listOf(
            FakeSource(script = stereoBlocks(44100, 0.3)),
            FakeSource(openError = AudioDecodeException(DecodeErrorCode.NOT_FOUND, "x")),
            FakeSource(script = mutableListOf(RuntimeException("x"))),
            FakeSource(script = MutableList(100) { "idle" }),
        )
        for (source in cases) {
            val (_, sink) = run(source)
            assertEquals(1, sink.terminals.size)
            assertEquals(sink.terminals.single(), sink.events.last())
        }
    }
}
