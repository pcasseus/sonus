// App Update 1.4: the Sonus Cover Archive store. Weeks are written once,
// in order, from where the archive left off; published issues are numbered
// 1, 2, 3...; nothing is written across a restore; issues round-trip
// exactly.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/homecoming/application/models/cover_archive.dart';
import 'package:sonus_next/features/homecoming/data/sqlite_cover_archive_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _first = CoverArchiveWeek.containing(DateTime(2026, 11, 18));
final _at = DateTime.utc(2026, 12, 7, 9);

CoverArchiveIssue _published(
  CoverArchiveWeek week, {
  CoverArchiveChartContext? chart,
}) => CoverArchiveIssue(
  week: week,
  status: CoverArchiveStatus.published,
  finalizedAtUtc: _at,
  artistId: 'artist-1',
  artistName: 'dUSK & co.',
  artworkPath: 'Z:/art.png',
  headlineId: 'AR-001',
  headline: 'Front and center',
  streams: 14,
  listeningTime: const Duration(hours: 2, minutes: 3),
  isOutrightLeader: true,
  topSongId: 'song-1',
  topSongTitle: 'Glass Hour',
  topSongStreams: 9,
  chart: chart,
);

CoverArchiveIssue _unpublished(CoverArchiveWeek week) =>
    CoverArchiveIssue.unpublished(
      week: week,
      reason: CoverArchiveUnpublishedReason.belowThreshold,
      finalizedAtUtc: _at,
    );

void main() {
  sqfliteFfiInit();
  late AppDatabase app;
  late SqliteCoverArchiveRepository store;

  setUp(() {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    store = SqliteCoverArchiveRepository(app);
  });
  tearDown(() => app.close());

  test('weeks are Monday to Sunday, with stable ids', () {
    expect(_first.id, '2026-11-16');
    expect(_first.sundayId, '2026-11-22');
    expect(CoverArchiveWeek.containing(DateTime(2026, 11, 22, 23, 59)), _first);
    expect(CoverArchiveWeek.containing(DateTime(2026, 11, 23)), _first.next);
    expect(CoverArchiveWeek.tryParse('2026-11-16'), _first);
    expect(CoverArchiveWeek.tryParse('2026-11-17'), isNull, reason: 'Tue');
    expect(CoverArchiveWeek.tryParse('16/11/2026'), isNull);
    expect(_first.hasEndedAt(DateTime(2026, 11, 22, 23, 59)), isFalse);
    expect(_first.hasEndedAt(DateTime(2026, 11, 23)), isTrue);
    // Across the end of daylight saving (US, 2026-11-01) a week is still
    // seven calendar days.
    final dst = CoverArchiveWeek.containing(DateTime(2026, 11, 1));
    expect(dst.id, '2026-10-26');
    expect(dst.next.id, '2026-11-02');
  });

  test('begins once; later calls keep the first beginning', () async {
    expect(await store.readState(), isNull);
    final state = await store.begin(nowUtc: _at, firstWeek: _first);
    expect(state.firstWeek, _first);
    expect(state.decidedThrough, isNull);
    expect(state.nextWeek, _first);
    final again = await store.begin(
      nowUtc: _at.add(const Duration(days: 30)),
      firstWeek: _first.next.next,
    );
    expect(again.firstWeek, _first);
    expect(again.activatedAtUtc, _at);
  });

  test('writes consecutive weeks once, numbering published issues; the '
      'state moves on; issues read back exactly, newest first', () async {
    await store.begin(nowUtc: _at, firstWeek: _first);
    final chart = CoverArchiveChartContext(
      weekStartUtc: DateTime.utc(2026, 11, 15),
      weekEndUtc: DateTime.utc(2026, 11, 22),
      songId: 'song-1',
      songTitle: 'Glass Hour',
      rank: 4,
    );
    final written = await store.finalize([
      _published(_first, chart: chart),
      _unpublished(_first.next),
      _published(_first.next.next),
    ], restoreGeneration: store.restoreGeneration);
    expect(written.map((i) => i.issueNumber), [1, null, 2]);
    final state = (await store.readState())!;
    expect(state.decidedThrough, _first.next.next);
    expect(state.lastIssueNumber, 2);

    final issues = await store.readIssues();
    expect(issues.map((i) => i.week), [_first.next.next, _first.next, _first]);
    expect(issues.last, _published(_first, chart: chart).numbered(1));
    expect(issues[1], _unpublished(_first.next));

    // The same weeks again: refused, nothing changes.
    expect(
      await store.finalize([
        _published(_first),
      ], restoreGeneration: store.restoreGeneration),
      isEmpty,
    );
    // A gap is refused too: weeks are decided in order.
    expect(
      await store.finalize([
        _published(_first.next.next.next.next),
      ], restoreGeneration: store.restoreGeneration),
      isEmpty,
    );
    final next = await store.finalize([
      _published(_first.next.next.next),
    ], restoreGeneration: store.restoreGeneration);
    expect(next.single.issueNumber, 3);
  });

  test('nothing is written across a restore', () async {
    await store.begin(nowUtc: _at, firstWeek: _first);
    final stale = store.restoreGeneration;
    await app.mutationCoordinator.runExclusiveRestore(() async {});
    expect(
      await store.finalize([_published(_first)], restoreGeneration: stale),
      isEmpty,
    );
    expect(await store.readIssues(), isEmpty);
  });

  test('a deleted issue is never decided again, and its number is never '
      'reused', () async {
    await store.begin(nowUtc: _at, firstWeek: _first);
    await store.finalize([
      _published(_first),
      _published(_first.next),
    ], restoreGeneration: store.restoreGeneration);
    final db = await app.database;
    await db.delete(
      DatabaseTables.magazineCoverIssues,
      where: 'week_start = ?',
      whereArgs: [_first.next.id],
    );
    expect(
      await store.finalize([
        _published(_first.next),
      ], restoreGeneration: store.restoreGeneration),
      isEmpty,
    );
    final later = await store.finalize([
      _published(_first.next.next),
    ], restoreGeneration: store.restoreGeneration);
    expect(later.single.issueNumber, 3);
  });

  test('weeks restored from a backup past the state are kept and not '
      'decided again', () async {
    await store.begin(nowUtc: _at, firstWeek: _first);
    final db = await app.database;
    // A backup brought back weeks the state has not reached.
    await db.insert(DatabaseTables.magazineCoverIssues, {
      'week_start': _first.next.id,
      'week_end': _first.next.sundayId,
      'status': 'unpublished',
      'unpublished_reason': 'noListening',
      'finalized_at_utc': _at.toIso8601String(),
    });
    expect(
      await store.finalize([
        _published(_first),
      ], restoreGeneration: store.restoreGeneration),
      isEmpty,
    );
    final next = await store.finalize([
      _published(_first.next.next),
    ], restoreGeneration: store.restoreGeneration);
    expect(next.single.week, _first.next.next);
  });
}
