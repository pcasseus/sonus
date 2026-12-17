package com.sonus.sonus_next.beattracker

import com.sonus.sonus_next.audiodecode.AudioDecodeJob
import com.sonus.sonus_next.audiodecode.PcmFrameSource
import com.sonus.sonus_next.autolyrics.AsrModelSpec
import com.sonus.sonus_next.autolyrics.AsrModelVerifier
import com.sonus.sonus_next.autolyrics.Pcm16kCollector
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Why a beat-tracking run produced no beats. */
enum class BeatTrackingError(val wireName: String) {
    ENGINE_UNAVAILABLE("engineUnavailable"),
    WEIGHTS_MISSING("weightsMissing"),
    WEIGHTS_INTEGRITY("weightsIntegrity"),
    AUDIO_UNDECODABLE("audioUndecodable"),
    AUDIO_TOO_LONG("audioTooLong"),
    AUDIO_TOO_SHORT("audioTooShort"),
    ENGINE_ERROR("engineError"),
    INVALID_ARGUMENT("invalidArgument"),
    BUSY("busy"),
    INTERNAL("internal"),
}

sealed class BeatTrackingOutcome {
    data class Completed(val beats: TrackedBeats) : BeatTrackingOutcome()

    object Cancelled : BeatTrackingOutcome()

    data class Failed(val error: BeatTrackingError, val message: String) : BeatTrackingOutcome()
}

/**
 * Sonus 1.7 Fusion: one recording's beats, on the device, in a fixed order
 * (the same as AutoLyrics' AsrTranscriptionRun):
 * 1. the weights are verified against their pinned size and SHA-256; a file
 *    that does not match is never loaded;
 * 2. the audio is decoded to 22.05 kHz mono in memory, at most
 *    [maxAudioSeconds];
 * 3. the tracker runs.
 *
 * [cancel] may be called from any thread and stops whichever step runs;
 * a stopped run never returns beats. Runs on the thread that calls [run].
 */
class BeatTrackingRun(
    private val jobId: String,
    private val weights: AsrModelSpec,
    private val threads: Int,
    private val engine: BeatTrackerEngine,
    private val verifier: AsrModelVerifier,
    private val sourceFactory: () -> PcmFrameSource,
    private val maxAudioSeconds: Int = DEFAULT_MAX_AUDIO_SECONDS,
) {
    private val cancelled = AtomicBoolean(false)
    private val decode = AtomicReference<AudioDecodeJob?>(null)
    private val signal = AtomicReference<BeatCancelSignal?>(null)

    val isCancelled: Boolean get() = cancelled.get()

    fun cancel() {
        cancelled.set(true)
        decode.get()?.cancel()
        signal.get()?.cancel()
    }

    fun run(): BeatTrackingOutcome {
        if (!engine.isAvailable) {
            return failed(BeatTrackingError.ENGINE_UNAVAILABLE, "No beat tracker for this device.")
        }
        if (isCancelled) return BeatTrackingOutcome.Cancelled
        when (verifier.verify(weights) { isCancelled }) {
            AsrModelVerifier.Result.OK -> Unit
            AsrModelVerifier.Result.CANCELLED -> return BeatTrackingOutcome.Cancelled
            AsrModelVerifier.Result.MISSING ->
                return failed(BeatTrackingError.WEIGHTS_MISSING, "The beat-tracker weights are not installed.")
            AsrModelVerifier.Result.SIZE_MISMATCH, AsrModelVerifier.Result.HASH_MISMATCH ->
                return failed(BeatTrackingError.WEIGHTS_INTEGRITY, "The beat-tracker weights do not match.")
        }
        if (isCancelled) return BeatTrackingOutcome.Cancelled

        val collector = Pcm16kCollector(
            maxSamples = maxAudioSeconds.toLong() * SAMPLE_RATE,
            onOverflow = { decode.get()?.cancel() },
            initialSamples = SAMPLE_RATE * 60,
            sampleRate = SAMPLE_RATE,
        )
        val job = AudioDecodeJob(
            jobId = jobId,
            sourceFactory = sourceFactory,
            targetSampleRate = SAMPLE_RATE,
            chunkFrames = SAMPLE_RATE,
            events = collector,
        )
        decode.set(job)
        if (isCancelled) job.cancel()
        job.run()
        decode.set(null)

        when (val decoded = collector.outcome) {
            Pcm16kCollector.Outcome.Completed -> Unit
            Pcm16kCollector.Outcome.Cancelled, Pcm16kCollector.Outcome.Pending -> return BeatTrackingOutcome.Cancelled
            Pcm16kCollector.Outcome.TooLong ->
                return failed(BeatTrackingError.AUDIO_TOO_LONG, "The recording is longer than $maxAudioSeconds seconds.")
            is Pcm16kCollector.Outcome.Failed -> return failed(BeatTrackingError.AUDIO_UNDECODABLE, decoded.message)
        }
        if (isCancelled) return BeatTrackingOutcome.Cancelled
        if (collector.samples < MIN_SAMPLES) {
            return failed(BeatTrackingError.AUDIO_TOO_SHORT, "The recording is too short to track.")
        }

        val cancelSignal = engine.newCancelSignal()
        signal.set(cancelSignal)
        val result = try {
            if (isCancelled) cancelSignal.cancel()
            engine.track(weights.path, collector.pcm(), collector.samples, threads, cancelSignal)
        } finally {
            signal.set(null)
            cancelSignal.close()
        }
        if (isCancelled) return BeatTrackingOutcome.Cancelled
        return when (result) {
            is BeatEngineResult.Ok -> BeatTrackingOutcome.Completed(result.beats)
            BeatEngineResult.Cancelled -> BeatTrackingOutcome.Cancelled
            BeatEngineResult.BadWeights ->
                failed(BeatTrackingError.WEIGHTS_INTEGRITY, "The beat-tracker weights could not be read.")
            BeatEngineResult.Failed -> failed(BeatTrackingError.ENGINE_ERROR, "The beat tracker failed.")
        }
    }

    private fun failed(error: BeatTrackingError, message: String) = BeatTrackingOutcome.Failed(error, message)

    companion object {
        /** The model's input rate (Beat This! front end). */
        const val SAMPLE_RATE = 22050

        /** Longer recordings are refused before the tracker runs (20 minutes). */
        const val DEFAULT_MAX_AUDIO_SECONDS = 20 * 60

        /** At least one FFT frame plus its padding (1024 samples). */
        private const val MIN_SAMPLES = 1025L
    }
}
