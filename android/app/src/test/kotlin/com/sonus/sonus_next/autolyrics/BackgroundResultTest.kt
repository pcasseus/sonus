package com.sonus.sonus_next.autolyrics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BackgroundResultTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val song = BackgroundPlanSong("s1", "/music/a \"b\".mp3", "sig")
    private val plan = BackgroundPlan.DISABLED.copy(
        enabled = true,
        model = AsrModelSpec("/m.bin", 10, "b".repeat(64)),
        modelLabel = "small.en q5_1",
        songs = listOf(song),
    )

    @Test
    fun writesJsonWithTheTranscriptAndItsHash() {
        // A real line break inside the transcript, escaped once more.
        val transcript = "{\"segments\":[{\"text\":\" Hi\n\",\"words\":[]}]}"
        val json = BackgroundResult(
            song = song,
            modelSha256 = "b".repeat(64),
            optionsKey = plan.optionsKey,
            engine = "whisper.cpp v1.9.6 small.en q5_1",
            outcome = BackgroundResultOutcome.Transcript(transcript),
            createdAtMs = 42,
        ).toJson()
        assertTrue(json.startsWith("{\"version\":1,\"songId\":\"s1\","))
        assertTrue(json.contains("\"audioPath\":\"/music/a \\\"b\\\".mp3\""))
        assertTrue(json.contains("\"status\":\"ok\""))
        assertTrue(json.contains("\"transcriptSha256\":\"${BackgroundResult.sha256Hex(transcript)}\""))
        // The transcript is one escaped JSON string.
        assertTrue(json.contains("\"transcript\":\"{\\\"segments\\\":[{\\\"text\\\":\\\" Hi\\n\\\",\\\"words\\\":[]}]}\""))
        assertTrue(json.endsWith("}"))
    }

    /**
     * The exact file the app reads: the same text is parsed by the Dart test
     * (auto_lyrics_background_results_test.dart, "reads the file Kotlin
     * writes"), so the two sides cannot drift apart.
     */
    @Test
    fun writesTheContractFileExactly() {
        val json = BackgroundResult(
            song = BackgroundPlanSong("s1", "/music/a.mp3", "sig-a"),
            modelSha256 = "b".repeat(64),
            optionsKey = "threads=4;language=en;dtw=small.en;beam=5",
            engine = "whisper.cpp v1.9.6 small.en q5_1",
            outcome = BackgroundResultOutcome.Transcript("""{"segments":[]}"""),
            createdAtMs = 42,
        ).toJson()
        assertEquals(CONTRACT, json)
    }

    @Test
    fun escapesControlCharacters() {
        val text = buildString { with(BackgroundResult) { quote("a\u0001\t\\") } }
        assertEquals("\"a\\u0001\\t\\\\\"", text)
    }

    @Test
    fun writesAFailure() {
        val json = BackgroundResult(
            song = song.copy(audioSignature = null),
            modelSha256 = "b".repeat(64),
            optionsKey = "k",
            engine = "e",
            outcome = BackgroundResultOutcome.Failure(BackgroundResultOutcome.TIME_LIMIT),
            createdAtMs = 1,
        ).toJson()
        assertTrue(json.contains("\"audioSignature\":null"))
        assertTrue(json.endsWith("\"status\":\"failed\",\"code\":\"time_limit\"}"))
    }

    @Test
    fun theKeyDependsOnFileModelAndSettings() {
        val key = BackgroundResult.keyOf(song, plan)
        assertEquals(64, key.length)
        assertEquals(key, BackgroundResult.keyOf(song.copy(), plan.copy()))
        assertNotEquals(key, BackgroundResult.keyOf(song.copy(audioPath = "/other.mp3"), plan))
        assertNotEquals(key, BackgroundResult.keyOf(song.copy(audioSignature = "changed"), plan))
        assertNotEquals(key, BackgroundResult.keyOf(song, plan.copy(model = plan.model!!.copy(sha256 = "c".repeat(64)))))
        assertNotEquals(key, BackgroundResult.keyOf(song, plan.copy(options = AsrOptions(beamSize = 1))))
    }

    @Test
    fun storesAtomicallyAndClears() {
        val store = BackgroundResultStore(folder.root.resolve("results"))
        val key = BackgroundResult.keyOf(song, plan)
        assertFalse(store.has(key))
        val result = BackgroundResult(song, "b".repeat(64), "k", "e", BackgroundResultOutcome.Failure("audio_unavailable"), 1)
        store.write(key, result)
        store.write(key, result)
        assertTrue(store.has(key))
        assertEquals(listOf("$key.json"), store.directory.list()!!.toList())
        store.clear()
        assertFalse(store.has(key))
    }

    companion object {
        const val CONTRACT = "{\"version\":1,\"songId\":\"s1\",\"audioPath\":\"/music/a.mp3\"," +
            "\"audioSignature\":\"sig-a\",\"modelSha256\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"," +
            "\"optionsKey\":\"threads=4;language=en;dtw=small.en;beam=5\"," +
            "\"engine\":\"whisper.cpp v1.9.6 small.en q5_1\",\"createdAtMs\":42,\"status\":\"ok\"," +
            "\"transcriptSha256\":\"cf84482b9efdd9291a36643471c6e09c79a69623f87a7b61265b660e54e69eaf\"," +
            "\"transcript\":\"{\\\"segments\\\":[]}\"}"
    }
}
