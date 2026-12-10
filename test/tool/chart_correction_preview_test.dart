// Chart correction preview (App Update 1.5, EXPR-1.5-FINAL-POLISH): shows
// exactly which plays a session removal would take out, and what it would
// change, using the app's own correction store, on a COPY of a device
// database. Nothing is ever written to the database given. To read the
// real ranking engine's answer, the correction is applied to the temporary
// copy alone, which is then discarded; the source's hash is checked
// unchanged at the end.
//
// Runs only with
//   --dart-define=SONUS_CORRECTION_DB=<database file>
//   --dart-define=SONUS_CORRECTION_SONG=<song id>
//   --dart-define=SONUS_CORRECTION_DATE=<YYYY-MM-DD, device-local>
//   --dart-define=SONUS_CORRECTION_AFTER=<HH:MM, device-local, exclusive>
// and optionally SONUS_CORRECTION_OUT=<report.json>. Times are this
// machine's local time, which must be the device's zone (checked against
// SONUS_CORRECTION_ZONE_OFFSET_MINUTES when given).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/schema/sonus100_schema.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_chart_service.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_view_size.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/domain/services/chart_correction_play_window.dart';

import 'support/preview_input_guard.dart';

const String _source = String.fromEnvironment('SONUS_CORRECTION_DB');
const String _permittedBackupDb = String.fromEnvironment(
  'SONUS_PERMITTED_BACKUP_DB',
);
const String _song = String.fromEnvironment('SONUS_CORRECTION_SONG');
const String _date = String.fromEnvironment('SONUS_CORRECTION_DATE');
const String _after = String.fromEnvironment('SONUS_CORRECTION_AFTER');
const String _out = String.fromEnvironment('SONUS_CORRECTION_OUT');
const String _offset = String.fromEnvironment(
  'SONUS_CORRECTION_ZONE_OFFSET_MINUTES',
);

String _hash(File f) => sha256.convert(f.readAsBytesSync()).toString();

String _local(DateTime utc) => utc.toLocal().toIso8601String();

/// Sunday 00:00 local of the chart week holding [local].
DateTime _weekStart(DateTime local) {
  final day = DateTime(local.year, local.month, local.day);
  return day.subtract(Duration(days: day.weekday % 7));
}

void main() {
  sqfliteFfiInit();

  test(
    'previews a session removal by local date and cutoff, on a copy',
    () async {
      // CHART-ADMIN PHASE 2: refuse archives, preferences, auth or session
      // records, and phone_backups but an explicitly permitted DB copy.
      PreviewInputGuard.check(
        _source,
        kind: PreviewInputKind.database,
        permittedBackupCopies: [_permittedBackupDb],
      );
      if (_out.isNotEmpty) {
        PreviewInputGuard.check(
          _out,
          kind: PreviewInputKind.outputFolder,
          permittedBackupCopies: [_permittedBackupDb],
        );
      }
      final source = File(_source);
      final before = _hash(source);
      final temp = Directory.systemTemp.createTempSync('sonus-correction-');
      final copy = source.copySync('${temp.path}/copy.db');
      final app = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: copy.path,
      );
      final store = SqliteChartCorrectionStore(app);
      final db = await app.database;

      final date = DateTime.parse(_date);
      final parts = _after.split(':');
      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);
      final cutoff = DateTime(date.year, date.month, date.day, hour, minute);
      final zoneMinutes = cutoff.timeZoneOffset.inMinutes;
      if (_offset.isNotEmpty) {
        expect(zoneMinutes, int.parse(_offset), reason: 'machine zone');
      }

      final song = (await db.rawQuery(
        'SELECT s.id, s.title, a.id AS artist_id, a.name AS artist '
        'FROM songs s JOIN artists a ON a.id = s.artist_id WHERE s.id = ?',
        [_song],
      )).single;
      final plays = await store.songPlays(_song);
      final dayPlays = [
        for (final p in plays)
          if (p.qualifiedAtUtc.toLocal().year == date.year &&
              p.qualifiedAtUtc.toLocal().month == date.month &&
              p.qualifiedAtUtc.toLocal().day == date.day)
            p,
      ]..sort((a, b) => a.qualifiedAtUtc.compareTo(b.qualifiedAtUtc));
      final chosen = ChartCorrectionPlayWindow.afterLocalTime(
        plays,
        date: date,
        hour: hour,
        minute: minute,
      );
      final chosenIds = {for (final p in chosen) p.playId};

      final sessions = {
        for (final row in await db.rawQuery(
          'SELECT q.id, s.started_at, s.ended_at, s.end_reason, '
          's.listened_duration_ms FROM qualified_plays q '
          'LEFT JOIN playback_sessions s ON s.id = q.playback_session_id '
          'WHERE q.song_id = ?',
          [_song],
        ))
          row['id']! as String: row,
      };

      final preview = await store.preview(
        RemoveSessionsRequest(
          id: 'preview-only',
          song: ChartCorrectionSong(
            songId: _song,
            title: song['title']! as String,
            artistName: song['artist']! as String,
          ),
          playIds: chosenIds,
        ),
      );

      // The Sonus 100 order (AllTimeChartRankingEngine: streams, then the
      // song that reached its count first, i.e. the earlier last counted
      // play, then id), now and with the removal.
      final standings = await db.rawQuery(
        'SELECT song_id, COUNT(*) AS n, MAX(qualified_at) AS last '
        'FROM qualified_plays WHERE ${Sonus100Schema.countedPlay('id')} '
        'GROUP BY song_id',
      );
      final directory = {
        for (final s in await store.songDirectory()) s.songId: s.total,
      };
      int rankOf(String songId, {required bool corrected}) {
        final rows =
            [
              for (final r in standings)
                (
                  id: r['song_id']! as String,
                  total: r['song_id'] == songId && corrected
                      ? preview.resultingTotal
                      : directory[r['song_id']]!,
                  last: r['song_id'] == songId && corrected
                      ? [
                          for (final p in plays)
                            if (p.counted && !chosenIds.contains(p.playId))
                              p.qualifiedAtUtc.toIso8601String(),
                        ].fold<String>('', (a, b) => b.compareTo(a) > 0 ? b : a)
                      : DateTime.parse(
                          r['last']! as String,
                        ).toUtc().toIso8601String(),
                ),
            ]..sort((a, b) {
              final t = b.total.compareTo(a.total);
              if (t != 0) return t;
              final l = a.last.compareTo(b.last);
              return l != 0 ? l : a.id.compareTo(b.id);
            });
        return rows.indexWhere((r) => r.id == songId) + 1;
      }

      final week = _weekStart(cutoff);
      final weekEnd = week.add(const Duration(days: 7));
      final month = DateTime(date.year, date.month);
      final nextMonth = DateTime(date.year, date.month + 1);
      int countIn(DateTime from, DateTime to, {required bool corrected}) => [
        for (final p in plays)
          if (p.counted &&
              !(corrected && chosenIds.contains(p.playId)) &&
              !p.qualifiedAtUtc.toLocal().isBefore(from) &&
              p.qualifiedAtUtc.toLocal().isBefore(to))
            p,
      ].length;

      // The real Sonus 100 (AllTimeChartService, as ChartsScope builds it),
      // before and after the correction, on the copy only.
      final engine = AllTimeChartService(
        qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
        library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
        playbackSessions: SqlitePlaybackSessionRepository(
          PlaybackSessionDao(db),
          appDatabase: app,
        ),
        corrections: store,
      );
      Future<int?> engineRank() async {
        final chart = await engine.load(
          chartType: ChartType.songs,
          referenceLocal: DateTime.now(),
          viewSize: ChartViewSize.top200,
          includeStats: false,
        );
        for (final entry in chart.entries) {
          if (entry.entity.entityId == _song) return entry.rank;
        }
        return null;
      }

      final engineNow = await engineRank();
      await store.apply(
        RemoveSessionsRequest(
          id: 'preview-on-copy',
          song: ChartCorrectionSong(
            songId: _song,
            title: song['title']! as String,
            artistName: song['artist']! as String,
          ),
          playIds: chosenIds,
        ),
      );
      final engineAfter = await engineRank();

      final report = <String, Object?>{
        'source': _source,
        'source_sha256': before,
        'database_version': (await db.rawQuery(
          'PRAGMA user_version',
        )).single.values.single,
        'song': song,
        'zone_offset_minutes': zoneMinutes,
        'zone_name': cutoff.timeZoneName,
        'cutoff_local_exclusive': cutoff.toIso8601String(),
        'cutoff_utc': cutoff.toUtc().toIso8601String(),
        'window_end_local_exclusive': DateTime(
          date.year,
          date.month,
          date.day + 1,
        ).toIso8601String(),
        'plays_that_day': [
          for (final p in dayPlays)
            {
              'play_id': p.playId,
              'qualified_local': _local(p.qualifiedAtUtc),
              'qualified_utc': p.qualifiedAtUtc.toUtc().toIso8601String(),
              'session_started_local':
                  switch (sessions[p.playId]?['started_at']) {
                    final String s => _local(DateTime.parse(s)),
                    _ => null,
                  },
              'end_reason': sessions[p.playId]?['end_reason'],
              'counted_now': p.counted,
              'selected': chosenIds.contains(p.playId),
            },
        ],
        'selected_count': chosen.length,
        'preview': {
          'kind': preview.kind.name,
          'previous_total': preview.previousTotal,
          'resulting_total': preview.resultingTotal,
          'play_count': preview.playCount,
        },
        'sonus100_rank_now': rankOf(_song, corrected: false),
        'sonus100_rank_after': rankOf(_song, corrected: true),
        'engine_rank_now': engineNow,
        'engine_rank_after': engineAfter,
        'chart_week_local': week.toIso8601String(),
        'song_streams_that_chart_week': {
          'now': countIn(week, weekEnd, corrected: false),
          'after': countIn(week, weekEnd, corrected: true),
        },
        'song_streams_that_month': {
          'now': countIn(month, nextMonth, corrected: false),
          'after': countIn(month, nextMonth, corrected: true),
        },
      };
      await app.close();
      expect(_hash(source), before, reason: 'the source is never written');

      final json = const JsonEncoder.withIndent('  ').convert(report);
      File('${temp.path}/report.json').writeAsStringSync(json);
      if (_out.isNotEmpty) File(_out).writeAsStringSync(json);
      // ignore: avoid_print
      print(json);
      expect(preview.playCount, chosen.length);
      // The hand-computed order must agree with the engine.
      expect(engineNow, rankOf(_song, corrected: false));
      expect(engineAfter, rankOf(_song, corrected: true));
    },
    skip: _source.isEmpty ? 'set --dart-define=SONUS_CORRECTION_DB' : false,
  );
}
