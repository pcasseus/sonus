package com.sonus.sonus_next.mix.capture

import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.BLOCK_FIELDS
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.DECK_FIELDS
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.D_COUNT
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.D_GOT
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.D_OFFSET
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.D_READ_START
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.D_STATE
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.F_BUS_FRAME
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.F_FRAMES
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.F_NANOS
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.STATE_FINISHED
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.STATE_IDLE
import com.sonus.sonus_next.mix.capture.PcmCaptureSession.Companion.STATE_UNDERRUN
import java.io.BufferedWriter
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Sonus 1.7 audio QA: the capture's writer-thread side. Writes
 *
 * - `<base>.wav`: 32-bit float, [PcmCaptureSession.channels] channels,
 *   frame i = bus frame `busStartFrame + i` (a block the capture dropped
 *   is written as zeros and logged as `captureGap`, so alignment holds);
 * - `<base>.blocks.csv`: one line per render block (bus frame, wall
 *   clock, and per deck the ring index read, frames got and state);
 * - `<base>.json`: format, timing, counters and the event log (control
 *   events plus events derived from the block records: deck start/stop,
 *   underruns, ring read jumps, finishes), sorted by bus frame.
 */
class PcmCaptureWriter(
    private val dir: File,
    val baseName: String,
    private val session: PcmCaptureSession,
) {
    val wavFile = File(dir, "$baseName.wav")
    val blocksFile = File(dir, "$baseName.blocks.csv")
    val sidecarFile = File(dir, "$baseName.json")

    private val channels = session.channels
    private val wav: RandomAccessFile
    private val blocks: BufferedWriter
    private val bytes = ByteBuffer.allocateDirect(session.maxBlockFrames * channels * 4).order(ByteOrder.LITTLE_ENDIAN)
    private val zeros = FloatArray(session.maxBlockFrames * channels)

    private var busStart = -1L
    private var expected = -1L
    var framesWritten = 0L
        private set
    var blockCount = 0L
        private set
    private var gapFrames = 0L
    private val events = ArrayList<CaptureEvent>()
    private val decks = Array(session.deckCount) { DeckTrack() }

    private class DeckTrack {
        var active = false
        var expectedRead = 0L
        var finishedLogged = false
        var underrunStart = -1L
        var underrunFrames = 0L
    }

    init {
        dir.mkdirs()
        wav = RandomAccessFile(wavFile, "rw")
        wav.setLength(0)
        wav.write(header(0))
        blocks = blocksFile.bufferedWriter()
        val deckColumns = (0 until session.deckCount).joinToString(",") { d ->
            "d${d}_offset,d${d}_count,d${d}_got,d${d}_readStart,d${d}_state"
        }
        blocks.write("busFrame,frames,uptimeNs,$deckColumns\n")
    }

    /** Drains the session's blocks and events into the files. */
    fun pump() {
        session.drain { record, pcm, frames -> block(record, pcm, frames) }
        while (true) events.add(session.pollEvent() ?: break)
    }

    /** An event the writer itself observes (output underruns). */
    fun addEvent(kind: String, busFrame: Long, fields: Map<String, Any?>, uptimeNanos: Long = System.nanoTime()) {
        events.add(CaptureEvent(kind, busFrame, uptimeNanos, fields))
    }

    private fun block(record: LongArray, pcm: FloatArray, frames: Int) {
        val first = record[F_BUS_FRAME]
        if (busStart < 0) {
            busStart = first
            expected = first
        }
        if (first > expected) {
            val gap = first - expected
            addEvent("captureGap", expected, mapOf("frames" to gap), record[F_NANOS])
            writeZeros(gap)
            gapFrames += gap
        } else if (first < expected) {
            addEvent("captureRewind", first, mapOf("expected" to expected), record[F_NANOS])
        }
        writeFloats(pcm, frames * channels)
        framesWritten += frames
        expected = first + frames
        blockCount++
        val line = StringBuilder().append(first).append(',').append(frames).append(',').append(record[F_NANOS])
        for (d in 0 until session.deckCount) {
            val base = BLOCK_FIELDS + d * DECK_FIELDS
            for (f in 0 until DECK_FIELDS) line.append(',').append(record[base + f])
            track(d, first, record, base)
        }
        blocks.write(line.append('\n').toString())
    }

    private fun track(deck: Int, first: Long, r: LongArray, base: Int) {
        val t = decks[deck]
        val state = r[base + D_STATE]
        val nanos = r[F_NANOS]
        if (state == STATE_IDLE) {
            closeUnderrun(deck, t)
            if (t.active) addEvent("deckRenderStop", first, mapOf("deck" to deck), nanos)
            t.active = false
            return
        }
        val at = first + r[base + D_OFFSET]
        val got = r[base + D_GOT]
        val readStart = r[base + D_READ_START]
        if (!t.active) {
            addEvent("deckRenderStart", at, mapOf("deck" to deck, "readIndex" to readStart), nanos)
            t.finishedLogged = false
        } else if (readStart != t.expectedRead) {
            closeUnderrun(deck, t)
            addEvent("deckReadJump", at, mapOf("deck" to deck, "from" to t.expectedRead, "to" to readStart), nanos)
            t.finishedLogged = false
        }
        t.active = true
        t.expectedRead = readStart + got
        if (state == STATE_UNDERRUN) {
            if (t.underrunStart < 0) t.underrunStart = at + got
            t.underrunFrames += r[base + D_COUNT] - got
        } else {
            closeUnderrun(deck, t)
        }
        if (state == STATE_FINISHED && !t.finishedLogged) {
            t.finishedLogged = true
            addEvent("deckFinished", at + got, mapOf("deck" to deck, "readIndex" to readStart + got), nanos)
        }
    }

    private fun closeUnderrun(deck: Int, t: DeckTrack) {
        if (t.underrunStart < 0) return
        addEvent("deckUnderrun", t.underrunStart, mapOf("deck" to deck, "frames" to t.underrunFrames), 0L)
        t.underrunStart = -1
        t.underrunFrames = 0
    }

    private fun writeZeros(frames: Long) {
        var left = frames
        val chunk = session.maxBlockFrames.toLong()
        while (left > 0) {
            val n = minOf(left, chunk).toInt()
            writeFloats(zeros, n * channels)
            left -= n
        }
        framesWritten += frames
    }

    private fun writeFloats(src: FloatArray, count: Int) {
        bytes.clear()
        bytes.asFloatBuffer().put(src, 0, count)
        bytes.limit(count * 4)
        val channel = wav.channel
        while (bytes.hasRemaining()) channel.write(bytes)
    }

    /**
     * Completes the files: the WAV header gets its sizes and the sidecar
     * is written. [meta] goes into the sidecar as it is.
     */
    fun finish(stopReason: String, meta: Map<String, Any?>): Map<String, Any?> {
        pump()
        for (d in decks.indices) closeUnderrun(d, decks[d])
        wav.seek(0)
        wav.write(header(framesWritten))
        wav.close()
        blocks.close()
        val sorted = events.sortedBy { it.busFrame } // stable: arrival order within a frame
        val summary = linkedMapOf<String, Any?>(
            "schema" to SCHEMA,
            "wav" to wavFile.name,
            "blocksCsv" to blocksFile.name,
            "sampleRate" to session.sampleRate,
            "channels" to channels,
            "channelLayout" to channelLayout(session.deckCount),
            "sampleFormat" to "float32",
            "busStartFrame" to busStart,
            "framesWritten" to framesWritten,
            "maxFrames" to session.maxFrames,
            "stopReason" to stopReason,
            "blocks" to blockCount,
            "drops" to mapOf(
                "blocks" to session.droppedBlocks,
                "frames" to session.droppedFrames,
                "oversizeBlocks" to session.oversizeBlocks,
                "gapFramesWritten" to gapFrames,
                "events" to session.droppedEvents,
            ),
        )
        summary.putAll(meta)
        summary["events"] = sorted.map { e ->
            linkedMapOf<String, Any?>("kind" to e.kind, "busFrame" to e.busFrame, "uptimeNs" to e.uptimeNanos) + e.fields
        }
        sidecarFile.writeText(CaptureJson.encode(summary) + "\n")
        return summary
    }

    /** Closes the files after a failure, keeping what was written. */
    fun abort(reason: String) {
        runCatching { finish("error: $reason", emptyMap()) }
        runCatching { wav.close() }
        runCatching { blocks.close() }
    }

    /** WAVE_FORMAT_EXTENSIBLE, IEEE float subformat, plus a fact chunk. */
    private fun header(frames: Long): ByteArray {
        val dataBytes = frames * channels * 4
        val b = ByteBuffer.allocate(HEADER_BYTES).order(ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray()).putInt((HEADER_BYTES - 8 + dataBytes).toInt()).put("WAVE".toByteArray())
        b.put("fmt ".toByteArray()).putInt(40)
        b.putShort(0xFFFE.toShort()).putShort(channels.toShort())
        b.putInt(session.sampleRate).putInt(session.sampleRate * channels * 4)
        b.putShort((channels * 4).toShort()).putShort(32)
        b.putShort(22).putShort(32).putInt(0) // cbSize, valid bits, channel mask (unassigned)
        // KSDATAFORMAT_SUBTYPE_IEEE_FLOAT 00000003-0000-0010-8000-00AA00389B71
        b.putInt(3).putShort(0).putShort(0x10)
        b.put(byteArrayOf(0x80.toByte(), 0x00, 0x00, 0xAA.toByte(), 0x00, 0x38, 0x9B.toByte(), 0x71))
        b.put("fact".toByteArray()).putInt(4).putInt(frames.toInt())
        b.put("data".toByteArray()).putInt(dataBytes.toInt())
        return b.array()
    }

    companion object {
        const val SCHEMA = "sonus.pcmCapture/1"
        const val HEADER_BYTES = 80

        fun channelLayout(deckCount: Int): List<String> =
            listOf("out.L", "out.R") + (0 until deckCount).flatMap { listOf("deck$it.L", "deck$it.R") }
    }
}
