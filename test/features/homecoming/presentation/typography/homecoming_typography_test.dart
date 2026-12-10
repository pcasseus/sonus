import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/presentation/typography/fraunces_coverage.dart';
import 'package:sonus_next/features/homecoming/presentation/typography/homecoming_font_licenses.dart';
import 'package:sonus_next/features/homecoming/presentation/typography/homecoming_typography.dart';

/// Code points in a TrueType font's cmap (formats 4 and 12).
Set<int> _cmap(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final tables = data.getUint16(4);
  int? cmap;
  for (var i = 0; i < tables; i++) {
    final record = 12 + 16 * i;
    final tag = String.fromCharCodes(bytes.sublist(record, record + 4));
    if (tag == 'cmap') cmap = data.getUint32(record + 8);
  }
  final base = cmap!;
  final subtables = data.getUint16(base + 2);
  final points = <int>{};
  for (var i = 0; i < subtables; i++) {
    final offset = base + data.getUint32(base + 4 + 8 * i + 4);
    switch (data.getUint16(offset)) {
      case 4:
        final segments = data.getUint16(offset + 6) ~/ 2;
        for (var s = 0; s < segments; s++) {
          final end = data.getUint16(offset + 14 + 2 * s);
          final start = data.getUint16(offset + 16 + 2 * segments + 2 * s);
          if (start == 0xFFFF) continue;
          for (var c = start; c <= end; c++) {
            points.add(c);
          }
        }
      case 12:
        final groups = data.getUint32(offset + 12);
        for (var g = 0; g < groups; g++) {
          final start = data.getUint32(offset + 16 + 12 * g);
          final end = data.getUint32(offset + 20 + 12 * g);
          for (var c = start; c <= end; c++) {
            points.add(c);
          }
        }
    }
  }
  return points;
}

class _Bundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(File(key).readAsBytesSync());
}

void main() {
  const dir = 'assets/fonts/fraunces';

  group('bundled Fraunces (user decision 2026-12-04)', () {
    test('only the two variable files and the OFL are bundled, unmodified', () {
      final files = Directory(dir)
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toSet();
      expect(files, {
        'Fraunces-VF.ttf',
        'Fraunces-Italic-VF.ttf',
        'OFL.txt',
        'SOURCE.md',
      });
      String sha(String name) =>
          sha256.convert(File('$dir/$name').readAsBytesSync()).toString();
      // The checksums recorded in SOURCE.md at retrieval (2026-12-04).
      expect(
        sha('Fraunces-VF.ttf'),
        '177ff6c0f14e5550a3c624247cd1189611d4eb65d000b14944c63d967958abbb',
      );
      expect(
        sha('Fraunces-Italic-VF.ttf'),
        'b24448c43702fac4ee856781d461a0dfba8d8e594b6e8e190234b75fed2c0e01',
      );
      expect(
        sha('OFL.txt'),
        'bdf4c22802eaf804f998195871c6b8938aac2ac14b2d78a8bd66a6f1eced833b',
      );
      final source = File('$dir/SOURCE.md').readAsStringSync();
      for (final name in [
        'Fraunces-VF.ttf',
        'Fraunces-Italic-VF.ttf',
        'OFL.txt',
      ]) {
        expect(source, contains('${sha(name)}  $name'));
      }
    });

    test('the licence is the SIL OFL 1.1 with no Reserved Font Name', () {
      final ofl = File('$dir/OFL.txt').readAsStringSync();
      expect(ofl, startsWith('Copyright 2018 The Fraunces Project Authors'));
      expect(ofl, contains('SIL Open Font License, Version 1.1'));
      expect(ofl.split('\n').first, isNot(contains('Reserved Font Name')));
    });

    test('pubspec declares the family, its italic and the licence asset', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final lines = pubspec.replaceAll('\r', '').split('\n');
      final at = lines.indexOf('    - family: Fraunces');
      expect(at, greaterThan(0));
      expect(lines[at - 1], '  fonts:');
      expect(lines.sublist(at + 1, at + 5), [
        '      fonts:',
        '        - asset: $dir/Fraunces-VF.ttf',
        '        - asset: $dir/Fraunces-Italic-VF.ttf',
        '          style: italic',
      ]);
      final assets = lines.indexOf('  assets:');
      expect(lines[assets + 1], '    - $frauncesLicenseAsset');
      // App Update 1.5 (B3 S2) bundles the 31 Expression launch families
      // after Fraunces; sonus_font_catalog_test.dart checks them.
      expect(
        lines.where((l) => l.trimLeft().startsWith('- family:')),
        hasLength(32),
        reason: 'Fraunces and the 31 Expression launch families',
      );
      expect(HomecomingType.fraunces, 'Fraunces');
    });

    test('the licence appears on the app licences page, once', () async {
      LicenseRegistry.reset();
      resetHomecomingFontLicensesForTest();
      addTearDown(() {
        LicenseRegistry.reset();
        resetHomecomingFontLicensesForTest();
      });
      registerHomecomingFontLicenses(bundle: _Bundle());
      registerHomecomingFontLicenses(bundle: _Bundle());
      final entries = await LicenseRegistry.licenses.toList();
      final fraunces = entries.where((e) => e.packages.contains('Fraunces'));
      expect(fraunces, hasLength(1));
      final text = fraunces.single.paragraphs.map((p) => p.text).join('\n');
      expect(text, contains('SIL Open Font License'));
    });
  });

  group('names Fraunces cannot draw (whole name in the fallback font)', () {
    test('the coverage table matches both bundled files', () {
      final upright = _cmap(File('$dir/Fraunces-VF.ttf').readAsBytesSync());
      final italic = _cmap(
        File('$dir/Fraunces-Italic-VF.ttf').readAsBytesSync(),
      );
      final both = upright.intersection(italic);
      final table = <int>{
        for (var i = 0; i < frauncesCodePointRanges.length; i += 2)
          for (
            var c = frauncesCodePointRanges[i];
            c <= frauncesCodePointRanges[i + 1];
            c++
          )
            c,
      };
      expect(table, both);
    });

    test('Latin names with accents are drawn in Fraunces', () {
      for (final name in [
        'Mira Solenne',
        'Zoë Ångström',
        'Live at the Örebro Konserthus',
        'Beyoncé & Ñandú — “Ça va?”',
        'Ősz Łódź Șerban',
      ]) {
        expect(frauncesCovers(name), isTrue, reason: name);
        expect(HomecomingType.nameStyleFor(name).fontFamily, 'Fraunces');
      }
    });

    test('a name with any other script uses the app font for all of it', () {
      for (final name in [
        'Алина Морозова',
        'Ελένη',
        '宇多田ヒカル',
        'Mira ♥ Solenne',
      ]) {
        expect(frauncesCovers(name), isFalse, reason: name);
        final style = HomecomingType.nameStyleFor(name);
        expect(style.fontFamily, isNull, reason: name);
        expect(style.fontStyle, HomecomingType.nameStyleFor('A').fontStyle);
        expect(style.fontWeight, HomecomingType.nameStyleFor('A').fontWeight);
      }
    });
  });
}
