package com.sonus.sonus_next.mix

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** F3-1: queue items from Dart's maps. */
class MixPlayerChannelTest {
    @Test
    fun `items parse from the Dart maps`() {
        assertEquals(
            SonusMixPlayer.Item(7, "/music/a.mp3"),
            MixPlayerChannel.item(mapOf("token" to 7, "source" to "/music/a.mp3")),
        )
        assertEquals(
            SonusMixPlayer.Item(8, "content://media/1"),
            MixPlayerChannel.item(mapOf("token" to 8L, "source" to "content://media/1")),
        )
        assertNull(MixPlayerChannel.item(null))
    }

    @Test(expected = IllegalArgumentException::class)
    fun `an item without a source is refused`() {
        MixPlayerChannel.item(mapOf("token" to 1))
    }

    @Test(expected = IllegalArgumentException::class)
    fun `an empty source is refused`() {
        MixPlayerChannel.item(mapOf("token" to 1, "source" to ""))
    }
}
