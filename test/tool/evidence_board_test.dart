// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): composes readable
// proposal boards from evidence renders. Reads a JSON spec and writes one
// PNG per board; does nothing unless SONUS_BOARD_SPEC is set. Reads only
// the PNGs the spec names; writes only to the spec's output folder.
//
// Spec: {"out": "<folder>", "boards": [{"name": "...", "title": "...",
//   "note": "...", "items": [{"path": "<png>", "caption": "..."}]}]}
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/bundled_fonts.dart';
import '../support/device_layout.dart';

const String _spec = String.fromEnvironment('SONUS_BOARD_SPEC');

void main() {
  testWidgets('compose evidence boards', (tester) async {
    if (_spec.isEmpty) return;
    await tester.runAsync(() async {
      await loadRealRoboto();
      await loadBundledSonusFonts();
    });
    final spec =
        jsonDecode(File(_spec).readAsStringSync()) as Map<String, dynamic>;
    final out = spec['out'] as String;
    for (final board in (spec['boards'] as List).cast<Map<String, dynamic>>()) {
      final items = (board['items'] as List).cast<Map<String, dynamic>>();
      const tileWidth = 360.0;
      const perRow = 4;
      final rows = (items.length / perRow).ceil();
      final images = <ui.Image>[];
      await tester.runAsync(() async {
        for (final item in items) {
          final codec = await ui.instantiateImageCodec(
            File(item['path'] as String).readAsBytesSync(),
          );
          images.add((await codec.getNextFrame()).image);
        }
      });
      final tileHeight = images
          .map((i) => i.height * tileWidth / i.width)
          .fold<double>(0, (a, b) => a > b ? a : b);
      final width = 48 + perRow * (tileWidth + 24);
      final height = 150 + rows * (tileHeight + 110);
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      const family = realRobotoFamily;
      const fallback = ['Inter'];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: Container(
              color: const Color(0xFFF4F2EE),
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    board['title'] as String,
                    style: const TextStyle(
                      fontFamily: family,
                      fontFamilyFallback: fallback,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF16181C),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    board['note'] as String? ?? '',
                    style: const TextStyle(
                      fontFamily: family,
                      fontFamilyFallback: fallback,
                      fontSize: 18,
                      color: Color(0xFF4A4F57),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 24,
                    runSpacing: 24,
                    children: [
                      for (var i = 0; i < items.length; i++)
                        SizedBox(
                          width: tileWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: tileWidth,
                                height:
                                    images[i].height *
                                    tileWidth /
                                    images[i].width,
                                child: RawImage(
                                  image: images[i],
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${i + 1}. ${items[i]['caption']}',
                                style: const TextStyle(
                                  fontFamily: family,
                                  fontFamilyFallback: fallback,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF16181C),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/${board['name']}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });
      for (final image in images) {
        image.dispose();
      }
    }
  });
}
