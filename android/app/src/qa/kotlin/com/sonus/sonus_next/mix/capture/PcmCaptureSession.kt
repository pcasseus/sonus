package com.sonus.sonus_next.mix.capture

import com.sonus.sonus_next.mix.PcmTap
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicInteger

/** One control-thread event, at the bus frame being rendered when it happened. */
data class CaptureEvent(
    val kind: String,
    val busFrame: Long,
    val uptimeNanos: Long,
    val fields: Map<String, Any?>,
)

/**
 * Sonus 1.7 audio QA: one bounded PCM capture, the render-thread side.
 *
 * Per render block it keeps, on the bus timeline, the final output (after
 * master gain and limiter) and each deck's ring audio (before EQ and
 * gains), interleaved as `out.L, out.R, deck0.L, deck0.R, deck1.L, ...`,
 * plus a block record (bus frame, wall clock, and per deck the ring index
 * read, frames got and state). The render thread only copies floats into
 * preallocated memory and bumps counters: a block that does not fit in
 * the rings is dropped and counted, never waited for. The writer thread
 * drains with [drain].
 *
 * Bounded: at most [maxFrames] bus frames are taken, then the session
 * stops accepting by itself.
 */
class PcmCaptureSession(
    val sampleRate: Int,
    val deckCount: Int,
    val maxFrames: Long,
    ringFrames: Int = sampleRate * 2,
    val maxBlockFrames: Int = 8192,
    recordCapacity: Int = 4096,
    private val maxEvents: Int = 20_000,
    private val nanoTime: () -> Long = System::nanoTime,
) : PcmTap {
    init {
        require(sampleRate > 0 && deckCount in 1..4 && maxFrames > 0) { "capture parameters" }
    }

    val channels = 2 + 2 * deckCount
    val recordLength = BLOCK_FIELDS + deckCount * DECK_FIELDS

    private val audio = FloatSpscRing(ringFrames * channels)
    private val records = LongSpscRing(recordCapacity * recordLength)

    // Render thread only.
    private val staging = FloatArray(maxBlockFrames * channels)
    private val record = LongArray(recordLength)
    private var blockOpen = false

    // Writer thread only.
    private val drainRecord = LongArray(recordLength)
    private val drainPcm = FloatArray(maxBlockFrames * channels)

    private val events = ConcurrentLinkedQueue<CaptureEvent>()
    private val eventCount = AtomicInteger(0)

    /** False once stopped: no further block or event is taken. */
    @Volatile
    var accepting = true
        private set

    /** Bus frames the capture has passed (captured or dropped). */
    @Volatile
    var consumedFrames = 0L
        private set

    @Volatile
    var droppedBlocks = 0
        private set

    @Volatile
    var droppedFrames = 0L
        private set

    @Volatile
    var oversizeBlocks = 0
        private set

    val droppedEvents: Int get() = maxOf(0, eventCount.get() - maxEvents)

    val limitReached: Boolean get() = consumedFrames >= maxFrames

    fun stop() {
        accepting = false
    }

    // ---- Render thread ----------------------------------------------------------

    override fun beginBlock(firstFrame: Long, frames: Int) {
        blockOpen = false
        if (!accepting || consumedFrames >= maxFrames) return
        if (frames > maxBlockFrames) {
            oversizeBlocks++
            droppedBlocks++
            val n = minOf(frames.toLong(), maxFrames - consumedFrames)
            droppedFrames += n
            consumedFrames += n
            return
        }
        java.util.Arrays.fill(staging, 0, frames * channels, 0f)
        java.util.Arrays.fill(record, 0L)
        record[F_BUS_FRAME] = firstFrame
        record[F_FRAMES] = frames.toLong()
        record[F_NANOS] = nanoTime()
        for (d in 0 until deckCount) record[BLOCK_FIELDS + d * DECK_FIELDS + D_READ_START] = -1
        blockOpen = true
    }

    override fun deckBlock(deck: Int, offset: Int, count: Int, pcm: FloatArray, got: Int, readStart: Long, finished: Boolean) {
        if (!blockOpen || deck !in 0 until deckCount) return
        val channel = 2 + deck * 2
        for (n in 0 until count) {
            val dst = (offset + n) * channels + channel
            staging[dst] = pcm[n * 2]
            staging[dst + 1] = pcm[n * 2 + 1]
        }
        val base = BLOCK_FIELDS + deck * DECK_FIELDS
        record[base + D_OFFSET] = offset.toLong()
        record[base + D_COUNT] = count.toLong()
        record[base + D_GOT] = got.toLong()
        record[base + D_READ_START] = readStart
        record[base + D_STATE] = when {
            got >= count -> STATE_PLAYING
            finished -> STATE_FINISHED
            else -> STATE_UNDERRUN
        }
    }

    override fun endBlock(out: FloatArray, frames: Int) {
        if (!blockOpen) return
        blockOpen = false
        for (n in 0 until frames) {
            staging[n * channels] = out[n * 2]
            staging[n * channels + 1] = out[n * 2 + 1]
        }
        val n = minOf(frames.toLong(), maxFrames - consumedFrames).toInt()
        record[F_FRAMES] = n.toLong()
        if (audio.free() >= n * channels && records.free() >= recordLength) {
            audio.write(staging, n * channels)
            records.write(record, recordLength)
        } else {
            droppedBlocks++
            droppedFrames += n
        }
        consumedFrames += n
    }

    // ---- Control threads --------------------------------------------------------

    /** Records a control event; thread-safe, bounded. */
    fun event(kind: String, busFrame: Long, fields: Map<String, Any?>) {
        if (!accepting) return
        if (eventCount.incrementAndGet() > maxEvents) return
        events.add(CaptureEvent(kind, busFrame, nanoTime(), fields))
    }

    // ---- Writer thread ----------------------------------------------------------

    /** Events recorded so far, oldest first (writer thread). */
    fun pollEvent(): CaptureEvent? = events.poll()

    /**
     * Hands every complete block to [sink] (record, then its interleaved
     * frames in a buffer reused between calls); returns how many.
     */
    fun drain(sink: (record: LongArray, pcm: FloatArray, frames: Int) -> Unit): Int {
        var blocks = 0
        while (records.available() >= recordLength) {
            records.read(drainRecord, recordLength)
            val frames = drainRecord[F_FRAMES].toInt()
            val got = audio.read(drainPcm, frames * channels)
            check(got == frames * channels) { "capture rings out of step" }
            sink(drainRecord, drainPcm, frames)
            blocks++
        }
        return blocks
    }

    companion object {
        const val F_BUS_FRAME = 0
        const val F_FRAMES = 1
        const val F_NANOS = 2
        const val BLOCK_FIELDS = 3

        const val D_OFFSET = 0
        const val D_COUNT = 1
        const val D_GOT = 2
        const val D_READ_START = 3
        const val D_STATE = 4
        const val DECK_FIELDS = 5

        /** The deck did not take part in the block. */
        const val STATE_IDLE = 0L
        const val STATE_PLAYING = 1L

        /** The deck's ring ran dry while it should have played. */
        const val STATE_UNDERRUN = 2L

        /** The deck's stream ended in this block. */
        const val STATE_FINISHED = 3L
    }
}
