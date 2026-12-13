package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin

/** F0-2: level measurement and the end-of-stream trace in [AudioDecodeJob]. */
class AudioDecodeJobLevelsTest {
    private class ScriptedSource(
        private val rate: Int,
        private val channels: Int,
        blocks: List<PcmBlock>,
        private val failAfter: Int? = null,
        private val trace: StreamTrace? = null,
    ) : PcmFrameSource {
        private val remaining = blocks.toMutableList()
        private var reads = 0
        var closed = false

        override fun open() = SourceInfo("audio/flac", "c2.android.flac.decoder", rate, channels, null, null)

        override fun read(): PcmBlock? {
            if (failAfter != null && reads++ == failAfter) {
                throw AudioDecodeException(DecodeErrorCode.MALFORMED_STREAM, "broken")
            }
            return if (remaining.isEmpty()) null else remaining.removeAt(0)
        }

        override fun trace() = trace

        override fun close() {
            closed = true
        }
    }

    private class Sink : DecodeEventSink {
        val order = mutableListOf<String>()
        val batches = mutableListOf<LevelBatch>()
        var stats: DecodeStats? = null

        override fun onInfo(jobId: String, info: SourceInfo, targetSampleRate: Int) {
            order.add("info")
        }

        override fun onChunk(jobId: String, index: Int, startFrame: Long, samples: FloatArray) {
            order.add("chunk")
        }

        override fun onLevels(jobId: String, batch: LevelBatch) {
            order.add("levels")
            batches.add(batch)
        }

        override fun onCompleted(jobId: String, stats: DecodeStats) {
            order.add("completed")
            this.stats = stats
        }

        override fun onCancelled(jobId: String, stats: DecodeStats) {
            order.add("cancelled")
            this.stats = stats
        }

        override fun onFailed(jobId: String, code: DecodeErrorCode, message: String) {
            order.add("failed")
        }
    }

    private fun stereoTone(rate: Int, seconds: Double, dbfs: Double, blockFrames: Int = 4096): List<PcmBlock> {
        val frames = (rate * seconds).toInt()
        val amplitude = 10.0.pow(dbfs / 20)
        val blocks = ArrayList<PcmBlock>()
        var frame = 0
        while (frame < frames) {
            val n = minOf(blockFrames, frames - frame)
            val samples = FloatArray(n * 2)
            for (i in 0 until n) {
                val v = (amplitude * sin(2 * PI * 1000.0 * (frame + i) / rate)).toFloat()
                samples[2 * i] = v
                samples[2 * i + 1] = v
            }
            blocks.add(PcmBlock(samples, n, 2, rate))
            frame += n
        }
        return blocks
    }

    private fun run(source: ScriptedSource, measureLevels: Boolean, configure: (AudioDecodeJob) -> Unit = {}): Sink {
        val sink = Sink()
        val job = AudioDecodeJob(
            jobId = "levels-1",
            sourceFactory = { source },
            targetSampleRate = 11025,
            chunkFrames = 11025,
            events = sink,
            measureLevels = measureLevels,
        )
        configure(job)
        job.run()
        return sink
    }

    @Test
    fun levelsAreMeasuredAtTheSourceRateAndBatchedBeforeTheTerminalEvent() {
        val rate = 48000
        val sink = run(ScriptedSource(rate, 2, stereoTone(rate, 2.55, -23.0)), measureLevels = true)
        assertEquals("completed", sink.order.last())
        assertTrue(sink.order.lastIndexOf("levels") < sink.order.indexOf("completed"))
        val segments = sink.batches.flatMap { it.segments }
        assertEquals(26, segments.size) // 25 full segments and one of 50 ms
        assertEquals((0 until 26).toList(), segments.map { it.index })
        assertEquals((rate * 2.55).toLong(), segments.sumOf { it.frames.toLong() })
        assertEquals(listOf(10, 10, 6), sink.batches.map { it.segments.size })
        val batch = sink.batches.first()
        assertEquals(rate, batch.sampleRate)
        assertEquals(2, batch.channels)
        assertEquals(4, batch.oversampling)
        assertTrue(batch.knownLayout)
        val lufs = -0.691 + 10 * log10(segments[10].weightedMeanSquare)
        assertEquals(-23.0, lufs, 0.05)
    }

    @Test
    fun withoutTheOptionNoLevelsAreSent() {
        val sink = run(ScriptedSource(44100, 2, stereoTone(44100, 1.0, -20.0)), measureLevels = false)
        assertTrue(sink.batches.isEmpty())
        assertEquals("completed", sink.order.last())
    }

    @Test
    fun aFailedDecodeSendsNoTrailingPartialSegment() {
        val sink = run(ScriptedSource(44100, 2, stereoTone(44100, 3.0, -20.0), failAfter = 20), measureLevels = true)
        assertEquals("failed", sink.order.last())
        // Only whole batches sent before the failure; no final flush.
        assertTrue(sink.batches.all { it.segments.size == 10 })
    }

    @Test
    fun aCancelledDecodeStopsSendingLevels() {
        lateinit var job: AudioDecodeJob
        val sink = Sink()
        val blocks = stereoTone(44100, 5.0, -20.0)
        val source = object : PcmFrameSource {
            var reads = 0
            override fun open() = SourceInfo("audio/flac", "x", 44100, 2, null, null)
            override fun read(): PcmBlock? {
                if (++reads == 15) job.cancel()
                return blocks.getOrNull(reads - 1)
            }
            override fun close() {}
        }
        job = AudioDecodeJob("c", { source }, 11025, 11025, sink, measureLevels = true)
        job.run()
        assertEquals("cancelled", sink.order.last())
        assertTrue(sink.batches.flatMap { it.segments }.size < 50)
    }

    @Test
    fun theSourceTraceIsReportedWithTheStats() {
        val trace = StreamTrace(10, 0, 900_000, 10, 0, 900_000, 4096, 0, true)
        val sink = run(ScriptedSource(44100, 2, stereoTone(44100, 1.0, -20.0), trace = trace), measureLevels = false)
        assertEquals(trace, sink.stats!!.trace)
    }

    @Test
    fun sourcesWithoutATraceReportNone() {
        val source = object : PcmFrameSource {
            override fun open() = SourceInfo("audio/mpeg", "x", 44100, 1, null, null)
            override fun read(): PcmBlock? = null
            override fun close() {}
        }
        val sink = Sink()
        AudioDecodeJob("n", { source }, 11025, 11025, sink).run()
        assertNotNull(sink.stats)
        assertNull(sink.stats!!.trace)
    }

    @Test
    fun aChannelCountChangeDuringLevelMeasurementFails() {
        val blocks = listOf(
            PcmBlock(FloatArray(2048), 1024, 2, 44100),
            PcmBlock(FloatArray(1024), 1024, 1, 44100),
        )
        val sink = run(ScriptedSource(44100, 2, blocks), measureLevels = true)
        assertEquals("failed", sink.order.last())
    }
}
