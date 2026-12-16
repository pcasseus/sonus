package com.sonus.sonus_next.mix

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * App Update 1.7 Audio Lab, F2-1: the shape of a gain ramp.
 *
 * Stored names are permanent keys (they travel in plans and, later, in
 * Audio Edits): `linear`, `equalPower`, `exponential`.
 */
enum class GainCurve(val key: String) {
    /** Straight line between the two gains. */
    LINEAR("linear"),

    /**
     * Quarter-sine weights: a fade-out and a fade-in of the same length
     * sum to constant power for uncorrelated material (cos² + sin² = 1).
     */
    EQUAL_POWER("equalPower"),

    /**
     * Linear in decibels between the two gains (floor -60 dB), which
     * sounds even to the ear for long fades.
     */
    EXPONENTIAL("exponential");

    companion object {
        fun fromKey(key: String?): GainCurve? = entries.firstOrNull { it.key == key }
    }
}

/**
 * One gain ramp on the mixer timeline: from [fromGain] at [startFrame] to
 * [toGain] at [startFrame] + [lengthFrames], evaluated per sample. Before
 * the ramp the gain is [fromGain]; after it, [toGain].
 */
data class GainRamp(
    val startFrame: Long,
    val lengthFrames: Long,
    val fromGain: Float,
    val toGain: Float,
    val curve: GainCurve,
) {
    init {
        require(lengthFrames >= 0) { "lengthFrames must not be negative" }
        require(fromGain >= 0f && toGain >= 0f) { "gains must not be negative" }
    }

    val endFrame: Long get() = startFrame + lengthFrames

    /** The gain at mixer frame [frame]. */
    fun gainAt(frame: Long): Float {
        if (frame <= startFrame) return if (lengthFrames == 0L && frame == startFrame) toGain else fromGain
        if (frame >= endFrame) return toGain
        val t = (frame - startFrame).toDouble() / lengthFrames
        return shape(t).toFloat()
    }

    private fun shape(t: Double): Double = when (curve) {
        GainCurve.LINEAR -> fromGain + (toGain - fromGain) * t
        GainCurve.EQUAL_POWER -> {
            // Weights cos/sin of a quarter turn: exactly fromGain at t=0 and
            // toGain at t=1; a 1->0 ramp is cos, a 0->1 ramp is sin.
            val a = t * PI / 2
            fromGain * cos(a) + toGain * sin(a)
        }
        GainCurve.EXPONENTIAL -> {
            val from = max(fromGain.toDouble(), FLOOR)
            val to = max(toGain.toDouble(), FLOOR)
            val g = from * Math.pow(to / from, t)
            // Land exactly on a true zero at the end, never a residual floor.
            if (t >= 1.0) toGain.toDouble() else min(max(g, 0.0), max(from, to))
        }
    }

    private companion object {
        const val FLOOR = 0.001 // -60 dB
    }
}

/**
 * A deck's gain over the mixer timeline: a resting gain plus ramps that
 * take effect at exact mixer frames. Each ramp governs from its own start
 * until the next ramp starts (the newest plan wins), and every ramp begins
 * at the gain the schedule had at that frame, so there is never a jump.
 * Owned by the render thread; changes arrive as commands (see [MixerBus]).
 */
class GainSchedule(initialGain: Float = 1f) {
    private val ramps = ArrayList<GainRamp>()
    private var resting = initialGain

    /** The gain the schedule settles at once every ramp has finished. */
    val settledGain: Float get() = ramps.lastOrNull()?.toGain ?: resting

    /** Adds [ramp]; ramps starting at or after its start are dropped. */
    fun add(ramp: GainRamp) {
        val from = gainAt(ramp.startFrame)
        ramps.removeAll { it.startFrame >= ramp.startFrame }
        ramps.add(ramp.copy(fromGain = from))
    }

    /**
     * Moves every ramp that starts at or after [fromFrame] [delta] frames
     * later (a deck whose start was held back keeps its opening ramp on
     * its first real frame).
     */
    fun shift(fromFrame: Long, delta: Long) {
        if (delta == 0L) return
        for (i in ramps.indices) {
            val ramp = ramps[i]
            if (ramp.startFrame >= fromFrame) ramps[i] = ramp.copy(startFrame = ramp.startFrame + delta)
        }
    }

    /** Sets the gain immediately and drops all ramps. */
    fun set(gain: Float) {
        ramps.clear()
        resting = gain
    }

    /** The gain at mixer frame [frame]. */
    fun gainAt(frame: Long): Float {
        var governing: GainRamp? = null
        for (ramp in ramps) {
            if (ramp.startFrame > frame) break
            governing = ramp
        }
        return governing?.gainAt(frame) ?: resting
    }

    /**
     * Writes the gain for frames [firstFrame] until [firstFrame] + [count]
     * into [out], then forgets ramps that can no longer govern a frame at
     * or after the block's end.
     */
    fun fill(firstFrame: Long, count: Int, out: FloatArray) {
        for (i in 0 until count) out[i] = gainAt(firstFrame + i)
        val end = firstFrame + count
        while (ramps.isNotEmpty()) {
            val first = ramps[0]
            val superseded = ramps.size >= 2 && ramps[1].startFrame <= end
            val finished = ramps.size == 1 && first.endFrame <= end
            if (!superseded && !finished) break
            resting = first.toGain
            ramps.removeAt(0)
        }
    }

    /** Whether the gain is constant from [firstFrame] for [count] frames. */
    fun isConstant(firstFrame: Long, count: Int): Boolean {
        val end = firstFrame + count
        return ramps.none { it.startFrame < end && it.endFrame > firstFrame } &&
            ramps.none { it.startFrame in (firstFrame + 1) until end }
    }
}
