/// Sonus 1.7 AutoLyrics: the app's side of the background work
/// (`AutoLyricsBackgroundWorker.kt`, SONUS_1_7_AUTOLYRICS_AL5.md §11).
///
/// The app decides what may run automatically and hands the next few songs
/// to Android as a [AutoLyricsBackgroundPlan]; a WorkManager job recognises
/// them while the device is charging and Sonus is not in the foreground,
/// also after Sonus was closed, and keeps each result on the device for the
/// app to gate, align and store ([AutoLyricsBackgroundResults]).
library;

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One song the background work may recognise.
@immutable
class AutoLyricsBackgroundSong {
  const AutoLyricsBackgroundSong({
    required this.songId,
    required this.audioPath,
    this.audioSignature,
  });

  final String songId;
  final String audioPath;
  final String? audioSignature;

  Map<String, Object?> toChannel() => {
    'songId': songId,
    'audioPath': audioPath,
    'audioSignature': audioSignature,
  };

  @override
  bool operator ==(Object other) =>
      other is AutoLyricsBackgroundSong &&
      other.songId == songId &&
      other.audioPath == audioPath &&
      other.audioSignature == audioSignature;

  @override
  int get hashCode => Object.hash(songId, audioPath, audioSignature);
}

/// The verified model and the recognition settings the background work
/// uses: the same as the app's own runs (`WhisperCppAsrProvider`).
@immutable
class AutoLyricsBackgroundEngine {
  const AutoLyricsBackgroundEngine({
    required this.modelPath,
    required this.modelSizeBytes,
    required this.modelSha256,
    required this.modelLabel,
    required this.threads,
    required this.language,
    required this.dtwPreset,
    required this.beamSize,
  });

  final String modelPath;
  final int modelSizeBytes;
  final String modelSha256;
  final String modelLabel;
  final int threads;
  final String language;
  final String dtwPreset;
  final int beamSize;

  /// The settings as the background result records them
  /// (`BackgroundPlan.optionsKey`).
  String get optionsKey =>
      'threads=$threads;language=$language;dtw=$dtwPreset;beam=$beamSize';

  @override
  bool operator ==(Object other) =>
      other is AutoLyricsBackgroundEngine &&
      other.modelPath == modelPath &&
      other.modelSizeBytes == modelSizeBytes &&
      other.modelSha256 == modelSha256 &&
      other.modelLabel == modelLabel &&
      other.optionsKey == optionsKey;

  @override
  int get hashCode => Object.hash(modelPath, modelSha256, optionsKey);
}

/// What the background work may do now.
@immutable
class AutoLyricsBackgroundPlan {
  const AutoLyricsBackgroundPlan({
    required this.engine,
    required this.songs,
    required this.perSong,
    required this.cooldown,
    required this.cooldownAfterTimeLimit,
  });

  /// Nothing runs.
  const AutoLyricsBackgroundPlan.none()
    : engine = null,
      songs = const [],
      perSong = const Duration(minutes: 5),
      cooldown = const Duration(minutes: 2),
      cooldownAfterTimeLimit = const Duration(minutes: 15);

  /// Null when AutoLyrics is off or no verified model is installed.
  final AutoLyricsBackgroundEngine? engine;

  /// In the order the app's queue would run them. At most 50.
  final List<AutoLyricsBackgroundSong> songs;
  final Duration perSong;
  final Duration cooldown;
  final Duration cooldownAfterTimeLimit;

  bool get isRunnable => engine != null && songs.isNotEmpty;

  Map<String, Object?> toChannel() {
    final engine = this.engine;
    return {
      'enabled': engine != null,
      'model': engine == null
          ? null
          : {
              'path': engine.modelPath,
              'sizeBytes': engine.modelSizeBytes,
              'sha256': engine.modelSha256,
            },
      'modelLabel': engine?.modelLabel ?? '',
      'threads': engine?.threads ?? 4,
      'language': engine?.language ?? 'en',
      'dtwPreset': engine?.dtwPreset ?? '',
      'beamSize': engine?.beamSize ?? 5,
      'perSongMs': perSong.inMilliseconds,
      'cooldownMs': cooldown.inMilliseconds,
      'cooldownAfterTimeLimitMs': cooldownAfterTimeLimit.inMilliseconds,
      'songs': [for (final song in songs) song.toChannel()],
    };
  }

  @override
  bool operator ==(Object other) =>
      other is AutoLyricsBackgroundPlan &&
      other.engine == engine &&
      listEquals(other.songs, songs) &&
      other.perSong == perSong &&
      other.cooldown == cooldown &&
      other.cooldownAfterTimeLimit == cooldownAfterTimeLimit;

  @override
  int get hashCode => Object.hash(engine, Object.hashAll(songs), perSong);
}

/// Schedules the background work. Every call is best effort: a failure is
/// logged and changes nothing in the app's own queue.
abstract interface class AutoLyricsBackgroundScheduler {
  /// Hands the next songs to the background work, or stops it when the
  /// plan has none (a running song that left the plan stops).
  Future<void> updatePlan(AutoLyricsBackgroundPlan plan);

  /// Stops the background run of [songId], if it is running.
  Future<void> cancelSong(String songId);

  /// AutoLyrics was turned off: cancels the work and deletes the plan and
  /// every background result.
  Future<void> stopAll();

  /// Sonus plays (or loads): the background work never runs then.
  Future<void> reportPlaying(bool playing);

  /// The folder of background results; null when there is none.
  Future<String?> resultsDirectory();

  /// A background run stored a result while the app runs.
  Stream<void> get resultsChanged;
}

/// No background work (tests, platforms without it).
class NoAutoLyricsBackgroundScheduler implements AutoLyricsBackgroundScheduler {
  const NoAutoLyricsBackgroundScheduler();

  @override
  Future<void> updatePlan(AutoLyricsBackgroundPlan plan) async {}

  @override
  Future<void> cancelSong(String songId) async {}

  @override
  Future<void> stopAll() async {}

  @override
  Future<void> reportPlaying(bool playing) async {}

  @override
  Future<String?> resultsDirectory() async => null;

  @override
  Stream<void> get resultsChanged => const Stream.empty();
}

/// Android: `sonus/autolyrics_background` (AutoLyricsBackgroundChannel.kt).
class PlatformAutoLyricsBackgroundScheduler
    implements AutoLyricsBackgroundScheduler {
  PlatformAutoLyricsBackgroundScheduler({
    @visibleForTesting MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'resultsChanged' && !_results.isClosed) {
        _results.add(null);
      }
      return null;
    });
  }

  static const String channelName = 'sonus/autolyrics_background';

  final MethodChannel _channel;
  final _results = StreamController<void>.broadcast();

  @override
  Stream<void> get resultsChanged => _results.stream;

  @override
  Future<void> updatePlan(AutoLyricsBackgroundPlan plan) =>
      _call('updatePlan', plan.toChannel());

  @override
  Future<void> cancelSong(String songId) =>
      _call('cancelSong', {'songId': songId});

  @override
  Future<void> stopAll() => _call('stopAll');

  @override
  Future<void> reportPlaying(bool playing) =>
      _call('reportPlaying', {'playing': playing});

  @override
  Future<String?> resultsDirectory() async {
    try {
      return await _channel.invokeMethod<String>('resultsDirectory');
    } on PlatformException catch (error) {
      _log('resultsDirectory', error);
    } on MissingPluginException catch (error) {
      _log('resultsDirectory', error);
    }
    return null;
  }

  Future<void> _call(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException catch (error) {
      _log(method, error);
    } on MissingPluginException catch (error) {
      _log(method, error);
    }
  }

  static void _log(String method, Object error) {
    developer.log(
      'AutoLyrics background $method failed (${error.runtimeType})',
      name: 'sonus.lyrics.auto_lyrics.background',
      level: 900,
    );
  }

  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    await _results.close();
  }
}
