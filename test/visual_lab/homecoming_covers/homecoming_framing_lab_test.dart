// App Update 1.4 Homecoming: adaptive framing calibration. For every
// artwork of the private real-art folder it draws the artwork whole with
// what the cover analysis reads from it - the quiet share of its top (the
// line; shaded above it is what may sit under the SONUS masthead) and the
// subject's centre (the crosshair) - and writes a text table beside the
// board, so thresholds are judged on the owner's real covers.
//
// Lab only, never a protected baseline, and it ships nothing: it runs only
// with --dart-define=SONUS_REAL_ART=<folder> (the same private, never
// committed folder and spec.json as homecoming_real_art_test.dart). Every
// artwork named in spec.json is measured once, then any other PNG or JPEG
// in the folder. Output goes to SONUS_LAB_OUT (default: <folder>/framing).
//
// Each artwork is measured from the small copies the app can decode: the
// analysis' own (48 px) and the backdrop's (64 px), so the two can be
// compared, with the time [CoverArtworkAnalysis.fromRgba] takes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../support/device_layout.dart';
import '../support/lab_board.dart';

const String _realArt = String.fromEnvironment('SONUS_REAL_ART');
const String _labOut = String.fromEnvironment('SONUS_LAB_OUT');

const List<int> _widths = [48, 64];

class _Measured {
  _Measured(this.width, this.analysis, this.micros, this.frameMicros);
  final int width;
  final CoverArtworkAnalysis analysis;

  /// Median time of the whole analysis, and of its framing part alone.
  final double micros;
  final double frameMicros;
}

Future<ui.Image> _decode(ImageProvider provider) {
  final done = Completer<ui.Image>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete(info.image.clone());
      info.dispose();
    },
    onError: (error, stack) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return done.future;
}

Future<_Measured> _measure(String path, int width) async {
  final image = await _decode(ResizeImage(FileImage(File(path)), width: width));
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  final w = image.width, h = image.height;
  image.dispose();
  return _Measured(
    width,
    CoverArtworkAnalysis.fromRgba(bytes, w, h),
    _time(() => CoverArtworkAnalysis.fromRgba(bytes, w, h)),
    _time(() => CoverArtworkAnalysis.frame(bytes, w, h)),
  );
}

/// The median time [run] takes, in microseconds, after a warm-up.
double _time(void Function() run) {
  for (var i = 0; i < 20; i++) {
    run();
  }
  final times = <int>[];
  for (var i = 0; i < 60; i++) {
    final sw = Stopwatch()..start();
    run();
    times.add(sw.elapsedMicroseconds);
  }
  times.sort();
  return times[times.length ~/ 2].toDouble();
}

ui.Paragraph _text(String s, double size, ui.Color colour, double maxWidth) {
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(
            fontFamily: realRobotoFamily,
            fontSize: size,
            maxLines: 1,
            ellipsis: '…',
          ),
        )
        ..pushStyle(
          ui.TextStyle(
            color: colour,
            fontFamily: realRobotoFamily,
            fontSize: size,
          ),
        )
        ..addText(s);
  return builder.build()..layout(ui.ParagraphConstraints(width: maxWidth));
}

/// The artwork whole at [side] px with the 48 px reading in yellow (red
/// when not confident) and the 64 px reading as a thin cyan line and cross.
ui.Picture _cell(ui.Image art, String title, List<_Measured> m, double side) {
  const captionHeight = 120.0;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, side, side + captionHeight),
    ui.Paint()..color = const ui.Color(0xFF0E0F12),
  );
  canvas.drawImageRect(
    art,
    Rect.fromLTWH(0, 0, art.width.toDouble(), art.height.toDouble()),
    Rect.fromLTWH(0, 0, side, side),
    ui.Paint()..filterQuality = ui.FilterQuality.medium,
  );
  for (final r in m.reversed) {
    final f = r.analysis.framing;
    final main = r.width == _widths.first;
    final colour = main
        ? (f.confident
              ? const ui.Color(0xFFFFD60A)
              : const ui.Color(0xFFFF453A))
        : const ui.Color(0xFF64D2FF);
    final stroke = main ? 4.0 : 2.0;
    final y = f.quietTop * side;
    if (main && y > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, side, y),
        ui.Paint()..color = const ui.Color(0x55000000),
      );
    }
    final line = ui.Paint()
      ..color = colour
      ..strokeWidth = stroke;
    canvas.drawLine(Offset(0, y), Offset(side, y), line);
    final c = Offset(f.focusX * side, f.focusY * side);
    final arm = main ? 26.0 : 16.0;
    canvas.drawLine(c - Offset(arm, 0), c + Offset(arm, 0), line);
    canvas.drawLine(c - Offset(0, arm), c + Offset(0, arm), line);
    canvas.drawCircle(
      c,
      arm * 0.55,
      ui.Paint()
        ..color = colour
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
  }
  var ty = side + 6;
  canvas.drawParagraph(
    _text(title, 20, const ui.Color(0xFFF2F4F7), side - 12),
    Offset(6, ty),
  );
  ty += 30;
  for (final r in m) {
    final f = r.analysis.framing;
    canvas.drawParagraph(
      _text(
        '${r.width}px  quietTop ${f.quietTop.toStringAsFixed(2)}  focus '
        '${f.focusX.toStringAsFixed(2)}, ${f.focusY.toStringAsFixed(2)}  '
        '${f.confident ? 'CONFIDENT' : 'unsure'}  '
        '${r.frameMicros.toStringAsFixed(0)} of '
        '${r.micros.toStringAsFixed(0)} µs',
        18,
        r.width == _widths.first
            ? const ui.Color(0xFFFFE680)
            : const ui.Color(0xFF9EE4FF),
        side - 12,
      ),
      Offset(6, ty),
    );
    ty += 28;
  }
  return recorder.endRecording();
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  final skip = _realArt.isEmpty;

  testWidgets(
    'framing calibration: quiet top and focus on the real artwork',
    skip: skip,
    (tester) async {
      final out = _labOut.isNotEmpty ? _labOut : '$_realArt/framing';
      final spec =
          jsonDecode(File('$_realArt/spec.json').readAsStringSync())
              as Map<String, Object?>;
      final files = <String, String>{};
      for (final entry in spec['cases']! as List<Object?>) {
        final c = entry! as Map<String, Object?>;
        final art = c['art'] as String?;
        if (art == null) continue;
        files.putIfAbsent(art, () => '${c['kind']}: ${c['title']}');
      }
      final extras =
          Directory(_realArt)
              .listSync()
              .whereType<File>()
              .map((f) => f.uri.pathSegments.last)
              .where(
                (n) =>
                    RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(n),
              )
              .where((n) => !files.containsKey(n))
              .toList()
            ..sort();
      for (final n in extras) {
        files[n] = '(not in spec)';
      }

      const side = 420.0;
      final cells = <BoardCell>[];
      final table = StringBuffer()
        ..writeln(
          'file\twhat\twidth\tquietTop\tfocusX\tfocusY\tconfident\t'
          'frameµs\tanalysisµs\tmasthead\tleftReadable\trightReadable',
        );
      for (final MapEntry(key: name, value: what) in files.entries) {
        final path = '$_realArt/$name';
        final measured = (await tester.runAsync(
          () => Future.wait([for (final w in _widths) _measure(path, w)]),
        ))!;
        final art = (await loadImageFile(tester, path))!;
        final short = name.replaceFirst('artwork_', '').substring(0, 8);
        final picture = _cell(art, '$short  $what', measured, side);
        final image = (await tester.runAsync(
          () => picture.toImage(side.toInt(), side.toInt() + 120),
        ))!;
        cells.add(BoardCell(short, image));
        for (final r in measured) {
          final f = r.analysis.framing;
          final a = r.analysis;
          table.writeln(
            '$short\t$what\t${r.width}\t${f.quietTop.toStringAsFixed(3)}\t'
            '${f.focusX.toStringAsFixed(3)}\t${f.focusY.toStringAsFixed(3)}\t'
            '${f.confident}\t${r.frameMicros.toStringAsFixed(0)}\t'
            '${r.micros.toStringAsFixed(0)}\t'
            '${a.masthead.name}\t${a.leftSideReadable}\t${a.rightSideReadable}',
          );
        }
      }
      final rows = <List<BoardCell>>[
        for (var i = 0; i < cells.length; i += 4)
          cells.sublist(i, (i + 4).clamp(0, cells.length)),
      ];
      await writeBoard(
        tester,
        '$out/framing_board.png',
        'Adaptive framing: quiet top (shaded) and focus. Yellow 48 px '
            '(red = not confident), cyan 64 px',
        rows,
        cellHeight: side + 120,
      );
      await tester.runAsync(() async {
        File('$out/framing_table.tsv')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(table.toString());
      });
      // ignore: avoid_print
      print(table);
    },
  );
}
