package com.sonus.sonus_next.autolyrics

import java.nio.FloatBuffer

/**
 * The whisper.cpp recogniser in libsonus_asr.so (src/main/cpp). The library
 * is built for arm64-v8a and x86_64 only; on any other ABI it is absent and
 * [isAvailable] is false, so AutoLyrics simply has no engine there.
 */
object WhisperNative : AsrEngine {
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

    override val label: String
        get() = if (loaded) nativeEngineLabel() else "unavailable"

    override fun newCancelSignal(): AsrCancelSignal {
        check(loaded) { "The recogniser is not available." }
        return NativeCancelSignal(nativeNewCancelFlag())
    }

    override fun transcribe(
        model: AsrModelSpec,
        pcm: FloatBuffer,
        samples: Long,
        options: AsrOptions,
        cancel: AsrCancelSignal,
    ): AsrEngineResult {
        require(pcm.isDirect) { "The PCM buffer must be direct." }
        require(cancel is NativeCancelSignal) { "The cancel signal must come from newCancelSignal()." }
        val bytes = nativeTranscribe(
            model.path,
            pcm,
            samples,
            options.threads,
            options.language,
            options.dtwPreset,
            options.beamSize,
            cancel.flag,
        ) ?: return AsrEngineResult(AsrEngineResult.ENGINE_ERROR, "no result")
        if (bytes.isEmpty()) return AsrEngineResult(AsrEngineResult.ENGINE_ERROR, "no result")
        return AsrEngineResult(bytes[0].toInt(), String(bytes, 1, bytes.size - 1, Charsets.UTF_8))
    }

    /** A native cancel flag; freed once, after the engine has returned. */
    private class NativeCancelSignal(val flag: Long) : AsrCancelSignal {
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

    private external fun nativeEngineLabel(): String

    private external fun nativeNewCancelFlag(): Long

    private external fun nativeCancel(flag: Long)

    private external fun nativeFreeCancelFlag(flag: Long)

    private external fun nativeTranscribe(
        modelPath: String,
        pcm: FloatBuffer,
        samples: Long,
        threads: Int,
        language: String,
        dtwPreset: String,
        beamSize: Int,
        cancelFlag: Long,
    ): ByteArray?
}
