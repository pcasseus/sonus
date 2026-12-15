package com.sonus.sonus_next.autolyrics

import java.nio.FloatBuffer

// Sonus 1.7 AutoLyrics, AL3: the on-device recogniser's plain-JVM
// contracts. Nothing in this file touches Android, so the pipeline is
// unit-tested on the JVM. Recognition reads the audio and the model only:
// nothing is uploaded and nothing is written.

/** Structured failure kinds sent to Dart. The wire names are permanent. */
enum class AsrErrorCode(val wireName: String) {
    INVALID_ARGUMENT("invalid_argument"),
    ENGINE_UNAVAILABLE("engine_unavailable"),
    MODEL_MISSING("model_missing"),
    MODEL_INTEGRITY("model_integrity"),
    MODEL_ERROR("model_error"),
    AUDIO_UNAVAILABLE("audio_unavailable"),
    AUDIO_UNDECODABLE("audio_undecodable"),
    AUDIO_TOO_LONG("audio_too_long"),
    ENGINE_ERROR("engine_error"),
    BUSY("busy"),
    INTERNAL("internal"),
}

/** The model file to load, with the identity it must have. */
data class AsrModelSpec(
    val path: String,
    val sizeBytes: Long,
    /** Lower-case hex SHA-256. */
    val sha256: String,
)

/** Recognition settings (see sonus_asr.h Options). */
data class AsrOptions(
    val threads: Int = 4,
    val language: String = "en",
    val dtwPreset: String = "small.en",
    val beamSize: Int = 5,
)

/** How one recognition ended. Exactly one per run. */
sealed class AsrRunOutcome {
    /** The transcript, as the engine's UTF-8 JSON (sonus_asr.cpp). */
    data class Completed(val transcriptJson: String) : AsrRunOutcome()

    /** Stopped on request. Nothing recognised is returned. */
    object Cancelled : AsrRunOutcome()

    data class Failed(val code: AsrErrorCode, val message: String) : AsrRunOutcome()
}

/** A cancel flag the native engine reads while it runs. */
interface AsrCancelSignal {
    fun cancel()

    /** Releases the flag. Called once, after the engine has returned. */
    fun close()
}

/** What the native engine returned (sonus_asr::Status and its payload). */
data class AsrEngineResult(val status: Int, val payload: String) {
    companion object {
        // sonus_asr.h Status; never renumber.
        const val OK = 0
        const val CANCELLED = 1
        const val MODEL_ERROR = 2
        const val INVALID_ARGUMENT = 3
        const val ENGINE_ERROR = 4
    }
}

/** The recogniser (whisper.cpp through JNI in the app; a fake in tests). */
interface AsrEngine {
    /** Whether the native library is present for this device's ABI. */
    val isAvailable: Boolean

    /** The engine and version, for example "whisper.cpp v1.9.6". */
    val label: String

    fun newCancelSignal(): AsrCancelSignal

    /**
     * Recognises the first [samples] floats of [pcm] (a direct buffer of
     * 16 kHz mono PCM). Blocks until it finishes or [cancel] is set.
     */
    fun transcribe(
        model: AsrModelSpec,
        pcm: FloatBuffer,
        samples: Long,
        options: AsrOptions,
        cancel: AsrCancelSignal,
    ): AsrEngineResult
}
