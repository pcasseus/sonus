// App Update 1.5 Expression, B3 S3: the shared rendering engine. The
// historical themes draw exactly what they drew; Expression themes get a
// page backdrop (atmosphere, texture, lighting), treated surfaces and
// opt-in motion, all limited by accessibility and low effects.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_surfaces.dart';
import 'package:sonus_next/core/design/sonus_theme_definition.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_treatment.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/widgets/sonus_theme_backdrop.dart';

import 'support/pre_s6_historical_themes.dart';

const _signal = SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal);

ThemeData _with(ThemeData base, SonusThemeTreatment treatment) => base.copyWith(
  extensions: [
    ...base.extensions.values.where((e) => e is! SonusThemeTreatment),
    treatment,
  ],
);

Future<List<int>> _pixels(SonusBackdropPainter painter) async {
  const size = Size(120, 200);
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  final image = await recorder.endRecording().toImage(120, 200);
  final data = await image.toByteData();
  return data!.buffer.asUint8List().toList();
}

final _backdrop = find.byKey(const ValueKey<String>('sonus-theme-backdrop'));

void main() {
  // The engine's path for a definition without a surface treatment, as
  // every historical theme was before B3 S6 (frozen definitions).
  group('a non-expressive definition keeps the plain look', () {
    ThemeData frozen(SonusAppearanceSpec spec) =>
        SonusThemeFactory.buildDefinition(
          preS6HistoricalDefinitions[spec.themeId]!,
          spec,
        );

    for (final id in SonusThemeId.values.take(9)) {
      test('${id.storageKey} before S6: no backdrop, opaque pages, same '
          'transitions', () {
        final theme = frozen(SonusAppearanceSpec(themeId: id));
        final colors = theme.extension<SonusColors>()!;
        expect(theme.extension<SonusThemeTreatment>()!.expressive, isFalse);
        expect(theme.scaffoldBackgroundColor, colors.background);
        expect(theme.appBarTheme.backgroundColor, colors.background);
        for (final builder in theme.pageTransitionsTheme.builders.values) {
          expect(builder, isNot(isA<SonusBackdropPageTransitionsBuilder>()));
        }
      });
    }

    testWidgets('the backdrop widget returns the page untouched', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: frozen(const SonusAppearanceSpec()),
          home: const SonusThemeBackdrop(child: Text('page')),
        ),
      );
      expect(_backdrop, findsNothing);
      expect(find.text('page'), findsOneWidget);
    });

    testWidgets('surfaces keep their historical paint', (tester) async {
      ShapeDecoration? found;
      await tester.pumpWidget(
        MaterialApp(
          theme: frozen(const SonusAppearanceSpec()),
          home: Builder(
            builder: (context) {
              found = SonusSurfaces.decorationOf(context);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(found, isNull);
    });
  });

  group('the nine modernized themes are expressive (B3 S6)', () {
    for (final id in SonusThemeId.values.take(9)) {
      test('${id.storageKey}: transparent pages, each route on its '
          'backdrop', () {
        final theme = SonusThemeFactory.build(SonusAppearanceSpec(themeId: id));
        expect(theme.extension<SonusThemeTreatment>()!.expressive, isTrue);
        expect(theme.scaffoldBackgroundColor, Colors.transparent);
        expect(theme.appBarTheme.backgroundColor, Colors.transparent);
        for (final builder in theme.pageTransitionsTheme.builders.values) {
          expect(builder, isA<SonusBackdropPageTransitionsBuilder>());
        }
      });
    }

    testWidgets('the default theme draws one backdrop under the page', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          home: const Scaffold(body: Text('page')),
        ),
      );
      expect(_backdrop, findsOneWidget);
      expect(find.text('page'), findsOneWidget);
    });
  });

  group('Sonus Signal (an Expression theme)', () {
    test('transparent pages, each route on its backdrop', () {
      final theme = SonusThemeFactory.build(_signal);
      expect(theme.extension<SonusThemeTreatment>()!.expressive, isTrue);
      expect(theme.scaffoldBackgroundColor, Colors.transparent);
      expect(
        theme.pageTransitionsTheme.builders[TargetPlatform.android],
        isA<SonusBackdropPageTransitionsBuilder>(),
      );
    });

    testWidgets('a pushed page and the first page each get one backdrop', (
      tester,
    ) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: SonusThemeFactory.build(_signal),
          home: const Scaffold(body: Text('first')),
        ),
      );
      expect(_backdrop, findsOneWidget);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('second')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('second'), findsOneWidget);
      // The first page is kept (offstage) with its own backdrop.
      expect(
        find.byKey(
          const ValueKey<String>('sonus-theme-backdrop'),
          skipOffstage: false,
        ),
        findsNWidgets(2),
      );
    });

    test('High contrast, low effects and Decoration off remove the '
        'atmosphere; High contrast makes surfaces solid', () {
      SonusThemeTreatment t(SonusAppearanceSpec spec) =>
          SonusThemeFactory.build(spec).extension<SonusThemeTreatment>()!;
      expect(t(_signal).atmosphere, isNotNull);
      expect(t(_signal).surface, SonusSurfaceTreatment.glass);
      for (final spec in const [
        SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          highContrast: true,
        ),
        SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          lowEffects: true,
        ),
        SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          decoration: SonusDecorationIntensity.off,
        ),
      ]) {
        expect(t(spec).atmosphere, isNull);
        expect(t(spec).lighting, SonusLighting.none);
      }
      expect(
        t(
          const SonusAppearanceSpec(
            themeId: SonusThemeId.sonusSignal,
            highContrast: true,
          ),
        ).surface,
        SonusSurfaceTreatment.flat,
      );
    });

    testWidgets('glass surfaces are translucent; High contrast ones solid', (
      tester,
    ) async {
      Future<ShapeDecoration?> decoration(SonusAppearanceSpec spec) async {
        ShapeDecoration? found;
        await tester.pumpWidget(
          MaterialApp(
            theme: SonusThemeFactory.build(spec),
            themeAnimationDuration: Duration.zero,
            home: Builder(
              builder: (context) {
                found = SonusSurfaces.decorationOf(context);
                return const SizedBox();
              },
            ),
          ),
        );
        return found;
      }

      final glass = await decoration(_signal);
      expect(glass!.color!.a, closeTo(0.78, 0.01));
      final solid = await decoration(
        const SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          highContrast: true,
        ),
      );
      expect(solid!.color!.a, 1);
    });
  });

  group('the painters', () {
    final theme = SonusThemeFactory.build(_signal);
    final colors = theme.extension<SonusColors>()!;
    final plain = theme.extension<SonusThemeTreatment>()!.copyWith(
      lighting: SonusLighting.none,
      texture: SonusTextureKind.none,
      textureStrength: 0,
    );

    test(
      'every texture and every lighting draws something of its own',
      () async {
        final flat = SonusBackdropPainter(
          treatment: SonusThemeTreatment(
            family: plain.family,
            surface: plain.surface,
            texture: SonusTextureKind.none,
            textureStrength: 0,
            lighting: SonusLighting.none,
            atmosphere: null,
            typeRoles: plain.typeRoles,
            decorativeMotion: SonusDecorativeMotion.none,
            expressive: true,
          ),
          colors: colors,
        );
        final base = await _pixels(flat);
        for (final texture in SonusTextureKind.values.skip(1)) {
          final drawn = await _pixels(
            SonusBackdropPainter(
              treatment: flat.treatment.copyWith(
                texture: texture,
                textureStrength: 0.06,
              ),
              colors: colors,
            ),
          );
          expect(drawn, isNot(equals(base)), reason: texture.name);
        }
        for (final lighting in SonusLighting.values.skip(1)) {
          final drawn = await _pixels(
            SonusBackdropPainter(
              treatment: flat.treatment.copyWith(lighting: lighting),
              colors: colors,
            ),
          );
          expect(drawn, isNot(equals(base)), reason: lighting.name);
        }
        final atmosphere = await _pixels(
          SonusBackdropPainter(
            treatment: flat.treatment.copyWith(
              atmosphere: const SonusAtmosphere(
                primary: Color(0xFF16233F),
                secondary: Color(0xFF111318),
              ),
            ),
            colors: colors,
          ),
        );
        expect(atmosphere, isNot(equals(base)));
      },
    );

    test('the same size and phase paint the same picture', () async {
      final painter = SonusBackdropPainter(
        treatment: plain.copyWith(
          texture: SonusTextureKind.starfield,
          textureStrength: 0.06,
        ),
        colors: colors,
      );
      expect(await _pixels(painter), await _pixels(painter));
    });
  });

  group('decorative motion', () {
    ThemeData moving(SonusDecorativeMotion motion) {
      final base = SonusThemeFactory.build(_signal);
      return _with(
        base,
        base.extension<SonusThemeTreatment>()!.copyWith(
          decorativeMotion: motion,
        ),
      );
    }

    testWidgets('runs only while a motion is set and the app is in front', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: moving(SonusDecorativeMotion.none),
          themeAnimationDuration: Duration.zero,
          home: const Scaffold(body: Text('still')),
        ),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          theme: moving(SonusDecorativeMotion.atmosphereDrift),
          themeAnimationDuration: Duration.zero,
          home: const Scaffold(body: Text('moving')),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.binding.hasScheduledFrame, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.binding.hasScheduledFrame, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    test('Reduce motion and low effects turn it off in the theme', () {
      for (final spec in const [
        SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          decorativeMotion: true,
          reduceMotion: true,
        ),
        SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          decorativeMotion: true,
          lowEffects: true,
        ),
      ]) {
        expect(
          SonusThemeFactory.build(
            spec,
          ).extension<SonusThemeTreatment>()!.decorativeMotion,
          SonusDecorativeMotion.none,
        );
      }
    });
  });
}
