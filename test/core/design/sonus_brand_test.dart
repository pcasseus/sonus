import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_brand.dart';
import 'package:sonus_next/core/design/sonus_contrast.dart';
import 'package:sonus_next/core/design/sonus_theme_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';

void main() {
  group('SonusBrand', () {
    test('the logo keeps the colours it has always had', () {
      // Before App Update 1.5 the accent logo read Concrete & Spray's
      // primary and secondary; the brand now owns the same values.
      final legacy = SonusThemeCatalog.of(SonusThemeId.concreteSpray).palette;
      expect(SonusBrand.markPrimary, legacy.primary);
      expect(SonusBrand.markSecondary, legacy.secondary);
    });

    test('Signal text and labels meet AA', () {
      expect(SonusContrast.ratio(SonusBrand.signalText,
          SonusBrand.signalBackground), greaterThanOrEqualTo(7));
      expect(SonusContrast.ratio(SonusBrand.signalSecondaryText,
          SonusBrand.signalSurface), greaterThanOrEqualTo(4.5));
      expect(SonusContrast.ratio(SonusBrand.onSignalBlue,
          SonusBrand.signalBlue), greaterThanOrEqualTo(4.5));
      // Why the dark label: white fails AA on the brand blue.
      expect(SonusContrast.ratio(Colors.white, SonusBrand.signalBlue),
          lessThan(4.5));
    });
  });

  group('SonusEditorialInks', () {
    test('are the approved category inks', () {
      expect(SonusEditorialInks.artist, const Color(0xFFE8333C));
      expect(SonusEditorialInks.song, const Color(0xFF3D7BFF));
      expect(SonusEditorialInks.album, const Color(0xFFE9B949));
      expect(SonusEditorialInks.coverInk, const Color(0xFF0B0B0F));
    });

    test('foregrounds on every ink are contrast-safe', () {
      for (final ink in const [SonusEditorialInks.artist,
          SonusEditorialInks.song, SonusEditorialInks.album]) {
        for (final large in [false, true]) {
          final on = SonusEditorialInks.onInk(ink, large: large);
          expect(SonusContrast.ratio(on, ink),
              greaterThanOrEqualTo(SonusEditorialInks.minimumRatio(large: large)),
              reason: '$ink large=$large');
        }
      }
      // White fails AA for normal text on the red and the blue, so they
      // take the dark ink.
      expect(SonusEditorialInks.onInk(SonusEditorialInks.artist),
          SonusEditorialInks.coverInk);
      expect(SonusEditorialInks.onInk(SonusEditorialInks.song),
          SonusEditorialInks.coverInk);
    });
  });
}
