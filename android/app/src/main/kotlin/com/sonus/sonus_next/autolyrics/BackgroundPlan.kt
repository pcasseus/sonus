package com.sonus.sonus_next.autolyrics

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.io.IOException
import java.util.zip.CRC32

// Sonus 1.7 AutoLyrics: the background work plan (SONUS_1_7_AUTOLYRICS_AL5.md
// §11). Dart decides which songs AutoLyrics may work on automatically (the
// O6 queue's own order, the existing-library rule, the model) and hands the
// next few to Kotlin with `updatePlan`; the background worker reads it in a
// process that may have no Flutter engine at all. Plain JVM, unit-tested.

/** One song the worker may recognise. */
data class BackgroundPlanSong(
    val songId: String,
    /** The bound audio file, a path or a content URI (AudioSourceRef). */
    val audioPath: String,
    /** The media binding's audio signature, echoed into the result. */
    val audioSignature: String?,
)

data class BackgroundPlan(
    val enabled: Boolean,
    /** Null when no verified model is installed: nothing runs. */
    val model: AsrModelSpec?,
    /** For example "small.en q5_1"; the result's engine is "<engine> <label>". */
    val modelLabel: String,
    val options: AsrOptions,
    /** The O6 budget (AutoLyricsWorkBudget), the same values as in Dart. */
    val perSongMs: Long,
    val cooldownMs: Long,
    val cooldownAfterTimeLimitMs: Long,
    /** In the order Dart would run them. */
    val songs: List<BackgroundPlanSong>,
) {
    /** Whether the worker has anything to do. */
    val isRunnable: Boolean get() = enabled && model != null && songs.isNotEmpty()

    /**
     * Identifies the recognition settings in a result; Dart builds the same
     * string (WhisperCppAsrProvider.optionsKey). A result made with other
     * settings is never used.
     */
    val optionsKey: String
        get() = "threads=${options.threads};language=${options.language};" +
            "dtw=${options.dtwPreset};beam=${options.beamSize}"

    companion object {
        const val MAX_SONGS = 50
        private const val MAGIC = 0x534c4250 // "SLBP"
        private const val VERSION = 1
        private val SHA256 = Regex("^[0-9a-f]{64}$")
        private val LANGUAGE = Regex("^[a-z]{2,3}$")
        private val PRESET = Regex("^[a-z0-9.]{0,24}$")
        private const val MAX_ID = 256
        private const val MAX_PATH = 4096
        private const val MAX_LABEL = 64
        private const val HOUR_MS = 60L * 60 * 1000

        val DISABLED = BackgroundPlan(
            enabled = false,
            model = null,
            modelLabel = "",
            options = AsrOptions(),
            perSongMs = 5 * 60 * 1000L,
            cooldownMs = 2 * 60 * 1000L,
            cooldownAfterTimeLimitMs = 15 * 60 * 1000L,
            songs = emptyList(),
        )

        /**
         * The plan Dart sent (`updatePlan`), or null when anything in it is
         * missing or out of range: a plan that is not exactly right is never
         * run.
         */
        fun fromChannel(args: Map<*, *>?): BackgroundPlan? {
            if (args == null) return null
            val enabled = args["enabled"] as? Boolean ?: return null
            val model = when (val raw = args["model"]) {
                null -> null
                is Map<*, *> -> modelOf(raw) ?: return null
                else -> return null
            }
            val modelLabel = (args["modelLabel"] as? String).orEmpty()
            val options = AsrOptions(
                threads = (args["threads"] as? Number)?.toInt() ?: return null,
                language = args["language"] as? String ?: return null,
                dtwPreset = args["dtwPreset"] as? String ?: return null,
                beamSize = (args["beamSize"] as? Number)?.toInt() ?: return null,
            )
            val rawSongs = args["songs"] as? List<*> ?: return null
            if (rawSongs.size > MAX_SONGS) return null
            val songs = rawSongs.map { songOf(it) ?: return null }
            val plan = BackgroundPlan(
                enabled = enabled,
                model = model,
                modelLabel = modelLabel,
                options = options,
                perSongMs = (args["perSongMs"] as? Number)?.toLong() ?: return null,
                cooldownMs = (args["cooldownMs"] as? Number)?.toLong() ?: return null,
                cooldownAfterTimeLimitMs = (args["cooldownAfterTimeLimitMs"] as? Number)?.toLong()
                    ?: return null,
                songs = songs,
            )
            return plan.takeIf { it.isValid() }
        }

        private fun modelOf(raw: Map<*, *>): AsrModelSpec? {
            val path = raw["path"] as? String ?: return null
            val size = (raw["sizeBytes"] as? Number)?.toLong() ?: return null
            val sha = (raw["sha256"] as? String)?.lowercase() ?: return null
            return AsrModelSpec(path, size, sha)
        }

        private fun songOf(raw: Any?): BackgroundPlanSong? {
            if (raw !is Map<*, *>) return null
            return BackgroundPlanSong(
                songId = raw["songId"] as? String ?: return null,
                audioPath = raw["audioPath"] as? String ?: return null,
                audioSignature = raw["audioSignature"] as? String,
            )
        }

        private fun BackgroundPlan.isValid(): Boolean {
            val m = model
            if (m != null && (m.path.isBlank() || m.path.length > MAX_PATH || m.sizeBytes <= 0 ||
                    !SHA256.matches(m.sha256))
            ) {
                return false
            }
            if (modelLabel.length > MAX_LABEL) return false
            if (options.threads !in 1..8 || options.beamSize !in 1..8 ||
                !LANGUAGE.matches(options.language) || !PRESET.matches(options.dtwPreset)
            ) {
                return false
            }
            if (perSongMs !in 1_000L..HOUR_MS || cooldownMs !in 0L..6 * HOUR_MS ||
                cooldownAfterTimeLimitMs !in 0L..6 * HOUR_MS
            ) {
                return false
            }
            if (songs.map { it.songId }.toSet().size != songs.size) return false
            return songs.all {
                it.songId.isNotBlank() && it.songId.length <= MAX_ID &&
                    it.audioPath.isNotBlank() && it.audioPath.length <= MAX_PATH &&
                    (it.audioSignature?.length ?: 0) <= MAX_ID
            }
        }

        /** Versioned and checksummed, so a torn or foreign file is never run. */
        fun encode(plan: BackgroundPlan): ByteArray {
            val bytes = ByteArrayOutputStream()
            DataOutputStream(bytes).use { out ->
                out.writeInt(MAGIC)
                out.writeInt(VERSION)
                out.writeBoolean(plan.enabled)
                val m = plan.model
                out.writeBoolean(m != null)
                if (m != null) {
                    out.writeUTF(m.path)
                    out.writeLong(m.sizeBytes)
                    out.writeUTF(m.sha256)
                }
                out.writeUTF(plan.modelLabel)
                out.writeInt(plan.options.threads)
                out.writeUTF(plan.options.language)
                out.writeUTF(plan.options.dtwPreset)
                out.writeInt(plan.options.beamSize)
                out.writeLong(plan.perSongMs)
                out.writeLong(plan.cooldownMs)
                out.writeLong(plan.cooldownAfterTimeLimitMs)
                out.writeInt(plan.songs.size)
                for (song in plan.songs) {
                    out.writeUTF(song.songId)
                    out.writeUTF(song.audioPath)
                    out.writeBoolean(song.audioSignature != null)
                    song.audioSignature?.let { out.writeUTF(it) }
                }
            }
            val body = bytes.toByteArray()
            val crc = CRC32().apply { update(body) }.value
            return body + ByteArrayOutputStream().also { DataOutputStream(it).writeLong(crc) }.toByteArray()
        }

        /** Null for anything that is not a complete, valid plan of this version. */
        fun decode(bytes: ByteArray): BackgroundPlan? {
            if (bytes.size < 16) return null
            val body = bytes.copyOfRange(0, bytes.size - 8)
            val stored = DataInputStream(ByteArrayInputStream(bytes, bytes.size - 8, 8)).readLong()
            if (CRC32().apply { update(body) }.value != stored) return null
            return try {
                DataInputStream(ByteArrayInputStream(body)).use { input ->
                    if (input.readInt() != MAGIC || input.readInt() != VERSION) return null
                    val enabled = input.readBoolean()
                    val model = if (input.readBoolean()) {
                        AsrModelSpec(input.readUTF(), input.readLong(), input.readUTF())
                    } else {
                        null
                    }
                    val label = input.readUTF()
                    val options = AsrOptions(
                        threads = input.readInt(),
                        language = input.readUTF(),
                        dtwPreset = input.readUTF(),
                        beamSize = input.readInt(),
                    )
                    val perSong = input.readLong()
                    val cooldown = input.readLong()
                    val cooldownAfterTimeLimit = input.readLong()
                    val count = input.readInt()
                    if (count !in 0..MAX_SONGS) return null
                    val songs = List(count) {
                        BackgroundPlanSong(
                            songId = input.readUTF(),
                            audioPath = input.readUTF(),
                            audioSignature = if (input.readBoolean()) input.readUTF() else null,
                        )
                    }
                    if (input.available() != 0) return null
                    BackgroundPlan(
                        enabled, model, label, options, perSong, cooldown, cooldownAfterTimeLimit, songs,
                    ).takeIf { it.isValid() }
                }
            } catch (error: IOException) {
                null
            }
        }
    }
}

/** The plan file, written atomically (temporary file, sync, rename). */
class BackgroundPlanStore(private val directory: File) {
    private val file get() = File(directory, "plan.bin")

    fun read(): BackgroundPlan? = try {
        if (file.isFile) BackgroundPlan.decode(file.readBytes()) else null
    } catch (error: IOException) {
        null
    }

    fun write(plan: BackgroundPlan) {
        AtomicFiles.write(file, BackgroundPlan.encode(plan))
    }

    fun delete() {
        file.delete()
    }
}

/**
 * Held while the plan or the results change, and while the worker decides
 * to store a result or to schedule its next run, so "AutoLyrics off" (plan
 * deleted, results cleared, work cancelled) and a finishing run can never
 * interleave: either the run stores and chains first and is then undone, or
 * it sees the plan gone and does neither.
 */
object BackgroundLock

/** Writes a whole file or nothing: a reader never sees half of one. */
object AtomicFiles {
    fun write(target: File, bytes: ByteArray) {
        val dir = target.parentFile ?: throw IOException("No folder for ${target.name}.")
        if (!dir.isDirectory && !dir.mkdirs()) throw IOException("Could not create the folder.")
        val temp = File(dir, "${target.name}.tmp")
        temp.outputStream().use { out ->
            out.write(bytes)
            out.flush()
            out.fd.sync()
        }
        // On Android rename(2) replaces the target atomically. A host whose
        // rename will not replace (Windows, where the JVM tests run) falls
        // back to delete-then-rename.
        if (!temp.renameTo(target) && !(target.delete() && temp.renameTo(target))) {
            temp.delete()
            throw IOException("Could not replace ${target.name}.")
        }
    }
}
