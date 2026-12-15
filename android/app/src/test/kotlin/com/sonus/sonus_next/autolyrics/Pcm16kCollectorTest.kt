package com.sonus.sonus_next.autolyrics

import com.sonus.sonus_next.audiodecode.DecodeErrorCode
import com.sonus.sonus_next.audiodecode.DecodeStats
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class Pcm16kCollectorTest {
    private val stats = DecodeStats(0, 0, 0, 16000, 0, 0, 0, null)

    @Test
    fun collectsChunksInOrderIntoADirectBuffer() {
        val collector = Pcm16kCollector(maxSamples = 100, onOverflow = {}, initialSamples = 3)
        collector.onChunk("j", 0, 0, floatArrayOf(1f, 2f))
        collector.onChunk("j", 1, 2, floatArrayOf(3f, 4f, 5f))
        collector.onCompleted("j", stats)
        assertEquals(Pcm16kCollector.Outcome.Completed, collector.outcome)
        assertEquals(5L, collector.samples)
        val pcm = collector.pcm()
        assertTrue(pcm.isDirect)
        assertEquals(5, pcm.remaining())
        assertEquals(listOf(1f, 2f, 3f, 4f, 5f), List(5) { pcm.get(it) })
    }

    @Test
    fun aRecordingOverTheLimitIsTooLongAndAsksOnceToStop() {
        var overflows = 0
        val collector = Pcm16kCollector(maxSamples = 4, onOverflow = { overflows++ })
        collector.onChunk("j", 0, 0, floatArrayOf(1f, 2f, 3f))
        collector.onChunk("j", 1, 3, floatArrayOf(4f, 5f))
        collector.onChunk("j", 2, 5, floatArrayOf(6f))
        collector.onCancelled("j", stats)
        assertEquals(1, overflows)
        assertEquals(Pcm16kCollector.Outcome.TooLong, collector.outcome)
    }

    @Test
    fun reportsCancellationAndDecodeFailures() {
        val cancelled = Pcm16kCollector(10, {})
        cancelled.onCancelled("j", stats)
        assertEquals(Pcm16kCollector.Outcome.Cancelled, cancelled.outcome)

        val failed = Pcm16kCollector(10, {})
        failed.onFailed("j", DecodeErrorCode.NOT_FOUND, "gone")
        assertEquals(Pcm16kCollector.Outcome.Failed(DecodeErrorCode.NOT_FOUND, "gone"), failed.outcome)
    }
}
