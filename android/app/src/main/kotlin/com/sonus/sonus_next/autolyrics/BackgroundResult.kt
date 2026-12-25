package com.sonus.sonus_next.autolyrics

import java.io.File
import java.io.IOException
import java.security.MessageDigest

// Sonus 1.7 AutoLyrics: what the background worker recognised, kept for the
// Dart side to use (SONUS_1_7_AUTOLYRICS_AL5.md §11). One JSON file per song
// in app-private no-backup storage; Dart checks every field and the
// transcript's SHA-256 before it uses one, then runs the same gate,
// alignment and store as for a run of its own. Nothing here is lyrics yet,
// and nothing leaves the device. Plain JVM, unit-tested.

/** How the recognition of one song ended, as far as the song is concerned. */
sealed class BackgroundResultOutcome {
    /** The engine's transcript JSON (sonus_asr.cpp), unchanged. */
    data class Transcript(val json: String) : BackgroundResultOutcome()

    /**
     * A failure of this song (its audio, its length, the engine on it, or
     * the per-song time limit): Dart records it as it would its own run.
     * [code] is a channel wire name (AsrErrorCode) or [TIME_LIMIT].
     */
    data class Failure(val code: String) : BackgroundResultOutcome()

    companion object {
        const val TIME_LIMIT = "time_limit"
    }
}

data class BackgroundResult(
    val song: BackgroundPlanSong,
    val modelSha256: String,
    val optionsKey: String,
    /** "<engine label> <model label>", as WhisperCppAsrProvider names it. */
    val engine: String,
    val outcome: BackgroundResultOutcome,
    val createdAtMs: Long,
) {
    fun toJson(): String = buildString {
        append('{')
        field("version", VERSION)
        field("songId", song.songId)
        field("audioPath", song.audioPath)
        field("audioSignature", song.audioSignature)
        field("modelSha256", modelSha256)
        field("optionsKey", optionsKey)
        field("engine", engine)
        field("createdAtMs", createdAtMs)
        when (outcome) {
            is BackgroundResultOutcome.Transcript -> {
                field("status", "ok")
                field("transcriptSha256", sha256Hex(outcome.json))
                field("transcript", outcome.json, last = true)
            }
            is BackgroundResultOutcome.Failure -> {
                field("status", "failed")
                field("code", outcome.code, last = true)
            }
        }
        append('}')
    }

    companion object {
        const val VERSION = 1

        /**
         * The file name: the SHA-256 of everything the result depends on,
         * so a result for another file, model or setting is never mistaken
         * for this one (and no song id or path appears in a file name).
         */
        fun keyOf(song: BackgroundPlanSong, plan: BackgroundPlan): String = sha256Hex(
            listOf(
                "v$VERSION",
                song.songId,
                song.audioPath,
                song.audioSignature.orEmpty(),
                plan.model?.sha256.orEmpty(),
                plan.optionsKey,
            ).joinToString("\n"),
        )

        fun sha256Hex(text: String): String =
            MessageDigest.getInstance("SHA-256").digest(text.toByteArray(Charsets.UTF_8))
                .joinToString("") { "%02x".format(it) }

        private fun StringBuilder.field(name: String, value: Any?, last: Boolean = false) {
            quote(name)
            append(':')
            when (value) {
                null -> append("null")
                is Number -> append(value.toString())
                else -> quote(value.toString())
            }
            if (!last) append(',')
        }

        /** RFC 8259 string escaping. */
        internal fun StringBuilder.quote(text: String) {
            append('"')
            for (c in text) {
                when {
                    c == '"' -> append("\\\"")
                    c == '\\' -> append("\\\\")
                    c == '\n' -> append("\\n")
                    c == '\r' -> append("\\r")
                    c == '\t' -> append("\\t")
                    c < ' ' -> append("\\u%04x".format(c.code))
                    else -> append(c)
                }
            }
            append('"')
        }
    }
}

/** The results folder. Written atomically; read by Dart (dart:io). */
class BackgroundResultStore(val directory: File) {
    private fun fileOf(key: String) = File(directory, "$key.json")

    fun has(key: String): Boolean = fileOf(key).isFile

    @Throws(IOException::class)
    fun write(key: String, result: BackgroundResult) {
        AtomicFiles.write(fileOf(key), result.toJson().toByteArray(Charsets.UTF_8))
    }

    /** Removes every result (AutoLyrics turned off). */
    fun clear() {
        directory.listFiles()?.forEach { it.delete() }
    }
}
