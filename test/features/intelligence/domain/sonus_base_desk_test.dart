// Sonus App Update 1.6: Sonus Base's desk writes only what finalized charts
// and published forecasts support, never replays history, and labels every
// prediction.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/intelligence/domain/records/records_ledger.dart';
import 'package:sonus_next/features/intelligence/domain/sonus_base/sonus_base_desk.dart';
import 'package:sonus_next/features/intelligence/domain/sonus_base/sonus_base_post.dart';

final _start = DateTime.utc(2026, 9, 6);

DateTime _week(int n) => _start.add(Duration(days: 7 * n));

FinalizedChartWeek _chart(int n, List<(String, String)> songs) =>
    FinalizedChartWeek(
      weekStartUtc: _week(n),
      weekEndUtc: _week(n + 1),
      entries: [
        for (final (i, (id, artist)) in songs.indexed)
          FinalizedChartEntry(
            entityId: id,
            rank: i + 1,
            title: 'Song $id',
            artistId: artist,
            artistName: 'Artist $artist',
          ),
      ],
    );

List<SonusBasePost> _compose(
  List<FinalizedChartWeek> weeks, {
  required DateTime storiesFrom,
}) {
  final ledger = RecordsLedgerBuilder().build(
    songWeeks: weeks,
    albumWeeks: const [],
  );
  final before = weeks.length < 2
      ? null
      : RecordsLedgerBuilder().build(
          songWeeks: weeks.sublist(0, weeks.length - 1),
          albumWeeks: const [],
        );
  return SonusBaseDesk.compose(
    SonusBaseInputs(
      nowUtc: weeks.last.weekEndUtc.add(const Duration(hours: 1)),
      storiesFromUtc: storiesFrom,
      ledger: ledger,
      ledgerBeforeLatest: before,
      songWeeks: weeks,
      credits: (entry) => {?entry.artistId},
    ),
  );
}

void main() {
  final weeks = [
    for (var n = 0; n < 6; n++)
      _chart(n, [
        if (n < 3) ('a', 'x') else ('b', 'y'),
        if (n < 3) ('b', 'y') else ('a', 'x'),
        ('c', 'z'),
      ]),
  ];

  test('history before the start is never told as news', () {
    final posts = _compose(weeks, storiesFrom: _week(6));
    expect(
      posts.where((p) => p.kind.isHistorical),
      isEmpty,
      reason: 'every record event happened before Sonus Base started',
    );
  });

  test('the same inputs always give the same posts with the same ids', () {
    final first = _compose(weeks, storiesFrom: _week(3));
    final second = _compose(weeks, storiesFrom: _week(3));
    expect(first.map((p) => p.id), second.map((p) => p.id));
    expect(first.map((p) => p.headline), second.map((p) => p.headline));
    expect(first.map((p) => p.id).toSet(), hasLength(first.length));
  });

  test('posts are history, never projections, without a forecast', () {
    final posts = _compose(weeks, storiesFrom: _week(0));
    expect(posts, isNotEmpty);
    expect(posts.where((p) => p.speculative), isEmpty);
    for (final post in posts) {
      expect(post.headline.trim(), isNotEmpty);
      expect(post.id, startsWith('base:'));
    }
  });

  test('a post survives storage exactly as published', () {
    final post = _compose(weeks, storiesFrom: _week(0)).first;
    final row = post.toRow(DateTime.utc(2026, 12, 11));
    final back = SonusBasePost.fromRow(row)!;
    expect(back.id, post.id);
    expect(back.kind, post.kind);
    expect(back.headline, post.headline);
    expect(back.body, post.body);
    expect(back.speculative, post.speculative);
    expect(back.facts.map((f) => f.value), post.facts.map((f) => f.value));
  });

  test('predictions are always labelled as projections', () {
    for (final kind in SonusBaseKind.values.where((k) => k.alwaysSpeculative)) {
      final post = SonusBasePost(
        id: 'base:test:${kind.name}',
        kind: kind,
        occurredAt: _week(1),
        headline: 'A projection',
        subjects: const [],
        speculative: true,
      );
      expect(post.status, 'PROJECTION');
      expect(post.kicker, contains('FORECAST'));
    }
  });
}
