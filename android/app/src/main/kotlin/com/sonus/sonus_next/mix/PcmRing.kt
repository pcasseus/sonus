package com.sonus.sonus_next.mix

import java.util.concurrent.atomic.AtomicLong

/**
 * App Update 1.7 Audio Lab, F2-1: a single-producer, single-consumer ring
 * of interleaved stereo float frames between one deck and the mixer.
 *
 * - The producer is the deck's playback thread ([DeckPcmIngest]); it
 *   never blocks: [write] takes what fits, which gives ExoPlayer its
 *   back-pressure (`handleBuffer` returns false while the ring is full).
 * - The consumer is the mixer's render thread; [read] takes what is
 *   there and never blocks.
 * - Frame counters only grow, so a frame keeps one index for its whole
 *   life: the deck's position and the mixer's alignment are both
 *   computed from these indices.
 * - [flush] (seek) is requested by the producer and applied by the
 *   consumer at its next read: frames written before the flush are
 *   discarded, frames written after it are kept.
 */
class PcmRing(val capacityFrames: Int) {
    init {
        require(capacityFrames > 0) { "capacityFrames must be positive" }
    }

    private val data = FloatArray(capacityFrames * CHANNELS)
    private val written = AtomicLong(0)
    private val read = AtomicLong(0)

    /** Frames before this index were flushed; the consumer skips them. */
    private val flushedBefore = AtomicLong(0)

    /** Frames written so far (the producer's index). */
    val writtenFrames: Long get() = written.get()

    /** Frames the consumer has taken or skipped so far. */
    val readFrames: Long get() = read.get()

    /** Frames waiting to be read, after any pending flush. */
    val availableFrames: Int
        get() = (written.get() - maxOf(read.get(), flushedBefore.get())).toInt()

    /** Room for the producer, counting a pending flush as already applied. */
    val freeFrames: Int get() = capacityFrames - availableFrames

    /**
     * Writes up to [frames] frames from [src] (interleaved stereo, from
     * [srcOffsetFrames]); returns how many fit.
     */
    fun write(src: FloatArray, srcOffsetFrames: Int, frames: Int): Int {
        val n = minOf(frames, freeFrames)
        if (n <= 0) return 0
        val start = written.get()
        copyIn(src, srcOffsetFrames, start, n)
        written.set(start + n) // publish after the data is in place
        return n
    }

    /** Requests that every frame written so far be discarded. */
    fun flush() {
        flushedBefore.set(written.get())
    }

    /**
     * Reads up to [frames] frames into [dst] (interleaved stereo, from
     * [dstOffsetFrames]); returns how many were read.
     */
    fun read(dst: FloatArray, dstOffsetFrames: Int, frames: Int): Int {
        applyFlush()
        val start = read.get()
        val n = minOf(frames.toLong(), written.get() - start).toInt()
        if (n <= 0) return 0
        copyOut(start, dst, dstOffsetFrames, n)
        // A flush that landed during the copy lets the producer reuse
        // these slots, so the copy may mix old and new frames: drop it.
        if (flushedBefore.get() > start) {
            applyFlush()
            return 0
        }
        read.set(start + n)
        return n
    }

    /** The index the next [read] starts at, after any pending flush. */
    fun nextReadIndex(): Long {
        applyFlush()
        return read.get()
    }

    private fun applyFlush() {
        val flushed = flushedBefore.get()
        if (flushed > read.get()) read.set(flushed)
    }

    private fun copyIn(src: FloatArray, srcOffsetFrames: Int, index: Long, frames: Int) {
        var done = 0
        while (done < frames) {
            val slot = ((index + done) % capacityFrames).toInt()
            val run = minOf(frames - done, capacityFrames - slot)
            System.arraycopy(src, (srcOffsetFrames + done) * CHANNELS, data, slot * CHANNELS, run * CHANNELS)
            done += run
        }
    }

    private fun copyOut(index: Long, dst: FloatArray, dstOffsetFrames: Int, frames: Int) {
        var done = 0
        while (done < frames) {
            val slot = ((index + done) % capacityFrames).toInt()
            val run = minOf(frames - done, capacityFrames - slot)
            System.arraycopy(data, slot * CHANNELS, dst, (dstOffsetFrames + done) * CHANNELS, run * CHANNELS)
            done += run
        }
    }

    companion object {
        /** The mixer bus is always stereo. */
        const val CHANNELS = 2
    }
}
