package com.sonus.sonus_next.mix

import java.nio.ByteBuffer
import java.nio.ByteOrder

/** PCM sample formats a deck can deliver. */
enum class PcmEncoding(val bytesPerSample: Int) { INT16(2), INT24(3), INT32(4), FLOAT(4) }

/**
 * App Update 1.7 Audio Lab, F2-1: the producer side of a deck, without
 * Android types (so it is unit-tested on the JVM). [DeckAudioSink] adapts
 * ExoPlayer's `AudioSink` calls onto it.
 *
 * - Converts 16-bit or float PCM with any channel count to stereo float
 *   (mono is duplicated; more than two channels keep the front pair).
 * - Trims gapless encoder delay at the start of a stream and encoder
 *   padding at its end, as ExoPlayer's own sink does, so continuous albums
 *   stay continuous.
 * - Resamples to the bus rate when the stream's rate differs.
 * - Writes into the deck's [PcmRing]. What does not fit waits in a pending
 *   buffer, and [handleBuffer] then refuses new input (back-pressure).
 * - Maps ring frame indices back to media time ([positionUsAt]) through
 *   segments that restart at each configure, flush and discontinuity.
 */
class DeckPcmIngest(
    private val ring: PcmRing,
    private val busRate: Int,
) {
    private data class Segment(val startIndex: Long, val startUs: Long)

    private var encoding = PcmEncoding.INT16
    private var channels = 2
    private var inRate = busRate
    private var resampler: StreamingResampler? = null

    private var trimStartRemaining = 0
    private var paddingFrames = 0

    // Input-domain stereo frames held back as possible end padding.
    private var hold = FloatArray(0)
    private var holdFrames = 0

    // Bus-rate frames waiting for room in the ring.
    private var pending = FloatArray(0)
    private var pendingFrames = 0
    private var pendingOffset = 0

    private val segments = ArrayDeque<Segment>()
    private var expectedNextUs = Long.MIN_VALUE
    private var configured = false

    @Volatile
    var endOfStreamWritten = false
        private set

    private var endRequested = false

    /** The next producer-side output index (ring written + pending). */
    val producerIndex: Long get() = ring.writtenFrames + (pendingFrames - pendingOffset)

    val isConfigured: Boolean get() = configured

    /**
     * A new format (or a new stream). Trimming applies to the stream that
     * starts here; held padding of the previous stream is dropped.
     */
    fun configure(sampleRate: Int, channelCount: Int, pcmEncoding: PcmEncoding, encoderDelay: Int, encoderPadding: Int) {
        require(sampleRate > 0 && channelCount > 0)
        val rateChanged = sampleRate != inRate || !configured
        encoding = pcmEncoding
        channels = channelCount
        inRate = sampleRate
        if (rateChanged) {
            // A gapless advance to another rate: the old resampler still
            // holds the previous stream's last half-filter of input. Play it
            // (a stream that already ended or was flushed holds nothing).
            if (!endRequested) resampler?.let { releaseTail(it) }
            resampler = if (sampleRate == busRate) null else StreamingResampler(sampleRate, busRate)
        }
        trimStartRemaining = encoderDelay.coerceAtLeast(0)
        paddingFrames = encoderPadding.coerceAtLeast(0)
        holdFrames = 0
        if (hold.size < paddingFrames * 2) hold = FloatArray(paddingFrames * 2)
        endOfStreamWritten = false
        endRequested = false
        configured = true
        expectedNextUs = Long.MIN_VALUE
    }

    /**
     * Takes a buffer of PCM at [presentationTimeUs]. Returns true if the
     * whole buffer was consumed; false (consuming nothing) while earlier
     * output still waits for room in the ring.
     */
    fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long): Boolean {
        check(configured) { "configure first" }
        if (!drainPending()) return false
        if (!buffer.hasRemaining()) return true
        val order = buffer.order()
        buffer.order(ByteOrder.nativeOrder())
        val frames = buffer.remaining() / (encoding.bytesPerSample * channels)
        if (expectedNextUs == Long.MIN_VALUE || kotlin.math.abs(presentationTimeUs - expectedNextUs) > DISCONTINUITY_US) {
            startSegment(presentationTimeUs)
        }
        expectedNextUs = presentationTimeUs + frames * 1_000_000L / inRate
        val stereo = toStereo(buffer, frames)
        buffer.position(buffer.limit())
        buffer.order(order)
        val afterTrim = trimStart(stereo, frames)
        emit(stereo, frames - afterTrim, afterTrim, holdPadding = true)
        drainPending()
        return true
    }

    /** The stream has ended: releases what is held, drops end padding. */
    fun playToEndOfStream() {
        if (!endRequested) {
            endRequested = true
            holdFrames = 0 // that is the encoder padding: never played
            resampler?.let { releaseTail(it) }
        }
        if (drainPending()) endOfStreamWritten = true
    }

    /** Sends what [r] holds back to the ring, as if the stream ended there. */
    private fun releaseTail(r: StreamingResampler) {
        val out = FloatArray(r.maxOutputFrames(0) * 2)
        appendPending(out, r.finish(out))
    }

    /** Whether anything is waiting to reach the ring. */
    fun hasPending(): Boolean = pendingFrames - pendingOffset > 0

    /** Retries writing pending output; true once nothing is pending. */
    fun drainPending(): Boolean {
        val waiting = pendingFrames - pendingOffset
        if (waiting <= 0) return true
        val n = ring.write(pending, pendingOffset, waiting)
        pendingOffset += n
        if (pendingOffset == pendingFrames) {
            pendingFrames = 0
            pendingOffset = 0
            if (endRequested) endOfStreamWritten = true
            return true
        }
        return false
    }

    /** The next buffer starts a new timeline segment (a stream change). */
    fun markDiscontinuity() {
        expectedNextUs = Long.MIN_VALUE
    }

    /** Seek: drops everything not yet played. The next buffer starts anew. */
    fun flush() {
        ring.flush()
        pendingFrames = 0
        pendingOffset = 0
        holdFrames = 0
        resampler?.reset()
        segments.clear()
        expectedNextUs = Long.MIN_VALUE
        endOfStreamWritten = false
        endRequested = false
    }

    /**
     * Media time, in µs, of ring frame [index] (for example the index the
     * mixer will read next), or null before any audio arrived.
     */
    fun positionUsAt(index: Long): Long? {
        var match: Segment? = null
        for (s in segments) {
            if (s.startIndex <= index) match = s else break
        }
        val s = match ?: segments.firstOrNull() ?: return null
        val frames = index - s.startIndex
        return s.startUs + frames * 1_000_000L / busRate
    }

    /** Forgets segments the reader has passed (keeps the current one). */
    fun prune(readIndex: Long) {
        while (segments.size > 1 && segments[1].startIndex <= readIndex) segments.removeFirst()
    }

    private fun startSegment(presentationTimeUs: Long) {
        // Frames still held as possible padding belong to the old segment.
        val index = producerIndex + heldOutputEstimate()
        if (segments.lastOrNull()?.startIndex == index) segments.removeLast()
        segments.addLast(Segment(index, presentationTimeUs))
    }

    /** Output frames the held padding would make if released (approximate). */
    private fun heldOutputEstimate(): Long = holdFrames.toLong() * busRate / inRate

    private fun trimStart(stereo: FloatArray, frames: Int): Int {
        if (trimStartRemaining <= 0) return frames
        val drop = minOf(trimStartRemaining, frames)
        trimStartRemaining -= drop
        // The segment's media time already accounts for the delay (the
        // extractor's timestamps start after it), so only samples drop.
        return frames - drop
    }

    /**
     * Sends [count] frames of [src] (from frame [offset]) towards the ring.
     * With padding to hold, the newest [paddingFrames] are kept back until
     * more audio proves they are not the stream's end.
     */
    private fun emit(src: FloatArray, offset: Int, count: Int, holdPadding: Boolean) {
        if (count <= 0) return
        if (!holdPadding || paddingFrames == 0) {
            output(src, offset, count)
            return
        }
        val total = holdFrames + count
        val release = total - paddingFrames
        if (release > 0) {
            // Release the oldest frames: first from hold, then from src.
            val fromHold = minOf(release, holdFrames)
            if (fromHold > 0) output(hold, 0, fromHold)
            val fromSrc = release - fromHold
            if (fromSrc > 0) output(src, offset, fromSrc)
            // New hold: the rest of hold, then the rest of src.
            val restHold = holdFrames - fromHold
            val newHold = FloatArray(maxOf(hold.size, paddingFrames * 2))
            System.arraycopy(hold, fromHold * 2, newHold, 0, restHold * 2)
            System.arraycopy(src, (offset + fromSrc) * 2, newHold, restHold * 2, (count - fromSrc) * 2)
            hold = newHold
            holdFrames = restHold + count - fromSrc
        } else {
            System.arraycopy(src, offset * 2, hold, holdFrames * 2, count * 2)
            holdFrames = total
        }
    }

    private fun output(src: FloatArray, offset: Int, count: Int) {
        val r = resampler
        if (r == null) {
            appendPending(src, count, offset)
        } else {
            val out = FloatArray(r.maxOutputFrames(count) * 2)
            val n = r.process(src, offset, count, out)
            appendPending(out, n)
        }
    }

    private fun appendPending(src: FloatArray, count: Int, offset: Int = 0) {
        if (count <= 0) return
        val waiting = pendingFrames - pendingOffset
        if (pendingOffset > 0) {
            System.arraycopy(pending, pendingOffset * 2, pending, 0, waiting * 2)
            pendingFrames = waiting
            pendingOffset = 0
        }
        if (pending.size < (pendingFrames + count) * 2) {
            pending = pending.copyOf(maxOf(pending.size * 2, (pendingFrames + count) * 2))
        }
        System.arraycopy(src, offset * 2, pending, pendingFrames * 2, count * 2)
        pendingFrames += count
    }

    private fun toStereo(buffer: ByteBuffer, frames: Int): FloatArray {
        val out = FloatArray(frames * 2)
        val base = buffer.position()
        for (f in 0 until frames) {
            val frameBase = base + f * channels * encoding.bytesPerSample
            val l = readSample(buffer, frameBase)
            val r = if (channels == 1) l else readSample(buffer, frameBase + encoding.bytesPerSample)
            out[f * 2] = l
            out[f * 2 + 1] = r
        }
        return out
    }

    private fun readSample(buffer: ByteBuffer, at: Int): Float = when (encoding) {
        PcmEncoding.INT16 -> buffer.getShort(at) / 32768f
        PcmEncoding.INT24 -> {
            // Little-endian packed 24-bit, sign-extended.
            val v = (buffer.get(at).toInt() and 0xff) or
                ((buffer.get(at + 1).toInt() and 0xff) shl 8) or
                (buffer.get(at + 2).toInt() shl 16)
            v / 8_388_608f
        }
        PcmEncoding.INT32 -> (buffer.getInt(at) / 2_147_483_648.0).toFloat()
        PcmEncoding.FLOAT -> buffer.getFloat(at)
    }

    private companion object {
        /** A gap or overlap this large starts a new timeline segment. */
        const val DISCONTINUITY_US = 200_000L
    }
}
