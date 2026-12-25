package com.sonus.sonus_next.autolyrics

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.sonus.sonus_next.audiodecode.AudioDecodeException
import com.sonus.sonus_next.audiodecode.AudioSourceRef
import com.sonus.sonus_next.audiodecode.MediaCodecPcmSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Sonus 1.7 AutoLyrics, AL3: `sonus/autolyrics_asr`, the on-device
 * recogniser for Dart (WhisperCppAsrProvider).
 *
 * - `engine` → `{available, label}`.
 * - `transcribe {jobId, audioPath, modelPath, modelSizeBytes, modelSha256,
 *   threads, language, dtwPreset, beamSize}` → `{status: ok, transcript}`,
 *   `{status: cancelled}` or `{status: failed, code, message}`, when the run
 *   ends. One run at a time, on one background thread.
 * - `cancel {jobId}` stops that run.
 *
 * Audio and model are read on the device. Nothing is uploaded or written.
 * The run also holds the process-wide [AsrRunGate]: while the background
 * worker recognises a song, a run asked for here is refused (`busy`).
 */
class AutoLyricsAsrChannel(
    context: Context,
    messenger: BinaryMessenger,
    private val engine: AsrEngine = WhisperNative,
    private val gate: AsrRunGate = AsrRunGate.process,
) : MethodChannel.MethodCallHandler {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private val main = Handler(Looper.getMainLooper())
    private val executor: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "sonus-autolyrics-asr").apply {
            isDaemon = true
            priority = Thread.MIN_PRIORITY
        }
    }
    private val verifier = AsrModelVerifier()
    private var current: Pair<String, AsrTranscriptionRun>? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "engine" -> result.success(
                mapOf("available" to engine.isAvailable, "label" to engine.label),
            )
            "transcribe" -> start(call, result)
            "cancel" -> {
                val jobId = call.argument<String>("jobId")
                synchronized(this) {
                    current?.takeIf { it.first == jobId }?.second?.cancel()
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        synchronized(this) { current?.second?.cancel() }
        executor.shutdown()
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val jobId = call.argument<String>("jobId")
        val modelPath = call.argument<String>("modelPath")
        val modelSize = call.argument<Number>("modelSizeBytes")?.toLong()
        val modelSha = call.argument<String>("modelSha256")
        val options = AsrOptions(
            threads = call.argument<Int>("threads") ?: AsrOptions().threads,
            language = call.argument<String>("language") ?: AsrOptions().language,
            dtwPreset = call.argument<String>("dtwPreset") ?: AsrOptions().dtwPreset,
            beamSize = call.argument<Int>("beamSize") ?: AsrOptions().beamSize,
        )
        val source = try {
            AudioSourceRef.parse(call.argument<String>("audioPath"))
        } catch (error: AudioDecodeException) {
            return reply(result, failed(AsrErrorCode.INVALID_ARGUMENT, "The audio source is not valid."))
        }
        if (jobId.isNullOrBlank() || modelPath.isNullOrBlank() || modelSize == null || modelSize <= 0 ||
            modelSha == null || !SHA256.matches(modelSha) || options.threads !in 1..MAX_THREADS ||
            options.beamSize !in 1..MAX_BEAM || !LANGUAGE.matches(options.language) ||
            !PRESET.matches(options.dtwPreset)
        ) {
            return reply(result, failed(AsrErrorCode.INVALID_ARGUMENT, "Invalid recognition arguments."))
        }
        val run = AsrTranscriptionRun(
            jobId = jobId,
            model = AsrModelSpec(modelPath, modelSize, modelSha.lowercase()),
            options = options,
            engine = engine,
            verifier = verifier,
            sourceFactory = { MediaCodecPcmSource(appContext, source) },
        )
        val lease: AsrRunGate.Lease
        synchronized(this) {
            if (current != null) {
                return reply(result, failed(AsrErrorCode.BUSY, "A recognition is already running."))
            }
            lease = gate.tryAcquire(AsrRunGate.Owner.FOREGROUND, null) { run.cancel() }
                ?: return reply(result, failed(AsrErrorCode.BUSY, "A recognition is already running."))
            current = jobId to run
        }
        try {
            executor.execute {
                val outcome = try {
                    run.run()
                } catch (error: OutOfMemoryError) {
                    AsrRunOutcome.Failed(AsrErrorCode.INTERNAL, "Recognition ran out of memory.")
                } catch (error: Exception) {
                    AsrRunOutcome.Failed(
                        AsrErrorCode.INTERNAL,
                        "Recognition failed unexpectedly (${error.javaClass.simpleName}).",
                    )
                } finally {
                    synchronized(this) { current = null }
                    lease.release()
                }
                main.post { reply(result, outcome) }
            }
        } catch (error: Exception) {
            synchronized(this) { current = null }
            lease.release()
            reply(result, failed(AsrErrorCode.INTERNAL, "The recognition could not be started."))
        }
    }

    private fun reply(result: MethodChannel.Result, outcome: AsrRunOutcome) {
        result.success(
            when (outcome) {
                is AsrRunOutcome.Completed -> mapOf("status" to "ok", "transcript" to outcome.transcriptJson)
                AsrRunOutcome.Cancelled -> mapOf("status" to "cancelled")
                is AsrRunOutcome.Failed -> mapOf(
                    "status" to "failed",
                    "code" to outcome.code.wireName,
                    "message" to outcome.message,
                )
            },
        )
    }

    private fun failed(code: AsrErrorCode, message: String) = AsrRunOutcome.Failed(code, message)

    companion object {
        const val CHANNEL = "sonus/autolyrics_asr"
        private const val MAX_THREADS = 8
        private const val MAX_BEAM = 8
        private val SHA256 = Regex("^[0-9a-fA-F]{64}$")
        private val LANGUAGE = Regex("^[a-z]{2,3}$")
        private val PRESET = Regex("^[a-z0-9.]{0,24}$")
    }
}
