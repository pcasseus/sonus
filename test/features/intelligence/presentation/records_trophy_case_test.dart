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
/// two-way tie), and 42 songs chart every week (a 42-way tie for chart
/// career). Madison Beer, Tate McRae and Demi Lovato each chart one album
/// (a three-way tie). No song re-enters, so that record is not set yet.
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
  const albums = [
    ('locket', 'locket', 'Madison Beer'),
    ('so-close', 'So Close To What', 'Tate McRae'),
    ('holy-fvck', 'HOLY FVCK', 'Demi Lovato'),
  ];
  final start = DateTime.utc(2026, 11, 1, 5);
  DateTime w(int i) => start.add(Duration(days: 7 * i));
  return RecordsLedgerBuilder().build(
    songWeeks: [
      _week(w(0), [wings, house, ...fillers]),
      _week(w(1), [house, wings, ...fillers]),
      _week(w(2), [house, wings, ...fillers]),
    ],
    albumWeeks: [_week(w(0), albums), _week(w(1), albums)],
  );
}

/// Each holder's own (fictional) artwork path.
String _art(RecordSubject subject, String id) => '/art/${subject.name}/$id.png';

const _madison = 'artist-Madison Beer';
const _tate = 'artist-Tate McRae';
const _demi = 'artist-Demi Lovato';

void main() {
  late RecordsLedger ledger;

  setUp(() => ledger = _ledger());

  Future<void> pump(
    WidgetTester tester, {
    SonusAppearanceSpec spec = const SonusAppearanceSpec(),
    Size size = const Size(411, 900),
    double textScale = 1,
    RecordArtworkLookup artwork = _art,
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
                      artwork: artwork,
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
  Finder award(LedgerRecordType type, String holderId) =>
      find.byKey(ValueKey<String>('trophy-${type.name}-$holderId'));
  Finder platform(LedgerRecordType type) =>
      find.byKey(ValueKey<String>('trophy-platform-${type.name}'));
  Finder awardsOn(LedgerRecordType type) => find.descendant(
    of: platform(type),
    matching: find.byWidgetPredicate(
      (w) =>
          w is TrophyPressable &&
          (w.key as ValueKey<String>?)?.value.startsWith(
                'trophy-${type.name}-',
              ) ==
              true,
    ),
  );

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

  String? artPath(WidgetTester tester, Finder within, String holderId) => tester
      .widget<RecordArtwork>(
        find.descendant(
          of: within,
          matching: find.byKey(ValueKey<String>('trophy-art-$holderId')),
        ),
      )
      .path;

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

    testWidgets('a sole holder has one award, with their own artwork', (
      tester,
    ) async {
      await pump(tester);
      const type = LedgerRecordType.artistWeeksAtNumberOne;
      final record = ledger.records[type]!;
      expect(record.holders.single.id, _tate);
      await scrollTo(tester, trophy(type));
      expect(platform(type), findsNothing);
      expect(
        artPath(tester, trophy(type), _tate),
        _art(RecordSubject.artist, _tate),
      );
      expect(
        find.descendant(of: trophy(type), matching: find.text('Tate McRae')),
        findsOneWidget,
      );
    });

    testWidgets('two holders: two awards, each their own, on one platform '
        'over one plaque', (tester) async {
      await pump(tester);
      const type = LedgerRecordType.artistNumberOnes;
      await scrollTo(tester, platform(type));
      expect(awardsOn(type), findsNWidgets(2));
      for (final id in [_madison, _tate]) {
        expect(
          artPath(tester, award(type, id), id),
          _art(RecordSubject.artist, id),
          reason: id,
        );
      }
      final plaque = trophy(type);
      expect(
        find.descendant(
          of: plaque,
          matching: find.text('MOST NO.\u00A01 SONGS'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: plaque,
          matching: find.text('Madison Beer · Tate McRae'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: plaque, matching: find.text('1 NO. 1 EACH — TIED')),
        findsOneWidget,
      );
      // The platform has the shelf to itself.
      final shelf = tester.getRect(platform(type));
      final cabinet = tester.getRect(
        find.byKey(const ValueKey('trophy-cabinet-artists')),
      );
      expect(shelf.width, greaterThan(cabinet.width * 0.9));
    });

    testWidgets('three holders: all three awards stand together', (
      tester,
    ) async {
      await pump(tester, size: const Size(384, 832));
      const type = LedgerRecordType.artistChartingAlbums;
      expect(ledger.records[type]!.holders, hasLength(3));
      await scrollTo(tester, platform(type));
      expect(awardsOn(type), findsNWidgets(3));
      final rects = [
        for (final id in [_madison, _tate, _demi])
          tester.getRect(award(type, id)),
      ];
      for (final id in [_madison, _tate, _demi]) {
        expect(
          artPath(tester, award(type, id), id),
          _art(RecordSubject.artist, id),
        );
      }
      // Side by side, equal, not overlapping.
      expect(rects[0].right, lessThanOrEqualTo(rects[1].left));
      expect(rects[1].right, lessThanOrEqualTo(rects[2].left));
      expect(rects[0].width, closeTo(rects[2].width, 0.5));
      expect(
        find.descendant(
          of: trophy(type),
          matching: find.text('3 artists tied'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: trophy(type), matching: find.text('1 ALBUM EACH')),
        findsOneWidget,
      );
      expect(find.byKey(ValueKey('trophy-${type.name}-all')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wide tie shows three awards, counts the rest, and opens '
        'the full gallery', (tester) async {
      await pump(tester);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      const type = LedgerRecordType.songLongestChartCareer;
      final record = ledger.records[type]!;
      expect(record.holders, hasLength(42));
      await scrollTo(tester, platform(type));
      expect(awardsOn(type), findsNWidgets(3));
      expect(
        find.descendant(of: trophy(type), matching: find.text('42 songs tied')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: trophy(type), matching: find.text('3 WEEKS EACH')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: platform(type),
          matching: find.textContaining(' · A Remarkably'),
        ),
        findsNothing,
      );
      final all = find.byKey(ValueKey('trophy-${type.name}-all'));
      await scrollTo(tester, all);
      expect(find.text('View all 42 holders'), findsOneWidget);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('record-holders-gallery-${type.name}')),
        findsOneWidget,
      );
      final last = record.holders.last.name;
      await tester.scrollUntilVisible(
        find.text(last),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(last), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(platform(type), findsOneWidget);
    });

    testWidgets('each award of a shared record opens the record; so does '
        'its plaque; back returns to the case', (tester) async {
      await pump(tester);
      const type = LedgerRecordType.artistNumberOnes;
      for (final target in [award(type, _tate), trophy(type)]) {
        await scrollTo(tester, target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('record-detail-${type.name}')),
          findsOneWidget,
        );
        // The hero honours both holders.
        expect(
          find.byKey(const ValueKey('record-hero-$_madison')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('record-hero-$_tate')),
          findsOneWidget,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(RecordDetailPage), findsNothing);
        expect(platform(type), findsOneWidget);
      }
    });

    testWidgets('a wide tie\'s record page lists a few holders and opens the '
        'rest; no standings repeat them', (tester) async {
      await pump(tester);
      await toSwitch(tester);
      await showCollection(tester, 'Songs');
      const type = LedgerRecordType.songLongestChartCareer;
      await scrollTo(tester, trophy(type));
      await tester.tap(trophy(type));
      await tester.pumpAndSettle();

      expect(find.text('Held by 42 songs'.toUpperCase()), findsOneWidget);
      expect(
        find.byKey(const ValueKey('record-standings'), skipOffstage: false),
        findsNothing,
      );
      final all = find.byKey(const ValueKey('record-holders-all'));
      await tester.scrollUntilVisible(
        all,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(all);
      await tester.pumpAndSettle();
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('record-holders-gallery-${type.name}')),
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

    testWidgets('the record page shows the ledger’s value and its history', (
      tester,
    ) async {
      await pump(tester);
      const type = LedgerRecordType.artistNumberOnes;
      await scrollTo(tester, trophy(type));
      await tester.tap(trophy(type));
      await tester.pumpAndSettle();

      final record = ledger.records[type]!;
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

    testWidgets('without artwork, artists show initials', (tester) async {
      await pump(tester, artwork: (_, _) => null);
      const type = LedgerRecordType.artistNumberOnes;
      await scrollTo(tester, platform(type));
      expect(
        find.descendant(of: award(type, _madison), matching: find.text('MB')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: award(type, _tate), matching: find.text('TM')),
        findsOneWidget,
      );
    });

    testWidgets('awards and plaques are buttons with their record in words', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);
      const type = LedgerRecordType.artistNumberOnes;
      await scrollTo(tester, platform(type));
      expect(
        tester.getSemantics(trophy(type)),
        matchesSemantics(
          label:
              'Most No. 1 songs. Madison Beer · Tate McRae. '
              '1 No. 1 each — tied. Opens the record.',
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(
        tester.getSemantics(award(type, _tate)),
        matchesSemantics(
          label:
              'Most No. 1 songs, shared. Tate McRae. '
              '1 No. 1 each — tied. Opens the record.',
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(tester.getSize(award(type, _tate)).height, greaterThan(44));
      expect(tester.getSize(trophy(type)).height, greaterThan(44));
      handle.dispose();
    });

    testWidgets('Record Watch groups equivalent contenders and opens the '
        'record', (tester) async {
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
      expect(career.single.status, WatchStatus.tied);
      expect(career.single.contenders.length, greaterThan(2));
      expect(career.single.who, endsWith('songs tied'));
      final row = find.byKey(ValueKey('record-watch-${career.single.key}'));
      await scrollTo(tester, row);
      expect(
        find.textContaining('Nothing here is official until'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('TIED FOR THE RECORD')),
        findsOneWidget,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('record-detail-songLongestChartCareer')),
        findsOneWidget,
      );
      // The record's page lists its contenders, each one on request.
      final watch = find.byKey(
        ValueKey('record-detail-watch-${career.single.key}'),
      );
      await tester.scrollUntilVisible(
        watch,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(watch);
      await tester.pumpAndSettle();
      await tester.tap(watch);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('record-watch-contenders')),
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
        await scrollTo(tester, platform(LedgerRecordType.artistChartingAlbums));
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

    testWidgets('a shared record page fits 320dp at 2x text', (tester) async {
      await pump(tester, size: const Size(320, 900), textScale: 2);
      const type = LedgerRecordType.artistChartingAlbums;
      await scrollTo(tester, trophy(type));
      await tester.tap(trophy(type));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final id in [_madison, _tate]) {
        expect(find.byKey(ValueKey('record-hero-$id')), findsOneWidget);
      }
    });

    testWidgets('with reduced motion the case still works', (tester) async {
      await pump(tester, spec: const SonusAppearanceSpec(reduceMotion: true));
      const type = LedgerRecordType.artistNumberOnes;
      await scrollTo(tester, award(type, _madison));
      await tester.tap(award(type, _madison));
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
      expect(compactNames(['A', 'B'], RecordSubject.artist), 'A · B');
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

    test('a shared record takes a shelf of its own; sole holders pair up '
        'in order', () {
      LedgerRecord rec(LedgerRecordType type, int holders) => LedgerRecord(
        type: type,
        value: 1,
        holders: [
          for (var i = 0; i < holders; i++)
            LedgerHolder(
              id: '${type.name}-$i',
              name: 'Holder $i',
              value: 1,
              sinceUtc: DateTime.utc(2026),
            ),
        ],
        events: const [],
        reigns: const [],
        standings: const [],
      );
      final a = rec(LedgerRecordType.artistChartingSongs, 1);
      final b = rec(LedgerRecordType.artistNumberOnes, 2);
      final c = rec(LedgerRecordType.artistTop10Hits, 1);
      final d = rec(LedgerRecordType.artistTop15Hits, 1);
      final e = rec(LedgerRecordType.artistChartingAlbums, 5);
      final rows = arrangeShelves([a, b, c, d, e], 2);
      // b is shared: its own shelf, first. a waits for c; d waits for a
      // partner that never comes and ends the case alone, after e.
      expect([for (final r in rows) r.shared], [true, false, true, false]);
      expect(rows[0].records, [b]);
      expect(rows[1].records, [a, c]);
      expect(rows[2].records, [e]);
      expect(rows[3].records, [d]);
      // Every record is placed exactly once.
      expect(rows.expand((r) => r.records), unorderedEquals([a, b, c, d, e]));
    });

    test('a platform shows up to three awards, two when very narrow', () {
      expect(awardsShown(2, 340), 2);
      expect(awardsShown(3, 340), 3);
      expect(awardsShown(4, 340), 3);
      expect(awardsShown(48, 340), 3);
      expect(awardsShown(3, 260), 2);
    });

    test('plaques: one name, two names and tied, then a count', () {
      final one = ledger.records[LedgerRecordType.artistWeeksAtNumberOne]!;
      final two = ledger.records[LedgerRecordType.artistNumberOnes]!;
      final three = ledger.records[LedgerRecordType.artistChartingAlbums]!;
      final unset = ledger.records[LedgerRecordType.songMostReentries]!;
      expect(PlaqueText.of(one).holders, 'Tate McRae');
      expect(PlaqueText.of(two).holders, 'Madison Beer · Tate McRae');
      expect(PlaqueText.of(two).value, '1 No. 1 each — tied');
      expect(PlaqueText.of(three).holders, '3 artists tied');
      expect(PlaqueText.of(three).value, '1 album each');
      expect(PlaqueText.of(unset).value, 'Not set yet');
    });

    test('watch statuses say only what the ledger knows', () {
      LedgerStanding s(String id, int value) =>
          LedgerStanding(id: id, name: id, value: value, active: true);
      LedgerHolder h(String id, int value) => LedgerHolder(
        id: id,
        name: id,
        value: value,
        sinceUtc: DateTime.utc(2026),
      );
      const type = LedgerRecordType.artistTop20Hits;
      final tied = RecordWatch(
        type: type,
        challenger: s('a', 10),
        record: 10,
        holders: [h('a', 10), h('b', 10)],
      );
      final extending = RecordWatch(
        type: LedgerRecordType.songLongestNumberOneRun,
        challenger: s('a', 5),
        record: 5,
        holders: [h('a', 5)],
      );
      final oneAway = RecordWatch(
        type: type,
        challenger: s('c', 9),
        record: 10,
        holders: [h('a', 10)],
      );
      expect(WatchStatus.of(tied), WatchStatus.tied);
      expect(WatchStatus.of(extending), WatchStatus.extending);
      expect(WatchStatus.of(oneAway), WatchStatus.oneAway);
      final groups = WatchGroup.group([oneAway, tied, extending]);
      expect(groups.first.standing, '9 of 10 songs');
      expect(groups[1].standing, '10 songs each');
      expect(groups[2].standing, '5 weeks and counting');
      for (final g in groups) {
        expect(g.status.label.toLowerCase(), isNot(contains('likely')));
      }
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
