package com.sonus.sonus_next.mix.capture

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.SystemClock
import android.util.Log
import com.sonus.sonus_next.mix.MixOutput
import com.sonus.sonus_next.mix.MixerBus
import com.sonus.sonus_next.mix.PcmCaptureHandle
import java.io.File

/**
 * Sonus 1.7 audio QA: the QA-only PCM capture of the native mixer, in a
 * qa build made with the capture flag (see `PcmCaptureGate`).
 *
 * Trigger: broadcasts that only adb can send. The receiver is registered
 * at runtime with the `android.permission.DUMP` broadcast permission,
 * which the adb shell holds and apps cannot obtain:
 *
 *     adb shell am broadcast -p com.sonus.sonus_next.qa \
 *         -a com.sonus.sonus_next.qa.PCM_CAPTURE_START --ei seconds 60 --es label block1-gap
 *     adb shell am broadcast -p com.sonus.sonus_next.qa -a com.sonus.sonus_next.qa.PCM_CAPTURE_STOP
 *     adb shell am broadcast -p com.sonus.sonus_next.qa -a com.sonus.sonus_next.qa.PCM_CAPTURE_STATUS
 *
 * It records only this app's own mixer PCM (the bus output and the decks'
 * input), never a microphone, another app or the system mix; it needs no
 * permission prompt and no MediaProjection. One capture at a time, at most
 * [PcmCapturePolicy.MAX_SECONDS] of bus time, into the app's own files
 * dir (`files/qa-pcm-capture`), within [PcmCapturePolicy.MAX_DIR_BYTES].
 */
class PcmCaptureController(
    context: Context,
    private val bus: MixerBus,
    private val output: MixOutput,
) : PcmCaptureHandle {
    private val appContext = context.applicationContext
    private val dir = File(appContext.filesDir, PcmCapturePolicy.DIR_NAME)
    private val actionStart = "${appContext.packageName}.PCM_CAPTURE_START"
    private val actionStop = "${appContext.packageName}.PCM_CAPTURE_STOP"
    private val actionStatus = "${appContext.packageName}.PCM_CAPTURE_STATUS"
    private val lock = Any()

    private class Active(
        val session: PcmCaptureSession,
        val writer: PcmCaptureWriter,
        val meta: Map<String, Any?>,
        val wallDeadlineMs: Long,
    ) {
        @Volatile var stopReason: String? = null
    }

    @Volatile
    private var active: Active? = null

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val message = handle(intent)
            Log.i(TAG, message)
            if (isOrderedBroadcast) resultData = message
        }
    }

    init {
        val filter = IntentFilter().apply {
            addAction(actionStart)
            addAction(actionStop)
            addAction(actionStatus)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            appContext.registerReceiver(receiver, filter, PERMISSION_DUMP, null, Context.RECEIVER_EXPORTED)
        } else {
            appContext.registerReceiver(receiver, filter, PERMISSION_DUMP, null)
        }
        Log.i(TAG, "QA PCM capture available (adb trigger only); nothing is recorded until asked")
    }

    private fun handle(intent: Intent): String = when (intent.action) {
        actionStart -> start(
            PcmCapturePolicy.clampSeconds(if (intent.hasExtra("seconds")) intent.getIntExtra("seconds", 0) else null),
            PcmCapturePolicy.sanitizeLabel(intent.getStringExtra("label")),
        )
        actionStop -> stop("request")
        actionStatus -> status()
        else -> "ignored"
    }

    private fun start(seconds: Int, label: String): String {
        synchronized(lock) { return startLocked(seconds, label) }
    }

    private fun startLocked(seconds: Int, label: String): String {
        active?.let { return "refused: a capture is running (${it.writer.baseName})" }
        val channels = 2 + 2 * bus.decks.size
        val planned = PcmCapturePolicy.plannedBytes(seconds, bus.sampleRate, channels)
        dir.mkdirs()
        val dirBytes = dir.listFiles()?.sumOf { it.length() } ?: 0L
        PcmCapturePolicy.refusal(dirBytes, dir.usableSpace, planned)?.let { return "refused: $it" }
        val now = System.currentTimeMillis()
        val base = PcmCapturePolicy.baseName(now, label)
        val session = PcmCaptureSession(bus.sampleRate, bus.decks.size, seconds.toLong() * bus.sampleRate)
        val writer = try {
            PcmCaptureWriter(dir, base, session)
        } catch (e: java.io.IOException) {
            Log.e(TAG, "cannot open capture files in $dir", e)
            return "refused: cannot open capture files (${e.message})"
        }
        val meta = linkedMapOf<String, Any?>(
            "label" to label,
            "package" to appContext.packageName,
            "requestedSeconds" to seconds,
            "startedWallClock" to PcmCapturePolicy.isoUtc(now),
            "startedUptimeMs" to SystemClock.uptimeMillis(),
            "startedBusFrame" to bus.framesRendered,
            "mixLatencyFrames" to (if (bus.limiterEnabled) bus.latencyFrames else 0),
            "limiterEnabled" to bus.limiterEnabled,
            "outputLatencyFramesAtStart" to output.latencyFrames(),
            "outputUnderrunsAtStart" to output.underrunCount(),
        )
        val a = Active(session, writer, meta, SystemClock.uptimeMillis() + seconds * 1000L + PcmCapturePolicy.WALL_CLOCK_SLACK_MS)
        active = a
        bus.tap = session
        Thread({ writeLoop(a) }, "sonus-pcm-capture").apply { priority = Thread.NORM_PRIORITY - 1 }.start()
        return "started ${writer.baseName} seconds=$seconds dir=files/${PcmCapturePolicy.DIR_NAME}"
    }

    private fun stop(reason: String): String {
        val a = active ?: return "idle"
        a.stopReason = reason
        a.session.stop()
        return "stopping ${a.writer.baseName}"
    }

    private fun status(): String {
        val a = active
        val files = dir.listFiles()?.sortedBy { it.name }?.joinToString("; ") { "${it.name} ${it.length()}" }.orEmpty()
        val state = if (a == null) {
            "idle"
        } else {
            "capturing ${a.writer.baseName} frames=${a.session.consumedFrames}/${a.session.maxFrames} " +
                "dropped=${a.session.droppedFrames}"
        }
        return "$state; files: $files"
    }

    /** The writer thread: drains to disk until the capture ends, then completes the files. */
    private fun writeLoop(a: Active) {
        var reason = "duration"
        try {
            var underruns = output.underrunCount()
            while (true) {
                a.writer.pump()
                val now = output.underrunCount()
                if (now != underruns) {
                    a.writer.addEvent("outputUnderrun", bus.framesRendered, mapOf("count" to now, "delta" to now - underruns))
                    underruns = now
                }
                if (SystemClock.uptimeMillis() > a.wallDeadlineMs) {
                    a.stopReason = a.stopReason ?: "wallClockLimit"
                    a.session.stop()
                }
                if (a.session.limitReached || !a.session.accepting) break
                Thread.sleep(POLL_MS)
            }
            a.session.stop()
            if (bus.tap === a.session) bus.tap = null
            Thread.sleep(SETTLE_MS) // a block already in flight completes into the rings
            reason = a.stopReason ?: "duration"
            val end = mapOf(
                "endedUptimeMs" to SystemClock.uptimeMillis(),
                "endedBusFrame" to bus.framesRendered,
                "outputUnderrunsAtEnd" to output.underrunCount(),
            )
            a.writer.finish(reason, a.meta + end)
            Log.i(
                TAG,
                "saved files/${PcmCapturePolicy.DIR_NAME}/${a.writer.wavFile.name} frames=${a.writer.framesWritten} " +
                    "reason=$reason dropped=${a.session.droppedFrames}",
            )
        } catch (e: Throwable) {
            a.session.stop()
            if (bus.tap === a.session) bus.tap = null
            Log.e(TAG, "capture ${a.writer.baseName} failed; partial files kept", e)
            a.writer.abort(e.toString())
        } finally {
            synchronized(lock) { if (active === a) active = null }
        }
    }

    override fun event(kind: String, fields: Map<String, Any?>) {
        val a = active ?: return
        a.session.event(kind, bus.framesRendered, fields + ("latencyFrames" to output.latencyFrames() + bus.latencyFrames))
    }

    override fun release() {
        stop("release")
        try {
            appContext.unregisterReceiver(receiver)
        } catch (e: IllegalArgumentException) {
            Log.w(TAG, "capture receiver was not registered", e)
        }
    }

    companion object {
        const val TAG = "SonusPcmCapture"

        /** Held by the adb shell, not grantable to apps. */
        const val PERMISSION_DUMP = "android.permission.DUMP"
        private const val POLL_MS = 20L
        private const val SETTLE_MS = 60L
    }
}
