package com.sonus.sonus_next.autolyrics

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BackgroundPlanTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val sha = "a".repeat(64)

    private fun args(
        songs: List<Map<String, Any?>> = listOf(
            mapOf("songId" to "s1", "audioPath" to "/music/a.mp3", "audioSignature" to "sig-a"),
            mapOf("songId" to "s2", "audioPath" to "content://media/2", "audioSignature" to null),
        ),
        model: Map<String, Any?>? = mapOf("path" to "/models/m.bin", "sizeBytes" to 190L, "sha256" to sha),
        enabled: Boolean = true,
    ): MutableMap<String, Any?> = mutableMapOf(
        "enabled" to enabled,
        "model" to model,
        "modelLabel" to "small.en q5_1",
        "threads" to 4,
        "language" to "en",
        "dtwPreset" to "small.en",
        "beamSize" to 5,
        "perSongMs" to 300_000,
        "cooldownMs" to 120_000,
        "cooldownAfterTimeLimitMs" to 900_000,
        "songs" to songs,
    )

    @Test
    fun readsAValidPlan() {
        val plan = BackgroundPlan.fromChannel(args())!!
        assertTrue(plan.isRunnable)
        assertEquals(listOf("s1", "s2"), plan.songs.map { it.songId })
        assertNull(plan.songs[1].audioSignature)
        assertEquals(AsrModelSpec("/models/m.bin", 190L, sha), plan.model)
        assertEquals("threads=4;language=en;dtw=small.en;beam=5", plan.optionsKey)
        assertEquals(300_000L, plan.perSongMs)
    }

    @Test
    fun aPlanWithoutModelOrSongsOrSettingIsNotRunnable() {
        assertFalse(BackgroundPlan.fromChannel(args(model = null))!!.isRunnable)
        assertFalse(BackgroundPlan.fromChannel(args(songs = emptyList()))!!.isRunnable)
        assertFalse(BackgroundPlan.fromChannel(args(enabled = false))!!.isRunnable)
        assertFalse(BackgroundPlan.DISABLED.isRunnable)
    }

    @Test
    fun refusesAnythingOutOfRange() {
        assertNull(BackgroundPlan.fromChannel(null))
        assertNull(BackgroundPlan.fromChannel(args().apply { remove("songs") }))
        assertNull(BackgroundPlan.fromChannel(args().apply { put("threads", 0) }))
        assertNull(BackgroundPlan.fromChannel(args().apply { put("threads", 64) }))
        assertNull(BackgroundPlan.fromChannel(args().apply { put("language", "EN!") }))
        assertNull(BackgroundPlan.fromChannel(args().apply { put("perSongMs", 0) }))
        assertNull(BackgroundPlan.fromChannel(args().apply { put("cooldownMs", -1) }))
        assertNull(
            BackgroundPlan.fromChannel(
                args(model = mapOf("path" to "/m", "sizeBytes" to 1L, "sha256" to "not-a-hash")),
            ),
        )
        assertNull(BackgroundPlan.fromChannel(args(songs = listOf(mapOf("songId" to "", "audioPath" to "/a")))))
        assertNull(BackgroundPlan.fromChannel(args(songs = listOf(mapOf("songId" to "s", "audioPath" to " ")))))
        val twice = mapOf("songId" to "s", "audioPath" to "/a")
        assertNull(BackgroundPlan.fromChannel(args(songs = listOf(twice, twice))))
        val many = List(BackgroundPlan.MAX_SONGS + 1) { mapOf("songId" to "s$it", "audioPath" to "/a") }
        assertNull(BackgroundPlan.fromChannel(args(songs = many)))
    }

    @Test
    fun roundTripsThroughItsFile() {
        val plan = BackgroundPlan.fromChannel(args())!!
        val store = BackgroundPlanStore(folder.root.resolve("background"))
        assertNull(store.read())
        store.write(plan)
        assertEquals(plan, store.read())
        // Replacing an existing plan.
        val next = plan.copy(songs = plan.songs.take(1))
        store.write(next)
        assertEquals(next, store.read())
        store.delete()
        assertNull(store.read())
    }

    @Test
    fun neverReadsATornOrForeignFile() {
        val bytes = BackgroundPlan.encode(BackgroundPlan.fromChannel(args())!!)
        assertNull(BackgroundPlan.decode(bytes.copyOf(bytes.size - 1)))
        assertNull(BackgroundPlan.decode(bytes.copyOfRange(0, 20)))
        val flipped = bytes.copyOf().also { it[12] = (it[12] + 1).toByte() }
        assertNull(BackgroundPlan.decode(flipped))
        assertNull(BackgroundPlan.decode(ByteArray(0)))
        assertNull(BackgroundPlan.decode("not a plan at all, honestly".toByteArray()))
    }

    @Test
    fun aPlanOfAnotherVersionIsNeverRun() {
        // As after an app update that changed the format: the app publishes
        // a new plan at its next start.
        val bytes = BackgroundPlan.encode(BackgroundPlan.fromChannel(args())!!)
        val body = bytes.copyOfRange(0, bytes.size - 8)
        body[7] = 2 // version 1 -> 2 (big-endian int at offset 4)
        val crc = java.util.zip.CRC32().apply { update(body) }.value
        val other = body + java.nio.ByteBuffer.allocate(8).putLong(crc).array()
        assertNull(BackgroundPlan.decode(other))
    }
}
