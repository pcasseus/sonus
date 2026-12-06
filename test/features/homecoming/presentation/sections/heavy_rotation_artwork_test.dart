// App Update 1.4 final release: artwork through Heavy Rotation. Ranks
// 02-10 each show their song's compact artwork beside the numeral (the
// shared artwork widget and placeholder), the #1 lead keeps its larger
// editorial artwork, rows stay one compact column, the artwork is never
// read twice by screen readers, and on narrow screens at large text it
// gives way to the words.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/widgets/sonus_artwork_image.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

void main() {
  setUpAll(loadHomecomingTestFonts);

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(393, 852),
    double textScale = 1,
  }) => pumpSection(
    tester,
    HeavyRotationSection(
      number: 3,
      state: HomeSectionState.ready(rotationSnapshot()),
      actions: RecordingActions(),
    ),
    size: size,
    textScale: textScale,
  );

  for (final (size, scale) in const [
    (Size(393, 852), 1.0),
    (Size(384, 832), 1.0),
    (Size(360, 780), 1.0),
    (Size(393, 852), 1.3),
  ]) {
    testWidgets('ranks 02-10 show compact artwork at ${size.width.toInt()} '
        'dp, ${scale}x', (tester) async {
      await pump(tester, size: size, textScale: scale);
      final snapshot = rotationSnapshot();
      for (var rank = 2; rank <= 10; rank++) {
        final art = _key('homecoming-heavy-art-$rank');
        expect(art, findsOneWidget, reason: '$rank');
        final image = tester.widget<SonusArtworkImage>(art);
        expect(image.size, HeavyRotationSection.compactArtSize);
        // The row's own song, through the shared resolver.
        expect(
          image.path,
          snapshot.entries[rank - 1].track.artworkPath,
          reason: '$rank',
        );
        // Compact: the art fits inside its row, never a card.
        final row = tester.getRect(_key('homecoming-heavy-$rank'));
        final rect = tester.getRect(art);
        expect(row.contains(rect.topLeft), isTrue, reason: '$rank');
        expect(rect.bottom, lessThanOrEqualTo(row.bottom + 0.5));
      }
      // The lead keeps its own treatment: no compact art for #1.
      expect(_key('homecoming-heavy-art-1'), findsNothing);
      expect(_key('homecoming-heavy-feature'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (size, scale) in const [
    (Size(320, 693), 1.0),
    (Size(320, 693), 2.0),
    (Size(393, 852), 2.0),
  ]) {
    testWidgets('${size.width.toInt()} dp at ${scale}x: the words come '
        'first, no artwork, no overflow', (tester) async {
      await pump(tester, size: size, textScale: scale);
      expect(_key('homecoming-heavy-art-2'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('beside the artwork the facts stay on one line (the short '
      'momentum form when needed), so rows of the same shape match', (
    tester,
  ) async {
    await pump(tester);
    final heights = {
      for (var rank = 2; rank <= 9; rank++)
        tester.getSize(_key('homecoming-heavy-$rank')).height.round(),
    };
    expect(heights, hasLength(1));
  });

  testWidgets('screen readers hear each row once; the artwork adds nothing', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    final node = tester.getSemantics(_key('homecoming-heavy-2'));
    expect(node.label, isNot(contains('artwork')));
    semantics.dispose();
  });
}
