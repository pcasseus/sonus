// Sonus Themes 2.0, T1: theme tokens for artwork reactivity, control radius
// and surface style. Vocabulary, per-theme defaults and accessibility
// clamping only; nothing on screen changes.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_reactivity.dart';
import 'package:sonus_next/core/design/sonus_theme_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';

SonusDecorationTokens tokens(SonusAppearanceSpec spec) =>
    SonusThemeFactory.build(spec).extension<SonusDecorationTokens>()!;

void main() {
  test('every historical theme keeps today\'s behaviour: Ambient, 12 '
      'radius, glass', () {
    // The nine themes that existed before App Update 1.5 (the first nine
    // ids); new themes are pinned by their own tests below.
    final historical = SonusThemeId.values.take(9).toList();
    expect(historical.last, SonusThemeId.evergreen);
    for (final id in historical) {
      final definition = SonusThemeCatalog.of(id);
      expect(definition.reactivityDefault, SonusReactivityMode.ambient);
      expect(definition.controlRadius, 12);
      expect(definition.surfaceStyle, SonusSurfaceStyle.glass);

      final theme = SonusThemeFactory.build(SonusAppearanceSpec(themeId: id));
      expect(theme.extension<SonusMetrics>()!.controlRadius, 12);
      expect(
        tokens(SonusAppearanceSpec(themeId: id)).reactivity,
        SonusReactivityMode.ambient,
      );
    }
  });

  test('Sonus Signal: Ambient, 12 radius, glass (EXPR-B3-SIGNAL)', () {
    final definition = SonusThemeCatalog.of(SonusThemeId.sonusSignal);
    expect(definition.reactivityDefault, SonusReactivityMode.ambient);
    expect(definition.controlRadius, 12);
    expect(definition.surfaceStyle, SonusSurfaceStyle.glass);
    final theme = SonusThemeFactory.build(
      const SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal),
    );
    expect(theme.extension<SonusMetrics>()!.controlRadius, 12);
  });

  test('the user\'s choice overrides the theme default', () {
    for (final mode in SonusReactivityMode.values) {
      expect(tokens(SonusAppearanceSpec(reactivity: mode)).reactivity, mode);
    }
  });

  test('accessibility and Decoration Off make every mode Static', () {
    for (final mode in SonusReactivityMode.values) {
      for (final spec in [
        SonusAppearanceSpec(reactivity: mode, highContrast: true),
        SonusAppearanceSpec(reactivity: mode, lowEffects: true),
        SonusAppearanceSpec(
          reactivity: mode,
          decoration: SonusDecorationIntensity.off,
        ),
      ]) {
        expect(tokens(spec).reactivity, SonusReactivityMode.static);
      }
    }
    // Subtle decoration still allows artwork colour.
    expect(
      tokens(
        const SonusAppearanceSpec(
          reactivity: SonusReactivityMode.immersive,
          decoration: SonusDecorationIntensity.subtle,
        ),
      ).reactivity,
      SonusReactivityMode.immersive,
    );
  });

  test('the spec compares and copies its reactivity', () {
    const a = SonusAppearanceSpec(reactivity: SonusReactivityMode.immersive);
    const b = SonusAppearanceSpec(reactivity: SonusReactivityMode.immersive);
    const c = SonusAppearanceSpec();
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(c));
    expect(
      a.copyWith(themeId: SonusThemeId.evergreen).reactivity,
      SonusReactivityMode.immersive,
    );
  });

  test('storage keys are stable and round-trip', () {
    expect(SonusReactivityMode.values.map((mode) => mode.storageKey), [
      'static',
      'ambient',
      'immersive',
    ]);
    for (final mode in SonusReactivityMode.values) {
      expect(SonusReactivityMode.fromStorageKey(mode.storageKey), mode);
    }
    expect(SonusReactivityMode.fromStorageKey('vivid'), isNull);
    expect(SonusReactivityMode.fromStorageKey(null), isNull);
  });
}
