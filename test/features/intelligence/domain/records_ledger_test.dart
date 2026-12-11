// Sonus App Update 1.6: the Records Ledger is reconstructed week by week
// from finalized charts, with ties, chronology and attribution.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/intelligence/domain/records/records_ledger.dart';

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

RecordsLedger _build(
  List<FinalizedChartWeek> weeks, {
  LedgerCredits? credits,
}) => RecordsLedgerBuilder(
  songCredits: credits,
).build(songWeeks: weeks, albumWeeks: const []);

void main() {
  test('an empty history has no records and claims nothing', () {
    final ledger = _build(const []);
    expect(ledger.isEmpty, isTrue);
    expect(ledger.records[LedgerRecordType.artistNumberOnes]!.value, isNull);
    expect(ledger.watch, isEmpty);
  });

  test('the longest No. 1 run is established, extended, then broken', () {
    final ledger = _build([
      _chart(0, [('a', 'x'), ('b', 'y')]),
      _chart(1, [('a', 'x'), ('b', 'y')]),
      _chart(2, [('b', 'y'), ('a', 'x')]),
      _chart(3, [('b', 'y'), ('a', 'x')]),
      _chart(4, [('b', 'y'), ('a', 'x')]),
    ]);
    final run = ledger.records[LedgerRecordType.songLongestNumberOneRun]!;
    expect(run.value, 3);
    expect(run.holders.single.id, 'b');
    expect(run.events.map((e) => e.kind), [
      LedgerEventKind.established,
      LedgerEventKind.extended,
      LedgerEventKind.tied,
      LedgerEventKind.broken,
    ]);
    final broken = run.events.last;
    expect(broken.weekStartUtc, _week(4));
    expect(broken.previousHolders.single.id, 'a');
    expect(broken.previousValue, 2);
    // a reigned from week 0 until b broke it in week 4.
    final aReign = run.reigns.firstWhere((r) => r.holderId == 'a');
    expect(aReign.fromUtc, _week(0));
    expect(aReign.untilUtc, _week(4));
    expect(aReign.value, 2);
    expect(run.reigns.firstWhere((r) => r.holderId == 'b').untilUtc, isNull);
  });

  test('a tie keeps both holders, in the order they reached it', () {
    final ledger = _build([
      _chart(0, [('a', 'x'), ('b', 'y')]),
      _chart(1, [('b', 'y'), ('a', 'x')]),
    ]);
    final ones = ledger.records[LedgerRecordType.artistNumberOnes]!;
    expect(ones.value, 1);
    expect(ones.isTied, isTrue);
    expect(ones.holders.map((h) => h.id), ['x', 'y']);
    expect(ones.events.last.kind, LedgerEventKind.tied);
  });

  test('a gap week breaks a run and makes the return a re-entry', () {
    final ledger = _build([
      _chart(0, [('a', 'x')]),
      _chart(2, [('a', 'x')]),
    ]);
    expect(
      ledger.records[LedgerRecordType.songLongestNumberOneRun]!.value,
      1,
    );
    expect(ledger.records[LedgerRecordType.songWeeksAtNumberOne]!.value, 2);
    expect(ledger.records[LedgerRecordType.songMostReentries]!.value, 1);
  });

  test('fastest to No. 1 and highest debut are records where lower wins', () {
    final ledger = _build([
      _chart(0, [('a', 'x'), ('b', 'y'), ('c', 'z')]),
      _chart(1, [('a', 'x'), ('c', 'z'), ('b', 'y')]),
      _chart(2, [('c', 'z'), ('d', 'w'), ('a', 'x')]),
    ]);
    final fastest = ledger.records[LedgerRecordType.songFastestToNumberOne]!;
    expect(fastest.value, 0);
    expect(fastest.holders.single.id, 'a');
    final debut = ledger.records[LedgerRecordType.songHighestDebut]!;
    expect(debut.value, 1);
    // c climbed from 3 to 2 and from 2 to 1; b fell. The largest climb is 1.
    expect(ledger.records[LedgerRecordType.songLargestClimb]!.value, 1);
  });

  test('a collaboration counts once for each main artist, never twice', () {
    Set<String> credits(FinalizedChartEntry e) =>
        e.entityId == 'duet' ? {'x', 'y'} : {e.artistId!};
    final ledger = _build(
      [
        _chart(0, [('duet', 'x'), ('solo', 'x')]),
        _chart(1, [('duet', 'x'), ('solo', 'x')]),
      ],
      credits: credits,
    );
    final charting = ledger.records[LedgerRecordType.artistChartingSongs]!;
    expect(charting.value, 2);
    expect(charting.holders.single.id, 'x');
    final standings = {for (final s in charting.standings) s.id: s.value};
    expect(standings, {'x': 2, 'y': 1});
    final weeksAtOne = ledger.records[LedgerRecordType.artistWeeksAtNumberOne]!;
    expect({for (final s in weeksAtOne.standings) s.id: s.value}, {
      'x': 2,
      'y': 2,
    });
  });

  test('simultaneous entries count the best single week', () {
    final ledger = _build([
      _chart(0, [('a', 'x'), ('b', 'x'), ('c', 'y')]),
      _chart(1, [('a', 'x'), ('c', 'y')]),
    ]);
    final record =
        ledger.records[LedgerRecordType.artistSimultaneousEntries]!;
    expect(record.value, 2);
    expect(record.holders.single.id, 'x');
  });

  test('a challenger one short of a record, still charting, is watched', () {
    final ledger = _build([
      _chart(0, [('a', 'x'), ('b', 'y')]),
      _chart(1, [('c', 'x'), ('b', 'y')]),
      _chart(2, [('b', 'y'), ('c', 'x')]),
    ]);
    // x has two No. 1 songs (a, c); y has one (b) and is on the chart.
    final watch = ledger.watch
        .where((w) => w.type == LedgerRecordType.artistNumberOnes)
        .toList();
    expect(watch.single.challenger.id, 'y');
    expect(watch.single.gap, 1);
    expect(watch.single.canExtend, isFalse);
  });

  test('the chronology lists every event in the order it happened', () {
    final ledger = _build([
      _chart(0, [('a', 'x')]),
      _chart(1, [('b', 'y'), ('a', 'x')]),
    ]);
    final weeks = ledger.chronology.map((e) => e.weekStartUtc).toList();
    expect(weeks, [...weeks]..sort());
    expect(ledger.firstWeekUtc, _week(0));
    expect(ledger.lastWeekUtc, _week(1));
  });
}
