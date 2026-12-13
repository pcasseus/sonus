// 1.6 production polish (owner direction 2026-12-12): a stream removed by
// Chart Administration no longer influences any active listening history
// or statistic. The representative case is the owner's FTH (Thumb In Thumb
// Out) removals of Dec 10, 2026: 13 sessions, then 1 more, of the song's
// 14 plays heard Dec 8-10.
//
// Before the change those sessions kept their listening time in Insights,
// stayed listed in Listening History and kept their segments in every
// listening-time figure. The ledger excludes them as soon as the removal
// is made; RemovedStreamPurge then deletes them permanently (see
// permanent_stream_removal_test.dart). Disposable databases only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/analytics/application/models/analytics_period.dart';
import 'package:sonus_next/features/analytics/application/services/analytics_summary_service.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_listening_segment_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/recovery/application/models/backup_table_coverage.dart';

const _fth = ChartCorrectionSong(
  songId: 'song-fth',
  title: 'FTH (Thumb In Thumb Out)',
  artistName: 'RealDimez',
);

class _Repos {
  _Repos(this.app, Database db)
    : plays = SqliteQualifiedPlayRepository(
        QualifiedPlayDao(db),
        appDatabase: app,
      ),
      sessions = SqlitePlaybackSessionRepository(
        PlaybackSessionDao(db),
        appDatabase: app,
      ),
      segments = SqlitePlaybackListeningSegmentRepository(
        PlaybackListeningSegmentDao(db),
        appDatabase: app,
      ),
      ledger = SqliteChartCorrectionStore(
        app,
        nowUtc: () => DateTime.utc(2026, 12, 11, 1, 4),
      );

  final AppDatabase app;
  final SqliteQualifiedPlayRepository plays;
  final SqlitePlaybackSessionRepository sessions;
  final SqlitePlaybackListeningSegmentRepository segments;
  final SqliteChartCorrectionStore ledger;

  static Future<_Repos> open(String path) async {
    final app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    return _Repos(app, await app.database);
  }

  Future<Duration> minutes() async =>
      (await AnalyticsSummaryService(qualifiedPlays: plays).load(
        period: AnalyticsPeriod.lifetime,
        referenceLocal: DateTime(2026, 12, 12, 12),
      )).qualifiedListeningDuration;

  Future<Set<String>> historyIds() async => {
    for (final s in await sessions.getHistoryPage(limit: 100)) s.id,
  };

  Future<Duration> segmentTime() async {
    var total = Duration.zero;
    for (final segment in await segments.getAll()) {
      total += segment.listenedDuration;
    }
    return total;
  }
}

var _n = 0;

/// One three-minute qualified play of [songId] at [at], with its session
/// and listening segment.
Future<String> _play(Database db, String songId, DateTime at) async {
  final n = ++_n;
  final stamp = at.toUtc().toIso8601String();
  final end = at.add(const Duration(minutes: 3)).toUtc().toIso8601String();
  await db.insert(DatabaseTables.playbackSessions, {
    'id': 'session-$n',
    'song_id': songId,
    'artist_id': 'artist',
    'album_id': 'album',
    'album_edition_id': 'edition',
    'song_title': songId,
    'artist_name': 'Artist',
    'album_title': 'Album',
    'album_edition_title': 'Album',
    'started_at': stamp,
    'ended_at': end,
    'listened_duration_ms': 180000,
    'track_duration_ms': 180000,
    'final_position_ms': 180000,
    'end_reason': 'completed',
    'source_context': 'library',
    'created_at': stamp,
    'updated_at': stamp,
  });
  await db.insert(DatabaseTables.playbackListeningSegments, {
    'id': 'segment-$n',
    'playback_session_id': 'session-$n',
    'started_at': stamp,
    'ended_at': end,
    'listened_duration_ms': 180000,
    'created_at': stamp,
    'updated_at': stamp,
  });
  await db.insert(DatabaseTables.qualifiedPlays, {
    'id': 'play-$n',
    'playback_session_id': 'session-$n',
    'song_id': songId,
    'artist_id': 'artist',
    'album_id': 'album',
    'album_edition_id': 'edition',
    'qualified_at': stamp,
    'listened_duration_ms': 180000,
    'track_duration_ms': 180000,
    'created_at': stamp,
  });
  return 'play-$n';
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late String path;
  late List<String> fth;
  late List<String> kept;

  setUp(() async {
    _n = 0;
    dir = await Directory.systemTemp.createTemp('sonus-removed-');
    path = '${dir.path}/sonus.db';
    final repos = await _Repos.open(path);
    final db = await repos.app.database;
    fth = [
      for (var i = 0; i < 11; i++)
        await _play(db, _fth.songId, DateTime.utc(2026, 12, 8, 21, i * 3)),
      for (var i = 0; i < 2; i++)
        await _play(db, _fth.songId, DateTime.utc(2026, 12, 9, 1, 50 + i * 3)),
      await _play(db, _fth.songId, DateTime.utc(2026, 12, 10, 13, 9)),
    ];
    // Legitimate plays: FTH after the removals, and another song.
    kept = [
      await _play(db, _fth.songId, DateTime.utc(2026, 12, 11, 21, 24)),
      await _play(db, 'song-other', DateTime.utc(2026, 12, 9, 12)),
    ];
    await repos.app.close();
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  Future<void> removeAsOnDec10(_Repos repos) async {
    await repos.ledger.apply(
      RemoveSessionsRequest(id: 'r1', song: _fth, playIds: fth.take(13)),
    );
    await repos.ledger.apply(
      RemoveSessionsRequest(id: 'r2', song: _fth, playIds: fth.skip(13)),
    );
  }

  test('before any removal every stream counts everywhere', () async {
    final repos = await _Repos.open(path);
    try {
      expect(await repos.plays.getAll(), hasLength(16));
      expect(await repos.minutes(), const Duration(minutes: 48));
      expect(await repos.historyIds(), hasLength(16));
      expect(await repos.segmentTime(), const Duration(minutes: 48));
    } finally {
      await repos.app.close();
    }
  });

  test('removed FTH streams leave streams, listening time, Listening History '
      'and segments; legitimate plays stay', () async {
    final repos = await _Repos.open(path);
    try {
      await removeAsOnDec10(repos);

      final counted = {for (final p in await repos.plays.getAll()) p.id};
      expect(counted, kept.toSet());
      // 2 legitimate plays of 3 minutes (48 before).
      expect(await repos.minutes(), const Duration(minutes: 6));
      expect(await repos.historyIds(), {'session-15', 'session-16'});
      expect(await repos.segmentTime(), const Duration(minutes: 6));
      expect(
        {for (final s in await repos.sessions.getAll()) s.id},
        {'session-15', 'session-16'},
      );
      // Account attachment still sees every session; nothing was deleted.
      expect(await repos.sessions.getAllIncludingRemoved(), hasLength(16));
      final db = await repos.app.database;
      expect(await db.query(DatabaseTables.qualifiedPlays), hasLength(16));
    } finally {
      await repos.app.close();
    }
  });

  test('repeating a removal is idempotent and a removed play cannot be '
      'removed twice', () async {
    final repos = await _Repos.open(path);
    try {
      await removeAsOnDec10(repos);
      final again = await repos.ledger.apply(
        RemoveSessionsRequest(id: 'r1', song: _fth, playIds: fth.take(13)),
      );
      expect(again.alreadyMade, isTrue);
      await expectLater(
        repos.ledger.apply(
          RemoveSessionsRequest(id: 'r3', song: _fth, playIds: [fth.first]),
        ),
        throwsA(isA<ChartCorrectionRejected>()),
      );
      expect(await repos.ledger.history(), hasLength(2));
      expect(await repos.minutes(), const Duration(minutes: 6));
      expect(await repos.historyIds(), hasLength(2));
    } finally {
      await repos.app.close();
    }
  });

  test('after a restart the removed streams stay out', () async {
    final first = await _Repos.open(path);
    await removeAsOnDec10(first);
    await first.app.close();

    final reopened = await _Repos.open(path);
    try {
      expect(await reopened.plays.getAll(), hasLength(2));
      expect(await reopened.minutes(), const Duration(minutes: 6));
      expect(await reopened.historyIds(), hasLength(2));
      expect(await reopened.segmentTime(), const Duration(minutes: 6));
    } finally {
      await reopened.app.close();
    }
  });

  test('a removal cannot be undone: the streams stay out', () async {
    final repos = await _Repos.open(path);
    try {
      await removeAsOnDec10(repos);
      final removal = (await repos.ledger.history()).firstWhere(
        (c) => c.playCount == 13,
      );
      await expectLater(
        repos.ledger.apply(
          UndoCorrectionRequest(id: 'u1', correctionId: removal.id),
        ),
        throwsA(isA<ChartCorrectionRejected>()),
      );
      expect(await repos.plays.getAll(), hasLength(2));
      expect(await repos.minutes(), const Duration(minutes: 6));
      expect(await repos.historyIds(), hasLength(2));
    } finally {
      await repos.app.close();
    }
  });

  test('backups carry the removal ledger, so a restore keeps them out', () {
    final portable = BackupCoverageContract.portableTableNames;
    expect(portable, contains(DatabaseTables.chartCorrections));
    expect(portable, contains(DatabaseTables.chartCorrectionPlays));
    expect(portable, contains(DatabaseTables.qualifiedPlays));
  });
}
