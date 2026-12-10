// App Update 1.5 Expression, B3 S2: the typography catalog, the bundled
// launch families (unmodified, licensed, declared, drawable offline), role
// suitability, weight mapping and the type-role resolver.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_font_catalog.dart';
import 'package:sonus_next/core/design/sonus_font_licenses.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_treatment.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/sonus_type_roles.dart';
import 'package:sonus_next/core/design/widgets/sonus_display_text.dart';

class _Bundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());
}

/// The 31 launch families (B3 plan, section 2.2).
const _launch = {
  'Playfair Display', 'Newsreader', 'Bebas Neue', 'Anton', 'DM Serif Display',
  'Plus Jakarta Sans', 'Big Shoulders', 'Cinzel', 'Instrument Serif',
  'Figtree', 'Oswald', 'Shrikhand', 'Young Serif', 'Space Grotesk',
  'Space Mono', 'Permanent Marker', 'Archivo', 'Bungee', 'Rubik Mono One',
  'Sora', 'Oxanium', 'Tilt Warp', 'Silkscreen', 'Syne', 'DM Sans', 'Manrope',
  'Montserrat', 'Inter', 'Cormorant', 'Literata', 'Caveat',
};

/// pubspec font assets per family.
Map<String, List<String>> _pubspecFonts() {
  final lines = File('pubspec.yaml').readAsStringSync()
      .replaceAll('\r', '')
      .split('\n');
  final out = <String, List<String>>{};
  String? current;
  for (final line in lines) {
    final family = RegExp(r'^    - family: (.+)$').firstMatch(line);
    if (family != null) {
      current = family.group(1)!.trim();
      out[current] = [];
      continue;
    }
    final asset = RegExp(r'^        - asset: (.+)$').firstMatch(line);
    if (asset != null && current != null) out[current]!.add(asset.group(1)!);
    if (line.startsWith('  assets:')) current = null;
  }
  return out;
}

void main() {
  group('the catalog', () {
    test('holds the 60 curated families, Fraunces and the 31 launch '
        'families bundled', () {
      final all = SonusFontCatalog.all;
      expect(all, hasLength(60));
      expect({for (final f in all) f.family}, hasLength(60));
      expect(SonusFontCatalog.bundledFamilies, {'Fraunces', ..._launch});
      expect(SonusFontCatalog.of('Roboto'), isNull,
          reason: 'the platform font has no entry');
      for (final family in all) {
        expect(family.roles, isNotEmpty, reason: family.family);
        expect(family.scripts, contains(SonusFontScript.latin));
        expect(family.isBundled, family.licenceAsset != null,
            reason: '${family.family}: bundled families carry their licence');
      }
    });

    test('Editorial takes heading-size faces, never showpiece faces '
        '(B3 S4)', () {
      final editorial = SonusFontCatalog.choicesFor(SonusTypeRole.editorial);
      for (final family in editorial) {
        expect(
          family.roles.contains(SonusTypeRole.editorial) ||
              family.readability != SonusFontReadability.showpiece,
          isTrue,
          reason: family.family,
        );
      }
      for (final name in ['DM Serif Display', 'Archivo', 'Sora',
          'Space Grotesk', 'Newsreader']) {
        expect(SonusFontCatalog.of(name)!.suits(SonusTypeRole.editorial),
            isTrue, reason: name);
      }
      for (final family in SonusFontCatalog.bundled.where(
        (f) =>
            f.readability == SonusFontReadability.showpiece &&
            !f.roles.contains(SonusTypeRole.editorial),
      )) {
        expect(family.suits(SonusTypeRole.editorial), isFalse,
            reason: family.family);
      }
    });

    test('Interface offers only text-safe families (TY-08)', () {
      final interface = SonusFontCatalog.choicesFor(SonusTypeRole.interface);
      expect(interface, isNotEmpty);
      for (final family in interface) {
        expect(family.readability, SonusFontReadability.text,
            reason: family.family);
      }
      for (final name in ['Bebas Neue', 'Silkscreen', 'Shrikhand', 'Caveat',
          'Fraunces']) {
        expect(SonusFontCatalog.of(name)!.suits(SonusTypeRole.interface),
            isFalse, reason: name);
      }
      expect(SonusFontCatalog.of('Inter')!.suits(SonusTypeRole.interface),
          isTrue);
    });

    test('weights map to what the files have; nothing is faked', () {
      final anton = SonusFontCatalog.of('Anton')!.weights;
      expect(anton.isVariable, isFalse);
      expect(anton.clamp(FontWeight.w900), FontWeight.w400);
      final spaceMono = SonusFontCatalog.of('Space Mono')!.weights;
      expect(spaceMono.clamp(FontWeight.w800), FontWeight.w700);
      expect(spaceMono.clamp(FontWeight.w300), FontWeight.w400);
      final cormorant = SonusFontCatalog.of('Cormorant')!.weights;
      expect(cormorant.clamp(FontWeight.w900), FontWeight.w700);
      expect(cormorant.clamp(FontWeight.w100), FontWeight.w300);
      expect(SonusFontCatalog.of('Inter')!.weights.clamp(FontWeight.w600),
          FontWeight.w600);
      expect(
        SonusFontCatalog.within(
          const TextStyle(fontFamily: 'Bebas Neue', fontWeight: FontWeight.w900),
        ).fontWeight,
        FontWeight.w400,
      );
      // The platform font and unknown families keep their request.
      const platform = TextStyle(fontWeight: FontWeight.w900);
      expect(SonusFontCatalog.within(platform), same(platform));
    });

    test('Reserved Font Names: Playfair Display and DM Serif Display', () {
      final reserved = {
        for (final f in SonusFontCatalog.bundled)
          if (f.reservedNames.isNotEmpty) f.family,
      };
      expect(reserved, {'Playfair Display', 'DM Serif Display'});
      for (final name in reserved) {
        final text = File(SonusFontCatalog.of(name)!.licenceAsset!)
            .readAsStringSync();
        expect(text, contains('Reserved Font Name'), reason: name);
      }
    });
  });

  group('the bundled files', () {
    test('are declared in pubspec, present and unmodified (SOURCES.md)', () {
      final fonts = _pubspecFonts();
      final sources = File('assets/fonts/SOURCES.md').readAsStringSync();
      for (final name in _launch) {
        expect(fonts[name], isNotNull, reason: '$name is not declared');
        expect(fonts[name], isNotEmpty);
        for (final asset in fonts[name]!) {
          final file = File(asset);
          expect(file.existsSync(), isTrue, reason: asset);
          final digest = sha256.convert(file.readAsBytesSync()).toString();
          final relative = asset.replaceFirst('assets/fonts/', '');
          expect(sources, contains('`$relative` | `$digest`'),
              reason: '$asset differs from its recorded upstream checksum');
        }
      }
      expect(fonts.keys.toSet(), {'Fraunces', ..._launch});
    });

    test('each carries its licence, declared as an asset', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final family in SonusFontCatalog.bundled) {
        final asset = family.licenceAsset!;
        expect(pubspec, contains('    - $asset'), reason: asset);
        final text = File(asset).readAsStringSync();
        expect(
          text,
          contains(switch (family.licence) {
            SonusFontLicence.ofl11 => 'SIL Open Font License',
            SonusFontLicence.apache2 => 'Apache License',
          }),
          reason: family.family,
        );
      }
      expect(SonusFontCatalog.of('Permanent Marker')!.licence,
          SonusFontLicence.apache2);
    });

    test('nothing is fetched at run time: no font download dependency', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('google_fonts')));
    });

    test('every bundled family loads and draws its own glyphs', () async {
      final fonts = _pubspecFonts();
      for (final name in _launch) {
        final loader = FontLoader(name);
        for (final asset in fonts[name]!) {
          loader.addFont(
            Future.value(ByteData.sublistView(File(asset).readAsBytesSync())),
          );
        }
        await loader.load();
        TextPainter paint(String family) => TextPainter(
          text: TextSpan(
            text: 'Sonus Café 100',
            style: TextStyle(fontFamily: family, fontSize: 20),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        // The test runner's own font draws every glyph as a 20 dp square.
        final fallback = paint('NotLoaded');
        final drawn = paint(name);
        expect(drawn.width, isNot(closeTo(fallback.width, 0.5)), reason: name);
      }
    });

    test('the licences page lists each Expression family once', () async {
      LicenseRegistry.reset();
      resetSonusFontLicensesForTest();
      addTearDown(() {
        LicenseRegistry.reset();
        resetSonusFontLicensesForTest();
      });
      registerSonusFontLicenses(bundle: _Bundle());
      registerSonusFontLicenses(bundle: _Bundle());
      final entries = await LicenseRegistry.licenses.toList();
      for (final name in _launch) {
        expect(entries.where((e) => e.packages.contains(name)), hasLength(1),
            reason: name);
      }
      expect(entries.where((e) => e.packages.contains('Fraunces')), isEmpty,
          reason: 'Fraunces is registered with the Homecoming fonts');
    });
  });

  group('the resolver', () {
    test('Interface skips families that are not text-safe', () {
      final r = SonusTypeRoleResolver.resolve(
        theme: const SonusTypeRoles(interface: 'Inter'),
        user: const SonusTypeRoles(interface: 'Bebas Neue'),
      );
      expect(r.interface, 'Inter');
    });

    test('an entity override (future per-artist or per-album choice) wins, '
        'then the user, then the theme', () {
      final r = SonusTypeRoleResolver.resolve(
        theme: const SonusTypeRoles(display: 'Fraunces', editorial: 'Fraunces'),
        user: const SonusTypeRoles(display: 'Anton', editorial: 'Newsreader'),
        entity: const SonusTypeRoles(display: 'Playfair Display'),
      );
      expect(r.display, 'Playfair Display');
      expect(r.editorial, 'Newsreader');
    });

    test('catalog-only families wait; they are never drawn', () {
      final r = SonusTypeRoleResolver.resolve(
        theme: const SonusTypeRoles(display: 'Fraunces'),
        user: const SonusTypeRoles(display: 'Climate Crisis'),
      );
      expect(SonusFontCatalog.of('Climate Crisis')!.delivery,
          SonusFontDelivery.catalogOnly);
      expect(r.display, 'Fraunces');
    });
  });

  group('the theme', () {
    test('a single-weight display face is never asked for a heavier weight',
        () {
      final theme = SonusThemeFactory.build(
        const SonusAppearanceSpec(
          themeId: SonusThemeId.sonusSignal,
          roleFonts: SonusTypeRoles(display: 'Anton'),
        ),
      );
      expect(theme.textTheme.displayLarge!.fontFamily, 'Anton');
      expect(theme.textTheme.headlineMedium!.fontWeight, FontWeight.w400);
      final text = theme.extension<SonusTextStyles>()!;
      expect(text.pageTitle.fontFamily, 'Anton');
      expect(text.pageTitle.fontWeight, FontWeight.w400);
    });

    test('the Accent style: its family, clamped weight, condensed faces '
        'scaled up', () {
      const label = TextStyle(fontSize: 12, fontWeight: FontWeight.w500);
      final textTheme = const TextTheme(labelMedium: label);
      final bebas = SonusThemeFactory.accentStyleFor(
        textTheme,
        const SonusTypeRoles(accent: 'Bebas Neue'),
      );
      expect(bebas.fontFamily, 'Bebas Neue');
      expect(bebas.fontWeight, FontWeight.w400);
      expect(bebas.fontSize, closeTo(15, 0.001));

      // No Accent face: the Interface face (or the platform's), unscaled.
      final plain = SonusThemeFactory.accentStyleFor(
        textTheme,
        SonusTypeRoles.none,
      );
      expect(plain.fontFamily, isNull);
      expect(plain.fontSize, 12);
      expect(plain.fontWeight, FontWeight.w700);
      expect(plain.letterSpacing, 1.0);
    });

    test('Signal keeps its accent on the readable platform face', () {
      final theme = SonusThemeFactory.build(
        const SonusAppearanceSpec(themeId: SonusThemeId.sonusSignal),
      );
      final treatment = theme.extension<SonusThemeTreatment>()!;
      expect(treatment.accentStyle.fontFamily,
          theme.textTheme.labelMedium!.fontFamily);
      expect(SonusFontCatalog.of(treatment.accentStyle.fontFamily ?? ''),
          isNull);
      expect(treatment.displayUppercase, isFalse);
    });
  });

  testWidgets('upper-case display keeps the original case for screen '
      'readers', (tester) async {
    final base = SonusThemeFactory.build(const SonusAppearanceSpec());
    final upper = base.copyWith(extensions: [
      ...base.extensions.values.where((e) => e is! SonusThemeTreatment),
      base.extension<SonusThemeTreatment>()!.copyWith(displayUppercase: true),
    ]);
    for (final (theme, shown) in [(base, 'Hot 100 Bulletin'), (upper, 'HOT 100 BULLETIN')]) {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        themeAnimationDuration: Duration.zero,
        home: const Scaffold(body: SonusDisplayText('Hot 100 Bulletin')),
      ));
      expect(find.text(shown), findsOneWidget);
      expect(find.bySemanticsLabel('Hot 100 Bulletin'), findsOneWidget);
    }
  });
}
