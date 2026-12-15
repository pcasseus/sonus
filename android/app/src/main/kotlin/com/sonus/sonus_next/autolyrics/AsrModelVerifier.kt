package com.sonus.sonus_next.autolyrics

import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

/**
 * Checks that a model file is exactly the pinned one (size and SHA-256)
 * before the engine may load it (owner decision O9). A file that does not
 * match is never loaded.
 *
 * Hashing a 190 MB model takes about a second on a phone, so a match is
 * remembered for the file's path, size and modification time: a changed or
 * replaced file is hashed again.
 */
class AsrModelVerifier(
    private val hasher: (File, () -> Boolean) -> String? = ::sha256Of,
) {
    enum class Result { OK, MISSING, SIZE_MISMATCH, HASH_MISMATCH, CANCELLED }

    private data class Identity(val path: String, val size: Long, val modified: Long, val sha256: String)

    private val verified = HashSet<Identity>()

    @Synchronized
    fun verify(spec: AsrModelSpec, shouldStop: () -> Boolean = { false }): Result {
        val file = File(spec.path)
        if (!file.isFile) return Result.MISSING
        val size = file.length()
        if (size != spec.sizeBytes) return Result.SIZE_MISMATCH
        val expected = spec.sha256.lowercase()
        val identity = Identity(file.canonicalPath, size, file.lastModified(), expected)
        if (identity in verified) return Result.OK
        val actual = hasher(file, shouldStop) ?: return Result.CANCELLED
        if (actual != expected) return Result.HASH_MISMATCH
        // Checked again: a file replaced while it was hashed is not trusted.
        if (file.length() != size || file.lastModified() != identity.modified) {
            return Result.HASH_MISMATCH
        }
        verified.add(identity)
        return Result.OK
    }

    companion object {
        private const val BUFFER_BYTES = 1 shl 20

        /** Lower-case hex SHA-256 of [file], or null when [shouldStop] said so. */
        fun sha256Of(file: File, shouldStop: () -> Boolean): String? {
            val digest = MessageDigest.getInstance("SHA-256")
            val buffer = ByteArray(BUFFER_BYTES)
            FileInputStream(file).use { input ->
                while (true) {
                    if (shouldStop()) return null
                    val read = input.read(buffer)
                    if (read < 0) break
                    digest.update(buffer, 0, read)
                }
            }
            return digest.digest().joinToString("") { "%02x".format(it) }
        }
    }
}
