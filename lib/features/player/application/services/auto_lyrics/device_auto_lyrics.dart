import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../../core/database/app_database.dart';
import '../../../../../core/lyrics/auto_lyrics/alignment/auto_lyrics_alignment_job.dart';
import '../../../../../core/lyrics/auto_lyrics/auto_lyrics_inventory_scan.dart';
import '../../../../../core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import '../../../../../core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import '../../../../../core/lyrics/auto_lyrics/engine/asr_model.dart';
import '../../../../../core/lyrics/auto_lyrics/engine/asr_model_controller.dart';
import '../../../../../core/lyrics/auto_lyrics/engine/asr_model_store.dart';
import '../../../../../core/lyrics/auto_lyrics/engine/whisper_cpp_asr_provider.dart';
import '../../../../../core/lyrics/auto_lyrics/settings/auto_lyrics_preferences.dart';
import '../../../../../core/lyrics/auto_lyrics/sqlite_auto_lyrics_status_store.dart';
import '../../../../../core/lyrics/auto_lyrics/transcription/auto_lyrics_transcription_job.dart';
import '../../../../../core/lyrics/auto_lyrics/work/auto_lyrics_alignment_work.dart';
import '../../../../../core/lyrics/auto_lyrics/work/auto_lyrics_device_signals.dart';
import '../../../../../core/lyrics/auto_lyrics/work/auto_lyrics_transcription_work.dart';
import '../../../../../core/lyrics/auto_lyrics/work/background/auto_lyrics_background_results.dart';
import '../../../../../core/lyrics/auto_lyrics/work/background/auto_lyrics_background_scheduler.dart';
import '../../../../../core/lyrics/auto_lyrics/work/background/background_transcript_provider.dart';
import '../../../../../core/lyrics/auto_lyrics/work/device_power_source.dart';
import '../../../../recovery/application/services/storage_space_probe.dart';
import '../../../domain/models/playback_state.dart';

/// Creates AutoLyrics on [database].
typedef AutoLyricsServiceFactory =
    AutoLyricsService Function(AppDatabase database);

/// Sonus 1.7 AL5: AutoLyrics on the device. whisper.cpp through
/// [WhisperCppAsrProvider], the model downloaded on request from the
/// configured hosting (Hugging Face at a pinned revision by default), and
/// the AL2 alignment and AL3 transcription jobs under the O6 queue.
/// Android only: the recogniser and the power reports are native.
///
/// Background work (SONUS_1_7_AUTOLYRICS_AL5.md §11): the automatic songs
/// are also handed to a WorkManager job, and every job first uses what that
/// job kept for the song ([BackgroundTranscriptProvider]); the ingest jobs
/// use only that, never the engine.
AutoLyricsService deviceAutoLyricsService(AppDatabase database) {
  final store = AsrModelStore(
    supportDirectory: getApplicationSupportDirectory,
    hosting: AsrModelHosting.fromEnvironment(),
    freeBytes: (folder) async {
      try {
        return await const PlatformStorageSpaceProbe().availableBytes(
          folder.path,
        );
      } on StorageSpaceUnavailable {
        // Unknown: the download still stops cleanly if a write fails.
        return null;
      }
    },
    isOnUnmeteredNetwork: () async {
      final links = await Connectivity().checkConnectivity();
      // Wi-Fi or Ethernet; mobile data, VPN-only or unknown links are not
      // treated as unmetered.
      return links.contains(ConnectivityResult.wifi) ||
          links.contains(ConnectivityResult.ethernet);
    },
  );
  final whisper = WhisperCppAsrProvider(store: store);
  final background = PlatformAutoLyricsBackgroundScheduler();
  final results = AutoLyricsBackgroundResults(
    directory: background.resultsDirectory,
  );
  final asr = BackgroundTranscriptProvider(
    results: results,
    engine: whisper.backgroundEngine,
    fallback: whisper,
  );
  final keptOnly = BackgroundTranscriptProvider(
    results: results,
    engine: whisper.backgroundEngine,
  );
  final statusStore = SqliteAutoLyricsStatusStore(appDatabase: database);
  return AutoLyricsService(
    statusStore: statusStore,
    preferences: AutoLyricsPreferences(),
    model: AsrModelController(store: store),
    scan: AutoLyricsInventoryScan(
      statusStore: statusStore,
      progressStore: AutoLyricsScanProgressStore(),
    ),
    signals: AutoLyricsDeviceSignals(),
    refreshEngine: whisper.refresh,
    background: background,
    backgroundResults: results,
    backgroundEngine: whisper.backgroundEngine,
    ingestJobs: {
      AutoLyricsNeed.timing: AutoLyricsAlignmentWork(
        AutoLyricsAlignmentJob(appDatabase: database, asr: keptOnly),
      ),
      AutoLyricsNeed.transcription: AutoLyricsTranscriptionWork(
        AutoLyricsTranscriptionJob(appDatabase: database, asr: keptOnly),
      ),
    },
    jobs: {
      AutoLyricsNeed.timing: AutoLyricsAlignmentWork(
        AutoLyricsAlignmentJob(appDatabase: database, asr: asr),
      ),
      AutoLyricsNeed.transcription: AutoLyricsTranscriptionWork(
        AutoLyricsTranscriptionJob(appDatabase: database, asr: asr),
      ),
    },
  );
}

/// Feeds the O6 conditions AutoLyrics' queue reads: power from the device,
/// whether Sonus is in the foreground (idle when it is not), and whether
/// it plays. The setting itself is reported by [AutoLyricsService].
class AutoLyricsConditionsBinding {
  AutoLyricsConditionsBinding({
    required this.signals,
    required Stream<PlaybackState> playback,
    required PlaybackState currentPlayback,
    DevicePowerSource power = const PlatformDevicePowerSource(),
  }) {
    _onPlayback(currentPlayback);
    _playback = playback.listen(_onPlayback);
    _power = power.watch().listen(
      (state) => signals.update(
        charging: state.charging,
        batterySaver: state.batterySaver,
        thermalThrottled: state.thermalThrottled,
      ),
    );
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _onLifecycle(lifecycle ?? AppLifecycleState.resumed);
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
  }

  final AutoLyricsDeviceSignals signals;
  late final StreamSubscription<PlaybackState> _playback;
  late final StreamSubscription<DevicePowerState> _power;
  late final AppLifecycleListener _lifecycle;

  /// Loading counts as playing: AutoLyrics never competes with playback.
  static bool isPlaying(PlaybackState state) =>
      state.isPlaying || state.status == PlaybackStatus.loading;

  void _onPlayback(PlaybackState state) =>
      signals.update(playing: isPlaying(state));

  void _onLifecycle(AppLifecycleState state) =>
      signals.update(idle: state != AppLifecycleState.resumed);

  void dispose() {
    unawaited(_playback.cancel());
    unawaited(_power.cancel());
    _lifecycle.dispose();
  }
}
