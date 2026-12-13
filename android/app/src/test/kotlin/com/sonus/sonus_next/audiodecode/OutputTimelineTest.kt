package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OutputTimelineTest {
    private fun us(frames: Long, rate: Int) = frames * 1_000_000L / rate

    private fun feed(timeline: OutputTimeline, rate: Int, firstFrames: Int, frame: Int, count: Int) {
        timeline.onBuffer(0, firstFrames)
        for (k in 1 until count) timeline.onBuffer(us(k.toLong() * frame, rate), frame)
    }

    @Test
    fun contiguousBuffersHaveNoGaps() {
        val timeline = OutputTimeline(44_100)
        feed(timeline, 44_100, 1152, 1152, 50)
        assertEquals(0, timeline.gaps)
        assertEquals(0L, timeline.leadingTrimUs)
    }

    // Device QA G4 (MP3, 48 kHz): 623-frame first buffer, next at 1152 frames.
    @Test
    fun aShortenedFirstFrameIsAPrimingTrimNotAGap() {
        val timeline = OutputTimeline(48_000)
        feed(timeline, 48_000, 623, 1152, 50)
        assertEquals(0, timeline.gaps)
        assertEquals(0L, timeline.gapUs)
        assertNull(timeline.firstGapBuffer)
        assertEquals(11_020.0, timeline.leadingTrimUs.toDouble(), 30.0)
    }

    // Device QA G6 (47 + 1105) and R6 E-AC-3 (1151 + 385 of 1536).
    @Test
    fun otherObservedTrimsAreRecognised() {
        for ((rate, first, frame) in listOf(Triple(44_100, 47, 1152), Triple(48_000, 1151, 1536))) {
            val timeline = OutputTimeline(rate)
            feed(timeline, rate, first, frame, 10)
            assertEquals(0, timeline.gaps)
            assertEquals(us((frame - first).toLong(), rate).toDouble(), timeline.leadingTrimUs.toDouble(), 30.0)
        }
    }

    // Device QA E6: the trim, then audio really skipped after damage.
    @Test
    fun aLaterGapStillCountsAfterATrim() {
        val rate = 44_100
        val timeline = OutputTimeline(rate)
        timeline.onBuffer(0, 47)
        timeline.onBuffer(us(1152, rate), 1152)
        timeline.onBuffer(us(2304, rate), 1152)
        timeline.onBuffer(us(2304 + 1152 + 5760, rate), 1152)
        assertEquals(1, timeline.gaps)
        assertEquals(3L, timeline.firstGapBuffer)
        assertEquals(us(5760, rate).toDouble(), timeline.gapUs.toDouble(), 30.0)
        assertEquals(us(1105, rate).toDouble(), timeline.leadingTrimUs.toDouble(), 30.0)
    }

    @Test
    fun aLateSecondBufferThatIsNotATrimStillCounts() {
        val rate = 44_100
        val timeline = OutputTimeline(rate)
        timeline.onBuffer(0, 1152)
        timeline.onBuffer(us(1152 + 4096, rate), 1152)
        assertEquals(1, timeline.gaps)
        assertEquals(1L, timeline.firstGapBuffer)
        assertEquals(0L, timeline.leadingTrimUs)

        val short = OutputTimeline(rate)
        short.onBuffer(0, 600)
        short.onBuffer(us(600 + 2000, rate), 1152)
        assertEquals(1, short.gaps)
        assertEquals(0L, short.leadingTrimUs)
    }

    @Test
    fun smallJitterIsNotAGap() {
        val timeline = OutputTimeline(44_100)
        timeline.onBuffer(0, 1152)
        timeline.onBuffer(us(1152, 44_100) + 1_500, 1152)
        assertEquals(0, timeline.gaps)
    }
}
