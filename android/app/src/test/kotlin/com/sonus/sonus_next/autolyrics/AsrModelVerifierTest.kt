package com.sonus.sonus_next.autolyrics

import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.security.MessageDigest

class AsrModelVerifierTest {
    @get:Rule
    val folder = TemporaryFolder()

    private fun sha(bytes: ByteArray) =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun model(bytes: ByteArray): File = folder.newFile("model.bin").apply { writeBytes(bytes) }

    @Test
    fun acceptsTheExactFile() {
        val bytes = ByteArray(3_000_000) { (it % 251).toByte() }
        val file = model(bytes)
        val result = AsrModelVerifier().verify(AsrModelSpec(file.path, bytes.size.toLong(), sha(bytes)))
        assertEquals(AsrModelVerifier.Result.OK, result)
    }

    @Test
    fun acceptsAnUpperCaseExpectedHash() {
        val bytes = "model".toByteArray()
        val file = model(bytes)
        val spec = AsrModelSpec(file.path, bytes.size.toLong(), sha(bytes).uppercase())
        assertEquals(AsrModelVerifier.Result.OK, AsrModelVerifier().verify(spec))
    }

    @Test
    fun refusesAMissingFile() {
        val spec = AsrModelSpec(File(folder.root, "absent.bin").path, 5, "0".repeat(64))
        assertEquals(AsrModelVerifier.Result.MISSING, AsrModelVerifier().verify(spec))
    }

    @Test
    fun refusesAWrongSizeWithoutHashing() {
        val bytes = "model".toByteArray()
        val file = model(bytes)
        var hashed = 0
        val verifier = AsrModelVerifier { f, stop -> hashed++; AsrModelVerifier.sha256Of(f, stop) }
        val result = verifier.verify(AsrModelSpec(file.path, 6, sha(bytes)))
        assertEquals(AsrModelVerifier.Result.SIZE_MISMATCH, result)
        assertEquals(0, hashed)
    }

    @Test
    fun refusesACorruptedFileOfTheRightSize() {
        val bytes = "model".toByteArray()
        val file = model(bytes)
        val expected = sha(bytes)
        file.writeBytes("modeL".toByteArray())
        val result = AsrModelVerifier().verify(AsrModelSpec(file.path, 5, expected))
        assertEquals(AsrModelVerifier.Result.HASH_MISMATCH, result)
    }

    @Test
    fun remembersAMatchUntilTheFileChanges() {
        val bytes = "model".toByteArray()
        val file = model(bytes)
        var hashed = 0
        val verifier = AsrModelVerifier { f, stop -> hashed++; AsrModelVerifier.sha256Of(f, stop) }
        val spec = AsrModelSpec(file.path, 5, sha(bytes))
        assertEquals(AsrModelVerifier.Result.OK, verifier.verify(spec))
        assertEquals(AsrModelVerifier.Result.OK, verifier.verify(spec))
        assertEquals(1, hashed)

        file.writeBytes("modeL".toByteArray())
        file.setLastModified(file.lastModified() + 10_000)
        assertEquals(AsrModelVerifier.Result.HASH_MISMATCH, verifier.verify(spec))
        assertEquals(2, hashed)
    }

    @Test
    fun stopsHashingWhenAsked() {
        val bytes = ByteArray(5_000_000)
        val file = model(bytes)
        val result = AsrModelVerifier().verify(AsrModelSpec(file.path, bytes.size.toLong(), sha(bytes))) { true }
        assertEquals(AsrModelVerifier.Result.CANCELLED, result)
    }
}
