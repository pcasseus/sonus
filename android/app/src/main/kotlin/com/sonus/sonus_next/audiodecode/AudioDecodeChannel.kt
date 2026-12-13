package com.sonus.sonus_next.audiodecode

import android.content.Context
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.Process
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ThreadFactory
import java.util.concurrent.atomic.AtomicInteger

/**
 * App Update 1.7 Audio Lab, F0-1: decodes local audio into reduced mono
 * PCM for analysis.
 *
 * - `start` {jobId, source, targetSampleRate, chunkFrames} starts a job on
 *   a background thread; `cancel` {jobId} stops it.
 * - F0-2 adds two optional start arguments: `measureLevels` (full-fidelity
 *   level segments, see [LevelMeter]) and `decoderName` (diagnostics only:
 *   decode with a named decoder).
 * - Every event goes to one event channel, tagged with its jobId, on the
 *   main thread and in order: `info`, then `chunk` and (when requested)
 *   `levels` events, then exactly one of `completed`, `cancelled` or
 *   `failed`. Terminal stats carry an end-of-stream `trace`.
 *
 * Read-only and independent of playback: it never touches the player, the
 * library database or the source files. Uses the application context only,
 * so it holds no activity.
 */
class AudioDecodeChannel(
    context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val appContext = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val jobs = ConcurrentHashMap<String, AudioDecodeJob>()
    private val executor: ExecutorService =
        Executors.newFixedThreadPool(MAX_CONCURRENT_JOBS, BackgroundThreadFactory())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)

    @Volatile
    private var sink: EventChannel.EventSink? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        cancelAll()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> start(call, result)
            "cancel" -> {
                call.argument<String>("jobId")?.let { jobs[it]?.cancel() }
                result.success(null)
            }
            "cancelAll" -> {
                cancelAll()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Cancels every job and stops accepting calls. */
    fun dispose() {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        sink = null
        cancelAll()
        executor.shutdown()
    }

    private fun cancelAll() {
        for (job in jobs.values) job.cancel()
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        val targetSampleRate = call.argument<Int>("targetSampleRate") ?: DEFAULT_TARGET_RATE
        val chunkFrames = call.argument<Int>("chunkFrames") ?: targetSampleRate
        val measureLevels = call.argument<Boolean>("measureLevels") ?: false
        val decoderName = call.argument<String>("decoderName")

        val source = try {
            AudioSourceRef.parse(call.argument<String>("source"))
        } catch (error: AudioDecodeException) {
            result.error(error.code.wireName, error.message, null)
            return
        }

        when {
            jobId.isNullOrBlank() -> return invalid(result, "A job id is required.")
            jobs.containsKey(jobId) -> return invalid(result, "The job id is already in use.")
            targetSampleRate !in SUPPORTED_TARGET_RATES ->
                return invalid(result, "The analysis rate must be 11025 or 22050 Hz.")
            chunkFrames !in MIN_CHUNK_FRAMES..MAX_CHUNK_FRAMES ->
                return invalid(result, "chunkFrames must be between $MIN_CHUNK_FRAMES and $MAX_CHUNK_FRAMES.")
            decoderName != null && !DECODER_NAME.matches(decoderName) ->
                return invalid(result, "The decoder name is not valid.")
            sink == null -> {
                result.error(DecodeErrorCode.INTERNAL.wireName, "No event listener is attached.", null)
                return
            }
            jobs.size >= MAX_CONCURRENT_JOBS -> {
                result.error(DecodeErrorCode.BUSY.wireName, "Too many decodes are running.", null)
                return
            }
        }

        val job = AudioDecodeJob(
            jobId = jobId,
            sourceFactory = { MediaCodecPcmSource(appContext, source, decoderName) },
            targetSampleRate = targetSampleRate,
            chunkFrames = chunkFrames,
            events = MainThreadSink(),
            memoryProbe = ::usedMemoryBytes,
            measureLevels = measureLevels,
        )
        jobs[jobId] = job
        try {
            executor.execute {
                try {
                    job.run()
                } finally {
                    jobs.remove(jobId)
                }
            }
        } catch (error: Exception) {
            jobs.remove(jobId)
            result.error(DecodeErrorCode.INTERNAL.wireName, "The decode could not be started.", null)
            return
        }
        result.success(null)
    }

    private fun invalid(result: MethodChannel.Result, message: String) {
        result.error(DecodeErrorCode.INVALID_ARGUMENT.wireName, message, null)
    }

    private fun post(event: Map<String, Any?>) {
        mainHandler.post { sink?.success(event) }
    }

    /** Java heap in use plus native heap allocated by this process. */
    private fun usedMemoryBytes(): Long {
        val runtime = Runtime.getRuntime()
        return runtime.totalMemory() - runtime.freeMemory() + Debug.getNativeHeapAllocatedSize()
    }

    private inner class MainThreadSink : DecodeEventSink {
        override fun onInfo(jobId: String, info: SourceInfo, targetSampleRate: Int) = post(
            mapOf(
                "jobId" to jobId,
                "type" to "info",
                "mime" to info.mime,
                "decoderName" to info.decoderName,
                "sampleRate" to info.sampleRate,
                "channelCount" to info.channelCount,
                "durationUs" to info.durationUs,
                "bitrate" to info.bitrate,
                "targetSampleRate" to targetSampleRate,
            ),
        )

        override fun onChunk(jobId: String, index: Int, startFrame: Long, samples: FloatArray) = post(
            mapOf(
                "jobId" to jobId,
                "type" to "chunk",
                "index" to index,
                "startFrame" to startFrame,
                "samples" to samples,
            ),
        )

        override fun onLevels(jobId: String, batch: LevelBatch) {
            val segments = batch.segments
            post(
                mapOf(
                    "jobId" to jobId,
                    "type" to "levels",
                    "firstSegment" to segments.first().index,
                    "sampleRate" to batch.sampleRate,
                    "channels" to batch.channels,
                    "channelWeights" to batch.channelWeights,
                    "knownLayout" to batch.knownLayout,
                    "oversampling" to batch.oversampling,
                    "frames" to IntArray(segments.size) { segments[it].frames },
                    "weightedMeanSquare" to DoubleArray(segments.size) { segments[it].weightedMeanSquare },
                    "samplePeak" to FloatArray(segments.size) { segments[it].samplePeak },
                    "truePeak" to FloatArray(segments.size) { segments[it].truePeak },
                    "overs" to IntArray(segments.size) { segments[it].overs },
                ),
            )
        }

        override fun onCompleted(jobId: String, stats: DecodeStats) =
            post(terminal(jobId, "completed", stats))

        override fun onCancelled(jobId: String, stats: DecodeStats) =
            post(terminal(jobId, "cancelled", stats))

        override fun onFailed(jobId: String, code: DecodeErrorCode, message: String) = post(
            mapOf(
                "jobId" to jobId,
                "type" to "failed",
                "code" to code.wireName,
                "message" to message,
            ),
        )

        private fun terminal(jobId: String, type: String, stats: DecodeStats) = mapOf(
            "jobId" to jobId,
            "type" to type,
            "inputFrames" to stats.inputFrames,
            "inputSampleRate" to stats.inputSampleRate,
            "outputFrames" to stats.outputFrames,
            "outputSampleRate" to stats.outputSampleRate,
            "elapsedUs" to stats.elapsedNanos / 1000,
            "startMemoryBytes" to stats.startMemoryBytes,
            "peakMemoryBytes" to stats.peakMemoryBytes,
            "cancelLatencyUs" to stats.cancelLatencyNanos?.let { it / 1000 },
            "trace" to stats.trace?.let { trace ->
                mapOf(
                    "inputUnits" to trace.inputUnits,
                    "firstInputTimeUs" to trace.firstInputTimeUs,
                    "lastInputTimeUs" to trace.lastInputTimeUs,
                    "outputBuffers" to trace.outputBuffers,
                    "firstOutputTimeUs" to trace.firstOutputTimeUs,
                    "lastOutputTimeUs" to trace.lastOutputTimeUs,
                    "lastOutputFrames" to trace.lastOutputFrames,
                    "endOfStreamFrames" to trace.endOfStreamFrames,
                    "sawEndOfStream" to trace.sawEndOfStream,
                    "timestampGaps" to trace.timestampGaps,
                    "timestampGapUs" to trace.timestampGapUs,
                    "firstGapBuffer" to trace.firstGapBuffer,
                    "firstGapUs" to trace.firstGapUs,
                    "firstOutputFrames" to trace.firstOutputFrames,
                    "encoderDelayFrames" to trace.encoderDelayFrames,
                    "encoderPaddingFrames" to trace.encoderPaddingFrames,
                    "leadingTrimUs" to trace.leadingTrimUs,
                )
            },
        )
    }

    private class BackgroundThreadFactory : ThreadFactory {
        private val count = AtomicInteger(0)

        override fun newThread(runnable: Runnable): Thread = Thread(
            {
                Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
                runnable.run()
            },
            "SonusAudioDecode-${count.incrementAndGet()}",
        )
    }

    companion object {
        const val METHOD_CHANNEL = "com.sonus.sonus_next/audio_decode"
        const val EVENT_CHANNEL = "com.sonus.sonus_next/audio_decode/events"
        const val MAX_CONCURRENT_JOBS = 2
        const val DEFAULT_TARGET_RATE = 11025
        val SUPPORTED_TARGET_RATES = setOf(11025, 22050)
        const val MIN_CHUNK_FRAMES = 1024
        const val MAX_CHUNK_FRAMES = 88200
        private val DECODER_NAME = Regex("[A-Za-z0-9._-]{1,128}")
    }
}
