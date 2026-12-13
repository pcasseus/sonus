package com.sonus.sonus_next.audiodecode

import kotlin.math.abs
import kotlin.math.roundToLong

/**
 * Follows the presentation times of a decoder's output buffers and counts
 * the gaps between them: audio the decoder never returned (F0-2 trace).
 *
 * A decoder that trims its priming samples (encoder plus decoder delay)
 * returns a shortened first buffer but stamps it at the frame's own start,
 * so the second buffer looks late by exactly the trimmed amount. Device QA
 * (F0-2-D, Samsung c2.sec MP3 and E-AC-3 decoders) measured this on every
 * such file: first buffer + gap = one whole regular buffer. That pattern is
 * reported as [leadingTrimUs], not as a gap; every other late start still
 * counts, including a later one in the same stream.
 */
internal class OutputTimeline(private val sampleRate: Int) {
    var buffers = 0L
        private set
    var firstOutputFrames = 0
        private set
    var gaps = 0
        private set
    var gapUs = 0L
        private set
    var firstGapBuffer: Long? = null
        private set
    var firstGapUs: Long? = null
        private set
    var leadingTrimUs = 0L
        private set

    private var expectedNextUs: Long? = null

    fun onBuffer(timeUs: Long, frames: Int) {
        val index = buffers++
        if (index == 0L) firstOutputFrames = frames
        expectedNextUs?.let { expected ->
            val gap = timeUs - expected
            if (gap > TIMESTAMP_GAP_TOLERANCE_US) {
                if (index == 1L && isPrimingTrim(gap, frames)) {
                    leadingTrimUs = gap
                } else {
                    if (firstGapBuffer == null) {
                        firstGapBuffer = index
                        firstGapUs = gap
                    }
                    gaps++
                    gapUs += gap
                }
            }
        }
        expectedNextUs = timeUs + frames * 1_000_000L / sampleRate
    }

    private fun isPrimingTrim(gapUs: Long, secondFrames: Int): Boolean {
        if (firstOutputFrames >= secondFrames) return false
        val gapFrames = (gapUs * sampleRate / 1_000_000.0).roundToLong()
        return abs(firstOutputFrames + gapFrames - secondFrames) <= 1
    }

    companion object {
        // A later start than this counts as skipped audio.
        const val TIMESTAMP_GAP_TOLERANCE_US = 2_000L
    }
}
