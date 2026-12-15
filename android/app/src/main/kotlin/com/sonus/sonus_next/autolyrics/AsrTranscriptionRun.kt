package com.sonus.sonus_next.autolyrics

import com.sonus.sonus_next.audiodecode.AudioDecodeJob
import com.sonus.sonus_next.audiodecode.DecodeErrorCode
import com.sonus.sonus_next.audiodecode.PcmFrameSource
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * One song's recognition, on the device, in a fixed order:
 * 1. the model file is verified against its pinned size and SHA-256
 *    ([AsrModelVerifier]); a file that does not match is never loaded;
 * 2. the audio is decoded to 16 kHz mono PCM in memory ([Pcm16kCollector]),
 *    at most [maxAudioSeconds];
 * 3. the engine recognises it.
 *
 * [cancel] may be called from any thread at any time. It stops whichever
 * step is running (hashing, decoding or the engine, through its abort
 * callback) and the outcome is [AsrRunOutcome.Cancelled]: nothing
 * recognised is returned, even if the engine had finished part of the song.
 *
 * Runs on the thread that calls [run]; the app uses one background thread.
 */
class AsrTranscriptionRun(
    private val jobId: String,
    private val model: AsrModelSpec,
    private val options: AsrOptions,
    private val engine: AsrEngine,
    private val verifier: AsrModelVerifier,
    private val sourceFactory: () -> PcmFrameSource,
    private val maxAudioSeconds: Int = DEFAULT_MAX_AUDIO_SECONDS,
) {
    private val cancelled = AtomicBoolean(false)
    private val decode = AtomicReference<AudioDecodeJob?>(null)
    private val signal = AtomicReference<AsrCancelSignal?>(null)

    val isCancelled: Boolean get() = cancelled.get()

    fun cancel() {
        cancelled.set(true)
        decode.get()?.cancel()
        signal.get()?.cancel()
    }

    fun run(): AsrRunOutcome {
        if (!engine.isAvailable) {
            return AsrRunOutcome.Failed(AsrErrorCode.ENGINE_UNAVAILABLE, "No recogniser for this device.")
        }
        if (isCancelled) return AsrRunOutcome.Cancelled

        when (verifier.verify(model) { isCancelled }) {
            AsrModelVerifier.Result.OK -> Unit
            AsrModelVerifier.Result.CANCELLED -> return AsrRunOutcome.Cancelled
            AsrModelVerifier.Result.MISSING ->
                return AsrRunOutcome.Failed(AsrErrorCode.MODEL_MISSING, "The model is not installed.")
            AsrModelVerifier.Result.SIZE_MISMATCH, AsrModelVerifier.Result.HASH_MISMATCH ->
                return AsrRunOutcome.Failed(
                    AsrErrorCode.MODEL_INTEGRITY,
                    "The model file does not match the expected checksum.",
                )
        }
        if (isCancelled) return AsrRunOutcome.Cancelled

        val collector = Pcm16kCollector(
            maxSamples = maxAudioSeconds.toLong() * Pcm16kCollector.SAMPLE_RATE,
            onOverflow = { decode.get()?.cancel() },
        )
        val job = AudioDecodeJob(
            jobId = jobId,
            sourceFactory = sourceFactory,
            targetSampleRate = Pcm16kCollector.SAMPLE_RATE,
            chunkFrames = Pcm16kCollector.SAMPLE_RATE,
            events = collector,
        )
        decode.set(job)
        if (isCancelled) job.cancel()
        job.run()
        decode.set(null)

        when (val decoded = collector.outcome) {
            Pcm16kCollector.Outcome.Completed -> Unit
            Pcm16kCollector.Outcome.Cancelled, Pcm16kCollector.Outcome.Pending ->
                return AsrRunOutcome.Cancelled
            Pcm16kCollector.Outcome.TooLong ->
                return AsrRunOutcome.Failed(
                    AsrErrorCode.AUDIO_TOO_LONG,
                    "The recording is longer than $maxAudioSeconds seconds.",
                )
            is Pcm16kCollector.Outcome.Failed -> return AsrRunOutcome.Failed(
                audioErrorOf(decoded.code),
                decoded.message,
            )
        }
        if (isCancelled) return AsrRunOutcome.Cancelled
        if (collector.samples == 0L) {
            return AsrRunOutcome.Failed(AsrErrorCode.AUDIO_UNDECODABLE, "The recording has no audio.")
        }

        val cancelSignal = engine.newCancelSignal()
        signal.set(cancelSignal)
        val result = try {
            if (isCancelled) cancelSignal.cancel()
            engine.transcribe(model, collector.pcm(), collector.samples, options, cancelSignal)
        } finally {
            signal.set(null)
            cancelSignal.close()
        }
        // Checked before the status: a run stopped at the very end may still
        // report success, and a stopped run never returns a transcript.
        if (isCancelled) return AsrRunOutcome.Cancelled
        return when (result.status) {
            AsrEngineResult.OK -> AsrRunOutcome.Completed(result.payload)
            AsrEngineResult.CANCELLED -> AsrRunOutcome.Cancelled
            AsrEngineResult.MODEL_ERROR -> AsrRunOutcome.Failed(AsrErrorCode.MODEL_ERROR, result.payload)
            AsrEngineResult.INVALID_ARGUMENT -> AsrRunOutcome.Failed(AsrErrorCode.INVALID_ARGUMENT, result.payload)
            else -> AsrRunOutcome.Failed(AsrErrorCode.ENGINE_ERROR, result.payload)
        }
    }

    companion object {
        /** Longer recordings are refused before the engine runs (20 minutes). */
        const val DEFAULT_MAX_AUDIO_SECONDS = 20 * 60

        fun audioErrorOf(code: DecodeErrorCode): AsrErrorCode = when (code) {
            DecodeErrorCode.NOT_FOUND, DecodeErrorCode.PERMISSION_DENIED, DecodeErrorCode.UNREADABLE ->
                AsrErrorCode.AUDIO_UNAVAILABLE
            DecodeErrorCode.INVALID_ARGUMENT -> AsrErrorCode.INVALID_ARGUMENT
            DecodeErrorCode.BUSY -> AsrErrorCode.BUSY
            DecodeErrorCode.INTERNAL -> AsrErrorCode.INTERNAL
            DecodeErrorCode.NO_AUDIO_TRACK, DecodeErrorCode.UNSUPPORTED_FORMAT,
            DecodeErrorCode.MALFORMED_STREAM, DecodeErrorCode.DECODER_FAILURE ->
                AsrErrorCode.AUDIO_UNDECODABLE
        }
    }
}
