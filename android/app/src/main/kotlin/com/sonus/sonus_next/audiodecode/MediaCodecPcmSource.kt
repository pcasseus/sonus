package com.sonus.sonus_next.audiodecode

import android.content.Context
import android.content.res.AssetFileDescriptor
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

/**
 * Decodes the first audio track of a local file or `content://` source with
 * Android's MediaExtractor and MediaCodec. Read-only: the source is opened
 * for reading and never written. Not thread-safe; one job drives it.
 *
 * Every failure is reported as an [AudioDecodeException] with a structured
 * code. [close] releases the codec, the extractor and any file descriptor,
 * and may be called more than once.
 *
 * [decoderName] (diagnostics only, F0-2) asks for a specific decoder, for
 * example to compare a vendor decoder with Android's own; it must be an
 * installed decoder for the track's type.
 */
class MediaCodecPcmSource(
    private val context: Context,
    private val source: AudioSourceRef,
    private val decoderName: String? = null,
) : PcmFrameSource {
    private var extractor: MediaExtractor? = null
    private var codec: MediaCodec? = null
    private var descriptor: AssetFileDescriptor? = null
    private val bufferInfo = MediaCodec.BufferInfo()
    private var inputDone = false
    private var outputDone = false
    private var sampleRate = 0
    private var channels = 0
    private var encoding = PcmEncoding.PCM_16BIT

    // End-of-stream trace (F0-2).
    private var inputUnits = 0L
    private var firstInputTimeUs: Long? = null
    private var lastInputTimeUs: Long? = null
    private var outputBuffers = 0L
    private var firstOutputTimeUs: Long? = null
    private var lastOutputTimeUs: Long? = null
    private var lastOutputFrames = 0
    private var endOfStreamFrames = 0
    private var sawEndOfStream = false
    private var expectedNextOutputUs: Long? = null
    private var timestampGaps = 0
    private var timestampGapUs = 0L
    private var firstGapBuffer: Long? = null
    private var firstGapUs: Long? = null
    private var firstOutputFrames = 0
    private var encoderDelayFrames: Int? = null
    private var encoderPaddingFrames: Int? = null

    override fun open(): SourceInfo {
        val extractor = MediaExtractor().also { this.extractor = it }
        setDataSource(extractor)

        val track = (0 until extractor.trackCount).firstOrNull { index ->
            extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)
                ?.startsWith("audio/") == true
        } ?: throw AudioDecodeException(
            DecodeErrorCode.NO_AUDIO_TRACK,
            "The source has no audio track.",
        )

        extractor.selectTrack(track)
        val format = extractor.getTrackFormat(track)
        val mime = format.getString(MediaFormat.KEY_MIME)!!
        sampleRate = format.intOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: 0
        channels = format.intOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: 0
        encoderDelayFrames = format.intOrNull(MediaFormat.KEY_ENCODER_DELAY)
        encoderPaddingFrames = format.intOrNull(MediaFormat.KEY_ENCODER_PADDING)
        if (sampleRate <= 0 || channels <= 0) {
            throw AudioDecodeException(
                DecodeErrorCode.MALFORMED_STREAM,
                "The audio track reports no sample rate or channel count.",
            )
        }

        val codec = try {
            if (decoderName == null) {
                MediaCodec.createDecoderByType(mime)
            } else {
                requireDecoder(decoderName, mime)
                MediaCodec.createByCodecName(decoderName)
            }
        } catch (error: AudioDecodeException) {
            throw error
        } catch (error: IOException) {
            throw unsupported(mime, error)
        } catch (error: IllegalArgumentException) {
            throw unsupported(mime, error)
        }
        this.codec = codec

        try {
            codec.configure(format, null, null, 0)
            codec.start()
        } catch (error: Exception) {
            throw unsupported(mime, error)
        }

        return SourceInfo(
            mime = mime,
            decoderName = codec.name,
            sampleRate = sampleRate,
            channelCount = channels,
            durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else {
                null
            },
            bitrate = format.intOrNull(MediaFormat.KEY_BIT_RATE),
        )
    }

    override fun read(): PcmBlock? {
        val codec = codec ?: throw AudioDecodeException(
            DecodeErrorCode.INTERNAL,
            "The decoder is not open.",
        )
        if (outputDone) return null

        try {
            if (!inputDone) feedInput(codec)

            val index = codec.dequeueOutputBuffer(bufferInfo, OUTPUT_TIMEOUT_US)
            return when {
                index >= 0 -> drainOutput(codec, index)
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    applyOutputFormat(codec.outputFormat)
                    emptyBlock()
                }
                else -> emptyBlock() // try again later; buffers changed
            }
        } catch (error: AudioDecodeException) {
            throw error
        } catch (error: MediaCodec.CodecException) {
            throw AudioDecodeException(
                DecodeErrorCode.DECODER_FAILURE,
                "The decoder failed (${error.diagnosticInfo}).",
                error,
            )
        } catch (error: IllegalStateException) {
            throw AudioDecodeException(
                DecodeErrorCode.DECODER_FAILURE,
                "The decoder entered an invalid state.",
                error,
            )
        } catch (error: IllegalArgumentException) {
            throw AudioDecodeException(
                DecodeErrorCode.MALFORMED_STREAM,
                "The audio data could not be read.",
                error,
            )
        }
    }

    override fun trace(): StreamTrace = StreamTrace(
        inputUnits = inputUnits,
        firstInputTimeUs = firstInputTimeUs,
        lastInputTimeUs = lastInputTimeUs,
        outputBuffers = outputBuffers,
        firstOutputTimeUs = firstOutputTimeUs,
        lastOutputTimeUs = lastOutputTimeUs,
        lastOutputFrames = lastOutputFrames,
        endOfStreamFrames = endOfStreamFrames,
        sawEndOfStream = sawEndOfStream,
        timestampGaps = timestampGaps,
        timestampGapUs = timestampGapUs,
        firstGapBuffer = firstGapBuffer,
        firstGapUs = firstGapUs,
        firstOutputFrames = firstOutputFrames,
        encoderDelayFrames = encoderDelayFrames,
        encoderPaddingFrames = encoderPaddingFrames,
    )

    private fun requireDecoder(name: String, mime: String) {
        val known = MediaCodecList(MediaCodecList.ALL_CODECS).codecInfos.any { info ->
            !info.isEncoder && info.name == name &&
                info.supportedTypes.any { it.equals(mime, ignoreCase = true) }
        }
        if (!known) {
            throw AudioDecodeException(
                DecodeErrorCode.UNSUPPORTED_FORMAT,
                "The decoder $name is not installed for $mime.",
            )
        }
    }

    override fun close() {
        val codec = this.codec
        this.codec = null
        if (codec != null) {
            try {
                codec.stop()
            } catch (ignored: Exception) {
            }
            try {
                codec.release()
            } catch (ignored: Exception) {
            }
        }
        try {
            extractor?.release()
        } catch (ignored: Exception) {
        }
        extractor = null
        try {
            descriptor?.close()
        } catch (ignored: Exception) {
        }
        descriptor = null
    }

    private fun setDataSource(extractor: MediaExtractor) {
        try {
            when (source) {
                is AudioSourceRef.FilePath -> {
                    val file = File(source.path)
                    if (!file.exists()) {
                        throw AudioDecodeException(
                            DecodeErrorCode.NOT_FOUND,
                            "The file does not exist.",
                        )
                    }
                    if (!file.canRead()) {
                        throw AudioDecodeException(
                            DecodeErrorCode.PERMISSION_DENIED,
                            "The file cannot be read with the current permissions.",
                        )
                    }
                    extractor.setDataSource(source.path)
                }

                is AudioSourceRef.ContentUri -> {
                    val afd = context.contentResolver.openAssetFileDescriptor(
                        Uri.parse(source.uri),
                        "r",
                    ) ?: throw AudioDecodeException(
                        DecodeErrorCode.UNREADABLE,
                        "The content provider returned no file.",
                    )
                    descriptor = afd
                    if (afd.declaredLength < 0) {
                        extractor.setDataSource(afd.fileDescriptor)
                    } else {
                        extractor.setDataSource(
                            afd.fileDescriptor,
                            afd.startOffset,
                            afd.declaredLength,
                        )
                    }
                }
            }
        } catch (error: AudioDecodeException) {
            throw error
        } catch (error: FileNotFoundException) {
            throw AudioDecodeException(
                DecodeErrorCode.NOT_FOUND,
                "The source could not be found.",
                error,
            )
        } catch (error: SecurityException) {
            throw AudioDecodeException(
                DecodeErrorCode.PERMISSION_DENIED,
                "Sonus has no permission to read the source.",
                error,
            )
        } catch (error: IOException) {
            throw AudioDecodeException(
                DecodeErrorCode.UNREADABLE,
                "The source is not a readable media file.",
                error,
            )
        } catch (error: IllegalArgumentException) {
            throw AudioDecodeException(
                DecodeErrorCode.UNREADABLE,
                "The source is not a readable media file.",
                error,
            )
        }
    }

    private fun feedInput(codec: MediaCodec) {
        val extractor = extractor ?: return
        repeat(MAX_INPUTS_PER_READ) {
            if (inputDone) return
            val index = codec.dequeueInputBuffer(0L)
            if (index < 0) return
            val buffer = codec.getInputBuffer(index) ?: throw AudioDecodeException(
                DecodeErrorCode.DECODER_FAILURE,
                "The decoder gave no input buffer.",
            )
            val size = extractor.readSampleData(buffer, 0)
            if (size < 0) {
                codec.queueInputBuffer(index, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                inputDone = true
            } else {
                val time = extractor.sampleTime
                codec.queueInputBuffer(index, 0, size, time, 0)
                inputUnits++
                if (firstInputTimeUs == null) firstInputTimeUs = time
                lastInputTimeUs = time
                extractor.advance()
            }
        }
    }

    private fun drainOutput(codec: MediaCodec, index: Int): PcmBlock? {
        val endOfStream = bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
        var block = emptyBlock()
        if (bufferInfo.size > 0) {
            val buffer = codec.getOutputBuffer(index) ?: throw AudioDecodeException(
                DecodeErrorCode.DECODER_FAILURE,
                "The decoder gave no output buffer.",
            )
            buffer.position(bufferInfo.offset)
            buffer.limit(bufferInfo.offset + bufferInfo.size)
            val samples = PcmConverter.toFloat(buffer, encoding)
            block = PcmBlock(samples, samples.size / channels, channels, sampleRate)
            outputBuffers++
            val time = bufferInfo.presentationTimeUs
            if (firstOutputTimeUs == null) {
                firstOutputTimeUs = time
                firstOutputFrames = block.frameCount
            }
            expectedNextOutputUs?.let { expected ->
                val gap = time - expected
                if (gap > TIMESTAMP_GAP_TOLERANCE_US) {
                    if (firstGapBuffer == null) {
                        firstGapBuffer = outputBuffers - 1
                        firstGapUs = gap
                    }
                    timestampGaps++
                    timestampGapUs += gap
                }
            }
            expectedNextOutputUs = time + block.frameCount * 1_000_000L / sampleRate
            lastOutputTimeUs = time
            lastOutputFrames = block.frameCount
        }
        codec.releaseOutputBuffer(index, false)
        if (endOfStream) {
            sawEndOfStream = true
            endOfStreamFrames = block.frameCount
            outputDone = true
            if (block.frameCount == 0) return null
        }
        return block
    }

    private fun applyOutputFormat(format: MediaFormat) {
        format.intOrNull(MediaFormat.KEY_SAMPLE_RATE)?.takeIf { it > 0 }?.let { sampleRate = it }
        format.intOrNull(MediaFormat.KEY_CHANNEL_COUNT)?.takeIf { it > 0 }?.let { channels = it }
        encoding = when (format.intOrNull(MediaFormat.KEY_PCM_ENCODING)) {
            null, AudioFormat.ENCODING_PCM_16BIT -> PcmEncoding.PCM_16BIT
            AudioFormat.ENCODING_PCM_8BIT -> PcmEncoding.PCM_8BIT_UNSIGNED
            AudioFormat.ENCODING_PCM_FLOAT -> PcmEncoding.PCM_FLOAT
            ENCODING_PCM_24BIT_PACKED -> PcmEncoding.PCM_24BIT_PACKED
            ENCODING_PCM_32BIT -> PcmEncoding.PCM_32BIT_INT
            else -> throw AudioDecodeException(
                DecodeErrorCode.UNSUPPORTED_FORMAT,
                "The decoder's output sample format is not supported.",
            )
        }
    }

    private fun emptyBlock() = PcmBlock(EMPTY, 0, channels, sampleRate)

    private fun unsupported(mime: String, cause: Throwable) = AudioDecodeException(
        DecodeErrorCode.UNSUPPORTED_FORMAT,
        "This device has no decoder for $mime.",
        cause,
    )

    private fun MediaFormat.intOrNull(key: String): Int? =
        if (containsKey(key)) {
            try {
                getInteger(key)
            } catch (error: Exception) {
                null
            }
        } else {
            null
        }

    private companion object {
        const val OUTPUT_TIMEOUT_US = 5_000L
        const val MAX_INPUTS_PER_READ = 4

        // A later start than this counts as skipped audio (F0-2 trace).
        const val TIMESTAMP_GAP_TOLERANCE_US = 2_000L

        // AudioFormat.ENCODING_PCM_24BIT_PACKED and ENCODING_PCM_32BIT
        // (API 31); their values, so older compile targets still build.
        const val ENCODING_PCM_24BIT_PACKED = 21
        const val ENCODING_PCM_32BIT = 22

        val EMPTY = FloatArray(0)
    }
}
