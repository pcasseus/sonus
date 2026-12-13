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

    /** How the stream ended, for end-of-stream validation (F0-2). */
    fun trace(): StreamTrace? = null
}

/**
 * What the extractor delivered and what the decoder returned (F0-2). Lets
 * the caller tell a decoder that dropped its last frames from a file that
 * really is shorter. Times are presentation times in microseconds.
 */
data class StreamTrace(
    val inputUnits: Long,
    val firstInputTimeUs: Long?,
    val lastInputTimeUs: Long?,
    val outputBuffers: Long,
    val firstOutputTimeUs: Long?,
    val lastOutputTimeUs: Long?,
    val lastOutputFrames: Int,
    val endOfStreamFrames: Int,
    val sawEndOfStream: Boolean,
    /** Output buffers that started later than the previous one ended. */
    val timestampGaps: Int = 0,
    /** The total time those gaps skipped: audio the decoder never returned. */
    val timestampGapUs: Long = 0,
    /** Index of the first output buffer that started late (0 = first). */
    val firstGapBuffer: Long? = null,
    /** How late that buffer started. */
    val firstGapUs: Long? = null,
    /** Frames in the first output buffer. */
    val firstOutputFrames: Int = 0,
    /** Encoder delay and padding the container declares, if it does. */
    val encoderDelayFrames: Int? = null,
    val encoderPaddingFrames: Int? = null,
    /** Priming samples the decoder trimmed from its first buffer (not missing audio). */
    val leadingTrimUs: Long = 0,
)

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
    val trace: StreamTrace? = null,
)

/**
 * Receives a job's events, in order. Exactly one terminal event
 * ([onCompleted], [onCancelled] or [onFailed]) ends every job, and it is
 * sent only after the source has been closed.
 */
interface DecodeEventSink {
    fun onInfo(jobId: String, info: SourceInfo, targetSampleRate: Int)

    fun onChunk(jobId: String, index: Int, startFrame: Long, samples: FloatArray)

    /**
     * Full-fidelity level segments (F0-2), only when levels were requested.
     * Batches are contiguous: [segments] continue from the previous batch.
     */
    fun onLevels(jobId: String, batch: LevelBatch) {}

    fun onCompleted(jobId: String, stats: DecodeStats)

    fun onCancelled(jobId: String, stats: DecodeStats)

    fun onFailed(jobId: String, code: DecodeErrorCode, message: String)
}

/** A batch of [LevelSegment]s with what the receiver needs to read them. */
class LevelBatch(
    val sampleRate: Int,
    val channels: Int,
    val channelWeights: DoubleArray,
    val knownLayout: Boolean,
    val oversampling: Int,
    val segments: List<LevelSegment>,
)
