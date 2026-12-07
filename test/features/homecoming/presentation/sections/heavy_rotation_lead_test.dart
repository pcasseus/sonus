// App Update 1.4, refinement 3: Heavy Rotation's #1 as the section's lead
// article, on the page rather than in a filled panel: the rank numeral,
// the title as a headline, the artist, the artwork at the end, both period
// labels under a hairline, and a discreet play button. The leader still
// plays on tap with the list as its queue and opens its actions on a long
// press; screen readers still hear its sentence, then its Play button, then
// ranks 2-10; it fits 320 dp at 2.0x in every theme.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/sonus_artwork_image.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';

import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

final Finder _feature = _key('homecoming-heavy-feature');
final Finder _lead = _key('homecoming-heavy-1');
final Finder _play = _key('homecoming-heavy-play');

/// Within the lead article.
Finder _inLead(Finder matching) =>
    find.descendant(of: _feature, matching: matching);

/// A stream fact on screen, by its words (the last two are drawn joined by
/// a no-break space).
Finder _fact(String words) => find.byWidgetPredicate(
  (widget) => widget is Text && widget.data?.replaceAll(' ', ' ') == words,
  description: 'fact "$words"',
);

/// A 46-character live-recording title, as seen on the phone.
const _longTitle = 'Bad Enough [Live from Henson Recording Studios]';

/// [rotationSnapshot] with the leader renamed to [title] and, optionally,
/// unavailable.
HeavyRotationSnapshot _leader({
  String? title,
  bool playable = true,
  HeavyRotationBasis basis = HeavyRotationBasis.currentMonth,
}) {
  final snapshot = rotationSnapshot(basis: basis);
  return HeavyRotationSnapshot(
    month: snapshot.month,
    status: snapshot.status,
    basis: snapshot.basis,
    entries: [
      for (final entry in snapshot.entries)
        HeavyRotationEntry(
          track: entry.rank == 1 && title != null
              ? homeTrack('song-rot-0', title, artist: 'Mira Solenne')
              : entry.track,
          rank: entry.rank,
          monthStreams: entry.monthStreams,
          recentStreams: entry.recentStreams,
          lastQualifiedAt: entry.lastQualifiedAt,
          isPlayable: entry.rank == 1 ? playable : entry.isPlayable,
        ),
    ],
    recentWindowStartUtc: snapshot.recentWindowStartUtc,
    recentWindowEndUtc: snapshot.recentWindowEndUtc,
  );
}

/// Fails if anything in the section paints a filled or outlined panel: a
/// box wider than half the section and taller than a hairline with a fill,
/// border, shadow, elevation or rounded clip.
void _expectNoPanel(WidgetTester tester) {
  final section = find.byKey(const ValueKey('homecoming-section-heavy'));
  final width = tester.getSize(_feature).width;
  bool large(Size size) => size.width > width / 2 && size.height > 24;
  bool visible(Color? color) => color != null && color.a > 0;

  for (final element
      in find
          .descendant(
            of: section,
            matching: find.byWidgetPredicate((_) => true),
          )
          .evaluate()) {
    final widget = element.widget;
    final box = element.renderObject;
    if (box is! RenderBox || !box.hasSize || !large(box.size)) continue;
    final reason = '${widget.runtimeType} ${box.size}';
    switch (widget) {
      case Card():
        fail('a Card: $reason');
      case ColoredBox(:final color):
        expect(visible(color), isFalse, reason: reason);
      case DecoratedBox(:final decoration) when decoration is BoxDecoration:
        expect(visible(decoration.color), isFalse, reason: reason);
        expect(decoration.gradient, isNull, reason: reason);
        expect(decoration.border, isNull, reason: reason);
        expect(decoration.boxShadow ?? const [], isEmpty, reason: reason);
      case Material(:final type, :final color, :final elevation):
        if (type != MaterialType.transparency) {
          expect(visible(color), isFalse, reason: reason);
          expect(elevation, 0, reason: reason);
        }
      case ClipRRect():
        fail('a rounded clip: $reason');
      default:
        break;
    }
    switch (box) {
      case RenderPhysicalModel(:final color, :final elevation):
      case RenderPhysicalShape(:final color, :final elevation):
        expect(visible(color) || elevation > 0, isFalse, reason: reason);
      default:
        break;
    }
  }
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  Future<RecordingActions> pump(
    WidgetTester tester, {
    HeavyRotationSnapshot? snapshot,
    Size size = const Size(393, 852),
    double textScale = 1,
    SonusThemeId theme = SonusThemeId.defaultTheme,
  }) async {
    final actions = RecordingActions();
    await pumpSection(
      tester,
      HeavyRotationSection(
        number: 3,
        issue: 'December 2026 issue',
        state: HomeSectionState.ready(snapshot ?? rotationSnapshot()),
        actions: actions,
      ),
      size: size,
      textScale: textScale,
      theme: homecomingTheme(themeId: theme),
    );
    return actions;
  }

  group('the lead article', () {
    testWidgets('the rank numeral, the title, the artist, the artwork and '
        'both period labels', (tester) async {
      await pump(tester);
      // A large italic rank numeral, larger than the section's own number.
      final numeral = tester.widget<Text>(_inLead(find.text('1')));
      expect(numeral.style?.fontStyle, FontStyle.italic);
      expect(numeral.style?.fontSize, greaterThanOrEqualTo(56));
      // The title as a headline, the artist beneath it.
      final title = tester.getRect(_inLead(find.text('Glass Hour')));
      final artist = tester.getRect(_inLead(find.text('Mira Solenne')));
      expect(
        tester.widget<Text>(_inLead(find.text('Glass Hour'))).style?.fontSize,
        greaterThanOrEqualTo(22),
      );
      expect(artist.top, greaterThanOrEqualTo(title.bottom));
      expect(
        tester.getRect(_inLead(find.text('1'))).bottom,
        lessThanOrEqualTo(title.top),
      );
      // The artwork at the end, beside the text.
      final art = tester.getRect(_inLead(find.byType(SonusArtworkImage)));
      final feature = tester.getRect(_feature);
      expect(art.right, closeTo(feature.right, 0.5));
      expect(art.left, greaterThan(title.right));
      expect(art.top, lessThan(title.bottom));
      // Both figures, each naming its period, below the headline.
      final month = tester.getRect(
        find.descendant(of: _lead, matching: _fact('31 streams this month')),
      );
      expect(
        find.descendant(
          of: _lead,
          matching: _fact('9 streams in the last 7 days'),
        ),
        findsOneWidget,
      );
      expect(month.top, greaterThanOrEqualTo(artist.bottom));
      expect(month.top, greaterThanOrEqualTo(art.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('last month\'s list: "streams in November", no seven-day '
        'figure', (tester) async {
      await pump(
        tester,
        snapshot: rotationSnapshot(
          basis: HeavyRotationBasis.previousMonthFallback,
        ),
      );
      expect(
        find.descendant(of: _lead, matching: _fact('31 streams in November')),
        findsOneWidget,
      );
      expect(_inLead(find.textContaining('7 days')), findsNothing);
      expect(_inLead(find.textContaining('this month')), findsNothing);
      expect(_play, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no filled card: no panel, fill, border, shadow or rounded '
        'clip; hairlines instead', (tester) async {
      for (final (size, scale) in const [
        (Size(393, 852), 1.0),
        (Size(320, 693), 1.0),
        (Size(320, 693), 2.0),
      ]) {
        await pump(tester, size: size, textScale: scale);
        _expectNoPanel(tester);
        // The facts sit under a hairline; a double rule leads into the
        // index.
        expect(_key('homecoming-heavy-break'), findsOneWidget);
        final rule = find.descendant(
          of: _feature,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container &&
                widget.constraints?.maxHeight == 1 &&
                widget.color != null,
          ),
        );
        expect(rule, findsOneWidget, reason: '$size ${scale}x');
        final hairline = tester.getRect(rule);
        expect(
          hairline.width,
          closeTo(tester.getSize(_feature).width, 0.5),
          reason: 'full width',
        );
      }
    });

    testWidgets('a discreet play button at the end of the facts\' line', (
      tester,
    ) async {
      await pump(tester);
      final feature = tester.getRect(_feature);
      final play = tester.getRect(_play);
      final month = tester.getRect(_fact('31 streams this month'));
      final recent = tester.getRect(_fact('9 streams in the last 7 days'));
      // A full touch target, its ring on the article's end edge, level
      // with the facts.
      expect(play.width, greaterThanOrEqualTo(48));
      expect(play.height, greaterThanOrEqualTo(48));
      expect(feature.contains(play.center), isTrue);
      expect(play.center.dx, greaterThan(feature.right - 30));
      expect(play.center.dy, greaterThan(month.top));
      expect(play.center.dy, lessThan(recent.bottom));
      // The facts never run under it.
      expect(month.right, lessThanOrEqualTo(play.left));
      expect(recent.right, lessThanOrEqualTo(play.left));
      // An outlined ring, not a filled disc.
      final button = tester.widget<IconButton>(_play);
      final background = button.style?.backgroundColor?.resolve({});
      expect(background == null || background.a == 0, isTrue);
      expect(button.style?.side?.resolve({}), isNotNull);
    });

    testWidgets('playback unchanged: the button and a tap on the article '
        'play with the list as queue; a long press opens the actions', (
      tester,
    ) async {
      final actions = await pump(tester);
      await tester.tap(_play);
      await tester.tap(_inLead(find.text('Glass Hour')));
      await tester.tap(_inLead(find.byType(SonusArtworkImage)));
      await tester.longPress(_lead);
      await tester.pump();
      expect(actions.log, [
        'play song-rot-0 of 10',
        'play song-rot-0 of 10',
        'play song-rot-0 of 10',
        'actions song-rot-0',
      ]);
    });

    testWidgets('an unavailable leader: dimmed artwork, "Unavailable", no '
        'play button, and a tap does nothing', (tester) async {
      final actions = await pump(tester, snapshot: _leader(playable: false));
      expect(_play, findsNothing);
      expect(
        find.descendant(of: _lead, matching: find.text('Unavailable')),
        findsOneWidget,
      );
      final opacity = tester.widget<Opacity>(
        find
            .ancestor(
              of: _inLead(find.byType(SonusArtworkImage)),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(opacity.opacity, 0.5);
      await tester.tap(_lead);
      await tester.longPress(_lead);
      await tester.pump();
      expect(actions.log, isEmpty);
      // The facts take the full width when there is no button.
      _expectNoPanel(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('narrow phones and large text', () {
    testWidgets('at 320 dp the artwork moves beside the numeral; the title '
        'takes the full width', (tester) async {
      await pump(
        tester,
        snapshot: _leader(title: _longTitle),
        size: const Size(320, 693),
      );
      final feature = tester.getRect(_feature);
      final art = tester.getRect(_inLead(find.byType(SonusArtworkImage)));
      final numeral = tester.getRect(_inLead(find.text('1')));
      final title = tester.getRect(_inLead(find.text(_longTitle)));
      expect(art.right, closeTo(feature.right, 0.5));
      expect(numeral.right, lessThan(art.left));
      expect(title.top, greaterThanOrEqualTo(art.bottom));
      expect(title.width, greaterThan(feature.width * 0.8));
      expect(tester.takeException(), isNull);
    });

    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('320 dp at ${scale}x: no overflow, the long title whole, '
          'the facts inside the article', (tester) async {
        await pump(
          tester,
          snapshot: _leader(title: _longTitle),
          size: const Size(320, 693),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        final paragraph = tester.renderObject<RenderParagraph>(
          _inLead(find.text(_longTitle)),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        final feature = tester.getRect(_feature);
        for (final finder in [
          _inLead(find.text(_longTitle)),
          _inLead(find.text('Mira Solenne')),
          _inLead(find.byType(SonusArtworkImage)),
          find.descendant(of: _lead, matching: _fact('31 streams this month')),
          _play,
        ]) {
          final rect = tester.getRect(finder);
          expect(rect.left, greaterThanOrEqualTo(feature.left - 0.5));
          expect(rect.bottom, lessThanOrEqualTo(feature.bottom + 0.5));
        }
        // Ranks 2-10 still follow, in order.
        expect(
          tester.getRect(_key('homecoming-heavy-2')).top,
          greaterThan(feature.bottom),
        );
      });
    }

    testWidgets('screen readers: the sentence, its Play button, then ranks '
        '2-10, at 320 dp and 2.0x too', (tester) async {
      final semantics = tester.ensureSemantics();
      for (final (size, scale) in const [
        (Size(393, 852), 1.0),
        // Tall enough that every rank is on screen.
        (Size(320, 3200), 2.0),
      ]) {
        await pump(tester, size: size, textScale: scale);
        final order = <String>[];
        for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
          final match = RegExp(r'^Number (\d+),').firstMatch(node.label);
          if (match != null) order.add(match.group(1)!);
          if (node.tooltip == 'Play Glass Hour') order.add('play');
        }
        expect(order, [
          '1',
          'play',
          for (var rank = 2; rank <= 10; rank++) '$rank',
        ], reason: '$size ${scale}x');
      }
      expect(
        find.semantics.byLabel(
          'Number 1, Glass Hour by Mira Solenne, 31 streams this month, '
          '9 streams in the last 7 days',
        ),
        findsOne,
      );
      semantics.dispose();
    });
  });

  group('themes', () {
    for (final theme in const [
      SonusThemeId.neonMixtape,
      SonusThemeId.concreteSpray,
      SonusThemeId.daylight,
    ]) {
      testWidgets('${theme.name}: no exceptions at 393 and 320 dp, the '
          'numeral and play ring in the theme\'s colours', (tester) async {
        for (final (size, scale) in const [
          (Size(393, 852), 1.0),
          (Size(320, 693), 2.0),
        ]) {
          await pump(
            tester,
            snapshot: _leader(title: _longTitle),
            size: size,
            textScale: scale,
            theme: theme,
          );
          expect(tester.takeException(), isNull, reason: '$size ${scale}x');
          final colors = SonusTheme.of(tester.element(_feature)).colors;
          final numeral = tester.widget<Text>(_inLead(find.text('1')));
          expect(numeral.style?.color, colors.accentPrimary);
          final ring = tester.widget<IconButton>(_play).style;
          expect(ring?.foregroundColor?.resolve({}), colors.playbackControl);
          _expectNoPanel(tester);
        }
      });
    }
  });
}
