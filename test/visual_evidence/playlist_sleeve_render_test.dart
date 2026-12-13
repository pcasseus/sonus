import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/playlists/presentation/widgets/playlist_sleeve.dart';

import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

/// Evidence for UI polish 2026-12-11: a Made by Sonus sleeve is drawn with
/// no printed label (the pages pass none, see playlists_design_test), at
/// the hero's size and a list row's, beside a Living Playlist's sleeve,
/// which keeps LIVING. Writes PNGs only with
/// --dart-define=SONUS_EVIDENCE_OUT.
const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

void main() {
  testWidgets('sleeves: Made by Sonus without a sticker, Living with its '
      'label', (tester) async {
    final art = BaselineArtworkFiles.ensure();
    final paths = art.allPaths.take(4).toList();
    await tester.binding.setSurfaceSize(const Size(411, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Widget sleeve(String caption, String? label, double size) => SizedBox(
      width: 180,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PlaylistSleeve(artworkPaths: paths, size: size, typeLabel: label),
          const SizedBox(height: 8),
          Text(caption),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: baselineTheme(const SonusAppearanceSpec()),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    sleeve('Made by Sonus (hero)', null, 160),
                    sleeve('Living Playlist (hero)', 'LIVING', 160),
                  ],
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 16,
                  children: [
                    sleeve('Made by Sonus (row)', null, 56),
                    sleeve('Living (row)', 'LIVING', 56),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (var round = 0; round < 8; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('MADE BY SONUS'), findsNothing);
    expect(find.text('LIVING'), findsOneWidget, reason: 'hero only');

    if (_out.isEmpty) return;
    await tester.runAsync(() async {
      final image = await captureImage(
        tester.element(find.byType(MaterialApp)),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/sleeves.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  });
}
