// App Update 1.6 Trophy Case: Sonus Records as a gallery of awards on
// shelves. Presentation only; every value here comes from the real
// RecordsLedgerBuilder over fictional chart weeks.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/features/charts/presentation/editorial/sonus_base_stories.dart';
import 'package:sonus_next/features/intelligence/domain/listening_facts.dart';
import 'package:sonus_next/features/intelligence/domain/records/records_ledger.dart';
import 'package:sonus_next/features/intelligence/domain/sonus_base/sonus_base_post.dart';
import 'package:sonus_next/features/intelligence/presentation/pages/records_ledger_page.dart';
import 'package:sonus_next/features/intelligence/presentation/pages/sonus_base_story_page.dart';
import 'package:sonus_next/features/intelligence/presentation/records/record_detail_page.dart';
import 'package:sonus_next/features/intelligence/presentation/records/trophy_catalog.dart';
import 'package:sonus_next/features/intelligence/presentation/records/trophy_widgets.dart';

const _fillers = 40;

FinalizedChartWeek _week(
  DateTime start,
  List<(String, String, String)> ranked,
) => FinalizedChartWeek(
  weekStartUtc: start,
  weekEndUtc: start.add(const Duration(days: 7)),
  entries: [
    for (final (i, (id, title, artist)) in ranked.indexed)
      FinalizedChartEntry(
        entityId: id,
        rank: i + 1,
        title: title,
        artistId: 'artist-$artist',
        artistName: artist,
      ),
  ],
);

/// Three song weeks: Madison Beer and Tate McRae each take a No. 1 (a
/// tie), and 42 songs chart every week (a 42-way tie for chart career).
/// No song re-enters, so that record is not set yet.
RecordsLedger _ledger() {
  final fillers = [
    for (var i = 0; i < _fillers; i++)
      (
        'filler-$i',
        'A Remarkably Long Filler Song Title Number $i',
        'Filler Band',
      ),
  ];
  const wings = ('wings', 'angel wings', 'Madison Beer');
  const house = ('house', 'Housewife', 'Tate McRae');
  final start = DateTime.utc(2026, 11, 1, 5);
  DateTime w(int i) => start.add(Duration(days: 7 * i));
  return RecordsLedgerBuilder().build(
    songWeeks: [
      _week(w(0), [wings, house, ...fillers]),
      _week(w(1), [house, wings, ...fillers]),
      _week(w(2), [house, wings, ...fillers]),
    ],
    albumWeeks: [
      _week(w(0), [
        ('locket', 'locket', 'Madison Beer'),
        ('so-close', 'So Close To What', 'Tate McRae'),
      ]),
      _week(w(1), [
        ('locket', 'locket', 'Madison Beer'),
        ('so-close', 'So Close To What', 'Tate McRae'),
      ]),
    ],
  );
}

void main() {
  late RecordsLedger ledger;

  setUp(() => ledger = _ledger());

  Future<void> pump(
    WidgetTester tester, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: SonusThemeFactory.build(spec),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => RecordsLedgerPage(
                      load: () async => ledger,
                      artwork: (_, _) => null,
                    ),
                  ),
                ),
                child: const Text('Open Records'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Records'));
    await tester.pumpAndSettle();
  }

  Future<void> showCollection(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Finder trophy(LedgerRecordType type) =>
      find.byKey(ValueKey<String>('trophy-${type.name}'));

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  // Back up to the collection switch.
  Future<void> toSwitch(WidgetTester tester) async {
    final shelf = find.byKey(const ValueKey('records-ledger-shelf'));
    await tester.scrollUntilVisible(
      shelf,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  group('Trophy Case', () {
    testWidgets('each collection stands its own records on shelves', (
      tester,
    ) async {
      await pump(tester);
      expect(
        find.byKey(const ValueKey('trophy-cabinet-artists')),
        findsOneWidget,
      );
      for (final type in TrophyCollection.artists.types) {
        await scrollTo(tester, trophy(type));
        expect(trophy(type), findsOneWidget, reason: type.name);
      }

      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      expect(
        find.byKey(const ValueKey('trophy-cabinet-songs')),
        findsOneWidget,
      );
      for (final type in TrophyCollection.songs.types) {
        await scrollTo(tester, trophy(type));
        expect(trophy(type), findsOneWidget, reason: type.name);
      }
      // No artist award stands in the song collection.
      expect(trophy(LedgerRecordType.artistNumberOnes), findsNothing);
    });

    testWidgets('a tie names two holders, never dozens', (tester) async {
      await pump(tester);
      // Two artists share Most No. 1 songs: both named, value marked tied.
      final numberOnes = trophy(LedgerRecordType.artistNumberOnes);
      await scrollTo(tester, numberOnes);
      expect(
        find.descendant(
          of: numberOnes,
          matching: find.text('Madison Beer & Tate McRae'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: numberOnes,
          matching: find.text('1 NO. 1 EACH · TIED'),
        ),
        findsOneWidget,
      );

      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      // 42 songs share the longest chart career: counted, not listed.
      final career = trophy(LedgerRecordType.songLongestChartCareer);
      await scrollTo(tester, career);
      expect(
        find.descendant(of: career, matching: find.text('42 songs tied')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: career, matching: find.text('3 WEEKS EACH · TIED')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: career, matching: find.textContaining(' & ')),
        findsNothing,
      );
    });

    testWidgets('an award opens its record page, which lists every holder, '
        'and back returns to the case', (tester) async {
      await pump(tester);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      final career = trophy(LedgerRecordType.songLongestChartCareer);
      await scrollTo(tester, career);
      await tester.tap(career);
      await tester.pumpAndSettle();

      expect(find.byType(RecordDetailPage), findsOneWidget);
      expect(find.text('Held by 42 songs'.toUpperCase()), findsOneWidget);
      // Every holder is on the page (the list scrolls).
      final record = ledger.records[LedgerRecordType.songLongestChartCareer]!;
      expect(record.holders, hasLength(42));
      final last = record.holders.last.name;
      await tester.scrollUntilVisible(
        find.text(last).first,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(last), findsWidgets);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(RecordDetailPage), findsNothing);
      expect(
        find.byKey(const ValueKey('trophy-cabinet-songs')),
        findsOneWidget,
      );
    });

    testWidgets('a cabinet is titled in the singular', (tester) async {
      await pump(tester);
      expect(find.text('ARTIST RECORDS'), findsOneWidget);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      expect(find.text('SONG RECORDS'), findsOneWidget);
    });

    testWidgets('a wide tie lists its holders once, without standings that '
        'repeat them', (tester) async {
      await pump(tester);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      final career = trophy(LedgerRecordType.songLongestChartCareer);
      await scrollTo(tester, career);
      await tester.tap(career);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('record-holders')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('record-standings'), skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets('the record page shows the ledger’s value, standings with '
        'shared ranks, and its history', (tester) async {
      await pump(tester);
      final numberOnes = trophy(LedgerRecordType.artistNumberOnes);
      await scrollTo(tester, numberOnes);
      await tester.tap(numberOnes);
      await tester.pumpAndSettle();

      final record = ledger.records[LedgerRecordType.artistNumberOnes]!;
      expect(record.value, 1);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('record-value'))).data,
        '1 No. 1 each · tied',
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('record-history')),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      // Madison Beer set it, Tate McRae tied it a week later.
      expect(find.text('SET'), findsOneWidget);
      expect(find.text('TIED'), findsOneWidget);
    });

    testWidgets('a record no one holds yet stands dim and does not open', (
      tester,
    ) async {
      expect(ledger.records[LedgerRecordType.songMostReentries]!.value, isNull);
      await pump(tester);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      final reentries = trophy(LedgerRecordType.songMostReentries);
      await scrollTo(tester, reentries);
      expect(
        find.descendant(of: reentries, matching: find.text('NOT SET YET')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: reentries, matching: find.byType(InkWell)),
        findsNothing,
      );
      await tester.tap(reentries, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(RecordDetailPage), findsNothing);
    });

    testWidgets('awards are buttons with their record in words', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      final numberOnes = trophy(LedgerRecordType.artistNumberOnes);
      await scrollTo(tester, numberOnes);
      expect(
        tester.getSemantics(numberOnes),
        matchesSemantics(
          label:
              'Most No. 1 songs. Madison Beer & Tate McRae. '
              '1 No. 1 each · tied. Opens the record.',
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(tester.getSize(numberOnes).height, greaterThan(44));
      handle.dispose();
    });

    testWidgets('Record Watch shows equivalent contenders once', (
      tester,
    ) async {
      await pump(tester);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      final groups = WatchGroup.group([
        for (final w in ledger.watch)
          if (TrophyCollection.songs.holds(w.type)) w,
      ]);
      final career = groups
          .where((g) => g.type == LedgerRecordType.songLongestChartCareer)
          .toList();
      expect(career, hasLength(1));
      expect(career.single.contenders.length, greaterThan(2));
      expect(career.single.who, endsWith('songs'));
      await scrollTo(tester, find.byKey(const ValueKey('record-watch')));
      expect(
        find.textContaining('Nothing here is official until'),
        findsOneWidget,
      );
    });

    for (final id in SonusThemeId.values) {
      testWidgets('${id.label}: every collection fits 320dp at 2x text', (
        tester,
      ) async {
        await pump(
          tester,
          spec: SonusAppearanceSpec(themeId: id),
          size: const Size(320, 900),
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        for (final label in ['Songs', 'Albums']) {
          await toSwitch(tester);
          await showCollection(tester, label);
          expect(tester.takeException(), isNull, reason: label);
          await scrollTo(
            tester,
            find.byKey(const ValueKey('record-watch')),
          ).catchError((_) {});
          expect(tester.takeException(), isNull, reason: label);
        }
      });
    }

    testWidgets('with reduced motion the case still works', (tester) async {
      await pump(tester, spec: const SonusAppearanceSpec(reduceMotion: true));
      final numberOnes = trophy(LedgerRecordType.artistNumberOnes);
      await scrollTo(tester, numberOnes);
      await tester.tap(numberOnes);
      await tester.pumpAndSettle();
      expect(find.byType(RecordDetailPage), findsOneWidget);
    });

    testWidgets('an empty book says so', (tester) async {
      ledger = RecordsLedger.empty;
      await pump(tester);
      expect(
        find.byKey(const ValueKey('records-ledger-empty')),
        findsOneWidget,
      );
    });
  });

  group('Sonus Base stories', () {
    Future<void> openStory(WidgetTester tester, SonusBasePost post) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          home: SonusBaseStoryPage(
            story: SonusBaseStories.of(post),
            post: post,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('sonus-base-open-records'));
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button);
      // The page shows its loading state without Sonus Base; that spins.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    SonusBasePost post(String id, SonusBaseKind kind) => SonusBasePost(
      id: id,
      kind: kind,
      occurredAt: DateTime.utc(2026, 12, 6),
      headline: 'A fictional headline',
      subjects: const [],
    );

    testWidgets('a record story opens that record, not the whole case', (
      tester,
    ) async {
      await openStory(
        tester,
        post(
          'base:ledger:songLongestNumberOneRun|broken|1|x|5',
          SonusBaseKind.historyMade,
        ),
      );
      expect(
        find.byKey(const ValueKey('record-detail-songLongestNumberOneRun')),
        findsOneWidget,
      );
    });

    testWidgets('any other historical story opens the Trophy Case', (
      tester,
    ) async {
      await openStory(
        tester,
        post('base:career:artist-x', SonusBaseKind.careerComparison),
      );
      expect(find.byKey(const ValueKey('records-ledger-page')), findsOneWidget);
    });
  });

  group('Trophy catalogue', () {
    test('every record has one award form, the same every time', () {
      for (final type in LedgerRecordType.values) {
        expect(type.form, type.form);
      }
      expect(LedgerRecordType.artistNumberOnes.form, TrophyForm.cup);
      expect(
        LedgerRecordType.songLongestChartCareer.form,
        TrophyForm.goldRecord,
      );
      expect(LedgerRecordType.songMostReentries.form, TrophyForm.plaque);
    });

    test('every record belongs to exactly one collection', () {
      for (final type in LedgerRecordType.values) {
        expect(
          TrophyCollection.values.where((c) => c.holds(type)),
          hasLength(1),
          reason: type.name,
        );
      }
    });

    test('compact names: one, two, then a count', () {
      expect(compactNames(['A'], RecordSubject.song), 'A');
      expect(compactNames(['A', 'B'], RecordSubject.artist), 'A & B');
      expect(
        compactNames(['A', 'B', 'C'], RecordSubject.album, tied: true),
        '3 albums tied',
      );
      expect(compactNames(['A', 'B', 'C'], RecordSubject.artist), '3 artists');
    });

    test('values read naturally', () {
      expect(
        recordValueLabel(LedgerRecordType.songLongestChartCareer, 1),
        '1 week',
      );
      expect(recordValueLabel(LedgerRecordType.songHighestDebut, 3), 'No. 3');
      expect(
        recordValueLabel(LedgerRecordType.songFastestToNumberOne, 0),
        'At debut',
      );
      expect(
        recordValueLabel(LedgerRecordType.artistNumberOnes, 2),
        '2 No. 1s',
      );
      expect(
        recordValueLabel(LedgerRecordType.songMostReentries, 1),
        '1 re-entry',
      );
    });

    test('equal values share a rank', () {
      expect(competitionRanks([5, 5, 4, 3, 3, 1]), [1, 1, 3, 4, 4, 6]);
    });

    test('a Sonus Base story names its record by its id', () {
      expect(
        recordTypeOfPost('base:ledger:songLongestNumberOneRun|broken|1|x|5'),
        LedgerRecordType.songLongestNumberOneRun,
      );
      expect(
        recordTypeOfPost('base:watch:artistNumberOnes:artist-1:1:1'),
        LedgerRecordType.artistNumberOnes,
      );
      expect(recordTypeOfPost('base:surge:artist:x'), isNull);
      expect(recordTypeOfPost('base:ledger:notAType|x'), isNull);
    });

    test('history groups one week’s ties into one row', () {
      final record = ledger.records[LedgerRecordType.songLongestChartCareer]!;
      final rows = RecordHistoryRow.of(record);
      final events = record.events.length;
      expect(rows.length, lessThan(events));
      expect(rows.fold<int>(0, (n, r) => n + r.holderNames.length), events);
    });

    test('"No. 1" is engraved so it never splits across lines', () {
      expect(
        engravedTitle(LedgerRecordType.songFastestToNumberOne),
        isNot(contains('No. 1')),
      );
      expect(
        engravedTitle(LedgerRecordType.songFastestToNumberOne),
        contains('No.\u00A01'),
      );
    });

    test('initials', () {
      expect(initialsOf('Madison Beer'), 'MB');
      expect(initialsOf('Doechii'), 'D');
      expect(initialsOf('Tyler, The Creator'), 'TC');
    });
  });
}
