package com.sonus.sonus_next.mix

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Process
import android.os.Debug

/** Where the mixer's stereo float frames go. */
interface MixOutput {
    val sampleRate: Int

    /** Writes [frames] frames, blocking until they are queued. */
    fun write(buf: FloatArray, frames: Int)

    fun play()
    fun pause()

    /** Drops what was written but not yet heard. Only while paused. */
    fun flush() = Unit

    /** Frames written but not yet heard. */
    fun latencyFrames(): Long

    /** Output underruns reported by the platform since creation. */
    fun underrunCount(): Int

    fun release()
}

/**
 * App Update 1.7 Audio Lab, F2-1: the one AudioTrack the engine plays
 * through (32-bit float, stereo, music attributes). Its buffer is the
 * platform minimum × [bufferMultiplier] (default 4, about 80–100 ms on
 * current phones): the "normal buffer size" the F2 exit criteria refer to.
 */
class AudioTrackOutput(
    override val sampleRate: Int,
    bufferMultiplier: Int = 4,
) : MixOutput {
    val bufferFrames: Int
    private val track: AudioTrack
    private var framesWritten = 0L

    init {
        val minBytes = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_STEREO,
            AudioFormat.ENCODING_PCM_FLOAT,
        )
        val bytes = maxOf(minBytes, 1) * bufferMultiplier
        bufferFrames = bytes / 8
        track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                    .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .build(),
            )
            .setBufferSizeInBytes(bytes)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
    }

    override fun write(buf: FloatArray, frames: Int) {
        var done = 0
        while (done < frames * 2) {
            val n = track.write(buf, done, frames * 2 - done, AudioTrack.WRITE_BLOCKING)
            if (n < 0) throw IllegalStateException("AudioTrack.write failed: $n")
            if (n == 0) break // paused or stopped
            done += n
        }
        framesWritten += done / 2
    }

    override fun play() = track.play()

    override fun pause() = track.pause()

    override fun flush() {
        track.flush()
        // The playback head restarts from zero after a flush.
        framesWritten = 0
    }

    override fun latencyFrames(): Long {
        val head = track.playbackHeadPosition.toLong() and 0xffffffffL
        return (framesWritten - head).coerceAtLeast(0)
    }

    override fun underrunCount(): Int = if (Build.VERSION.SDK_INT >= 24) track.underrunCount else 0

    override fun release() = track.release()

    companion object {
        /** The device's native output rate, else 48 kHz. */
        fun nativeRate(audioManager: AudioManager): Int =
            audioManager.getProperty(AudioManager.PROPERTY_OUTPUT_SAMPLE_RATE)?.toIntOrNull() ?: 48_000
    }
}

/**
 * App Update 1.7 Audio Lab, F2-1: the render thread. Renders blocks of
 * [blockFrames] from the bus and writes them to the output, which blocks
 * and so paces the loop. Runs at audio priority. Paused, it stops
 * rendering, so the bus timeline stops with the sound.
 */
class MixRenderThread(
    private val bus: MixerBus,
    private val output: MixOutput,
    private val blockFrames: Int = 1024,
) : Thread("sonus-mix-render") {
    @Volatile private var running = true
    @Volatile private var paused = true

    /** Whether the loop is waiting while paused (not rendering or writing). */
    private var parked = false
    private val lock = Object()

    /** CPU time spent rendering (not blocked in the output), ns. */
    @Volatile var renderCpuNanos = 0L
        private set

    @Volatile var failure: Throwable? = null
        private set

    override fun run() {
        Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
        val buf = FloatArray(blockFrames * 2)
        try {
            while (running) {
                synchronized(lock) {
                    parked = true
                    lock.notifyAll()
                    while (paused && running) lock.wait()
                    parked = false
                }
                if (!running) break
                val t0 = Debug.threadCpuTimeNanos()
                bus.render(buf, blockFrames)
                renderCpuNanos += Debug.threadCpuTimeNanos() - t0
                output.write(buf, blockFrames)
            }
        } catch (t: Throwable) {
            failure = t
        }
    }

    fun setPaused(value: Boolean) {
        synchronized(lock) {
            paused = value
            if (value) output.pause() else output.play()
            lock.notifyAll()
        }
    }

    /**
     * Pauses, waits (briefly) until the loop is parked so no block is in
     * flight, and drops the output's queued audio: after a seek or a new
     * item nothing of the old audio is heard.
     */
    fun pauseAndFlush(maxWaitMs: Long = 200) {
        synchronized(lock) {
            paused = true
            output.pause()
            val deadline = android.os.SystemClock.uptimeMillis() + maxWaitMs
            while (!parked && running && isAlive) {
                val left = deadline - android.os.SystemClock.uptimeMillis()
                if (left <= 0) break
                lock.wait(left)
            }
            output.flush()
        }
    }

    fun shutdown() {
        synchronized(lock) {
            running = false
            lock.notifyAll()
        }
        output.pause()
        join(1000)
    }
}
