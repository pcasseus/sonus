import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/application/services/heavy_rotation_service.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';

import '../../support/homecoming_fakes.dart';

final DateTime _now = DateTime(2026, 12, 20, 12);
DateTime _dec(int day, [int hour = 10]) => DateTime(2026, 12, day, hour);
DateTime _nov(int day, [int hour = 10]) => DateTime(2026, 11, day, hour);

class _Harness {
  _Harness(List<QualifiedPlay> plays, {List<LibraryTrack>? tracks}) {
    final ids = {for (final p in plays) p.songId};
    service = HeavyRotationService(
      library: FakeLibrary(tracks: tracks ?? [for (final id in ids) track(id)]),
      qualifiedPlays: FakeQualifiedPlays(writes, plays),
    );
  }

  final WriteLog writes = WriteLog();
  late final HeavyRotationService service;

  Future<HeavyRotationSnapshot> load([DateTime? at]) =>
      service.load(referenceLocal: at ?? _now);
}

List<String> _ids(HeavyRotationSnapshot s) => [
  for (final e in s.entries) e.track.songId,
];

void main() {
  test('rules: at least 2 streams, 3 entries, 10 songs, 7 days', () {
    expect(HeavyRotationRules.minimumMonthStreams, 2);
    expect(HeavyRotationRules.minimumCurrentEntries, 3);
    expect(HeavyRotationRules.maximumEntries, 10);
    expect(HeavyRotationRules.recentDays, 7);
  });

  test('ranks the current month by month streams, month to date', () async {
    final h = _Harness([
      ...plays('a', 3, _dec(2)),
      ...plays('b', 6, _dec(3)),
      ...plays('c', 4, _dec(4)),
      ...plays('once', 1, _dec(19)),
    ]);
    final s = await h.load();

    expect(s.basis, HeavyRotationBasis.currentMonth);
    expect(s.month, MagazineMonth(2026, 12));
    expect(s.status, MagazinePeriodStatus.monthToDate);
    expect(_ids(s), ['b', 'c', 'a'], reason: 'one stream never qualifies');
    expect([for (final e in s.entries) e.rank], [1, 2, 3]);
    expect([for (final e in s.entries) e.monthStreams], [6, 4, 3]);
    expect(h.writes.attempts, isEmpty);
  });

  test('recent streams never outrank month streams', () async {
    // "early" has more month streams; "hot" has all of its in the last
    // seven days. Month streams stay primary: no double counting.
    final h = _Harness([
      ...plays('early', 5, _dec(1)),
      ...plays('hot', 4, _dec(18)),
      ...plays('c', 2, _dec(2)),
    ]);
    final s = await h.load();
    expect(_ids(s).take(2), ['early', 'hot']);
    final hot = s.entries[1];
    expect(hot.monthStreams, 4);
    expect(hot.recentStreams, 4);
    expect(s.entries.first.recentStreams, 0);
  });

  test('recent listening breaks a tie in month streams, before the latest '
      'play', () async {
    // Both have 3 December streams. "steady" has three in the last seven
    // days; "spike" has one, but it is the latest play of all.
    final h = _Harness([
      play('steady', _dec(14)),
      play('steady', _dec(15)),
      play('steady', _dec(16)),
      play('spike', _dec(2)),
      play('spike', _dec(3)),
      play('spike', _dec(19)),
      ...plays('c', 2, _dec(2)),
    ]);
    final s = await h.load();
    expect(_ids(s).take(2), ['steady', 'spike']);
    expect(s.entries.first.recentStreams, 3);
    expect(s.entries[1].recentStreams, 1);
  });

  test('then the latest qualified play, then song id', () async {
    final h = _Harness([
      ...plays('zed', 2, _dec(2)),
      ...plays('abe', 2, _dec(2)),
      ...plays('late', 2, _dec(5)),
    ]);
    expect(_ids(await h.load()), ['late', 'abe', 'zed']);
  });

  test('the recent window is the seven calendar days before loading', () async {
    final h = _Harness([
      ...plays('a', 2, _dec(13, 11)), // 7 days and 1 hour before
      ...plays('b', 2, _dec(13, 13)), // inside
      ...plays('c', 2, _dec(2)),
    ]);
    final s = await h.load();
    final byId = {for (final e in s.entries) e.track.songId: e};
    expect(byId['a']!.recentStreams, 0);
    expect(byId['b']!.recentStreams, 2);
    expect(s.recentWindowStartUtc, DateTime(2026, 12, 13, 12).toUtc());
    expect(s.recentWindowEndUtc, _now.toUtc());
  });

  test(
    'early in a month, recent plays from last month only break ties',
    () async {
      final h = _Harness([
        ...plays('a', 2, DateTime(2027, 1, 4)),
        ...plays('b', 2, DateTime(2027, 1, 4)),
        ...plays('c', 2, DateTime(2027, 1, 4)),
        ...plays('b', 5, DateTime(2026, 12, 30)),
      ]);
      final s = await h.load(DateTime(2027, 1, 5, 12));
      expect(s.month, MagazineMonth(2027, 1));
      expect([for (final e in s.entries) e.monthStreams], [2, 2, 2]);
      expect(_ids(s).first, 'b', reason: 'December plays count as recent only');
    },
  );

  test('blocked and missing songs are skipped; unavailable ones stay, '
      'not playable', () async {
    final h = _Harness(
      [
        ...plays('blocked', 9, _dec(2)),
        ...plays('missing', 8, _dec(2)),
        ...plays('offline', 7, _dec(2)),
        ...plays('a', 3, _dec(2)),
        ...plays('b', 2, _dec(2)),
      ],
      tracks: [
        track('blocked', blocked: true),
        track('offline', available: false),
        track('a'),
        track('b'),
      ],
    );
    final s = await h.load();
    expect(_ids(s), ['offline', 'a', 'b']);
    expect(s.entries.first.isPlayable, isFalse);
    expect(s.entries.first.rank, 1);
  });

  test('at most ten songs', () async {
    final h = _Harness([
      for (var i = 0; i < 14; i++) ...plays('s$i', 2 + i, _dec(2)),
    ]);
    final s = await h.load();
    expect(s.entries, hasLength(10));
    expect(s.entries.first.track.songId, 's13');
  });

  group('insufficient current month', () {
    test('shows last month\'s favourites, labelled', () async {
      final h = _Harness([
        ...plays('n1', 4, _nov(5)),
        ...plays('n2', 2, _nov(9)),
        ...plays('d1', 5, _dec(2)),
        ...plays('d2', 2, _dec(2)),
      ]);
      final s = await h.load();
      expect(s.basis, HeavyRotationBasis.previousMonthFallback);
      expect(s.month, MagazineMonth(2026, 11));
      expect(s.status, MagazinePeriodStatus.completedMonth);
      expect(_ids(s), ['n1', 'n2']);
      expect([for (final e in s.entries) e.recentStreams], [0, 0]);
    });

    test('three eligible songs this month is enough', () async {
      final h = _Harness([
        ...plays('n1', 9, _nov(5)),
        ...plays('d1', 2, _dec(2)),
        ...plays('d2', 2, _dec(2)),
        ...plays('d3', 2, _dec(2)),
      ]);
      expect((await h.load()).basis, HeavyRotationBasis.currentMonth);
    });

    test(
      'with no favourites last month, this month\'s few are shown',
      () async {
        final h = _Harness([
          ...plays('d1', 2, _dec(2)),
          ...plays('n1', 1, _nov(3)),
        ]);
        final s = await h.load();
        expect(s.basis, HeavyRotationBasis.currentMonth);
        expect(_ids(s), ['d1']);
      },
    );

    test('empty with nothing in either month', () async {
      final h = _Harness([...plays('old', 9, DateTime(2026, 10, 3))]);
      final s = await h.load();
      expect(s.isEmpty, isTrue);
      expect(s.basis, HeavyRotationBasis.currentMonth);
      expect(s.month, MagazineMonth(2026, 12));
    });

    test('a January list falls back to December of the year before', () async {
      final h = _Harness([...plays('d1', 3, _dec(20))]);
      final s = await h.load(DateTime(2027, 1, 2, 9));
      expect(s.month, MagazineMonth(2026, 12));
      expect(s.basis, HeavyRotationBasis.previousMonthFallback);
    });
  });
}
