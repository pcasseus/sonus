// Heavy Rotation's index as one editorial column: rank order top to
// bottom, long titles wrapping to two lines, an even rhythm between rows,
// screen readers in rank order, and full touch targets at 320 dp and 2.0x.
// App Update 1.4: both figures name their period ("2 streams this month",
// "12 streams in the last 7 days"; "2 streams in November" for last
// month's list), on screen and for screen readers; beside the compact
// artwork (final release) the short momentum form keeps one line.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Finder _row(int rank) => _key('homecoming-heavy-$rank');

/// A stream fact on screen, by its words: the last two are drawn joined by
/// a no-break space so they never part ("this month", "7 days").
Finder _fact(String words) => find.byWidgetPredicate(
  (widget) => widget is Text && widget.data?.replaceAll('\u00A0', ' ') == words,
  description: 'fact "$words"',
);

/// [rotationSnapshot] with every entry's month and recent streams set.
HeavyRotationSnapshot _withCounts(
  HeavyRotationSnapshot snapshot, {
  required int month,
  required int recent,
}) => HeavyRotationSnapshot(
  month: snapshot.month,
  status: snapshot.status,
  basis: snapshot.basis,
  entries: [
    for (final entry in snapshot.entries)
      HeavyRotationEntry(
        track: entry.track,
        rank: entry.rank,
        monthStreams: month,
        recentStreams: recent,
        lastQualifiedAt: entry.lastQualifiedAt,
        isPlayable: entry.isPlayable,
      ),
  ],
  recentWindowStartUtc: snapshot.recentWindowStartUtc,
  recentWindowEndUtc: snapshot.recentWindowEndUtc,
);

/// A 46-character live-recording title, as seen on the phone.
const _longTitle = 'Bad Enough [Live from Henson Recording Studios]';

/// Far longer than any two lines can hold.
const _extremeTitle =
    'An Unusually Long Song Title That Keeps Going [Live from Henson '
    'Recording Studios, Los Angeles, Late Show Extended Version]';

/// [rotationSnapshot] with rank 2 renamed to [title].
HeavyRotationSnapshot _withTitle(String title) {
  final snapshot = rotationSnapshot();
  return HeavyRotationSnapshot(
    month: snapshot.month,
    status: snapshot.status,
    basis: snapshot.basis,
    entries: [
      for (final entry in snapshot.entries)
        HeavyRotationEntry(
          track: entry.rank == 2
              ? homeTrack('song-rot-1', title, artist: 'Ines Vale')
              : entry.track,
          rank: entry.rank,
          monthStreams: entry.monthStreams,
          recentStreams: entry.recentStreams,
          lastQualifiedAt: entry.lastQualifiedAt,
          isPlayable: entry.isPlayable,
        ),
    ],
    recentWindowStartUtc: snapshot.recentWindowStartUtc,
    recentWindowEndUtc: snapshot.recentWindowEndUtc,
  );
}

/// The lines [title] takes on screen, and whether it was shortened.
(int, bool) _lines(WidgetTester tester, String title) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: title.length),
  );
  final tops = {for (final box in boxes) box.top.round()};
  return (tops.length, paragraph.didExceedMaxLines);
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  Future<RecordingActions> pump(
    WidgetTester tester, {
    HeavyRotationSnapshot? snapshot,
    Size size = const Size(393, 852),
    double textScale = 1,
  }) async {
    final actions = RecordingActions();
    await pumpSection(
      tester,
      HeavyRotationSection(
        number: 3,
        state: HomeSectionState.ready(snapshot ?? rotationSnapshot()),
        actions: actions,
      ),
      size: size,
      textScale: textScale,
    );
    return actions;
  }

  group('one column', () {
    for (final (size, scale) in const [
      (Size(393, 852), 1.0),
      (Size(320, 693), 1.0),
      (Size(393, 852), 1.3),
      (Size(320, 693), 2.0),
    ]) {
      testWidgets('ranks 02-10 read top to bottom at '
          '${size.width.toInt()} dp, ${scale}x', (tester) async {
        await pump(tester, size: size, textScale: scale);
        final feature = tester.getRect(_key('homecoming-heavy-feature'));
        Rect? previous;
        for (var rank = 2; rank <= 10; rank++) {
          final row = tester.getRect(_row(rank));
          // The full width of the section, under the lead article.
          expect(row.left, closeTo(feature.left, 0.5), reason: '$rank');
          expect(row.width, closeTo(feature.width, 0.5), reason: '$rank');
          expect(
            row.top,
            greaterThanOrEqualTo(previous?.bottom ?? feature.bottom),
            reason: '$rank follows ${rank - 1}',
          );
          previous = row;
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('an even rhythm: a hairline between rows, the same height '
        'for the same shape of row', (tester) async {
      await pump(tester);
      final heights = <double>{};
      for (var rank = 2; rank <= 10; rank++) {
        final row = tester.getRect(_row(rank));
        heights.add(row.height.roundToDouble());
        if (rank < 10) {
          final next = tester.getRect(_row(rank + 1));
          expect(next.top - row.bottom, closeTo(1, 0.01), reason: '$rank');
        }
      }
      expect(heights, hasLength(1), reason: 'one-line titles, equal rows');
      expect(
        find.descendant(
          of: _key('homecoming-section-heavy'),
          matching: find.byType(Divider),
        ),
        findsNWidgets(8),
      );
    });
  });

  group('long titles', () {
    testWidgets('a 46-character title wraps to two lines at 393 dp, not '
        'shortened', (tester) async {
      await pump(tester, snapshot: _withTitle(_longTitle));
      final (lines, shortened) = _lines(tester, _longTitle);
      expect(lines, 2);
      expect(shortened, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the same title is whole at 320 dp, and at 2.0x', (
      tester,
    ) async {
      await pump(
        tester,
        snapshot: _withTitle(_longTitle),
        size: const Size(320, 693),
      );
      expect(_lines(tester, _longTitle).$2, isFalse);
      await pump(
        tester,
        snapshot: _withTitle(_longTitle),
        size: const Size(320, 693),
        textScale: 2,
      );
      expect(_lines(tester, _longTitle).$2, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only beyond two lines at 1.0x is a title shortened; large '
        'text gives it more lines and keeps the facts', (tester) async {
      await pump(tester, snapshot: _withTitle(_extremeTitle));
      var (lines, shortened) = _lines(tester, _extremeTitle);
      expect(lines, 2);
      expect(shortened, isTrue);

      await pump(
        tester,
        snapshot: _withTitle(_extremeTitle),
        size: const Size(320, 693),
        textScale: 2,
      );
      (lines, shortened) = _lines(tester, _extremeTitle);
      expect(lines, 6);
      // The facts are still shown in full, inside the row.
      final row = tester.getRect(_row(2));
      final facts = tester.getRect(_fact('28 streams this month'));
      expect(facts.top, greaterThanOrEqualTo(row.top));
      expect(facts.bottom, lessThanOrEqualTo(row.bottom));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('screen readers move in rank order: 1, its play button, '
      'then 2 to 10', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    final order = <String>[];
    for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
      final label = node.label;
      final match = RegExp(r'^Number (\d+),').firstMatch(label);
      if (match != null) order.add(match.group(1)!);
      if (node.tooltip == 'Play Glass Hour') order.add('play');
    }
    // The featured song's sentence, then its play button, then rank 2.
    expect(order, [
      '1',
      'play',
      for (var rank = 2; rank <= 10; rank++) '$rank',
    ]);
    // One sentence per row, as before.
    expect(
      find.semantics.byLabel(
        'Number 3, Low Tide Letters by The Velvet Cartographers, 25 streams '
        'this month, 7 streams in the last 7 days',
      ),
      findsOne,
    );
    semantics.dispose();
  });

  for (final (size, scale) in const [
    (Size(320, 693), 2.0),
    (Size(393, 852), 1.0),
  ]) {
    testWidgets('no overflow and full touch targets at '
        '${size.width.toInt()} dp, ${scale}x', (tester) async {
      await pump(
        tester,
        snapshot: _withTitle(_longTitle),
        size: size,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      for (var rank = 2; rank <= 10; rank++) {
        expect(
          tester.getSize(_row(rank)).height,
          greaterThanOrEqualTo(48),
          reason: '$rank',
        );
      }
      final play = tester.getSize(_key('homecoming-heavy-play'));
      expect(play.width, greaterThanOrEqualTo(48));
      expect(play.height, greaterThanOrEqualTo(48));
    });
  }

  testWidgets('playback is unchanged: the feature\'s "Play {Song}" button, '
      'and a tap on any row', (tester) async {
    final actions = await pump(tester, snapshot: _withTitle(_longTitle));
    final play = find.byTooltip('Play Glass Hour');
    expect(play, findsOneWidget);
    expect(_key('homecoming-heavy-play'), findsOneWidget);
    await tester.tap(play);
    await tester.tap(_row(2));
    await tester.ensureVisible(_row(10));
    await tester.pumpAndSettle();
    await tester.tap(_row(10));
    await tester.longPress(_row(9));
    await tester.pump();
    expect(actions.log, [
      'play song-rot-0 of 10',
      'play song-rot-1 of 10',
      'play song-rot-9 of 10',
      'actions song-rot-8',
    ]);
  });

  group('period labels (App Update 1.4)', () {
    final november = rotationSnapshot(
      basis: HeavyRotationBasis.previousMonthFallback,
    );

    test('the month figure names its month; the momentum line its 7 days', () {
      final december = rotationSnapshot();
      expect(december.status, MagazinePeriodStatus.monthToDate);
      expect(november.status, MagazinePeriodStatus.completedMonth);
      expect(
        HomecomingSectionCopy.heavyMonthStreams(2, december),
        '2 streams this month',
      );
      expect(
        HomecomingSectionCopy.heavyMonthStreams(1, december),
        '1 stream this month',
      );
      expect(
        HomecomingSectionCopy.heavyMonthStreams(2, november),
        '2 streams in November',
      );
      expect(
        HomecomingSectionCopy.heavyMonthStreams(1, november),
        '1 stream in November',
      );
      expect(
        HomecomingSectionCopy.lastSevenDaysStreams(12),
        '12 streams in the last 7 days',
      );
      expect(
        HomecomingSectionCopy.lastSevenDaysStreams(1),
        '1 stream in the last 7 days',
      );
      expect(HomecomingSectionCopy.lastSevenDays(12), '12 in the last 7 days');
    });

    testWidgets('this month: every song shows "streams this month" beside '
        'its last 7 days', (tester) async {
      await pump(tester);
      for (var rank = 1; rank <= 10; rank++) {
        final month = 31 - (rank - 1) * 3;
        expect(
          find.descendant(
            of: _row(rank),
            matching: _fact('$month streams this month'),
          ),
          findsOneWidget,
          reason: '$rank',
        );
      }
      // App Update 1.4: beside the compact artwork the index rows keep
      // both facts on one line with the short momentum form, which still
      // names its period (screen readers hear the long form).
      expect(_fact('8 in the last 7 days'), findsOneWidget);
      expect(_fact('1 in the last 7 days'), findsOneWidget);
      expect(find.textContaining('November'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('last month\'s list names November, never "this month", and '
        'has no momentum line', (tester) async {
      await pump(tester, snapshot: november);
      expect(find.text('Your most-streamed songs of November'), findsOneWidget);
      for (var rank = 1; rank <= 10; rank++) {
        final month = 31 - (rank - 1) * 3;
        expect(
          find.descendant(
            of: _row(rank),
            matching: _fact('$month streams in November'),
          ),
          findsOneWidget,
          reason: '$rank',
        );
      }
      expect(find.textContaining('this'), findsNothing);
      expect(find.textContaining('last'), findsNothing);
    });

    testWidgets('one stream is "1 stream", in both labels', (tester) async {
      await pump(
        tester,
        snapshot: _withCounts(rotationSnapshot(), month: 1, recent: 1),
      );
      expect(_fact('1 stream this month'), findsNWidgets(10));
      expect(
        find.descendant(
          of: _row(2),
          // Short beside the artwork; the long form is spoken.
          matching: _fact('1 in the last 7 days'),
        ),
        findsOneWidget,
      );
      await pump(tester, snapshot: _withCounts(november, month: 1, recent: 0));
      expect(_fact('1 stream in November'), findsNWidgets(10));
    });

    testWidgets('at 320 dp and 2.0x the short momentum form still names its '
        'period, and a wrapped label never leaves "month" or "days" alone', (
      tester,
    ) async {
      await pump(tester, size: const Size(320, 693), textScale: 2);
      final row = _row(2);
      expect(
        find.descendant(of: row, matching: _fact('8 in the last 7 days')),
        findsOneWidget,
      );
      for (final (words, tail) in const [
        ('28 streams this month', 'this month'),
        ('8 in the last 7 days', '7 days'),
      ]) {
        final finder = find.descendant(of: row, matching: _fact(words));
        final text = tester.widget<Text>(finder).data!;
        final paragraph = tester.renderObject<RenderParagraph>(finder);
        final start = text.length - tail.length;
        final tops = {
          for (final box in paragraph.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: text.length),
          ))
            box.top.round(),
        };
        expect(tops, hasLength(1), reason: '"$tail" stays on one line');
        // The label does wrap here: two lines, the break before the tail.
        final all = {
          for (final box in paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: text.length),
          ))
            box.top.round(),
        };
        expect(all, hasLength(2), reason: words);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('screen readers hear both full forms, whatever fits on '
        'screen', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, size: const Size(320, 693), textScale: 2);
      expect(
        find.semantics.byLabel(
          'Number 1, Glass Hour by Mira Solenne, 31 streams this month, '
          '9 streams in the last 7 days',
        ),
        findsOne,
      );
      expect(
        find.semantics.byLabel(
          'Number 2, Saltwater Static by Ines Vale, 28 streams this month, '
          '8 streams in the last 7 days',
        ),
        findsOne,
      );
      await tester.ensureVisible(_row(10));
      await tester.pumpAndSettle();
      expect(
        find.semantics.byLabel(
          'Number 10, Wild Geometry by Teo Marlowe, 4 streams this month',
        ),
        findsOne,
        reason: 'no momentum: no seven-day figure',
      );
      await pump(tester, snapshot: november);
      expect(
        find.semantics.byLabel(
          'Number 2, Saltwater Static by Ines Vale, 28 streams in November',
        ),
        findsOne,
      );
      // Spoken text is plain: no no-break spaces.
      for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
        expect(node.label, isNot(contains('\u00A0')));
      }
      semantics.dispose();
    });

    for (final basis in HeavyRotationBasis.values) {
      for (final size in const [Size(320, 693), Size(393, 852)]) {
        for (final scale in const [1.0, 1.3, 2.0]) {
          testWidgets('no overflow: ${basis.name} at ${size.width.toInt()} '
              'dp, ${scale}x, with large counts', (tester) async {
            await pump(
              tester,
              snapshot: _withCounts(
                rotationSnapshot(basis: basis),
                month: 1234,
                recent: basis == HeavyRotationBasis.currentMonth ? 168 : 0,
              ),
              size: size,
              textScale: scale,
            );
            expect(tester.takeException(), isNull);
            final feature = tester.getRect(_key('homecoming-heavy-feature'));
            for (var rank = 1; rank <= 10; rank++) {
              final label = basis == HeavyRotationBasis.currentMonth
                  ? '1234 streams this month'
                  : '1234 streams in November';
              final fact = tester.getRect(
                find.descendant(of: _row(rank), matching: _fact(label)),
              );
              final row = tester.getRect(_row(rank));
              expect(fact.right, lessThanOrEqualTo(feature.right + 0.5));
              expect(fact.bottom, lessThanOrEqualTo(row.bottom + 0.5));
            }
          });
        }
      }
    }
  });
}
