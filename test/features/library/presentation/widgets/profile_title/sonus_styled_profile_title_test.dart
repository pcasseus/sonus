import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/core/design/widgets/profile/sonus_immersive_profile.dart';
import 'package:sonus_next/features/library/application/profile_title/profile_title_style_repository.dart';
import 'package:sonus_next/features/library/domain/profile_title/profile_title_style.dart';
import 'package:sonus_next/features/library/presentation/widgets/profile_title/sonus_styled_profile_title.dart';

import '../../../../../support/bundled_fonts.dart';

const _artist = ProfileTitleTarget.artist('artist-1');
const _ground = Color(0xFF14101C);

ProfileTitleStyle _family(String family, {int? colour}) => ProfileTitleStyle(
  source: ProfileTitleSource.bundledFamily,
  family: family,
  colorValue: colour,
);

ThemeData _theme({bool highContrast = false}) => SonusThemeFactory.build(
  SonusAppearanceSpec(
    themeId: SonusThemeId.y2kReplay,
    typography: SonusTypographyPreset.editorial,
    highContrast: highContrast,
  ),
);

Widget _host(
  Widget Function(BuildContext context) title, {
  ProfileTitleStyleRepository? repository,
  bool highContrast = false,
  double textScale = 1,
}) {
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _theme(highContrast: highContrast),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(384, 400),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        backgroundColor: _ground,
        body: Center(
          child: RepaintBoundary(
            key: const ValueKey<String>('capture'),
            child: SizedBox(
              width: 344,
              child: ColoredBox(
                color: _ground,
                child: Builder(builder: title),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (repository == null) return app;
  return ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
    value: repository,
    child: app,
  );
}

Widget _styled(
  BuildContext context, {
  String text = 'Madison Beer',
  ProfileTitleSurface surface = ProfileTitleSurface.artistHero,
  ProfileTitleTarget? target = _artist,
}) => SonusStyledProfileTitle(
  text,
  target: target,
  surface: surface,
  textKey: const ValueKey<String>('title-text'),
  style: surface.baseStyle(context),
  grounds: const [_ground],
);

Text _text(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey<String>('title-text')));

Future<Uint8List> _pixels(WidgetTester tester) async {
  late Uint8List bytes;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('capture')),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    bytes = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!.buffer.asUint8List();
    image.dispose();
  });
  return bytes;
}

void main() {
  setUpAll(loadBundledSonusFonts);

  group('the default title is exactly the old one', () {
    for (final (surface, text) in [
      (ProfileTitleSurface.artistHero, 'Madison Beer'),
      (ProfileTitleSurface.releaseHero, 'So Close To What'),
      (ProfileTitleSurface.songHero, 'Healthy Habit (Live)'),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${surface.name} at text $scale, pixel for pixel', (
          tester,
        ) async {
          // Before: what each surface drew until now.
          await tester.pumpWidget(
            _host(
              (context) => switch (surface) {
                ProfileTitleSurface.songHero => Text(
                  text,
                  key: const ValueKey<String>('title-text'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: SonusTheme.of(context).colors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                _ => SonusProfileTitle(
                  text,
                  textKey: const ValueKey<String>('title-text'),
                  style: surface.baseStyle(context),
                ),
              },
              textScale: scale,
            ),
          );
          final before = await _pixels(tester);

          // After: with an empty repository and with a default style.
          final repository = InMemoryProfileTitleStyleRepository({
            const ProfileTitleStyleKey.song('other'): _family('Anton'),
          });
          await tester.pumpWidget(
            _host(
              (context) => _styled(context, text: text, surface: surface),
              repository: repository,
              textScale: scale,
            ),
          );
          expect(await _pixels(tester), before);
          await tester.pumpWidget(
            _host(
              (context) => _styled(context, text: text, surface: surface),
              textScale: scale,
            ),
          );
          expect(await _pixels(tester), before);
        });
      }
    }

    testWidgets('builds SonusProfileTitle on the heroes', (tester) async {
      await tester.pumpWidget(_host(_styled));
      expect(find.byType(SonusProfileTitle), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('profile-title-custom')),
        findsNothing,
      );
    });
  });

  group('a custom style', () {
    testWidgets('draws its face and keeps the plain name for screen readers', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final repository = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Playfair Display',
          sizeScale: 1.2,
          weight: 900,
          alignment: ProfileTitleAlignment.center,
          letterSpacing: 0.1,
          letterCase: ProfileTitleCase.upper,
          colorValue: 0xFFF2C14E,
        ),
      });
      await tester.pumpWidget(_host(_styled, repository: repository));

      final text = _text(tester);
      expect(text.data, 'MADISON BEER');
      expect(text.style?.fontFamily, 'Playfair Display');
      expect(text.style?.fontWeight, FontWeight.w900);
      expect(text.style?.color, const Color(0xFFF2C14E));
      expect(text.textAlign, TextAlign.center);
      final size = text.style!.fontSize!;
      expect(text.style?.letterSpacing, closeTo(0.1 * size, 0.001));
      expect(find.byType(SonusProfileTitle), findsNothing);

      final node = tester.getSemantics(find.byType(SonusStyledProfileTitle));
      expect(node.label, 'Madison Beer');
      expect(node.flagsCollection.isHeader, isTrue);
      semantics.dispose();
    });

    testWidgets('only uses weights the family really has', (tester) async {
      // Anton has one weight, 400.
      final repository = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Anton',
          weight: 900,
        ),
      });
      await tester.pumpWidget(_host(_styled, repository: repository));
      expect(_text(tester).style?.fontWeight, FontWeight.w400);
      expect(profileTitleWeights('Anton'), [400]);
      expect(profileTitleWeights('Playfair Display'), [
        400,
        500,
        600,
        700,
        800,
        900,
      ]);
    });

    testWidgets('a showpiece face is never set below its readable size', (
      tester,
    ) async {
      final repository = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.song('song-1'): ProfileTitleStyle(
          source: ProfileTitleSource.bundledFamily,
          family: 'Shrikhand',
          sizeScale: 0.8,
        ),
      });
      await tester.pumpWidget(
        _host(
          (context) => _styled(
            context,
            surface: ProfileTitleSurface.songHero,
            target: const ProfileTitleTarget.song('song-1'),
          ),
          repository: repository,
        ),
      );
      expect(_text(tester).style?.fontFamily, 'Shrikhand');
      expect(_text(tester).style!.fontSize, greaterThanOrEqualTo(28));
    });

    testWidgets('redraws as soon as a style is saved or removed', (
      tester,
    ) async {
      final repository = InMemoryProfileTitleStyleRepository();
      await tester.pumpWidget(_host(_styled, repository: repository));
      expect(find.byType(SonusProfileTitle), findsOneWidget);

      await repository.save(
        const ProfileTitleStyleKey.artist('artist-1'),
        _family('Cinzel'),
      );
      await tester.pump();
      expect(_text(tester).style?.fontFamily, 'Cinzel');

      await repository.remove(const ProfileTitleStyleKey.artist('artist-1'));
      await tester.pump();
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('a song known only from its history stays default', (
      tester,
    ) async {
      final repository = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.song('song-1'): _family('Anton'),
      });
      await tester.pumpWidget(
        _host(
          (context) => _styled(
            context,
            surface: ProfileTitleSurface.songHero,
            target: null,
          ),
          repository: repository,
        ),
      );
      expect(_text(tester).style?.fontFamily, isNot('Anton'));
    });
  });

  group('falls back to the default title', () {
    Future<void> pump(
      WidgetTester tester,
      ProfileTitleStyle style, {
      String text = 'Madison Beer',
      bool highContrast = false,
      double textScale = 1,
    }) async {
      final repository = InMemoryProfileTitleStyleRepository({
        const ProfileTitleStyleKey.artist('artist-1'): style,
      });
      await tester.pumpWidget(
        _host(
          (context) => _styled(context, text: text),
          repository: repository,
          highContrast: highContrast,
          textScale: textScale,
        ),
      );
    }

    testWidgets('under High contrast, whatever the style', (tester) async {
      await pump(tester, _family('Playfair Display'), highContrast: true);
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('at large text, for showpiece faces only', (tester) async {
      await pump(tester, _family('Shrikhand'), textScale: 1.6);
      expect(find.byType(SonusProfileTitle), findsOneWidget);

      await pump(tester, _family('Shrikhand'), textScale: 1.3);
      expect(_text(tester).style?.fontFamily, 'Shrikhand');

      // Display and text-safe faces keep their face, with word fitting.
      await pump(tester, _family('Playfair Display'), textScale: 2);
      expect(_text(tester).style?.fontFamily, 'Playfair Display');
    });

    testWidgets('when the face lacks any character of the name', (
      tester,
    ) async {
      await pump(tester, _family('Bebas Neue'), text: 'Земфира');
      expect(find.byType(SonusProfileTitle), findsOneWidget);
      await pump(tester, _family('Playfair Display'), text: 'Земфира');
      expect(_text(tester).style?.fontFamily, 'Playfair Display');
    });

    testWidgets('for an imported font that is not here', (tester) async {
      await pump(
        tester,
        ProfileTitleStyle.fromJson({
          'source': 'imported_font',
          'fontAssetId': 'missing',
        }),
      );
      expect(find.byType(SonusProfileTitle), findsOneWidget);
      await pump(tester, _family('Not Bundled'));
      expect(find.byType(SonusProfileTitle), findsOneWidget);
    });

    testWidgets('a faint colour gives way to the theme colour only', (
      tester,
    ) async {
      // Near the ground colour: far under 4.5:1.
      await pump(tester, _family('Cinzel', colour: 0xFF2A2233));
      final text = _text(tester);
      expect(text.style?.fontFamily, 'Cinzel');
      expect(text.style?.color, isNot(const Color(0xFF2A2233)));
      expect(
        ProfileTitleRendering.of(
          _family('Cinzel', colour: 0xFF2A2233),
          text: 'Madison Beer',
          highContrast: false,
          textScale: 1,
          grounds: const [_ground],
        ).colourFallback,
        isTrue,
      );
    });
  });

  test('contrast is checked against every ground', () {
    const white = Color(0xFFFFFFFF);
    expect(
      ProfileTitleRendering.colourReadable(white, const [Color(0xFF000000)]),
      isTrue,
    );
    expect(
      ProfileTitleRendering.colourReadable(white, const [
        Color(0xFF000000),
        Color(0xFFDDDDDD),
      ]),
      isFalse,
    );
  });
}
