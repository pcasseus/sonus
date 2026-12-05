// Heavy Rotation's index as one editorial column: rank order top to
// bottom, long titles wrapping to two lines, an even rhythm between rows,
// screen readers in rank order, and full touch targets at 320 dp and 2.0x.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

Finder _row(int rank) => _key('homecoming-heavy-$rank');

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
          // The full width of the section, under the featured panel.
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
      final facts = tester.getRect(find.text('28 streams'));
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
        'Number 3, Low Tide Letters by The Velvet Cartographers, 25 streams, '
        '7 streams in the last 7 days',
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
}
