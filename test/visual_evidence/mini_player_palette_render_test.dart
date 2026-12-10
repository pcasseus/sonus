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
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/widgets/playback/sonus_mini_player.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

/// Optional folder of real cover images on this machine (never committed;
/// EXPR-1.5-ACCEPTANCE-CLOSURE item 6). Each PNG/JPG in it is rendered like
/// the drawn covers, and its quantized candidates are written beside the
/// renders so the chosen colour can be checked against the artwork.
const String _localCovers = String.fromEnvironment('SONUS_EVIDENCE_COVERS');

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

  final local = <String, String>{
    if (_localCovers.isNotEmpty)
      for (final f in Directory(_localCovers).listSync().whereType<File>())
        if (RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(f.path))
          f.uri.pathSegments.last.split('.').first: f.path,
  };

  for (final MapEntry(key: name, value: path) in local.entries) {
    test('candidates: $name', () async {
      if (_out.isEmpty) return;
      final codec = await ui.instantiateImageCodec(
        File(path).readAsBytesSync(),
        targetWidth: 128,
      );
      final frame = await codec.getNextFrame();
      final data = (await frame.image.toByteData())!;
      final pixels = <int>[];
      for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
        final r = data.getUint8(i), g = data.getUint8(i + 1);
        final b = data.getUint8(i + 2), a = data.getUint8(i + 3);
        if (a < 255) continue;
        pixels.add((a << 24) | (r << 16) | (g << 8) | b);
      }
      final quantized = await QuantizerCelebi().quantize(pixels, 128);
      final total = quantized.colorToCount.values.fold<int>(0, (a, b) => a + b);
      final rows = quantized.colorToCount.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final seed = SonusArtworkPalette.expressiveSeed(quantized.colorToCount);
      final lines = <String>[
        'cover: $name',
        'expressive seed: ${seed == null ? 'none (Material unchanged)' : '#${(seed & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}'}',
        'top candidates (share, HCT chroma, hue):',
        for (final e in rows.take(14))
          '  #${(e.key & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}  '
              '${(100 * e.value / total).toStringAsFixed(1)}%  '
              'C${Hct.fromInt(e.key).chroma.toStringAsFixed(0)}  '
              'H${Hct.fromInt(e.key).hue.toStringAsFixed(0)}',
      ];
      File('$_out/${name}__candidates.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('${lines.join('\n')}\n');
    });
  }

  for (final cover in [..._covers.keys, ...local.keys]) {
    for (final MapEntry(key: theme, value: spec) in specs.entries) {
      testWidgets('mini-player: $cover, $theme', (tester) async {
        setDevice(tester, size: const Size(384, 200), ratio: 2);
        final path =
            local[cover] ?? (await tester.runAsync(() => _cover(dir, cover)))!;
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
