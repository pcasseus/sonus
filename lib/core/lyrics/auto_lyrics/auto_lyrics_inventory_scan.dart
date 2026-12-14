/// Sonus 1.7 AutoLyrics: the deferred, resumable inventory of existing songs
/// that miss lyrics (owner decision, 2026-12-14).
///
/// When AutoLyrics is first enabled, [AutoLyricsInventoryScan.begin] records
/// that the existing library still has to be looked at; the scan itself
/// runs later ([AutoLyricsInventoryScan.resume]), a page of songs at a time,
/// and saves its place after every page, so it can stop and pick up where
/// it left off. It only reads lyrics rows and records each song's need
/// (`auto_lyrics_status`): it never reads audio, never transcribes and never
/// starts the alignment or transcription of any song. Whatever schedules
/// that later (AL4) is separate and bound by the O6 rules.
///
/// Progress is device-local (SharedPreferences), never backed up or synced.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sqlite_auto_lyrics_status_store.dart';

/// Where the inventory scan stands.
@immutable
class AutoLyricsScanProgress {
  const AutoLyricsScanProgress({
    required this.startedAt,
    this.afterSongId,
    this.examined = 0,
    this.completedAt,
  });

  static const int version = 1;

  /// When AutoLyrics was first enabled and the scan was requested (UTC).
  final String startedAt;

  /// The last song examined: the scan resumes after it.
  final String? afterSongId;

  /// Songs examined so far.
  final int examined;

  /// When the scan reached the end of the library (UTC); null until then.
  final String? completedAt;

  bool get isComplete => completedAt != null;

  Map<String, Object?> toJson() => {
    'version': version,
    'startedAt': startedAt,
    'afterSongId': afterSongId,
    'examined': examined,
    'completedAt': completedAt,
  };

  /// Null when [json] is not a progress document of this version.
  static AutoLyricsScanProgress? fromJson(Object? json) {
    if (json is! Map<String, Object?> || json['version'] != version) {
      return null;
    }
    final startedAt = json['startedAt'];
    final after = json['afterSongId'];
    final examined = json['examined'];
    final completedAt = json['completedAt'];
    if (startedAt is! String ||
        (after != null && after is! String) ||
        examined is! int ||
        examined < 0 ||
        (completedAt != null && completedAt is! String)) {
      return null;
    }
    return AutoLyricsScanProgress(
      startedAt: startedAt,
      afterSongId: after as String?,
      examined: examined,
      completedAt: completedAt as String?,
    );
  }
}

typedef AutoLyricsGetString = Future<String?> Function(String key);
typedef AutoLyricsSetString = Future<void> Function(String key, String value);

/// The scan's progress, as one versioned JSON document in
/// SharedPreferences. Nothing here touches SQLite, backups or sync.
class AutoLyricsScanProgressStore {
  AutoLyricsScanProgressStore({this._preferences});

  @visibleForTesting
  AutoLyricsScanProgressStore.forTesting({
    required AutoLyricsGetString getString,
    required AutoLyricsSetString setString,
  }) : _preferences = null,
       _getStringOverride = getString,
       _setStringOverride = setString;

  static const String key = 'autolyrics.inventory_scan';

  SharedPreferencesAsync? _preferences;
  AutoLyricsGetString? _getStringOverride;
  AutoLyricsSetString? _setStringOverride;

  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  /// Null when nothing was stored. An unreadable document is reported as
  /// [FormatException], never silently treated as a finished scan.
  Future<AutoLyricsScanProgress?> read() async {
    final raw = await (_getStringOverride ?? _platform.getString)(key);
    if (raw == null) return null;
    final progress = AutoLyricsScanProgress.fromJson(jsonDecode(raw));
    if (progress == null) {
      throw const FormatException('Unreadable AutoLyrics scan progress');
    }
    return progress;
  }

  Future<void> write(AutoLyricsScanProgress progress) =>
      (_setStringOverride ?? _platform.setString)(
        key,
        jsonEncode(progress.toJson()),
      );
}

/// How a [AutoLyricsInventoryScan.resume] call ended.
enum AutoLyricsScanStop {
  /// Nothing to do: the scan was never requested.
  notRequested,

  /// The whole library has been examined (now or earlier).
  complete,

  /// Stopped between pages because it was asked to; resumable.
  paused,
}

class AutoLyricsScanRun {
  const AutoLyricsScanRun({
    required this.stop,
    required this.progress,
    this.summary = const AutoLyricsDetectionSummary(),
  });

  final AutoLyricsScanStop stop;
  final AutoLyricsScanProgress? progress;

  /// What this call changed.
  final AutoLyricsDetectionSummary summary;
}

class AutoLyricsInventoryScan {
  AutoLyricsInventoryScan({
    required this.statusStore,
    required this.progressStore,
    this.pageSize = 200,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    if (pageSize < 1) throw ArgumentError.value(pageSize, 'pageSize');
  }

  final SqliteAutoLyricsStatusStore statusStore;
  final AutoLyricsScanProgressStore progressStore;

  /// Songs per page (one transaction each).
  final int pageSize;
  final DateTime Function() _now;

  String _stamp() => _now().toUtc().toIso8601String();

  /// Requests the scan, when AutoLyrics is first enabled. Does not scan.
  /// A scan already requested, running or finished is kept as it is, so
  /// enabling AutoLyrics again never restarts it.
  Future<AutoLyricsScanProgress> begin() async {
    final existing = await progressStore.read();
    if (existing != null) return existing;
    final progress = AutoLyricsScanProgress(startedAt: _stamp());
    await progressStore.write(progress);
    return progress;
  }

  /// Examines the songs not yet examined, a page at a time, saving the
  /// place after every page. [shouldPause] is asked before every page;
  /// when it answers true the scan stops there and the next call goes on
  /// from the same place. Songs added after the scan passed them are
  /// detected at import.
  Future<AutoLyricsScanRun> resume({bool Function()? shouldPause}) async {
    var progress = await progressStore.read();
    if (progress == null) {
      return const AutoLyricsScanRun(
        stop: AutoLyricsScanStop.notRequested,
        progress: null,
      );
    }
    var summary = const AutoLyricsDetectionSummary();
    while (!progress!.isComplete) {
      if (shouldPause?.call() ?? false) {
        return AutoLyricsScanRun(
          stop: AutoLyricsScanStop.paused,
          progress: progress,
          summary: summary,
        );
      }
      final page = await statusStore.detectPage(
        afterSongId: progress.afterSongId,
        limit: pageSize,
      );
      summary += page.summary;
      progress = AutoLyricsScanProgress(
        startedAt: progress.startedAt,
        afterSongId: page.lastSongId ?? progress.afterSongId,
        examined: progress.examined + page.songs,
        completedAt: page.songs < pageSize ? _stamp() : null,
      );
      await progressStore.write(progress);
    }
    return AutoLyricsScanRun(
      stop: AutoLyricsScanStop.complete,
      progress: progress,
      summary: summary,
    );
  }
}
