// Loads every font family pubspec.yaml bundles (App Update 1.5 Expression,
// B3), so lab renders and layout checks draw the real faces. Call from
// setUpAll: fonts cannot load inside a widget test's fake async zone.
import 'dart:io';

import 'package:flutter/services.dart';

/// The families declared in pubspec.yaml, with their asset paths.
Map<String, List<String>> pubspecFontFamilies() {
  final lines = File(
    'pubspec.yaml',
  ).readAsStringSync().replaceAll('\r', '').split('\n');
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

Future<void> loadBundledSonusFonts() async {
  for (final MapEntry(key: family, value: assets)
      in pubspecFontFamilies().entries) {
    final loader = FontLoader(family);
    for (final asset in assets) {
      loader.addFont(
        Future.value(ByteData.sublistView(File(asset).readAsBytesSync())),
      );
    }
    await loader.load();
  }
}
