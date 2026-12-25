package com.sonus.sonus_next

import android.content.Intent
import android.os.StatFs
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import com.ryanheise.audioservice.AudioServiceActivity
import com.ryanheise.audioservice.SonusForegroundRelease
import com.sonus.sonus_next.audiodecode.AudioDecodeChannel
import com.sonus.sonus_next.autolyrics.AutoLyricsAsrChannel
import com.sonus.sonus_next.autolyrics.AutoLyricsBackgroundChannel
import com.sonus.sonus_next.autolyrics.BackgroundProcessState
import com.sonus.sonus_next.autolyrics.DevicePowerChannel
import com.sonus.sonus_next.beattracker.BeatTrackerChannel
import com.sonus.sonus_next.mix.MixPlayerChannel
import com.sonus.sonus_next.mix.MixPocChannel
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

// SN-44: AudioServiceActivity provides the Flutter engine that audio_service
// keeps alive with its media service, so playback, the coordinator and
// listening analytics continue when this activity is destroyed in the
// background. Channels below are re-registered on each new activity.
class MainActivity : AudioServiceActivity() {
    private val publicationChannel =
        "com.sonus.sonus_next/backup_publication"

    private val storageChannel = "com.sonus.sonus_next/storage"

    private val mediaSessionChannel = "com.sonus.sonus_next/media_session"

    private var backupDocuments: BackupDocumentChannel? = null

    private var audioLibrary: AudioLibraryChannel? = null

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (audioLibrary?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }

        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    // Sonus 1.7 AutoLyrics: the background worker runs only while no Sonus
    // activity is in the foreground (O6 "idle").
    override fun onResume() {
        super.onResume()
        BackgroundProcessState.sonusResumed = true
    }

    override fun onPause() {
        BackgroundProcessState.sonusResumed = false
        super.onPause()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (backupDocuments?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }

        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        backupDocuments = BackupDocumentChannel(
            this,
            flutterEngine.dartExecutor.binaryMessenger
        )

        AppInfoChannel(this, flutterEngine.dartExecutor.binaryMessenger)

        // App Update 1.5: the theme's launcher icon. Uses the application
        // context only, so, like the media session channel, it stays
        // registered when the activity goes: the icon is switched as Sonus
        // goes to the background.
        LauncherIconChannel(this, flutterEngine.dartExecutor.binaryMessenger)

        audioLibrary = AudioLibraryChannel(
            this,
            flutterEngine.dartExecutor.binaryMessenger
        )

        // App Update 1.7 Audio Lab (F0-1): read-only decoding of local audio
        // into mono PCM for analysis. F1-2 analyses the playing queue with
        // it, also while Sonus plays with no activity (the engine outlives
        // the activity, see SN-44), so it is bound to the engine, not to the
        // activity: it holds the application context only, and is created
        // again only for a new engine.
        bindAudioDecode(flutterEngine.dartExecutor.binaryMessenger)

        // App Update 1.7 Audio Lab (F2-1): the two-deck mixing proof of
        // concept, used only by the debug harness. Engine-bound like the
        // decode channel; it creates nothing until the harness starts it.
        bindMixPoc(flutterEngine.dartExecutor.binaryMessenger)
        // Sonus 1.7 AL3: the on-device recogniser (AutoLyrics). Nothing runs
        // until Dart asks; like decoding, it needs no activity.
        bindAutoLyricsAsr(flutterEngine.dartExecutor.binaryMessenger)
        bindBeatTracker(flutterEngine.dartExecutor.binaryMessenger)
        // Sonus 1.7 AL5: charging, power save and thermal status for the
        // AutoLyrics work conditions (O6). Engine-bound like the recogniser.
        bindDevicePower(flutterEngine.dartExecutor.binaryMessenger)
        // Sonus 1.7 AutoLyrics: the background work's plan and results
        // (WorkManager). Engine-bound like the recogniser.
        bindAutoLyricsBackground(flutterEngine.dartExecutor.binaryMessenger)

        // Uses no activity, so it is deliberately left registered in
        // cleanUpFlutterEngine: a session can end while no activity exists.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            mediaSessionChannel
        ).setMethodCallHandler { call, result ->
            if (call.method != "releaseForeground") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            result.success(SonusForegroundRelease.release())
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            publicationChannel
        ).setMethodCallHandler { call, result ->
            if (call.method != "publishNoReplace") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val source = call.argument<String>("source")
            val destination = call.argument<String>("destination")

            if (source.isNullOrBlank() || destination.isNullOrBlank()) {
                result.error(
                    "INVALID_PATH",
                    "Backup paths are required.",
                    null
                )
                return@setMethodCallHandler
            }

            try {
                // Publish a verified candidate without replacing a target.
                Os.link(source, destination)
                result.success(null)
            } catch (error: ErrnoException) {
                if (error.errno == OsConstants.EEXIST) {
                    result.error(
                        "DESTINATION_EXISTS",
                        "Backup destination already exists.",
                        null
                    )
                } else {
                    result.error(
                        "PUBLICATION_FAILED",
                        "Atomic backup publication failed: ${error.errno}",
                        null
                    )
                }
            } catch (error: Exception) {
                result.error(
                    "PUBLICATION_FAILED",
                    "Atomic backup publication failed.",
                    null
                )
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            storageChannel
        ).setMethodCallHandler { call, result ->
            if (call.method != "availableBytes") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val path = call.argument<String>("path")

            if (path.isNullOrBlank()) {
                result.error("INVALID_PATH", "A storage path is required.", null)
                return@setMethodCallHandler
            }

            try {
                // Space available to this app on the volume holding the path.
                result.success(StatFs(path).availableBytes)
            } catch (error: Exception) {
                result.error(
                    "STORAGE_QUERY_FAILED",
                    "Free storage could not be determined.",
                    null
                )
            }
        }
    }

    // With audio_service the Flutter engine outlives this activity. Detach
    // every channel that depends on it, so a call made while no activity
    // exists fails (MissingPluginException) instead of reaching a destroyed
    // activity. Before SN-44 such calls could not happen at all, because
    // the engine was destroyed with the activity. The next activity
    // registers the channels again in configureFlutterEngine.
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        for (channel in listOf(
            publicationChannel,
            storageChannel,
            BackupDocumentChannel.CHANNEL,
            AppInfoChannel.CHANNEL,
            AudioLibraryChannel.CHANNEL
        )) {
            MethodChannel(messenger, channel).setMethodCallHandler(null)
        }

        backupDocuments = null
        audioLibrary = null
        // The audio decode channel is deliberately left registered: it uses
        // no activity, and playback-time analysis (F1-2) goes on without one.
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun bindAudioDecode(messenger: BinaryMessenger) {
        synchronized(AudioDecodeBinding) {
            if (AudioDecodeBinding.messenger === messenger) return
            AudioDecodeBinding.channel?.dispose()
            AudioDecodeBinding.channel = AudioDecodeChannel(applicationContext, messenger)
            AudioDecodeBinding.messenger = messenger
        }
    }

    private fun bindMixPoc(messenger: BinaryMessenger) {
        synchronized(AudioDecodeBinding) {
            if (AudioDecodeBinding.mixMessenger === messenger) return
            AudioDecodeBinding.mixPoc?.dispose()
            AudioDecodeBinding.mixPoc = MixPocChannel(applicationContext, messenger)
            AudioDecodeBinding.mixPlayer?.dispose()
            AudioDecodeBinding.mixPlayer = MixPlayerChannel(applicationContext, messenger)
            AudioDecodeBinding.mixMessenger = messenger
        }
    }

    private fun bindBeatTracker(messenger: BinaryMessenger) {
        synchronized(AudioDecodeBinding) {
            if (AudioDecodeBinding.beatMessenger === messenger) return
            AudioDecodeBinding.beat?.dispose()
            AudioDecodeBinding.beat = BeatTrackerChannel(applicationContext, messenger)
            AudioDecodeBinding.beatMessenger = messenger
        }
    }

    private fun bindAutoLyricsAsr(messenger: BinaryMessenger) {
        synchronized(AudioDecodeBinding) {
            if (AudioDecodeBinding.asrMessenger === messenger) return
            AudioDecodeBinding.asr?.dispose()
            AudioDecodeBinding.asr = AutoLyricsAsrChannel(applicationContext, messenger)
            AudioDecodeBinding.asrMessenger = messenger
        }
    }

    private fun bindDevicePower(messenger: BinaryMessenger) {
        synchronized(AudioDecodeBinding) {
            if (AudioDecodeBinding.powerMessenger === messenger) return
            AudioDecodeBinding.power?.dispose()
            AudioDecodeBinding.power = DevicePowerChannel(applicationContext, messenger)
            AudioDecodeBinding.powerMessenger = messenger
        }
    }

    private fun bindAutoLyricsBackground(messenger: BinaryMessenger) {
        synchronized(AudioDecodeBinding) {
            if (AudioDecodeBinding.backgroundMessenger === messenger) return
            AudioDecodeBinding.background?.dispose()
            AudioDecodeBinding.background = AutoLyricsBackgroundChannel(applicationContext, messenger)
            AudioDecodeBinding.backgroundMessenger = messenger
        }
    }

    /**
     * The one audio decode channel of the process, and the engine messenger
     * it serves. A new activity on the same engine keeps it (and its running
     * jobs); a new engine replaces it.
     */
    private object AudioDecodeBinding {
        var messenger: BinaryMessenger? = null
        var channel: AudioDecodeChannel? = null

        // F2-1: the mixing proof of concept's channel, bound the same way.
        var mixMessenger: BinaryMessenger? = null
        var mixPoc: MixPocChannel? = null
        var mixPlayer: MixPlayerChannel? = null

        // AL3: the AutoLyrics recogniser's channel, bound the same way.
        var asrMessenger: BinaryMessenger? = null
        var asr: AutoLyricsAsrChannel? = null

        // Sonus 1.7 Fusion: the beat tracker's channel, bound the same way.
        var beatMessenger: BinaryMessenger? = null
        var beat: BeatTrackerChannel? = null

        // AL5: the AutoLyrics power reports, bound the same way.
        var powerMessenger: BinaryMessenger? = null
        var power: DevicePowerChannel? = null

        // AutoLyrics background work, bound the same way.
        var backgroundMessenger: BinaryMessenger? = null
        var background: AutoLyricsBackgroundChannel? = null
    }
}
