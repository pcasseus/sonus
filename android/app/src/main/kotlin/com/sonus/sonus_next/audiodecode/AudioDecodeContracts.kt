package com.sonus.sonus_next.audiodecode

import java.io.Closeable
import java.net.URI
import java.net.URISyntaxException

// App Update 1.7 Audio Lab, F0-1: the decode pipeline's plain-JVM contracts.
// Nothing in this file touches Android, so the pipeline is unit-tested on
// the JVM. Decoding only reads the source; it never writes to it.

/** Structured failure kinds sent to Dart. The wire names are permanent. */
enum class DecodeErrorCode(val wireName: String) {
    INVALID_ARGUMENT("invalid_argument"),
    NOT_FOUND("not_found"),
    PERMISSION_DENIED("permission_denied"),
    UNREADABLE("unreadable"),
    NO_AUDIO_TRACK("no_audio_track"),
    UNSUPPORTED_FORMAT("unsupported_format"),
    MALFORMED_STREAM("malformed_stream"),
    DECODER_FAILURE("decoder_failure"),
    BUSY("busy"),
    INTERNAL("internal"),
}

class AudioDecodeException(
    val code: DecodeErrorCode,
    message: String,
    cause: Throwable? = null,
) : Exception(message, cause)

/**
 * Where the audio comes from: a local file path, or an Android
 * `content://` URI (Storage Access Framework). Network and other schemes are
 * refused: decoding never fetches anything.
 */
sealed class AudioSourceRef {
    data class FilePath(val path: String) : AudioSourceRef()

    data class ContentUri(val uri: String) : AudioSourceRef()

    companion object {
        fun parse(raw: String?): AudioSourceRef {
            val value = raw?.trim().orEmpty()
            if (value.isEmpty()) {
                throw AudioDecodeException(
                    DecodeErrorCode.INVALID_ARGUMENT,
                    "An audio source is required.",
                )
            }

            val schemeEnd = value.indexOf("://")
            if (schemeEnd > 0) {
                return when (value.substring(0, schemeEnd).lowercase()) {
                    "content" -> ContentUri(value)
                    "file" -> FilePath(filePathOf(value))
                    else -> throw AudioDecodeException(
                        DecodeErrorCode.INVALID_ARGUMENT,
                        "Only local files and content:// sources can be decoded.",
                    )
                }
            }

            if (!value.startsWith("/")) {
                throw AudioDecodeException(
                    DecodeErrorCode.INVALID_ARGUMENT,
                    "A file source must be an absolute path.",
                )
            }
            return FilePath(value)
        }

        private fun filePathOf(value: String): String {
            val path = try {
                URI(value).path
            } catch (error: URISyntaxException) {
                null
            }
            if (path.isNullOrEmpty() || !path.startsWith("/")) {
                throw AudioDecodeException(
                    DecodeErrorCode.INVALID_ARGUMENT,
                    "The file:// source is not a valid absolute path.",
                )
            }
            return path
        }
    }
}

/** What the container and decoder report about the source. */
data class SourceInfo(
    val mime: String,
    val decoderName: String?,
    val sampleRate: Int,
    val channelCount: Int,
    val durationUs: Long?,
    val bitrate: Int?,
)

/** The decoder's raw output sample formats this pipeline understands. */
enum class PcmEncoding(val bytesPerSample: Int) {
    PCM_8BIT_UNSIGNED(1),
    PCM_16BIT(2),
    PCM_24BIT_PACKED(3),
    PCM_32BIT_INT(4),
    PCM_FLOAT(4),
}

/**
 * One block of decoded audio: interleaved samples in [-1, 1].
 * A block with [frameCount] 0 means "no output yet" and is not an error.
 */
class PcmBlock(
    val samples: FloatArray,
    val frameCount: Int,
    val channels: Int,
    val sampleRate: Int,
)

/** A decoder of one source. [read] returns null at the end of the stream. */
interface PcmFrameSource : Closeable {
    fun open(): SourceInfo

    fun read(): PcmBlock?
}

/** Measurements of one decode, reported with its terminal event. */
data class DecodeStats(
    val inputFrames: Long,
    val inputSampleRate: Int,
    val outputFrames: Long,
    val outputSampleRate: Int,
    val elapsedNanos: Long,
    val startMemoryBytes: Long,
    val peakMemoryBytes: Long,
    val cancelLatencyNanos: Long?,
)

/**
 * Receives a job's events, in order. Exactly one terminal event
 * ([onCompleted], [onCancelled] or [onFailed]) ends every job, and it is
 * sent only after the source has been closed.
 */
interface DecodeEventSink {
    fun onInfo(jobId: String, info: SourceInfo, targetSampleRate: Int)

    fun onChunk(jobId: String, index: Int, startFrame: Long, samples: FloatArray)

    fun onCompleted(jobId: String, stats: DecodeStats)

    fun onCancelled(jobId: String, stats: DecodeStats)

    fun onFailed(jobId: String, code: DecodeErrorCode, message: String)
}
