package com.sonus.sonus_next.audiodecode

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class PcmConverterTest {
    private fun bytes(vararg values: Int): ByteBuffer =
        ByteBuffer.wrap(ByteArray(values.size) { values[it].toByte() })

    @Test
    fun sixteenBit() {
        val buffer = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
        buffer.putShort(0).putShort(Short.MAX_VALUE).putShort(Short.MIN_VALUE).putShort(16384)
        buffer.flip()
        assertArrayEquals(
            floatArrayOf(0f, 32767f / 32768f, -1f, 0.5f),
            PcmConverter.toFloat(buffer, PcmEncoding.PCM_16BIT),
            0f,
        )
    }

    @Test
    fun eightBitUnsigned() {
        assertArrayEquals(
            floatArrayOf(-1f, 0f, 127f / 128f),
            PcmConverter.toFloat(bytes(0, 128, 255), PcmEncoding.PCM_8BIT_UNSIGNED),
            0f,
        )
    }

    @Test
    fun twentyFourBitPacked() {
        // 0x400000 = +0.5; 0xC00000 = -0.5; 0x800000 = -1.
        val out = PcmConverter.toFloat(
            bytes(0x00, 0x00, 0x40, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x80),
            PcmEncoding.PCM_24BIT_PACKED,
        )
        assertArrayEquals(floatArrayOf(0.5f, -0.5f, -1f), out, 0f)
    }

    @Test
    fun thirtyTwoBitInt() {
        val buffer = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
        buffer.putInt(Int.MIN_VALUE).putInt(1 shl 30)
        buffer.flip()
        assertArrayEquals(
            floatArrayOf(-1f, 0.5f),
            PcmConverter.toFloat(buffer, PcmEncoding.PCM_32BIT_INT),
            0f,
        )
    }

    @Test
    fun float() {
        val buffer = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
        buffer.putFloat(-0.25f).putFloat(0.75f)
        buffer.flip()
        assertArrayEquals(
            floatArrayOf(-0.25f, 0.75f),
            PcmConverter.toFloat(buffer, PcmEncoding.PCM_FLOAT),
            0f,
        )
    }

    @Test
    fun readsFromPositionToLimitWithoutMovingThem() {
        val buffer = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
        buffer.putShort(1).putShort(16384).putShort(-16384).putShort(2)
        buffer.position(2)
        buffer.limit(6)
        val out = PcmConverter.toFloat(buffer, PcmEncoding.PCM_16BIT)
        assertArrayEquals(floatArrayOf(0.5f, -0.5f), out, 0f)
        assertEquals(2, buffer.position())
        assertEquals(6, buffer.limit())
    }

    @Test
    fun aTrailingPartialSampleIsIgnored() {
        val out = PcmConverter.toFloat(bytes(0x00, 0x40, 0x7F), PcmEncoding.PCM_16BIT)
        assertArrayEquals(floatArrayOf(0.5f), out, 0f)
    }
}
