// Render evidence for EXPR-1.5-ACCEPTANCE item 7: the dock's mini-player
// with covers whose largest area is neutral but that carry real colour
// (the "Housewife" case), across themes. Real SonusMiniPlayer, embedded in
// the real SonusDockSurface, with the app-wide artwork palette. The same
// file renders the code before and after the change (run it on each
// commit). PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

/// Covers drawn as bands of flat colour: (colour, share of the height).
const Map<String, List<(Color, double)>> _covers = {
  // Cream wall, tan furniture, a red dress and green foliage.
  'housewife_like': [
    (Color(0xFFE8DCC4), 0.46),
    (Color(0xFF8B6B4A), 0.28),
    (Color(0xFFC62828), 0.14),
    (Color(0xFF2E7D32), 0.12),
  ],
  // A dark photo with a vivid pink title.
  'black_pink_title': [(Color(0xFF0A0A0A), 0.84), (Color(0xFFE91E63), 0.16)],
  // Grey concrete with a mustard sign.
  'grey_mustard': [
    (Color(0xFF7A7A78), 0.55),
    (Color(0xFF3A3A3A), 0.30),
    (Color(0xFFC9A227), 0.15),
  ],
  // Control: a vivid cover (unchanged by design).
  'vivid_blue_orange': [(Color(0xFF1565C0), 0.62), (Color(0xFFEF6C00), 0.38)],
};

Future<String> _cover(Directory dir, String name) async {
  const size = 400.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  var top = 0.0;
  for (final (colour, share) in _covers[name]!) {
    canvas.drawRect(
      Rect.fromLTWH(0, top, size, size * share),
      Paint()..color = colour,
    );
    top += size * share;
  }
  final image = await recorder.endRecording().toImage(400, 400);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${dir.path}/$name.png')
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
  return file.path;
}

void main() {
  final specs = <String, SonusAppearanceSpec>{
    'sonusSignal': const SonusAppearanceSpec(),
    'tapeDeck': const SonusAppearanceSpec(themeId: SonusThemeId.tapeDeck),
    'daylight': const SonusAppearanceSpec(themeId: SonusThemeId.daylight),
    'high_contrast': const SonusAppearanceSpec(highContrast: true),
    'low_effects': const SonusAppearanceSpec(lowEffects: true),
  };
  late Directory dir;
  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('sonus_palette_evidence');
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  for (final cover in _covers.keys) {
    for (final MapEntry(key: theme, value: spec) in specs.entries) {
      testWidgets('mini-player: $cover, $theme', (tester) async {
        setDevice(tester, size: const Size(384, 200), ratio: 2);
        final path = (await tester.runAsync(() => _cover(dir, cover)))!;
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: baselineTheme(spec),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SonusDockSurface(
                    child: SonusMiniPlayer(
                      title: 'Housewife-like cover',
                      artist: cover,
                      isPlaying: false,
                      artworkPath: path,
                      progress: 0.4,
                      embedded: true,
                      onPlayPause: () {},
                      onNext: () {},
                      onPrevious: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 60)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        if (_out.isEmpty) return;
        final element = tester.element(find.byType(MaterialApp));
        await tester.runAsync(() async {
          final image = await captureImage(element);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$_out/${cover}__$theme.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
      });
    }
  }
}
