import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_definition.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_treatment.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/sonus_type_roles.dart';

import 'support/pre_s6_historical_themes.dart';

SonusThemeTreatment _treatment(SonusAppearanceSpec spec) =>
    SonusThemeFactory.build(spec).extension<SonusThemeTreatment>()!;

/// A theme offering decorative motion; none of the catalog themes does in
/// B2, so the gating is checked against this one.
final _moving = SonusThemeDefinition(
  id: SonusThemeId.sonusSignal,
  identity: 'test',
  palette: SonusThemeCatalog.of(SonusThemeId.sonusSignal).palette,
  motif: SonusMotif.signal,
  progressStyle: SonusProgressStyle.minimalLinear,
  cardRadius: 16,
  artworkRadius: 12,
  hasTexture: true,
  motionCurve: Curves.linear,
  texture: SonusTextureKind.grain,
  lighting: SonusLighting.topGlow,
  decorativeMotion: SonusDecorativeMotion.beatPulse,
);

void main() {
  group('SonusTypeRoleResolver', () {
    test('user choice, then theme default, then the platform default', () {
      final r = SonusTypeRoleResolver.resolve(
        theme: const SonusTypeRoles(display: 'Fraunces'),
        user: const SonusTypeRoles(editorial: 'Fraunces'),
      );
      expect(
        r,
        const SonusTypeRoles(display: 'Fraunces', editorial: 'Fraunces'),
      );
    });

    test('a family this build cannot draw is skipped, not applied', () {
      // Gloock is catalog data only (not bundled in B3); Big Shoulders,
      // used here before B3 S2, is now bundled.
      final r = SonusTypeRoleResolver.resolve(
        theme: const SonusTypeRoles(display: 'Fraunces'),
        user: const SonusTypeRoles(display: 'Gloock', accent: 'Nope'),
      );
      expect(r.display, 'Fraunces');
      expect(r.accent, isNull);
    });

    test('Bold text and High contrast keep Interface on the readable '
        'platform face', () {
      for (final (bold, hc) in [(true, false), (false, true)]) {
        final r = SonusTypeRoleResolver.resolve(
          theme: const SonusTypeRoles(),
          user: const SonusTypeRoles(
            interface: 'Fraunces',
            display: 'Fraunces',
          ),
          boldText: bold,
          highContrast: hc,
        );
        expect(r.interface, isNull);
        expect(r.display, 'Fraunces');
      }
    });

    test('roles round-trip through storage keys', () {
      const roles = SonusTypeRoles(display: 'Fraunces', accent: 'X');
      expect(roles.toJson(), {'display': 'Fraunces', 'accent': 'X'});
      expect(
        roles.withRole(SonusTypeRole.accent, null),
        const SonusTypeRoles(display: 'Fraunces'),
      );
      for (final role in SonusTypeRole.values) {
        expect(SonusTypeRole.fromStorageKey(role.storageKey), role);
      }
      expect(SonusTypeRole.fromStorageKey('bogus'), isNull);
    });
  });

  group('SonusThemeTreatment from the factory', () {
    test('is registered for every theme', () {
      for (final id in SonusThemeId.values) {
        final t = _treatment(SonusAppearanceSpec(themeId: id));
        expect(t.family, SonusThemeCatalog.of(id).family, reason: id.label);
      }
    });

    test('a definition without new token groups gets no lighting, '
        'atmosphere, roles or motion', () {
      // The historical themes before B3 S6 (frozen definition).
      const spec = SonusAppearanceSpec(
        themeId: SonusThemeId.concreteSpray,
        decorativeMotion: true,
      );
      final t = SonusThemeFactory.buildDefinition(
        preS6HistoricalDefinitions[SonusThemeId.concreteSpray]!,
        spec,
      ).extension<SonusThemeTreatment>()!;
      expect(t.lighting, SonusLighting.none);
      expect(t.atmosphere, isNull);
      expect(t.typeRoles.isEmpty, isTrue);
      expect(t.decorativeMotion, SonusDecorativeMotion.none);
      expect(t.texture, SonusTextureKind.grain);
    });

    test('modernized Concrete & Spray: matte, grain, its own faces, no '
        'motion to offer (B3 S6)', () {
      final t = _treatment(const SonusAppearanceSpec(decorativeMotion: true));
      expect(t.expressive, isTrue);
      expect(t.surface, SonusSurfaceTreatment.matte);
      expect(t.texture, SonusTextureKind.grain);
      expect(t.lighting, SonusLighting.none);
      expect(t.typeRoles.display, 'Permanent Marker');
      expect(t.typeRoles.editorial, 'Archivo');
      expect(t.decorativeMotion, SonusDecorativeMotion.none);
    });

    test('Sonus Signal sets Display and Editorial in Fraunces and leaves '
        'Interface to the preset', () {
      final signal = SonusThemeFactory.build(
        const SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal),
      );
      final legacy = SonusThemeFactory.build(
        const SonusAppearanceSpec(themeId: SonusThemeId.concreteSpray),
      );
      expect(signal.textTheme.displayLarge!.fontFamily, 'Fraunces');
      expect(signal.textTheme.headlineMedium!.fontFamily, 'Fraunces');
      expect(signal.textTheme.titleLarge!.fontFamily, 'Fraunces');
      expect(
        signal.textTheme.bodyMedium!.fontFamily,
        legacy.textTheme.bodyMedium!.fontFamily,
      );
      expect(
        signal.textTheme.labelLarge!.fontFamily,
        legacy.textTheme.labelLarge!.fontFamily,
      );
    });

    test("the user's global role font applies to that role", () {
      // Interface takes text-safe families only since B3 S2 (TY-08), so
      // the bundled Inter stands in for the Fraunces this test used in B2.
      final theme = SonusThemeFactory.build(
        const SonusAppearanceSpec(
          themeId: SonusThemeId.concreteSpray,
          roleFonts: SonusTypeRoles(interface: 'Inter'),
        ),
      );
      expect(theme.textTheme.bodyMedium!.fontFamily, 'Inter');
      expect(
        theme.extension<SonusThemeTreatment>()!.typeRoles.interface,
        'Inter',
      );
    });

    test('decorative motion runs only when opted in, and never under Reduce '
        'motion or low effects', () {
      SonusDecorativeMotion motion(SonusAppearanceSpec spec) =>
          SonusThemeFactory.treatmentFor(
            _moving,
            spec,
            SonusTypeRoles.none,
          ).decorativeMotion;
      expect(motion(const SonusAppearanceSpec()), SonusDecorativeMotion.none);
      expect(
        motion(const SonusAppearanceSpec(decorativeMotion: true)),
        SonusDecorativeMotion.beatPulse,
      );
      expect(
        motion(
          const SonusAppearanceSpec(decorativeMotion: true, reduceMotion: true),
        ),
        SonusDecorativeMotion.none,
      );
      expect(
        motion(
          const SonusAppearanceSpec(decorativeMotion: true, lowEffects: true),
        ),
        SonusDecorativeMotion.none,
      );
    });

    test('lighting and texture follow decoration level and low effects', () {
      SonusThemeTreatment t(SonusAppearanceSpec spec) =>
          SonusThemeFactory.treatmentFor(_moving, spec, SonusTypeRoles.none);
      final standard = t(const SonusAppearanceSpec());
      expect(standard.lighting, SonusLighting.topGlow);
      expect(standard.textureStrength, greaterThan(0));
      for (final spec in const [
        SonusAppearanceSpec(lowEffects: true),
        SonusAppearanceSpec(decoration: SonusDecorationIntensity.off),
      ]) {
        expect(t(spec).lighting, SonusLighting.none);
        expect(t(spec).textureStrength, 0);
      }
    });

    test('lerp switches discrete tokens at the midpoint', () {
      final a = _treatment(
        const SonusAppearanceSpec(themeId: SonusThemeId.concreteSpray),
      );
      final b = _treatment(
        const SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal),
      );
      expect(a.lerp(b, 0.25).family, a.family);
      expect(a.lerp(b, 0.75).family, b.family);
      expect(a.lerp(null, 0.5), a);
    });
  });
}
