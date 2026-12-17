package com.sonus.sonus_next.beattracker

import android.content.Context
import com.sonus.sonus_next.autolyrics.AsrModelSpec
import java.io.File
import java.io.IOException

/**
 * The bundled beat-tracker weights (Beat This! small0, MIT, converted to
 * half precision by tool/beat_tracker/convert_beat_this.py). Native code
 * reads a file, so the asset is copied once to no-backup app storage; the
 * copy is verified (size and SHA-256) before every run by the caller.
 */
object BeatTrackerWeights {
    const val ASSET = "beat_tracker/beat_this_small0_f16_v1.sbtw"
    const val SIZE_BYTES = 4_485_998L
    const val SHA256 = "ebd41daa6e7177f6b187716bfbfbb005f327306850a1b559795f17eb07462d22"

    fun spec(context: Context): AsrModelSpec =
        AsrModelSpec(file(context).path, SIZE_BYTES, SHA256)

    /**
     * Copies the asset when the copy is missing or has the wrong size (a
     * wrong hash is caught by verification, which refuses the file; the
     * next install replaces it). Atomic: a partial copy is never left under
     * the final name.
     */
    @Throws(IOException::class)
    fun install(context: Context) {
        val target = file(context)
        if (target.isFile && target.length() == SIZE_BYTES) return
        target.parentFile?.mkdirs()
        val partial = File(target.path + ".partial")
        context.assets.open(ASSET).use { input ->
            partial.outputStream().use { output -> input.copyTo(output) }
        }
        if (!partial.renameTo(target)) {
            partial.delete()
            throw IOException("Could not install the beat-tracker weights.")
        }
    }

    /** Removes a copy that failed verification, so the next run reinstalls it. */
    fun discard(context: Context) {
        file(context).delete()
    }

    private fun file(context: Context): File =
        File(File(context.noBackupFilesDir, "beat_tracker"), File(ASSET).name)
}
