// App Update 1.4 Homecoming, refinement 3: compact song artwork in the Hot
// 100 Bulletin. A small square thumbnail beside each ranked song, Top 5 and
// Top 10, with the standard placeholder when a song has none; every chart
// fact, the expansion, View Full Hot 100 and the row's spoken sentence are
// kept, and nothing overflows at 320 dp or at large text.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/widgets/sonus_artwork_image.dart';
import 'package:sonus_next/core/design/widgets/sonus_decorations.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/models/hot100_bulletin.dart';
import 'package:sonus_next/features/homecoming/presentation/navigation/homecoming_actions.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/hot100_bulletin_section.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_test_fonts.dart';

/// Records the section's navigations, and would show View Full Hot 100
/// (which EXPR-1.5-ACCEPTANCE item 8 removed from the section).
class _Actions extends HomecomingActions {
  final List<String> log = [];

  @override
  void openSong(
    BuildContext context, {
    required String songId,
    String? title,
  }) => log.add('song $songId');

  @override
  bool canOpenFullHot100(BuildContext context) => true;

  @override
  void openFullHot100(BuildContext context, {DateTime? weekStartUtc}) =>
      log.add('full hot 100');
}

const _longTitle = 'Bad Enough [Live from Henson Recording Studios]';

/// Title, artist, movement, previous rank, artwork (null: none or no
/// longer in the library).
const List<(String, String, ChartMovement, int?, String?)> _fixture = [
  ('Glass Hour', 'Mira Solenne', ChartMovement.same, 1, '/art/1.png'),
  (_longTitle, 'The Velvet Cartographers', ChartMovement.up, 14, '/art/2.png'),
  ('Paper Satellites', 'Okoye', ChartMovement.newEntry, null, '/art/3.png'),
  ('Overpass', 'Lune Harbour', ChartMovement.down, 2, null),
  (
    'Saltwater Static (Extended Version)',
    'Ines Vale featuring Teo Marlowe',
    ChartMovement.reentry,
    null,
    '/art/5.png',
  ),
  ('Night Bus Home', 'Mira Solenne', ChartMovement.up, 9, '/art/6.png'),
  ('Velvet Hours', 'Teo Marlowe', ChartMovement.reentry, null, null),
  ('Quiet Parade', 'Okoye', ChartMovement.down, 5, '/art/8.png'),
  ('Northbound', 'Juniper Atlas', ChartMovement.newEntry, null, '/art/9.png'),
  ('Lantern Season', 'Ines Vale', ChartMovement.up, 23, '/art/10.png'),
  ('Afterimage', 'Lune Harbour', ChartMovement.up, 14, '/art/11.png'),
];

Hot100Bulletin _bulletin({Map<int, String?> art = const {}}) => Hot100Bulletin(
  snapshotId: 'songs-2026-11-22',
  weekStartUtc: DateTime.utc(2026, 11, 22),
  weekEndUtc: DateTime.utc(2026, 11, 29),
  finalizedAt: DateTime.utc(2026, 11, 29),
  provenance: ChartSnapshotProvenance.original,
  rows: [
    for (final (i, (title, artist, movement, previous, path))
        in _fixture.take(Hot100Bulletin.expandedLength).indexed)
      Hot100BulletinRow(
        rank: i + 1,
        songId: 'song-${i + 1}',
        title: title,
        artistName: artist,
        qualifiedStreams: 140 - i * 9,
        movement: movement,
        previousRank: previous,
        peakRank: i + 1,
        weeksOnChart: 2,
        artworkPath: art.containsKey(i + 1) ? art[i + 1] : path,
      ),
  ],
);

Finder _art(int rank) => find.byKey(ValueKey('homecoming-bulletin-art-$rank'));
Finder _row(int rank) => find.byKey(ValueKey('homecoming-bulletin-$rank'));
// The tag and its frame share the key; the tag is the outer one.
Finder _move(int rank) =>
    find.byKey(ValueKey('homecoming-bulletin-move-$rank')).first;
const _expand = ValueKey<String>('homecoming-bulletin-expand');
const _fullChart = ValueKey<String>('homecoming-bulletin-full-chart');

void main() {
  setUpAll(loadHomecomingTestFonts);

  Future<_Actions> pump(
    WidgetTester tester, {
    Hot100Bulletin? bulletin,
    Size size = const Size(393, 852),
    double textScale = 1,
  }) async {
    final actions = _Actions();
    // A fresh section each time (collapsed), whatever was pumped before.
    await tester.pumpWidget(const SizedBox());
    await pumpSection(
      tester,
      Hot100BulletinSection(
        number: 2,
        state: HomeSectionState.ready(bulletin ?? _bulletin()),
        actions: actions,
        toLocal: (instant) => instant.toUtc(),
      ),
      size: size,
      textScale: textScale,
    );
    return actions;
  }

  Future<void> expand(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(_expand));
    await tester.pump();
    await tester.tap(find.byKey(_expand));
    await tester.pumpAndSettle();
  }

  group('Hot 100 Bulletin artwork', () {
    testWidgets('a square thumbnail beside each of the Top 5', (tester) async {
      await pump(tester);
      for (var rank = 1; rank <= 5; rank++) {
        expect(_art(rank), findsOneWidget, reason: 'rank $rank');
        expect(
          find.descendant(of: _row(rank), matching: _art(rank)),
          findsOneWidget,
        );
        final image = tester.widget<SonusArtworkImage>(_art(rank));
        expect(image.size, 40);
        expect(image.circular, isFalse);
        expect(image.placeholderIcon, Icons.music_note_rounded);
        expect(tester.getSize(_art(rank)), const Size(40, 40));
      }
      expect(_art(6), findsNothing);
      expect(tester.widget<SonusArtworkImage>(_art(1)).path, '/art/1.png');
      expect(tester.widget<SonusArtworkImage>(_art(2)).path, '/art/2.png');
    });

    testWidgets('and beside each of the Top 10 once expanded', (tester) async {
      await pump(tester);
      await expand(tester);
      for (var rank = 1; rank <= 10; rank++) {
        expect(_art(rank), findsOneWidget, reason: 'rank $rank');
        expect(
          tester.widget<SonusArtworkImage>(_art(rank)).path,
          _fixture[rank - 1].$5,
        );
      }
      expect(_art(11), findsNothing);
      await tester.tap(find.byKey(_expand));
      await tester.pumpAndSettle();
      expect(_art(6), findsNothing);
      expect(_art(5), findsOneWidget);
    });

    testWidgets('the thumbnail sits between the rank and the title', (
      tester,
    ) async {
      await pump(tester);
      for (final rank in [1, 3, 4]) {
        final number = find.descendant(
          of: _row(rank),
          matching: find.text('$rank'),
        );
        final title = find.descendant(
          of: _row(rank),
          matching: find.text(_fixture[rank - 1].$1),
        );
        expect(
          tester.getTopRight(number).dx,
          lessThanOrEqualTo(tester.getTopLeft(_art(rank)).dx),
        );
        expect(
          tester.getTopRight(_art(rank)).dx,
          lessThan(tester.getTopLeft(title).dx),
        );
      }
    });

    testWidgets('a song without artwork, or no longer in the library, shows '
        'the standard placeholder', (tester) async {
      await pump(tester);
      await expand(tester);
      for (final rank in [4, 7]) {
        expect(tester.widget<SonusArtworkImage>(_art(rank)).path, isNull);
        expect(
          find.descendant(
            of: _art(rank),
            matching: find.byType(SonusArtworkPlaceholder),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _art(rank),
            matching: find.byIcon(Icons.music_note_rounded),
          ),
          findsOneWidget,
        );
      }
      // A blank path is no artwork either.
      await pump(tester, bulletin: _bulletin(art: {2: '   '}));
      expect(
        find.descendant(
          of: _art(2),
          matching: find.byType(SonusArtworkPlaceholder),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unreadable artwork file falls back to the placeholder', (
      tester,
    ) async {
      final missing =
          '${Directory.systemTemp.path}/sonus-bulletin-missing-art.png';
      await pump(tester, bulletin: _bulletin(art: {1: missing}));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: _art(1),
          matching: find.byType(SonusArtworkPlaceholder),
        ),
        findsOneWidget,
      );
      // The row's facts are all still shown.
      expect(find.text('Glass Hour'), findsOneWidget);
      expect(find.text('140 streams'), findsOneWidget);
    });

    testWidgets('every chart fact is kept', (tester) async {
      final actions = await pump(tester);
      expect(find.text("This Week's Top 10"), findsOneWidget);
      expect(find.text('Week of November 22–28, 2026 · Final'), findsOneWidget);
      for (var rank = 1; rank <= 5; rank++) {
        final (title, artist, _, _, _) = _fixture[rank - 1];
        expect(
          find.descendant(of: _row(rank), matching: find.text('$rank')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: _row(rank), matching: find.text(title)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: _row(rank), matching: find.text(artist)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: _row(rank),
            matching: find.text('${140 - (rank - 1) * 9} streams'),
          ),
          findsOneWidget,
        );
        expect(_move(rank), findsOneWidget);
      }
      expect(find.descendant(of: _move(1), matching: find.text('=')), findsOne);
      expect(
        find.descendant(
          of: _move(2),
          matching: find.byIcon(Icons.arrow_upward_rounded),
        ),
        findsOne,
      );
      expect(
        find.descendant(of: _move(2), matching: find.text('12')),
        findsOne,
      );
      expect(
        find.descendant(of: _move(3), matching: find.text('NEW')),
        findsOne,
      );
      expect(
        find.descendant(
          of: _move(4),
          matching: find.byIcon(Icons.arrow_downward_rounded),
        ),
        findsOne,
      );
      expect(
        find.descendant(of: _move(5), matching: find.text('RE-ENTRY')),
        findsOne,
      );

      await tester.tap(_row(3));
      expect(actions.log, ['song song-3']);
      // EXPR-1.5-ACCEPTANCE item 8: no "View Full Sonus 100" link (the
      // lifetime chart is not this weekly ranking), even where a shell
      // could open it.
      expect(find.byKey(_fullChart), findsNothing);
      expect(find.text('Show the Top 10'), findsOneWidget);
      await expand(tester);
      expect(find.text('Show the Top 5'), findsOneWidget);
      expect(_row(10), findsOneWidget);
      expect(find.text('Lantern Season'), findsOneWidget);
      expect(find.byKey(_fullChart), findsNothing);
      expect(actions.log, ['song song-3']);
    });

    testWidgets('the row still reads as one sentence; the thumbnail is '
        'decorative', (tester) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      expect(
        find.semantics.byLabel(
          'Number 2, $_longTitle by The Velvet Cartographers, up 12 from 14, '
          '131 streams that week',
        ),
        findsOne,
      );
      final node = tester.getSemantics(_row(2));
      expect(node.label, contains('Number 2, $_longTitle'));
      expect(node.hint, 'Opens the stats for $_longTitle');
      // Nothing inside the row is announced on its own.
      var children = 0;
      node.visitChildren((_) {
        children++;
        return true;
      });
      expect(children, 0);
      expect(
        find.bySemanticsLabel(RegExp('artwork|image', caseSensitive: false)),
        findsNothing,
      );
      semantics.dispose();
    });

    testWidgets('a compact line, not a card: rows keep their height', (
      tester,
    ) async {
      await pump(tester);
      // One-line titles keep the Bulletin's 60 dp chart line.
      for (final rank in [3, 4]) {
        expect(tester.getSize(_row(rank)).height, lessThanOrEqualTo(64));
      }
      // The rank stays the larger figure beside the thumbnail.
      final rank1 = tester.renderObject<RenderParagraph>(
        find.descendant(of: _row(1), matching: find.text('1')),
      );
      expect(rank1.text.style?.fontSize, 38);
    });

    testWidgets('393 dp at text 1.0: movement and streams stay beside the '
        'title', (tester) async {
      await pump(tester);
      for (var rank = 1; rank <= 5; rank++) {
        final title = find.descendant(
          of: _row(rank),
          matching: find.text(_fixture[rank - 1].$1),
        );
        expect(
          tester.getTopLeft(_move(rank)).dx,
          greaterThan(tester.getTopRight(title).dx),
          reason: 'rank $rank',
        );
      }
    });

    testWidgets('320 dp and large text: the facts move under the artist, '
        'all shown in full', (tester) async {
      for (final (size, scale) in const [
        (Size(320, 693), 1.0),
        (Size(320, 693), 2.0),
        (Size(393, 852), 2.0),
      ]) {
        await pump(tester, size: size, textScale: scale);
        await expand(tester);
        for (var rank = 1; rank <= 10; rank++) {
          final artist = find.descendant(
            of: _row(rank),
            matching: find.text(_fixture[rank - 1].$2),
          );
          final streams = find.descendant(
            of: _row(rank),
            matching: find.text('${140 - (rank - 1) * 9} streams'),
          );
          final row = tester.getRect(_row(rank));
          expect(
            tester.getTopLeft(_move(rank)).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(artist).dy),
            reason: '$size $scale rank $rank',
          );
          for (final fact in [_move(rank), streams, _art(rank)]) {
            final rect = tester.getRect(fact);
            expect(rect.left, greaterThanOrEqualTo(row.left));
            expect(rect.right, lessThanOrEqualTo(row.right + 0.01));
            expect(rect.bottom, lessThanOrEqualTo(row.bottom + 0.01));
          }
        }
      }
    });

    testWidgets('no overflow at 320 and 393 dp, text 1.0, 1.3 and 2.0, '
        'collapsed and expanded, with long titles and labels', (tester) async {
      for (final size in const [Size(320, 693), Size(393, 852)]) {
        for (final scale in const [1.0, 1.3, 2.0]) {
          await pump(tester, size: size, textScale: scale);
          expect(tester.takeException(), isNull, reason: '$size $scale');
          await expand(tester);
          expect(tester.takeException(), isNull, reason: '$size $scale');
          expect(_row(10), findsOneWidget, reason: '$size $scale');
          for (var rank = 1; rank <= 10; rank++) {
            expect(tester.getSize(_art(rank)), const Size(40, 40));
            // The rank numeral is never wrapped.
            final number = tester.renderObject<RenderParagraph>(
              find.descendant(of: _row(rank), matching: find.text('$rank')),
            );
            expect(number.didExceedMaxLines, isFalse);
            expect(number.size.height, lessThan(scale > 1 ? 80 : 50));
          }
        }
      }
    });
  });
}
