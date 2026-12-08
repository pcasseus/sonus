// App Update 1.5 Expression, Checkpoint B3 S6: before/after evidence for
// the protected screens, for named approval EXPR-B3-LEGACY-THEMES.
//
// Renders every protected golden scenario exactly as its baseline test
// does (same scenarios, same pump steps, same fonts, same capture), and
// compares it with the committed golden, which is the "before". Reports
// exact differences, not the protected tolerance: the share of pixels
// that changed at all, the share beyond the tolerance (8/255), and the
// largest channel change. Nothing in test/visual_baselines is written.
//
// Boards and STATS.md only with --dart-define=SONUS_LAB_OUT=<folder>
// (outside the repository).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../../visual_baselines/navigation_baseline_test.dart'
    show navigationScenarios;
import '../../visual_baselines/now_playing_baseline_test.dart'
    show nowPlayingScenarios, openNowPlaying;
import '../../visual_baselines/support/baseline_app.dart';
import '../../visual_baselines/support/baseline_fonts.dart';
import '../expression_brand/support/expression_capture.dart' as ex;
import '../support/lab_board.dart';

class _Shot {
  _Shot(this.suite, this.name, this.pump);

  final String suite;
  final String name;
  final Future<void> Function(WidgetTester tester) pump;
}

class _Result {
  _Result(
    this.shot,
    this.before,
    this.after,
    this.diff,
    this.stats, {
    required this.beforeRgba,
    required this.afterRgba,
  });

  final _Shot shot;
  final ui.Image before;
  final ui.Image after;
  final ui.Image diff;
  final _Stats stats;
  final Uint8List beforeRgba;
  final Uint8List afterRgba;
}

/// One connected area of pixels changed beyond the tolerance (8/255),
/// found on a 12 px grid.
class _Region {
  _Region(this.left, this.top, this.right, this.bottom);

  int left, top, right, bottom;
  int over = 0;
  int maxDelta = 0;
  // Sums of the before/after colours of the changed pixels.
  final List<int> beforeSum = [0, 0, 0];
  final List<int> afterSum = [0, 0, 0];

  int get width => right - left;
  int get height => bottom - top;

  String _hex(List<int> sum) => sum
      .map((v) => (v ~/ math.max(1, over)).toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();

  String describe() =>
      '($left,$top) ${width}x$height px: $over px beyond 8/255, '
      'max $maxDelta, mean #${_hex(beforeSum)} -> #${_hex(afterSum)}';
}

List<_Region> _regions(Uint8List a, Uint8List b, int w, int h) {
  const cell = 12;
  final cols = (w + cell - 1) ~/ cell, rows = (h + cell - 1) ~/ cell;
  final hot = List<bool>.filled(cols * rows, false);
  int delta(int i) {
    var d = 0;
    for (var c = 0; c < 3; c++) {
      d = math.max(d, (a[i * 4 + c] - b[i * 4 + c]).abs());
    }
    return d;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (delta(y * w + x) > 8) hot[(y ~/ cell) * cols + x ~/ cell] = true;
    }
  }
  final seen = List<bool>.filled(cols * rows, false);
  final regions = <_Region>[];
  for (var start = 0; start < hot.length; start++) {
    if (!hot[start] || seen[start]) continue;
    final region = _Region(1 << 30, 1 << 30, 0, 0);
    final stack = [start];
    seen[start] = true;
    while (stack.isNotEmpty) {
      final t = stack.removeLast();
      final cx = t % cols, cy = t ~/ cols;
      region.left = math.min(region.left, cx * cell);
      region.top = math.min(region.top, cy * cell);
      region.right = math.max(region.right, math.min(w, (cx + 1) * cell));
      region.bottom = math.max(region.bottom, math.min(h, (cy + 1) * cell));
      for (var dy = -1; dy <= 1; dy++) {
        for (var dx = -1; dx <= 1; dx++) {
          final nx = cx + dx, ny = cy + dy;
          if (nx < 0 || ny < 0 || nx >= cols || ny >= rows) continue;
          final n = ny * cols + nx;
          if (hot[n] && !seen[n]) {
            seen[n] = true;
            stack.add(n);
          }
        }
      }
    }
    for (var y = region.top; y < region.bottom; y++) {
      for (var x = region.left; x < region.right; x++) {
        final i = y * w + x;
        final d = delta(i);
        if (d <= 8) continue;
        region.over++;
        region.maxDelta = math.max(region.maxDelta, d);
        for (var c = 0; c < 3; c++) {
          region.beforeSum[c] += b[i * 4 + c];
          region.afterSum[c] += a[i * 4 + c];
        }
      }
    }
    regions.add(region);
  }
  regions.sort((x, y) => y.over.compareTo(x.over));
  return regions;
}

/// [image] cut to [r] (with a margin) and enlarged [scale] times.
Future<ui.Image> _crop(ui.Image image, _Region r, double scale) async {
  const margin = 16;
  final src = Rect.fromLTRB(
    math.max(0, r.left - margin).toDouble(),
    math.max(0, r.top - margin).toDouble(),
    math.min(image.width, r.right + margin).toDouble(),
    math.min(image.height, r.bottom + margin).toDouble(),
  );
  final recorder = ui.PictureRecorder();
  final dst = Rect.fromLTWH(0, 0, src.width * scale, src.height * scale);
  Canvas(
    recorder,
  ).drawImageRect(image, src, dst, Paint()..filterQuality = FilterQuality.none);
  return recorder.endRecording().toImage(dst.width.round(), dst.height.round());
}

class _Stats {
  _Stats({
    required this.sameSize,
    required this.anyShare,
    required this.overShare,
    required this.maxDelta,
  });

  final bool sameSize;
  final double anyShare;
  final double overShare;
  final int maxDelta;

  /// The protected comparator's verdict (8/255, 0.2% of pixels).
  bool get passesProtected => sameSize && overShare <= 0.002;

  String pct(double v) => '${(v * 100).toStringAsFixed(2)}%';
}

List<_Shot> _shots() {
  final shots = <_Shot>[];
  for (final s in standardScenarios) {
    shots.add(
      _Shot(
        'roster',
        s.name,
        (t) => pumpBaselineApp(t, s, destination: AppDestination.library),
      ),
    );
  }
  for (final s in standardScenarios) {
    shots.add(_Shot('home', s.name, (t) => pumpBaselineApp(t, s)));
  }
  for (final s in const [
    BaselineScenario('s26_scrolled_track'),
    BaselineScenario('s26_scrolled_no_track', withTrack: false),
  ]) {
    shots.add(
      _Shot('home', s.name, (t) async {
        await pumpBaselineApp(t, s);
        await t.drag(
          find.byKey(const ValueKey<String>('home-top-artists-heading')),
          const Offset(0, -700),
        );
        await settleArtwork(t);
      }),
    );
  }
  for (final s in navigationScenarios) {
    shots.add(
      _Shot(
        'navigation',
        s.name,
        (t) => pumpBaselineApp(t, s, destination: AppDestination.tracks),
      ),
    );
  }
  for (final s in nowPlayingScenarios) {
    shots.add(_Shot('now_playing', s.name, (t) => openNowPlaying(t, s)));
  }
  return shots;
}

Future<(ui.Image, Uint8List)> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return (image, data!.buffer.asUint8List());
}

Future<ui.Image> _fromPixels(Uint8List rgba, int w, int h) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: w,
    height: h,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  return (await codec.getNextFrame()).image;
}

void main() {
  setUpAll(loadBaselineFonts);

  testWidgets('S6 protected before/after boards', (tester) async {
    if (ex.labOut.isEmpty) {
      markTestSkipped('SONUS_LAB_OUT not set');
      return;
    }
    final results = <_Result>[];
    for (final shot in _shots()) {
      await tester.pumpWidget(const SizedBox());
      await shot.pump(tester);
      expect(tester.takeException(), isNull, reason: shot.name);
      final element = find.byType(MaterialApp).evaluate().single;
      final result = await tester.runAsync(() async {
        final captured = await captureImage(element);
        final afterPng = (await captured.toByteData(
          format: ui.ImageByteFormat.png,
        ))!.buffer.asUint8List();
        final (after, a) = await _decode(afterPng);
        final goldenPng = await File(
          'test/visual_baselines/goldens/${shot.suite}/${shot.name}.png',
        ).readAsBytes();
        final (before, b) = await _decode(goldenPng);
        final sameSize =
            after.width == before.width && after.height == before.height;
        var any = 0, over = 0, maxDelta = 0;
        final w = after.width, h = after.height;
        final diff = Uint8List(w * h * 4);
        for (var i = 0; i < w * h; i++) {
          var delta = 0;
          if (sameSize) {
            for (var c = 0; c < 3; c++) {
              delta = math.max(delta, (a[i * 4 + c] - b[i * 4 + c]).abs());
            }
          } else {
            delta = 255;
          }
          if (delta > 0) any++;
          if (delta > 8) over++;
          maxDelta = math.max(maxDelta, delta);
          // Unchanged: a dim copy of the new image. Changed: magenta,
          // amplified 8x so a faint grain is visible.
          final grey = (a[i * 4] + a[i * 4 + 1] + a[i * 4 + 2]) ~/ 12;
          final amp = math.min(255, delta * 8);
          diff[i * 4] = delta == 0 ? grey : math.max(grey, amp);
          diff[i * 4 + 1] = delta == 0 ? grey : grey ~/ 2;
          diff[i * 4 + 2] = delta == 0 ? grey : math.max(grey, amp);
          diff[i * 4 + 3] = 255;
        }
        return _Result(
          shot,
          before,
          after,
          await _fromPixels(diff, w, h),
          _Stats(
            sameSize: sameSize,
            anyShare: any / (w * h),
            overShare: over / (w * h),
            maxDelta: maxDelta,
          ),
          beforeRgba: b,
          afterRgba: a,
        );
      });
      results.add(result!);
    }
    await tester.pumpWidget(const SizedBox());

    // One board per suite: before | after | diff, two scenarios a row.
    for (final suite in ['roster', 'home', 'navigation', 'now_playing']) {
      final mine = results.where((r) => r.shot.suite == suite).toList();
      final rows = <List<BoardCell>>[];
      for (var i = 0; i < mine.length; i += 2) {
        rows.add([
          for (final r in mine.skip(i).take(2)) ...[
            BoardCell('${r.shot.name} · before (golden)', r.before),
            BoardCell('${r.shot.name} · after', r.after),
            BoardCell(
              'diff ×8 · ${r.stats.pct(r.stats.anyShare)} changed, '
              '${r.stats.pct(r.stats.overShare)} >8/255, max ${r.stats.maxDelta}',
              r.diff,
            ),
          ],
        ]);
      }
      await ex.board(
        tester,
        'S6_${suite}_before_after.png',
        'B3 S6 · protected $suite: before (committed golden), after (S6), '
            'difference ×8',
        rows,
        cellHeight: 900,
      );
    }

    final lines = <String>[
      '# B3 S6: protected screens, before and after',
      '',
      'Exact comparison of every protected golden with the S6 rendering '
          '(same scenarios, pump steps, fonts and capture as the baseline '
          'tests). "Protected verdict" applies the protected comparator '
          '(at most 0.2% of pixels beyond 8/255).',
      '',
      '| Suite | Scenario | Same size | Changed (any) | Changed (>8/255) '
          '| Max channel change | Protected verdict |',
      '|---|---|---|---|---|---|---|',
      for (final r in results)
        '| ${r.shot.suite} | ${r.shot.name} | ${r.stats.sameSize ? 'yes' : 'NO'} '
            '| ${r.stats.pct(r.stats.anyShare)} '
            '| ${r.stats.pct(r.stats.overShare)} | ${r.stats.maxDelta} '
            '| ${r.stats.passesProtected ? 'passes' : 'fails'} |',
      '',
      'Images: ${results.length}; identical: '
          '${results.where((r) => r.stats.anyShare == 0).length}; pass the '
          'protected tolerance: '
          '${results.where((r) => r.stats.passesProtected).length}.',
    ];
    File('${ex.labOut}/STATS.md').writeAsStringSync('${lines.join('\n')}\n');

    // Where the changes beyond the tolerance are, for every image that has
    // any, and enlarged crops of the largest areas in the Monochrome
    // scenarios (the two beyond the protected tolerance among them).
    final report = <String>[
      '# B3 S6: where the changes beyond 8/255 are',
      '',
      'Connected areas on a 12 px grid, largest first; colours are the mean '
          'of the changed pixels, before -> after.',
    ];
    for (final r in results.where((r) => r.stats.overShare > 0)) {
      final regions = _regions(
        r.afterRgba,
        r.beforeRgba,
        r.after.width,
        r.after.height,
      );
      report
        ..add('')
        ..add('## ${r.shot.suite}/${r.shot.name} (${regions.length} areas)')
        ..addAll(regions.take(12).map((g) => '- ${g.describe()}'));
      if (!r.shot.name.contains('monochrome') || regions.isEmpty) continue;
      final cells = await tester.runAsync(() async {
        final out = <BoardCell>[];
        for (final (i, g) in regions.take(8).indexed) {
          out
            ..add(BoardCell('#${i + 1} before', await _crop(r.before, g, 3)))
            ..add(BoardCell('#${i + 1} after', await _crop(r.after, g, 3)));
        }
        return out;
      });
      final rows = <List<BoardCell>>[
        for (var i = 0; i < cells!.length; i += 4)
          cells.skip(i).take(4).toList(),
      ];
      await ex.board(
        tester,
        'S6_focus_${r.shot.suite}_${r.shot.name}.png',
        'B3 S6 · ${r.shot.suite}/${r.shot.name}: largest areas beyond 8/255, '
            '3× (nearest-neighbour)',
        rows,
        cellHeight: 360,
      );
    }
    File('${ex.labOut}/REGIONS.md').writeAsStringSync('${report.join('\n')}\n');
  });
}
