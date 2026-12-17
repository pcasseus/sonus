package com.sonus.sonus_next.beattracker

import java.nio.FloatBuffer

/** Beats and downbeats of one recording, in seconds from its start. */
data class TrackedBeats(val beats: DoubleArray, val downbeats: DoubleArray, val frames: Int)

/** What the native tracker returned. */
sealed class BeatEngineResult {
    data class Ok(val beats: TrackedBeats) : BeatEngineResult()

    object Cancelled : BeatEngineResult()

    object BadWeights : BeatEngineResult()

    object Failed : BeatEngineResult()
}

/** A cancel flag the native tracker polls between chunks. */
interface BeatCancelSignal : AutoCloseable {
    fun cancel()

    override fun close()
}

/** The tracker behind [BeatTrackingRun]; [BeatTrackerNative] on the device. */
interface BeatTrackerEngine {
    val isAvailable: Boolean

    fun newCancelSignal(): BeatCancelSignal

    /** [pcm]: direct, mono at [BeatTrackingRun.SAMPLE_RATE], from 0 to [samples]. */
    fun track(weightsPath: String, pcm: FloatBuffer, samples: Long, threads: Int, cancel: BeatCancelSignal): BeatEngineResult
}

/**
 * Sonus 1.7 Fusion: the beat tracker in libsonus_asr.so (src/main/cpp/beat_tracker,
 * a ggml port of Beat This!). Absent on ABIs the library is not built for.
 */
object BeatTrackerNative : BeatTrackerEngine {
    private val loaded: Boolean by lazy {
        try {
            System.loadLibrary("sonus_asr")
            true
        } catch (error: UnsatisfiedLinkError) {
            false
        } catch (error: SecurityException) {
            false
        }
    }

    override val isAvailable: Boolean get() = loaded

    override fun newCancelSignal(): BeatCancelSignal {
        check(loaded) { "The beat tracker is not available." }
        return NativeCancelSignal(nativeNewCancelFlag())
    }

    override fun track(
        weightsPath: String,
        pcm: FloatBuffer,
        samples: Long,
        threads: Int,
        cancel: BeatCancelSignal,
    ): BeatEngineResult {
        require(pcm.isDirect) { "The PCM buffer must be direct." }
        require(cancel is NativeCancelSignal) { "The cancel signal must come from newCancelSignal()." }
        val out = nativeTrack(weightsPath, pcm, samples, threads, cancel.flag) ?: return BeatEngineResult.Failed
        return decode(out)
    }

    /** See beat_tracker_jni.cpp: [status, frames, beats, downbeats, times...]. */
    internal fun decode(out: DoubleArray): BeatEngineResult {
        if (out.size < 4) return BeatEngineResult.Failed
        return when (out[0].toInt()) {
            0 -> {
                val beats = out[2].toInt()
                val downbeats = out[3].toInt()
                if (beats < 0 || downbeats < 0 || out.size != 4 + beats + downbeats) return BeatEngineResult.Failed
                BeatEngineResult.Ok(
                    TrackedBeats(
                        beats = out.copyOfRange(4, 4 + beats),
                        downbeats = out.copyOfRange(4 + beats, 4 + beats + downbeats),
                        frames = out[1].toInt(),
                    ),
                )
            }
            1 -> BeatEngineResult.Cancelled
            2 -> BeatEngineResult.BadWeights
            else -> BeatEngineResult.Failed
        }
    }

    /** A native cancel flag; freed once, after the tracker has returned. */
    private class NativeCancelSignal(val flag: Long) : BeatCancelSignal {
        private var open = true

        @Synchronized
        override fun cancel() {
            if (open) nativeCancel(flag)
        }

        @Synchronized
        override fun close() {
            if (!open) return
            open = false
            nativeFreeCancelFlag(flag)
        }
    }

    private external fun nativeNewCancelFlag(): Long

    private external fun nativeCancel(flag: Long)

    private external fun nativeFreeCancelFlag(flag: Long)

    private external fun nativeTrack(
        weightsPath: String,
        pcm: FloatBuffer,
        samples: Long,
        threads: Int,
        cancelFlag: Long,
    ): DoubleArray?
}
