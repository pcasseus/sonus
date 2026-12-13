package com.sonus.sonus_next.audiodecode

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Converts a decoder's output bytes (little-endian, as Android's MediaCodec
 * produces them) into float samples in [-1, 1]. Reads from the buffer's
 * position to its limit without moving either. A trailing partial sample
 * is ignored.
 */
object PcmConverter {
    fun toFloat(buffer: ByteBuffer, encoding: PcmEncoding): FloatArray {
        val view = buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        val count = view.remaining() / encoding.bytesPerSample
        val out = FloatArray(count)
        var position = view.position()

        when (encoding) {
            PcmEncoding.PCM_8BIT_UNSIGNED -> for (i in 0 until count) {
                out[i] = ((view.get(position).toInt() and 0xFF) - 128) / 128f
                position += 1
            }

            PcmEncoding.PCM_16BIT -> for (i in 0 until count) {
                out[i] = view.getShort(position) / 32768f
                position += 2
            }

            PcmEncoding.PCM_24BIT_PACKED -> for (i in 0 until count) {
                val b0 = view.get(position).toInt() and 0xFF
                val b1 = view.get(position + 1).toInt() and 0xFF
                val b2 = view.get(position + 2).toInt() // sign carries
                out[i] = ((b2 shl 16) or (b1 shl 8) or b0) / 8388608f
                position += 3
            }

            PcmEncoding.PCM_32BIT_INT -> for (i in 0 until count) {
                out[i] = (view.getInt(position) / 2147483648.0).toFloat()
                position += 4
            }

            PcmEncoding.PCM_FLOAT -> for (i in 0 until count) {
                out[i] = view.getFloat(position)
                position += 4
            }
        }
        return out
    }
}
