// Sonus App Update 1.6 ships as 1.6.0 (Sonus Expression was 1.5.0). The
// version name
// lives only in pubspec.yaml (Android reads it as flutter.versionName and
// About shows it through the app-info channel); the versionCode is always
// supplied by tool/build-release.ps1 so it stays monotonic across builds.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the version name is 1.6.0, set once in pubspec.yaml', () {
    final pubspec = File('pubspec.yaml').readAsLinesSync();
    final version = pubspec.where((line) => line.startsWith('version: '));
    expect(version, hasLength(1));
    expect(version.single, matches(RegExp(r'^version: 1\.6\.0\+\d+$')));
  });

  test('Android takes the name from Flutter, never a hardcoded value', () {
    final gradle = File('android/app/build.gradle.kts');
    final text = gradle.existsSync()
        ? gradle.readAsStringSync()
        : File('android/app/build.gradle').readAsStringSync();
    expect(text, contains('versionName = flutter.versionName'));
  });

  test('release builds always pass their own monotonic build number', () {
    final script = File('tool/build-release.ps1').readAsStringSync();
    expect(script, contains(r'"--build-number=$versionCode"'));
  });
}
