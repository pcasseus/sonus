import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_font_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_definition.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/sonus_type_roles.dart';

import 'support/pre_s6_historical_themes.dart';

void main() {
  group('catalog', () {
    test('defines every theme exactly once', () {
      final ids = SonusThemeCatalog.all.map((d) => d.id).toList();

      expect(ids, SonusThemeId.values);
    });

    test('storage keys are unique and stable', () {
      expect(SonusThemeId.values.map((id) => id.storageKey).toList(), [
        'concrete_spray',
        'kickflip',
        'after_hours',
        'y2k_replay',
        'neon_mixtape',
        'haze_2017',
        'monochrome',
        'daylight',
        'evergreen',
        // App Update 1.5 Expression: new themes are appended; the nine
        // historical keys above are permanent.
        'sonus_signal',
        // B3 S4 (B3-D3): the four new Expression launch themes.
        'newsprint_night',
        'voltage',
        'dusk',
        'tape_deck',
      ]);

      for (final id in SonusThemeId.values) {
        expect(SonusThemeId.fromStorageKey(id.storageKey), id);
      }

      expect(SonusThemeId.fromStorageKey('unknown'), isNull);
      expect(SonusThemeId.fromStorageKey(null), isNull);
    });

    test('Concrete & Spray is the default and uses the Revision 9 palette', () {
      expect(SonusThemeId.defaultTheme, SonusThemeId.concreteSpray);

      final palette = SonusThemeCatalog.of(SonusThemeId.concreteSpray).palette;

      expect(palette.background, const Color(0xFF17191D));
      expect(palette.surface, const Color(0xFF22252B));
      expect(palette.raisedSurface, const Color(0xFF2D3138));
      expect(palette.neutral, const Color(0xFF575D64));
      expect(palette.primary, const Color(0xFF398BFF));
      expect(palette.secondary, const Color(0xFFFF4F91));
      expect(palette.text, const Color(0xFFEDE9DF));
      expect(palette.secondaryText, const Color(0xFFADB2BA));
      expect(palette.divider, const Color(0xFF3B4048));
    });

    test('Sonus Signal is the new-install theme; existing installs keep '
        'Concrete & Spray as the fallback', () {
      expect(SonusThemeId.newInstallTheme, SonusThemeId.sonusSignal);
      expect(SonusThemeId.defaultTheme, SonusThemeId.concreteSpray);
      expect(SonusThemeId.sonusSignal.label, 'Sonus Signal');
    });

    test('Sonus Signal uses the approved Direction A palette', () {
      final definition = SonusThemeCatalog.of(SonusThemeId.sonusSignal);
      final palette = definition.palette;

      expect(palette.background, const Color(0xFF111318));
      expect(palette.surface, const Color(0xFF1A1D24));
      expect(palette.raisedSurface, const Color(0xFF242833));
      expect(palette.text, const Color(0xFFF2EFE8));
      expect(palette.secondaryText, const Color(0xFFA9AFBC));
      expect(palette.divider, const Color(0xFF2C313C));
      expect(palette.primary, const Color(0xFF4D8DFF));
      expect(palette.secondary, const Color(0xFFFF5C98));
      expect(definition.motif, SonusMotif.signal);
      expect(definition.family, SonusThemeFamily.minimal);
    });

    test('Sonus Signal keeps the S1 decisions (EXPR-B3-SIGNAL)', () {
      final definition = SonusThemeCatalog.of(SonusThemeId.sonusSignal);
      // A single navy field fading into the charcoal background.
      expect(
        definition.atmosphere,
        const SonusAtmosphere(
          primary: Color(0xFF16233F),
          secondary: Color(0xFF111318),
        ),
      );
      expect(definition.atmosphere!.secondary, definition.palette.background);
      expect(definition.lighting, SonusLighting.topGlow);
      expect(definition.controlRadius, 12);
      expect(definition.typeRoles.display, 'Fraunces');
      expect(definition.typeRoles.editorial, 'Fraunces');
      // Interface and Accent stay on the readable platform face.
      expect(definition.typeRoles.interface, isNull);
      expect(definition.typeRoles.accent, isNull);
    });

    test('every theme is placed in a family', () {
      for (final definition in SonusThemeCatalog.all) {
        expect(definition.family, isNotNull, reason: definition.id.label);
      }
      // Street & Culture holds the two themes that defined it.
      expect(
        SonusThemeCatalog.of(SonusThemeId.concreteSpray).family,
        SonusThemeFamily.street,
      );
      expect(
        SonusThemeCatalog.of(SonusThemeId.kickflip).family,
        SonusThemeFamily.street,
      );
    });

    test('the nine historical themes keep everything that places things '
        '(B3 S6)', () {
      // Modernized paint only: keys, motifs, progress styles, radii, curves,
      // families and reactivity are exactly as before S6, so layout and the
      // Library roster's composition do not move.
      for (final MapEntry(key: id, value: before)
          in preS6HistoricalDefinitions.entries) {
        final after = SonusThemeCatalog.of(id);
        final key = id.storageKey;
        expect(after.id, before.id, reason: key);
        expect(after.motif, before.motif, reason: key);
        expect(after.progressStyle, before.progressStyle, reason: key);
        expect(after.cardRadius, before.cardRadius, reason: key);
        expect(after.artworkRadius, before.artworkRadius, reason: key);
        expect(after.controlRadius, before.controlRadius, reason: key);
        expect(after.motionCurve, before.motionCurve, reason: key);
        expect(after.family, before.family, reason: key);
        expect(after.reactivityDefault, before.reactivityDefault, reason: key);
        expect(after.surfaceStyle, before.surfaceStyle, reason: key);
        expect(after.palette.brightness, before.palette.brightness);
        // And they are now expressive, with their own four-face sets.
        expect(after.isExpressive, isTrue, reason: key);
        expect(after.typeRoles.display, isNotNull, reason: key);
        expect(after.typeRoles.editorial, isNotNull, reason: key);
        expect(after.typeRoles.accent, isNotNull, reason: key);
      }
      expect(preS6HistoricalDefinitions.keys, SonusThemeId.values.take(9));
    });

    test('the modernized treatments are the approved launch set (B3 S6)', () {
      // Plan section 2.1. Y2K Replay keeps its chrome motif (the ten
      // pre-S4 themes keep distinct decorations).
      const expected = {
        'concrete_spray': (
          'matte',
          'grain',
          'none',
          false,
          'none',
          'Permanent Marker',
          'Archivo',
          null,
          'Bebas Neue',
          false,
        ),
        'kickflip': (
          'flat',
          'grain',
          'none',
          false,
          'none',
          'Bungee',
          'Archivo',
          'Plus Jakarta Sans',
          'Rubik Mono One',
          false,
        ),
        'after_hours': (
          'glass',
          'starfield',
          'neonBloom',
          true,
          'atmosphereDrift',
          'Sora',
          'Instrument Serif',
          'Sora',
          'Oxanium',
          false,
        ),
        'y2k_replay': (
          'satin',
          'none',
          'topGlow',
          true,
          'highlightShimmer',
          'Tilt Warp',
          'Sora',
          'Sora',
          'Silkscreen',
          false,
        ),
        'neon_mixtape': (
          'glass',
          'scanlines',
          'neonBloom',
          true,
          'beatPulse',
          'Syne',
          'Space Grotesk',
          'DM Sans',
          'Big Shoulders',
          false,
        ),
        'haze_2017': (
          'glass',
          'grain',
          'vignette',
          true,
          'atmosphereDrift',
          'Instrument Serif',
          'Instrument Serif',
          'Manrope',
          'Space Mono',
          false,
        ),
        'monochrome': (
          'flat',
          'none',
          'none',
          false,
          'none',
          'Montserrat',
          'Newsreader',
          'Inter',
          'Bebas Neue',
          true,
        ),
        'daylight': (
          'paper',
          'paperFibre',
          'sunset',
          false,
          'none',
          'Instrument Serif',
          'Newsreader',
          'Figtree',
          'Space Mono',
          false,
        ),
        'evergreen': (
          'matte',
          'paperFibre',
          'topGlow',
          true,
          'atmosphereDrift',
          'Cormorant',
          'Literata',
          'Figtree',
          'Caveat',
          false,
        ),
      };
      for (final MapEntry(:key, :value) in expected.entries) {
        final d = SonusThemeCatalog.of(SonusThemeId.fromStorageKey(key)!);
        final (
          surface,
          texture,
          lighting,
          atmosphere,
          motion,
          display,
          editorial,
          interface,
          accent,
          upper,
        ) = value;
        expect(d.effectiveSurface.name, surface, reason: key);
        expect(d.effectiveTexture.name, texture, reason: key);
        expect(d.lighting.name, lighting, reason: key);
        expect(d.atmosphere != null, atmosphere, reason: key);
        expect(d.decorativeMotion.name, motion, reason: key);
        expect(d.typeRoles.display, display, reason: key);
        expect(d.typeRoles.editorial, editorial, reason: key);
        expect(d.typeRoles.interface, interface, reason: key);
        expect(d.typeRoles.accent, accent, reason: key);
        expect(d.displayUppercase, upper, reason: key);
        expect(d.hasTexture, texture != 'none', reason: key);
      }
    });

    test('every theme is black-based', () {
      // Sonus is a black music app: light colours may be text and accents,
      // never the page or its main surfaces.
      for (final definition in SonusThemeCatalog.all) {
        final palette = definition.palette;
        final name = definition.id.label;

        expect(palette.brightness, Brightness.dark, reason: name);
        expect(
          palette.background.computeLuminance(),
          lessThan(0.015),
          reason: '$name background must be black or near-black',
        );
        for (final surface in [palette.surface, palette.raisedSurface]) {
          expect(
            surface.computeLuminance(),
            lessThan(0.05),
            reason: '$name surfaces must stay dark',
          );
        }
      }
    });

    test('every theme keeps a distinct background and accent pair', () {
      final pairs = {
        for (final definition in SonusThemeCatalog.all)
          (definition.palette.background, definition.palette.primary),
      };

      expect(pairs, hasLength(SonusThemeId.values.length));
    });

    test('the ten pre-S4 themes keep distinct motifs', () {
      // Expression launch themes may share a decoration vocabulary with a
      // historical theme (B3 plan 2.1: rules, neon, stickers); each theme
      // still differs as a whole (next test).
      final motifs = SonusThemeId.values
          .take(10)
          .map((id) => SonusThemeCatalog.of(id).motif)
          .toSet();

      expect(motifs, hasLength(10));
    });

    test('every theme has a distinct look; treatments differ within each '
        'family; every typed theme has its own four faces (B3 S4)', () {
      String signature(SonusThemeDefinition d) => [
        d.motif,
        d.effectiveSurface,
        d.effectiveTexture,
        d.lighting,
        d.palette.brightness,
        d.palette.background,
        d.palette.primary,
      ].join('|');

      final all = SonusThemeCatalog.all;
      expect(all.map(signature).toSet(), hasLength(all.length));

      final byFamily = <SonusThemeFamily, List<SonusThemeDefinition>>{};
      for (final d in all.where((d) => d.family != null)) {
        byFamily.putIfAbsent(d.family!, () => []).add(d);
      }
      for (final MapEntry(key: family, value: themes) in byFamily.entries) {
        final treatments = themes
            .map(
              (d) => [
                d.motif,
                d.effectiveSurface,
                d.effectiveTexture,
                d.lighting,
              ].join('|'),
            )
            .toSet();
        expect(treatments, hasLength(themes.length), reason: family.label);
      }

      final typed = all.where((d) => !d.typeRoles.isEmpty).toList();
      final faces = typed
          .map(
            (d) => [
              d.typeRoles.display,
              d.typeRoles.editorial,
              d.typeRoles.interface,
              d.typeRoles.accent,
            ].join('|'),
          )
          .toSet();
      expect(faces, hasLength(typed.length));
    });

    test('every face a theme declares is bundled and suits its role, so '
        'the resolver never skips a theme default (B3 S4)', () {
      for (final d in SonusThemeCatalog.all) {
        for (final (role, family) in [
          (SonusTypeRole.display, d.typeRoles.display),
          (SonusTypeRole.editorial, d.typeRoles.editorial),
          (SonusTypeRole.interface, d.typeRoles.interface),
          (SonusTypeRole.accent, d.typeRoles.accent),
        ]) {
          if (family == null) continue;
          expect(
            SonusFontAvailability.isAvailableFor(role, family),
            isTrue,
            reason: '${d.id.label}: $family for ${role.name}',
          );
        }
      }
    });

    test('the four new launch themes: families, faces and treatments '
        '(B3 S4, plan 2.1)', () {
      SonusThemeDefinition d(SonusThemeId id) => SonusThemeCatalog.of(id);

      final newsprint = d(SonusThemeId.newsprintNight);
      expect(newsprint.family, SonusThemeFamily.editorial);
      expect(newsprint.effectiveSurface, SonusSurfaceTreatment.paper);
      expect(newsprint.effectiveTexture, SonusTextureKind.paperFibre);
      expect(newsprint.typeRoles.display, 'Playfair Display');
      expect(newsprint.typeRoles.editorial, 'Newsreader');
      expect(newsprint.typeRoles.interface, isNull);
      expect(newsprint.typeRoles.accent, 'Bebas Neue');

      final voltage = d(SonusThemeId.voltage);
      expect(voltage.family, SonusThemeFamily.electric);
      expect(voltage.effectiveSurface, SonusSurfaceTreatment.glass);
      expect(voltage.lighting, SonusLighting.neonBloom);
      expect(voltage.decorativeMotion, SonusDecorativeMotion.beatPulse);
      expect(voltage.displayUppercase, isTrue);
      expect(voltage.typeRoles.display, 'Anton');

      final dusk = d(SonusThemeId.dusk);
      expect(dusk.family, SonusThemeFamily.atmospheric);
      expect(dusk.effectiveTexture, SonusTextureKind.grain);
      expect(dusk.lighting, SonusLighting.sunset);
      expect(dusk.decorativeMotion, SonusDecorativeMotion.atmosphereDrift);
      expect(dusk.displayUppercase, isTrue);
      expect(dusk.typeRoles.display, 'Cinzel');

      final tape = d(SonusThemeId.tapeDeck);
      expect(tape.family, SonusThemeFamily.retro);
      expect(tape.effectiveSurface, SonusSurfaceTreatment.paper);
      expect(tape.effectiveTexture, SonusTextureKind.tapeStripes);
      expect(tape.typeRoles.display, 'Shrikhand');

      for (final theme in [newsprint, voltage, dusk, tape]) {
        expect(theme.isExpressive, isTrue, reason: theme.id.label);
        for (final family in [
          theme.typeRoles.display,
          theme.typeRoles.editorial,
          theme.typeRoles.interface,
          theme.typeRoles.accent,
        ].nonNulls) {
          expect(
            SonusFontCatalog.bundledFamilies,
            contains(family),
            reason: '${theme.id.label}: $family must be bundled',
          );
        }
      }
    });
  });

  // WCAG 2.2 AA: 4.5:1 for text, 3:1 for icons and UI components.
  for (final highContrast in [false, true]) {
    group(highContrast ? 'high-contrast tokens' : 'tokens', () {
      for (final definition in SonusThemeCatalog.all) {
        final colors = SonusThemeFactory.colorsFor(
          definition,
          highContrast: highContrast,
        );
        final surfaces = {
          'background': colors.background,
          'surface': colors.surface,
          'raisedSurface': colors.raisedSurface,
        };

        test('${definition.id.label} meets AA contrast', () {
          for (final MapEntry(key: name, value: surface) in surfaces.entries) {
            _expectContrast(colors.textPrimary, surface, 4.5, 'text on $name');
            _expectContrast(
              colors.textSecondary,
              surface,
              4.5,
              'secondary text on $name',
            );
            _expectContrast(colors.border, surface, 3, 'border on $name');
            _expectContrast(colors.focus, surface, 3, 'focus on $name');
            _expectContrast(
              colors.accentPrimary,
              surface,
              3,
              'primary accent on $name',
            );
            _expectContrast(colors.chartUp, surface, 3, 'chart up on $name');
            _expectContrast(
              colors.chartDown,
              surface,
              3,
              'chart down on $name',
            );
            _expectContrast(
              colors.chartReentry,
              surface,
              3,
              'chart re-entry on $name',
            );
          }
          expect(colors.chartReentry, isNot(colors.chartNew));

          _expectContrast(
            colors.onAccentPrimary,
            colors.accentPrimary,
            4.5,
            'label on primary accent',
          );
          _expectContrast(
            colors.onPlaybackControl,
            colors.playbackControl,
            4.5,
            'icon on playback control',
          );
          _expectContrast(
            colors.onArtworkPlaceholder,
            colors.artworkPlaceholder,
            3,
            'icon on artwork placeholder',
          );
          _expectContrast(
            colors.progressActive,
            colors.raisedSurface,
            3,
            'progress on the mini-player',
          );
        });
      }
    });
  }

  test('high contrast never weakens secondary text or borders', () {
    for (final definition in SonusThemeCatalog.all) {
      final normal = SonusThemeFactory.colorsFor(
        definition,
        highContrast: false,
      );
      final strong = SonusThemeFactory.colorsFor(
        definition,
        highContrast: true,
      );

      for (final surface in [normal.background, normal.surface]) {
        expect(
          SonusContrast.ratio(strong.textSecondary, surface),
          greaterThanOrEqualTo(
            SonusContrast.ratio(normal.textSecondary, surface),
          ),
          reason: definition.id.label,
        );
        expect(
          SonusContrast.ratio(strong.border, surface),
          greaterThanOrEqualTo(SonusContrast.ratio(normal.border, surface)),
          reason: definition.id.label,
        );
      }
    }
  });

  test('chart movement colours differ from each other in every theme', () {
    // Colour is never the only signal (icons carry movement too), but up and
    // down must still be distinguishable.
    for (final definition in SonusThemeCatalog.all) {
      final SonusColors colors = SonusThemeFactory.colorsFor(
        definition,
        highContrast: false,
      );

      expect(colors.chartUp, isNot(colors.chartDown));
    }
  });
}

void _expectContrast(
  Color foreground,
  Color background,
  double min,
  String what,
) {
  final ratio = SonusContrast.ratio(foreground, background);

  expect(
    ratio,
    greaterThanOrEqualTo(min),
    reason: '$what is ${ratio.toStringAsFixed(2)}:1, needs $min:1',
  );
}
