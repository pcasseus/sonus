package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class PcmChunkerTest {
    private data class Chunk(val index: Int, val startFrame: Long, val size: Int, val first: Float)

    @Test
    fun chunksAreFixedSizeOrderedAndContiguous() {
        val chunks = mutableListOf<Chunk>()
        val chunker = PcmChunker(4) { index, start, samples ->
            chunks.add(Chunk(index, start, samples.size, samples[0]))
        }
        chunker.add(FloatArray(3) { it.toFloat() })
        chunker.add(FloatArray(6) { (it + 3).toFloat() })
        chunker.finish()

        assertEquals(
            listOf(Chunk(0, 0, 4, 0f), Chunk(1, 4, 4, 4f), Chunk(2, 8, 1, 8f)),
            chunks,
        )
        assertEquals(9L, chunker.totalFrames)
        assertEquals(3, chunker.chunkCount)
    }

    @Test
    fun finishingWithNothingPendingEmitsNothing() {
        var calls = 0
        val chunker = PcmChunker(4) { _, _, _ -> calls++ }
        chunker.add(FloatArray(4))
        chunker.finish()
        assertEquals(1, calls)
    }

    @Test
    fun chunksAreCopiesNotTheReusedBuffer() {
        val chunks = mutableListOf<FloatArray>()
        val chunker = PcmChunker(2) { _, _, samples -> chunks.add(samples) }
        chunker.add(floatArrayOf(1f, 2f, 3f, 4f))
        assertEquals(1f, chunks[0][0])
        assertEquals(3f, chunks[1][0])
    }
}

class AudioSourceRefTest {
    @Test
    fun contentUrisAreKeptAsGiven() {
        val uri = "content://com.android.externalstorage.documents/tree/primary%3AMusic/document/primary%3AMusic%2Fa.mp3"
        assertEquals(AudioSourceRef.ContentUri(uri), AudioSourceRef.parse("  $uri  "))
    }

    @Test
    fun absolutePathsAreFiles() {
        assertEquals(
            AudioSourceRef.FilePath("/storage/emulated/0/Music/a b.flac"),
            AudioSourceRef.parse("/storage/emulated/0/Music/a b.flac"),
        )
    }

    @Test
    fun fileUrisAreDecodedToPaths() {
        assertEquals(
            AudioSourceRef.FilePath("/sdcard/Music/a b.mp3"),
            AudioSourceRef.parse("file:///sdcard/Music/a%20b.mp3"),
        )
    }

    @Test
    fun networkAndRelativeAndBlankSourcesAreRefused() {
        for (raw in listOf(null, "", "   ", "https://example.com/a.mp3", "http://x/a.mp3", "ftp://x/a", "Music/a.mp3", "file://relative")) {
            try {
                AudioSourceRef.parse(raw)
                fail("accepted $raw")
            } catch (error: AudioDecodeException) {
                assertEquals(raw.toString(), DecodeErrorCode.INVALID_ARGUMENT, error.code)
            }
        }
    }

    @Test
    fun wireNamesAreStable() {
        assertEquals(
            listOf(
                "invalid_argument", "not_found", "permission_denied", "unreadable",
                "no_audio_track", "unsupported_format", "malformed_stream",
                "decoder_failure", "busy", "internal",
            ),
            DecodeErrorCode.values().map { it.wireName },
        )
        assertTrue(DecodeErrorCode.values().map { it.wireName }.toSet().size == DecodeErrorCode.values().size)
    }
}
