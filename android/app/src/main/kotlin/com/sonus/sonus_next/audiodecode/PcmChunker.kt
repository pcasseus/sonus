package com.sonus.sonus_next.audiodecode

/**
 * Groups mono output into fixed-size chunks with consecutive indices and
 * contiguous start frames. Only the last chunk may be shorter.
 */
class PcmChunker(
    private val chunkFrames: Int,
    private val emit: (index: Int, startFrame: Long, samples: FloatArray) -> Unit,
) {
    init {
        require(chunkFrames > 0) { "chunkFrames must be positive" }
    }

    private val pending = FloatArray(chunkFrames)
    private var fill = 0
    private var nextIndex = 0
    private var emittedFrames = 0L
    private var finished = false

    val chunkCount: Int get() = nextIndex
    val totalFrames: Long get() = emittedFrames + fill

    fun add(samples: FloatArray) {
        check(!finished) { "add after finish" }
        var offset = 0
        while (offset < samples.size) {
            val take = minOf(chunkFrames - fill, samples.size - offset)
            System.arraycopy(samples, offset, pending, fill, take)
            fill += take
            offset += take
            if (fill == chunkFrames) emitPending()
        }
    }

    fun finish() {
        check(!finished) { "finish twice" }
        finished = true
        if (fill > 0) emitPending()
    }

    private fun emitPending() {
        val chunk = pending.copyOf(fill)
        emit(nextIndex, emittedFrames, chunk)
        nextIndex++
        emittedFrames += fill
        fill = 0
    }
}
