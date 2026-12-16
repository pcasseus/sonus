package com.sonus.sonus_next.mix

import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.AuxEffectInfo
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.audio.AudioSink
import java.nio.ByteBuffer

/**
 * App Update 1.7 Audio Lab, F2-1: the `AudioSink` of one ExoPlayer deck.
 * Instead of an AudioTrack it feeds the deck's ring on the shared
 * [MixerBus] (through [DeckPcmIngest]); the bus owns the one output.
 *
 * ExoPlayer keeps everything it does well (extraction, decoding, gapless
 * metadata, seeking, `content://` sources, errors); this sink only takes
 * the decoded PCM. Its position is the deck's audio as the mixer has
 * consumed it, less the output's latency, so ExoPlayer's clock follows
 * what is actually heard. Back-pressure: [handleBuffer] returns false
 * while the ring is full, which paces decoding to playback.
 *
 * Playback speed, tunnelling, offload and per-sink volume are not
 * supported (the engine does not use them; gains belong to the bus).
 */
@OptIn(UnstableApi::class)
class DeckAudioSink(
    private val deck: MixDeck,
    busRate: Int,
    /** Frames between the mixer reading a frame and it being heard. */
    private val outputLatencyFrames: () -> Long,
    /** Told when ExoPlayer starts or pauses this sink (its playback thread). */
    private val onPlayingChanged: (Boolean) -> Unit = {},
    /** Told when ExoPlayer flushes this sink (a seek or a new item). */
    private val onFlush: () -> Unit = {},
    /**
     * Sonus 1.7 audio QA: sink calls for the QA-only PCM capture's event
     * log, with the ring index they apply at. Null in production.
     */
    private val diagnostics: ((String, Map<String, Any?>) -> Unit)? = null,
) : AudioSink {
    val ingest = DeckPcmIngest(deck.ring, busRate)
    private var listener: AudioSink.Listener? = null
    private var attributes = AudioAttributes.DEFAULT
    private var parameters = PlaybackParameters.DEFAULT
    private var inputFormat: Format? = null

    @Volatile
    var isPlaying = false
        private set

    override fun setListener(listener: AudioSink.Listener) {
        this.listener = listener
    }

    override fun supportsFormat(format: Format): Boolean =
        getFormatSupport(format) != AudioSink.SINK_FORMAT_UNSUPPORTED

    override fun getFormatSupport(format: Format): Int =
        if (MimeTypes.AUDIO_RAW == format.sampleMimeType && encodingOf(format.pcmEncoding) != null) {
            AudioSink.SINK_FORMAT_SUPPORTED_DIRECTLY
        } else {
            AudioSink.SINK_FORMAT_UNSUPPORTED
        }

    override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
        if (!ingest.isConfigured) return AudioSink.CURRENT_POSITION_NOT_SET
        val read = deck.ring.nextReadIndex()
        val heard = maxOf(0L, read - outputLatencyFrames())
        ingest.prune(heard)
        return ingest.positionUsAt(heard) ?: AudioSink.CURRENT_POSITION_NOT_SET
    }

    override fun configure(inputFormat: Format, specifiedBufferSize: Int, outputChannels: IntArray?) {
        val encoding = encodingOf(inputFormat.pcmEncoding)
            ?: throw AudioSink.ConfigurationException("Unsupported PCM encoding ${inputFormat.pcmEncoding}", inputFormat)
        this.inputFormat = inputFormat
        ingest.configure(
            inputFormat.sampleRate,
            inputFormat.channelCount,
            encoding,
            inputFormat.encoderDelay,
            inputFormat.encoderPadding,
        )
        deck.endOfStream = false
        diagnostics?.invoke(
            "sinkConfigure",
            mapOf(
                "ringIndex" to ingest.producerIndex,
                "sampleRate" to inputFormat.sampleRate,
                "channels" to inputFormat.channelCount,
                "encoding" to encoding.name,
                "encoderDelay" to inputFormat.encoderDelay,
                "encoderPadding" to inputFormat.encoderPadding,
            ),
        )
    }

    override fun play() {
        isPlaying = true
        onPlayingChanged(true)
        diagnostics?.invoke("sinkPlay", mapOf("ringIndex" to ingest.producerIndex))
    }

    override fun handleDiscontinuity() {
        ingest.markDiscontinuity()
        diagnostics?.invoke("sinkDiscontinuity", mapOf("ringIndex" to ingest.producerIndex))
    }

    override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean =
        ingest.handleBuffer(buffer, presentationTimeUs)

    override fun playToEndOfStream() {
        val wasWritten = ingest.endOfStreamWritten
        ingest.playToEndOfStream()
        if (ingest.endOfStreamWritten) deck.endOfStream = true
        if (!wasWritten && ingest.endOfStreamWritten) {
            diagnostics?.invoke("sinkEndOfStream", mapOf("ringIndex" to ingest.producerIndex))
        }
    }

    override fun isEnded(): Boolean {
        if (!ingest.endOfStreamWritten) playToEndOfStream()
        return ingest.endOfStreamWritten && deck.ring.availableFrames == 0
    }

    override fun hasPendingData(): Boolean = deck.ring.availableFrames > 0 || ingest.hasPending()

    override fun setPlaybackParameters(playbackParameters: PlaybackParameters) {
        // Only normal speed and pitch; anything else is ignored.
        parameters = PlaybackParameters.DEFAULT
    }

    override fun getPlaybackParameters(): PlaybackParameters = parameters

    override fun setSkipSilenceEnabled(skipSilenceEnabled: Boolean) = Unit

    override fun getSkipSilenceEnabled(): Boolean = false

    override fun setAudioAttributes(audioAttributes: AudioAttributes) {
        attributes = audioAttributes
    }

    override fun getAudioAttributes(): AudioAttributes = attributes

    override fun setAudioSessionId(audioSessionId: Int) = Unit

    override fun setAuxEffectInfo(auxEffectInfo: AuxEffectInfo) = Unit

    override fun enableTunnelingV21() = Unit

    override fun disableTunneling() = Unit

    override fun setVolume(volume: Float) = Unit

    override fun pause() {
        isPlaying = false
        onPlayingChanged(false)
        diagnostics?.invoke("sinkPause", mapOf("ringIndex" to ingest.producerIndex))
    }

    override fun flush() {
        diagnostics?.invoke("sinkFlush", mapOf("ringIndex" to ingest.producerIndex))
        ingest.flush()
        deck.endOfStream = false
        onFlush()
    }

    override fun reset() {
        flush()
        if (isPlaying) {
            isPlaying = false
            onPlayingChanged(false)
        }
    }

    companion object {
        fun encodingOf(pcmEncoding: Int): PcmEncoding? = when (pcmEncoding) {
            C.ENCODING_PCM_16BIT -> PcmEncoding.INT16
            C.ENCODING_PCM_24BIT -> PcmEncoding.INT24
            C.ENCODING_PCM_32BIT -> PcmEncoding.INT32
            C.ENCODING_PCM_FLOAT -> PcmEncoding.FLOAT
            else -> null
        }
    }
}
