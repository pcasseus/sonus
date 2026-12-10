// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the full correction
// impact preview is READ-ONLY (proved by the listening database file's
// sha256, its rows and the copy being gone) and its figures are the app's
// own on a synthetic fixture.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/application/services/correction_impact/chart_correction_impact_previewer.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/services/sqlite_correction_preview_copies.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/domain/moments/correction_moment_guard.dart';
import 'package:sonus_next/features/library/data/daos/library_query_dao.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_query_repository.dart';

import '../../support/synthetic_listening_fixtures.dart';

/// Week of Sunday 2026-11-01 (local) is complete by "now".
final _now = DateTime(2026, 11, 10, 12);
final _monday = DateTime(2026, 11, 2, 9);
final _tuesday = DateTime(2026, 11, 3, 9);
final _tuesdayLate = DateTime(2026, 11, 3, 10);

String _sha(File file) => sha256.convert(file.readAsBytesSync()).toString();

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late File file;
  late AppDatabase database;
  late SqliteChartCorrectionStore store;
  late ChartCorrectionService service;

  /// Synthetic listening: B (Artist Y) 10 plays Monday, A (Artist X) 12
  /// plays Tuesday from 09:00 (#1 from its 11th), C (Artist Z) 9 plays
  /// Tuesday from 10:00 (#3).
  Future<Map<String, List<String>>> seed() async {
    final db = await database.database;
    final listening = SyntheticListening(db);
    final ids = <String, List<String>>{};
    Future<void> listen(
      String song,
      String artist,
      String album,
      DateTime from,
      int count,
    ) async {
      ids[song] = await listening.listen(
        song: song,
        artist: artist,
        album: album,
        fromLocal: from,
        count: count,
      );
    }

    await listen('b', 'y', 'q', _monday, 10);
    await listen('a', 'x', 'p', _tuesday, 12);
    await listen('c', 'z', 'r', _tuesdayLate, 9);

    // The Moments Sonus told as it went (the 1.5 recorder, no correction).
    await AllTimeMomentService(
      qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
      library: SqliteLibraryQueryRepository(LibraryQueryDao(db)),
      moments: SqliteChartMomentRepository(database),
      playbackSessions: SqlitePlaybackSessionRepository(PlaybackSessionDao(db)),
      activationUtc: DateTime.utc(2026, 10, 1),
      now: () => _tuesdayLate.add(const Duration(hours: 1)),
      corrections: store,
    ).record(referenceLocal: _tuesdayLate.add(const Duration(hours: 1)));
    return ids;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sonus_impact_preview_');
    await databaseFactoryFfi.setDatabasesPath(dir.path);
    file = File(path.join(dir.path, 'listening.db'));
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: file.path,
    );
    store = SqliteChartCorrectionStore(database, nowUtc: () => _now.toUtc());
    service = ChartCorrectionService(
      store: store,
      changes: LibraryChangeSignal(),
      impact: ChartCorrectionImpactPreviewer(
        copies: SqliteCorrectionPreviewCopies(
          database,
          databaseFactory: databaseFactoryFfi,
        ),
        nowLocal: () => _now,
        momentsActivationUtc: DateTime.utc(2026, 10, 1),
      ),
    );
  });

  tearDown(() async {
    await database.close();
    await dir.delete(recursive: true);
  });

  RemoveSessionsRequest removeLastFourOfA(Map<String, List<String>> ids) =>
      RemoveSessionsRequest(
        id: 'review-1',
        song: const ChartCorrectionSong(
          songId: 'song-a',
          title: 'Synthetic a',
          artistName: 'Synthetic Artist x',
        ),
        playIds: ids['a']!.sublist(8),
      );

  Future<Map<String, Object?>> rowCounts() async {
    final db = await database.database;
    Future<int> count(String table) async =>
        (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n']!
            as int;
    return {
      for (final table in [
        DatabaseTables.chartCorrections,
        DatabaseTables.chartCorrectionPlays,
        DatabaseTables.chartMomentEvents,
        DatabaseTables.qualifiedPlays,
        DatabaseTables.playbackSessions,
      ])
        table: await count(table),
      'data_version': (await db.rawQuery('PRAGMA data_version')).single.values
          .single,
    };
  }

  test('READ-ONLY: the listening database file, its rows and its totals '
      'are unchanged, and the copy is gone', () async {
    final ids = await seed();
    final rowsBefore = await rowCounts();
    final hashBefore = _sha(file);
    final copy = File(
      path.join(dir.path, SqliteCorrectionPreviewCopies.fileName),
    );

    final impact = await service.impact(removeLastFourOfA(ids));
    expect(impact.lifetimeStreams.after, 8, reason: 'it did compute');

    expect(_sha(file), hashBefore, reason: 'not one byte written');
    expect(await rowCounts(), rowsBefore);
    expect(await store.effectiveTotal('song-a'), 12);
    expect(await store.history(), isEmpty);
    expect(copy.existsSync(), isFalse, reason: 'the copy is deleted');

    // Previewing again computes the same and still writes nothing.
    final again = await service.impact(removeLastFourOfA(ids));
    expect(again.sonus100.rank.after, impact.sonus100.rank.after);
    expect([for (final m in again.moments) m.classified.key], [
      for (final m in impact.moments) m.classified.key,
    ]);
    expect(_sha(file), hashBefore);
  });

  test('a request that cannot be made is refused, and the copy is still '
      'deleted', () async {
    await seed();
    final hashBefore = _sha(file);
    await expectLater(
      service.impact(
        RemoveSessionsRequest(
          id: 'review-x',
          song: const ChartCorrectionSong(
            songId: 'song-a',
            title: 'Synthetic a',
            artistName: 'Synthetic Artist x',
          ),
          playIds: const ['no-such-play'],
        ),
      ),
      throwsA(isA<ChartCorrectionRejected>()),
    );
    expect(_sha(file), hashBefore);
    expect(
      File(
        path.join(dir.path, SqliteCorrectionPreviewCopies.fileName),
      ).existsSync(),
      isFalse,
    );
  });

  test('exact figures on every surface it computes', () async {
    final ids = await seed();
    final impact = await service.impact(removeLastFourOfA(ids));

    expect(impact.songTitle, 'Synthetic a');
    expect(impact.artistName, 'Synthetic Artist x');
    expect(impact.albumTitle, 'Synthetic Album p');

    // Song Stats / ledger.
    expect((impact.lifetimeStreams.before, impact.lifetimeStreams.after), (
      12,
      8,
    ));
    // Sonus 100: #1 → #3 (B and C pass it); its peak is #2 in the
    // corrected history (it never passes B).
    final place = impact.sonus100;
    expect((place.rank.before, place.rank.after), (1, 3));
    expect((place.peak.before, place.peak.after), (1, 2));
    expect((place.streams.before, place.streams.after), (12, 8));
    expect(place.bubblingUnderAfter, isFalse);
    expect(impact.otherSongsMoved, 2);

    // Albums & EPs.
    final album = impact.album!;
    expect((album.rank.before, album.rank.after), (1, 3));
    expect(impact.otherAlbumsMoved, 2);
    expect((impact.albumStreams.before, impact.albumStreams.after), (12, 8));

    // Artist rankings.
    expect((impact.artistLifetime.before, impact.artistLifetime.after), (
      1,
      3,
    ));
    expect((
      impact.artistLifetimeStreams.before,
      impact.artistLifetimeStreams.after,
    ), (12, 8));
    expect((impact.artistWeek.before, impact.artistWeek.after), (1, 3));
    expect(impact.otherArtistsMoved, 2);

    // Weekly history: the completed week of 1 Nov, reconstructed.
    final week = impact.weeks.single;
    expect(week.weekStartUtc, DateTime(2026, 11, 1).toUtc());
    expect((week.rank.before, week.rank.after), (1, 3));
    expect((week.lifetime.before, week.lifetime.after), (12, 8));
    expect(week.recorded, isFalse);
    expect(week.othersChanged, 2);

    // Song Stats: one chart week and one month change.
    expect(impact.songWeeksChanged, 1);
    expect(impact.songMonthsChanged, 1);

    // Chart Journey: never #1 in the corrected history.
    expect(impact.journeyNumberOneDays.after, 0);
    expect(impact.journeyPeak.after, 2);

    // Moments: A's #1 is retracted (class 2); C reaching #2 for the first
    // time is newly implied (class 3), with the correction as provenance.
    final retracted = {for (final m in impact.retracted) m.classified.key};
    expect(retracted, {
      'alltime|songs|numberOne|song-a|',
      'alltime|songs|careerNumberOne|song-a|',
      'alltime|albums|numberOne|album-p|',
      'alltime|albums|careerNumberOne|album-p|',
      'alltime|artists|topArtist|artist-x|play-21',
    });
    expect(impact.revised, isEmpty);
    expect(
      impact.retracted.every((m) => m.told != null),
      isTrue,
      reason: 'retractions are Moments that were told',
    );
    final implied = impact.implied.toList();
    expect({for (final m in implied) m.classified.key}, {
      'alltime|songs|newPeak|song-c|2',
      'alltime|albums|newPeak|album-r|2',
    });
    for (final m in implied) {
      expect(m.momentClass, CorrectionMomentClass.correctedHistory);
      expect(m.classified.correctionId, 'review-1');
      expect(m.classified.correctionAppliedAtUtc, _now.toUtc());
      expect(m.told, isNull);
      expect(m.corrected, isNotNull);
    }
    expect(impact.momentsKept, greaterThan(0));
  });

  test('without a previewer the review says so (no impact)', () {
    final plain = ChartCorrectionService(
      store: store,
      changes: LibraryChangeSignal(),
    );
    expect(plain.previewsImpact, isFalse);
    expect(service.previewsImpact, isTrue);
  });
}
