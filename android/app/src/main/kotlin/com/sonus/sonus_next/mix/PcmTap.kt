package com.sonus.sonus_next.mix

/**
 * Sonus 1.7 audio QA: a read-only tap on the render thread, used only by
 * the QA-only PCM capture (docs/sonus-1.7/SONUS_1_7_AUDIO_CAPTURE_QA.md).
 *
 * Production never has one: [MixerBus.tap] stays null, so a render block
 * costs one field read. An implementation runs on the render thread and
 * must not block, lock or allocate: it copies floats into preallocated
 * memory and counts.
 */
interface PcmTap {
    /** A render block of [frames] frames starts at bus frame [firstFrame]. */
    fun beginBlock(firstFrame: Long, frames: Int)

    /**
     * Deck [deck] took part in the block from frame [offset] for [count]
     * frames. [pcm] (interleaved stereo, from index 0) is its ring audio
     * before EQ and gains: decoded, trimmed and resampled. [got] frames
     * were real audio, read from ring index [readStart]; the rest is
     * silence (an underrun, or the end when [finished]).
     */
    fun deckBlock(deck: Int, offset: Int, count: Int, pcm: FloatArray, got: Int, readStart: Long, finished: Boolean)

    /** The block's final output: after master gain and the limiter. */
    fun endBlock(out: FloatArray, frames: Int)
}

/**
 * Sonus 1.7 audio QA: the capture as the player sees it, for control
 * events (item changes, sink configure/flush, transitions) that are
 * recorded beside the PCM. Null in production (see `PcmCaptureGate`).
 */
interface PcmCaptureHandle {
    /** Records [kind] at the bus frame being rendered now; thread-safe. */
    fun event(kind: String, fields: Map<String, Any?> = emptyMap())

    /** Stops any capture and unregisters the trigger. */
    fun release()
}
