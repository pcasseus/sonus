// App Update 1.5 Expression, Checkpoint B1: capture helpers for the brand
// lab. Boards and reports are written only with
// --dart-define=SONUS_LAB_OUT=<folder> (outside the repository).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/device_layout.dart';
import '../../support/lab_board.dart';
import 'brand_proposal.dart';
import 'typography_catalog.dart';

const String labOut = String.fromEnvironment('SONUS_LAB_OUT');

/// Folder holding the downloaded specimen fonts (never bundled, never
/// committed). Typography boards are skipped without it.
const String labFonts = String.fromEnvironment('SONUS_LAB_FONTS');

const _captureKey = ValueKey<String>('expression-brand-capture');

class LabDevice {
  const LabDevice(this.label, this.size, this.ratio, [this.textScale = 1]);
  final String label;
  final Size size;
  final double ratio;
  final double textScale;
}

/// The owner's Galaxy S26 Ultra (384 × 832 dp).
const s26 = LabDevice('S26 384×832', Size(384, 832), 2.8125);
const s26Text13 = LabDevice('S26 · text 1.3', Size(384, 832), 2.8125, 1.3);
const s26Text20 = LabDevice('S26 · text 2.0', Size(384, 832), 2.8125, 2.0);
const narrow = LabDevice('360×780', Size(360, 780), 3.0);

/// Pumps [child] at [device] and returns it as an image. Boards render at
/// [ratio] (default 1.5×, like the protected goldens) to keep files small.
Future<ui.Image> capture(
  WidgetTester tester,
  Widget child, {
  LabDevice device = s26,
  double ratio = 1.5,
}) async {
  tester.view.physicalSize = device.size * device.ratio;
  tester.view.devicePixelRatio = device.ratio;
  addTearDown(tester.view.reset);
  // A fresh tree each time, so stateful samples start from their own
  // configuration rather than the previous capture's state.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: realRobotoFamily,
      ),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(device.textScale),
          ),
          child: RepaintBoundary(
            key: _captureKey,
            child: SizedBox.fromSize(
              size: device.size,
              child: Material(type: MaterialType.transparency, child: child),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: ratio)))!;
}

Future<void> board(
  WidgetTester tester,
  String file,
  String title,
  List<List<BoardCell>> rows, {
  double cellHeight = 1040,
}) async {
  if (labOut.isEmpty) return;
  await writeBoard(tester, '$labOut/$file', title, rows, cellHeight: cellHeight);
}

void writeReport(String file, String text) {
  if (labOut.isEmpty) return;
  File('$labOut/$file')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
}

/// A markdown table of [tokens]' contrast checks.
String contrastTable(BrandTokens tokens) {
  final b = StringBuffer()
    ..writeln('| Pair | Foreground | Background | Ratio | Minimum | Result |')
    ..writeln('|---|---|---|---|---|---|');
  for (final c in tokens.checks) {
    b.writeln('| ${c.label} | ${hex(c.fg)} | ${hex(c.bg)}'
        '${c.bg.a < 1 ? ' @${(c.bg.a * 100).round()}%' : ''} | '
        '${c.ratio.toStringAsFixed(2)} | ${c.minimum} | '
        '${c.passes ? 'pass' : 'FAIL'} |');
  }
  return b.toString();
}

/// Registers each shortlisted (not bundled) font under its lab family
/// name. Returns false when [labFonts] is unset or a file is missing.
Future<bool> loadSpecimenFonts() async {
  if (labFonts.isEmpty) return false;
  for (final font in FontCatalog.all) {
    if (font.bundled) continue;
    final loader = FontLoader(font.labFamily);
    for (final name in font.files) {
      final file = File('$labFonts/${font.folder}/$name');
      if (!file.existsSync()) return false;
      loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await loader.load();
  }
  return true;
}

/// Bytes of a candidate's files ([FontCandidate.bundled]: the asset).
int fontBytes(FontCandidate font) {
  if (font.bundled) {
    return File('assets/fonts/fraunces/Fraunces-VF.ttf').lengthSync();
  }
  return font.files.fold(
    0,
    (sum, name) => sum + File('$labFonts/${font.folder}/$name').lengthSync(),
  );
}

/// A coloured swatch with its hex and label, for boards.
class Swatch extends StatelessWidget {
  const Swatch(this.label, this.color, {super.key, this.width = 112, this.on});
  final String label;
  final Color color;
  final double width;
  final Color? on;

  @override
  Widget build(BuildContext context) {
    final ink = on ?? (color.computeLuminance() > 0.35 ? Colors.black : Colors.white);
    return Container(
      width: width,
      height: 72,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontFamily: realRobotoFamily, fontSize: 11,
                  color: ink, fontWeight: FontWeight.w600)),
          Text(hex(color), style: TextStyle(fontFamily: realRobotoFamily,
              fontSize: 11, color: ink)),
        ],
      ),
    );
  }
}

Uint8List? pngBytes(ByteData? data) => data?.buffer.asUint8List();
