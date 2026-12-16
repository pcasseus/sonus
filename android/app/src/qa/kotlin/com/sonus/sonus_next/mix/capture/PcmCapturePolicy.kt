package com.sonus.sonus_next.mix.capture

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Sonus 1.7 audio QA: the capture's fixed limits and request checks
 * (pure, so the JVM tests cover them).
 */
object PcmCapturePolicy {
    /** Captures live in the app's own files dir, readable with `adb run-as`. */
    const val DIR_NAME = "qa-pcm-capture"

    const val DEFAULT_SECONDS = 30
    const val MAX_SECONDS = 180

    /** Captures are evidence and are never deleted automatically; past this, new ones are refused. */
    const val MAX_DIR_BYTES = 1L shl 30

    /** Free space that must remain on the device after the largest capture. */
    const val FREE_SPACE_MARGIN_BYTES = 256L shl 20

    /** A paused bus renders nothing: the capture also ends after this much wall time. */
    const val WALL_CLOCK_SLACK_MS = 10 * 60 * 1000L

    const val MAX_LABEL = 40

    fun clampSeconds(requested: Int?): Int = (requested ?: DEFAULT_SECONDS).coerceIn(1, MAX_SECONDS)

    /** Letters, digits, '-' and '_' only (it becomes part of a file name). */
    fun sanitizeLabel(raw: String?): String =
        raw.orEmpty().filter { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_' }
            .take(MAX_LABEL)
            .ifEmpty { "capture" }

    /** The WAV's size at most (float32), plus room for the sidecar files. */
    fun plannedBytes(seconds: Int, sampleRate: Int, channels: Int): Long =
        seconds.toLong() * sampleRate * channels * 4 + SIDECAR_ALLOWANCE_BYTES

    /** Why a capture may not start, or null. */
    fun refusal(dirBytes: Long, usableBytes: Long, plannedBytes: Long): String? = when {
        dirBytes + plannedBytes > MAX_DIR_BYTES ->
            "storage cap: ${dirBytes shr 20} MiB of captures kept; clean up first (see the QA doc)"
        usableBytes - plannedBytes < FREE_SPACE_MARGIN_BYTES -> "not enough free space on the device"
        else -> null
    }

    fun baseName(utcMillis: Long, label: String): String {
        val format = SimpleDateFormat("yyyyMMdd'T'HHmmss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        return "pcm-${format.format(Date(utcMillis))}-${sanitizeLabel(label)}"
    }

    fun isoUtc(utcMillis: Long): String {
        val format = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        return format.format(Date(utcMillis))
    }

    private const val SIDECAR_ALLOWANCE_BYTES = 8L shl 20
}
