// App Update 1.4 Homecoming: measurements of the covers' artwork work
// (decodes, decoded sizes, image cache, layers, repaints, raster time) with
// the owner's real artwork, through the real pager, at the S26 Ultra's
// in-page cover size.
//
// Measurement only, never a baseline, and it ships nothing: it runs only
// with --dart-define=SONUS_PERF_ART=<private folder> (the real-artwork lab's
// folder: spec.json and the files). Without it every test is skipped. The
// report goes to SONUS_PERF_OUT (default: the folder's perf/ next to it)
// and to the console. Desktop numbers are relative: the raster times are
// Skia on the CPU, not the phone's GPU.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';

import '../../../../support/device_layout.dart' show realRobotoFamily;
import '../../support/homecoming_cover_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

const String _art = String.fromEnvironment('SONUS_PERF_ART');
const String _out = String.fromEnvironment('SONUS_PERF_OUT');
const String _tag = String.fromEnvironment('SONUS_PERF_TAG');

class _Decode {
  _Decode(this.at);
  final int at;
  Size? intrinsic;
  Size? target;
  @override
  String toString() =>
      '${_s(intrinsic)} -> ${_s(target)}'
      '${target == null ? '' : ' (${(target!.width * target!.height * 4 / 1e6).toStringAsFixed(2)} MB)'}';
}

String _s(Size? s) => s == null
    ? '?'
    : '${s.width.toStringAsFixed(0)}x${s.height.toStringAsFixed(0)}';

/// Counts every image decode (codec) the framework asks for, and its
/// decoded size.
class _PerfBinding extends AutomatedTestWidgetsFlutterBinding {
  final decodes = <_Decode>[];
  final watch = Stopwatch()..start();

  @override
  Future<ui.Codec> instantiateImageCodecWithSize(
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) {
    final record = _Decode(watch.elapsedMilliseconds);
    decodes.add(record);
    return super.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final t =
            getTargetSize?.call(w, h) ??
            ui.TargetImageSize(width: w, height: h);
        record.intrinsic = Size(w.toDouble(), h.toDouble());
        final tw = t.width ?? (t.height == null ? w : t.height! * w / h);
        final th = t.height ?? (t.width == null ? h : t.width! * h / w);
        record.target = Size(
          tw.toDouble().roundToDouble(),
          th.toDouble().roundToDouble(),
        );
        return t;
      },
    );
  }
}

class _Case {
  _Case(this.label, this.kind, this.title, this.artist, this.art);
  final String label;
  final String kind;
  final String title;
  final String artist;
  final String art;

  MagazineCover get cover => switch (kind) {
    'artist' => artistCover(
      name: title,
      streams: 24,
      listening: const Duration(hours: 1),
      artworkPath: art,
    ),
    'song' => songCover(
      title: title,
      artistName: artist,
      streams: 4,
      length: const Duration(seconds: 257),
      artworkPath: art,
    ),
    _ => albumCover(
      title: title,
      artistName: artist,
      streams: 9,
      trackCount: 16,
      length: const Duration(seconds: 2743),
      genre: 'Pop',
      artworkPath: art,
    ),
  };
}

/// The S26 Ultra: 1080×2340 at 2.8125 is 384×832 dp; the in-page cover is
/// 384×572 dp (516 visible above the pager's 56 dp controls).
const Size _screen = Size(384, 832);
const Size _coverSize = Size(384, 572);
const double _ratio = 2.8125;

final _captureKey = GlobalKey();

void main() {
  final binding = _PerfBinding();
  setUpAll(loadHomecomingTestFonts);

  final skip = _art.isEmpty;
  final cases = <_Case>[];
  if (!skip) {
    final spec =
        jsonDecode(File('$_art/spec.json').readAsStringSync())
            as Map<String, Object?>;
    for (final raw in spec['cases']! as List<Object?>) {
      final c = raw! as Map<String, Object?>;
      if (c['board'] != 'main') continue;
      cases.add(
        _Case(
          c['label']! as String,
          c['kind']! as String,
          c['title']! as String,
          (c['artist'] as String?) ?? '',
          '$_art/${c['art']}',
        ),
      );
    }
  }
  final report = StringBuffer();
  void log(String line) {
    report.writeln(line);
    // ignore: avoid_print
    print(line);
  }

  tearDownAll(() {
    if (skip) return;
    final dir = _out.isNotEmpty ? _out : '$_art/../perf';
    File('$dir/${_tag.isEmpty ? '' : '${_tag}_'}cover_artwork_perf.txt')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(report.toString());
  });

  Widget app(
    MagazineIssueSnapshot issue,
    CoverArtworkInsights insights, {
    bool active = true,
  }) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(brightness: Brightness.dark, fontFamily: realRobotoFamily),
    home: Align(
      alignment: Alignment.topCenter,
      child: RepaintBoundary(
        key: _captureKey,
        child: SizedBox.fromSize(
          size: _coverSize,
          child: Material(
            type: MaterialType.transparency,
            child: MagazineCoverPager(
              issue: issue,
              active: active,
              insights: insights,
              onImportMusic: () {},
              onShuffleLibrary: () {},
            ),
          ),
        ),
      ),
    ),
  );

  Finder inCover(int index, Key key) => find.descendant(
    of: find.byKey(ValueKey<String>('magazine-cover-$index')),
    matching: find.byKey(key),
  );

  /// Whether the image at [key] in cover [index] has pixels: null when the
  /// cover draws no such image.
  bool? hasPixels(int index, Key key) {
    final f = find.descendant(
      of: inCover(index, key),
      matching: find.byType(RawImage),
    );
    final elements = f.evaluate().toList();
    if (elements.isEmpty) return null;
    return elements.every(
      (e) => (e.renderObject! as RenderImage).image != null,
    );
  }

  String imageState(int index) {
    String one(String name, Key key) {
      final v = hasPixels(index, key);
      return v == null ? '' : '$name ${v ? 'Y' : '-'} ';
    }

    return '${one('art', MagazineCoverView.artworkKey)}'
        '${one('backdrop', MagazineCoverView.backdropKey)}'
        '${one('halo', const ValueKey<String>('magazine-cover-album-halo'))}';
  }

  bool allPixels(int index) => [
    MagazineCoverView.artworkKey,
    MagazineCoverView.backdropKey,
    const ValueKey<String>('magazine-cover-album-halo'),
  ].every((k) => hasPixels(index, k) ?? true);

  Map<String, int> layerStats(WidgetTester tester) {
    final counts = <String, int>{};
    void walk(Layer layer) {
      counts.update(
        layer.runtimeType.toString(),
        (v) => v + 1,
        ifAbsent: () => 1,
      );
      if (layer is ContainerLayer) {
        var child = layer.firstChild;
        while (child != null) {
          walk(child);
          child = child.nextSibling;
        }
      }
    }

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    walk(boundary.debugLayer!);
    return counts;
  }

  Future<String> rasterTime(WidgetTester tester, {int runs = 12}) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final times = <int>[];
    await tester.runAsync(() async {
      for (var i = 0; i < runs + 1; i++) {
        final sw = Stopwatch()..start();
        final image = await boundary.toImage(pixelRatio: _ratio);
        // Force the raster to complete.
        await image.toByteData();
        sw.stop();
        image.dispose();
        if (i > 0) times.add(sw.elapsedMicroseconds);
      }
    });
    times.sort();
    return 'raster (CPU Skia, cover at device pixels) median '
        '${(times[times.length ~/ 2] / 1000).toStringAsFixed(1)} ms, '
        'min ${(times.first / 1000).toStringAsFixed(1)} ms';
  }

  String cacheStats() {
    final c = PaintingBinding.instance.imageCache;
    return 'imageCache: ${c.currentSize} entries, '
        '${(c.currentSizeBytes / 1e6).toStringAsFixed(1)} MB, '
        'live ${c.liveImageCount}, pending ${c.pendingImageCount}';
  }

  /// UI-thread time of each frame pumped by [beat] (real microseconds).
  final frameCost = <int>[];

  /// One real-time beat and a frame.
  Future<void> beat(WidgetTester tester, {int ms = 16}) async {
    await tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: ms)),
    );
    final sw = Stopwatch()..start();
    await tester.pump(Duration(milliseconds: ms));
    frameCost.add(sw.elapsedMicroseconds);
  }

  testWidgets(
    'covers: decodes, sizes, cache, layers, repaints, first '
    'pixels',
    skip: skip,
    (tester) async {
      tester.view.physicalSize = _screen * _ratio;
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      binding.decodes.clear();
      final insights = CoverArtworkInsights();
      final order = ['artist', 'song', 'album'];
      final chosen = [
        for (final k in order) cases.firstWhere((c) => c.kind == k),
      ];
      final issue = issueOf([for (final c in chosen) c.cover]);
      log(
        '# Cover artwork perf ${_tag.isEmpty ? '' : '[$_tag] '}'
        '(S26 in page ${_s(_coverSize)} dp at $_ratio; screen ${_s(_screen)})',
      );
      for (final c in chosen) {
        log('  ${c.kind}: ${c.art.split('/').last}');
      }

      // ---- cold show of the first cover
      final paints = <String, int>{};
      debugOnProfilePaint = (ro) => paints.update(
        ro.runtimeType.toString(),
        (v) => v + 1,
        ifAbsent: () => 1,
      );
      addTearDown(() => debugOnProfilePaint = null);
      final shown = binding.watch.elapsedMilliseconds;
      await tester.pumpWidget(app(issue, insights));
      log('\n## Cold show, cover 0 (${chosen[0].kind})');
      log('frame 0: ${imageState(0)}');
      var frame = 0;
      String? last;
      while (frame < 200) {
        await beat(tester);
        frame++;
        final state = imageState(0);
        if (state != last) {
          log(
            'frame $frame (+${binding.watch.elapsedMilliseconds - shown} ms '
            'real): $state',
          );
          last = state;
        }
        if (allPixels(0) &&
            PaintingBinding.instance.imageCache.pendingImageCount == 0) {
          break;
        }
      }
      await tester.runAsync(insights.pending);
      await tester.pump();
      log('decodes so far: ${binding.decodes.length}');
      for (final d in binding.decodes) {
        log('  decode at +${d.at - shown} ms: $d');
      }
      log(cacheStats());

      // ---- each cover settled: layers, paints, raster, painted sizes
      Future<void> settled(int index) async {
        log('\n## Cover $index (${chosen[index].kind}) settled');
        log('images (decoded vs box at device pixels):');
        final cover = find.byKey(ValueKey<String>('magazine-cover-$index'));
        for (final e
            in find
                .descendant(of: cover, matching: find.byType(RawImage))
                .evaluate()) {
          final ro = e.renderObject! as RenderImage;
          final image = ro.image;
          final box = ro.size * _ratio;
          final parentKey = e
              .findAncestorWidgetOfExactType<Image>()
              ?.key
              .toString();
          log(
            '  $parentKey: decoded '
            '${image == null ? 'none' : '${image.width}x${image.height}'} '
            '(${image == null ? 0 : (image.width * image.height * 4 / 1e6).toStringAsFixed(2)} MB), '
            'box ${_s(box)} fit ${ro.fit?.name}',
          );
        }
        log('layers: ${layerStats(tester)}');
        log(await rasterTime(tester));
      }

      await settled(0);

      // ---- automatic turns
      Future<void> turn(int from) async {
        final to = (from + 1) % chosen.length;
        final before = binding.decodes.length;
        paints.clear();
        // The cover rests: a little real time for work started after it
        // settled (the 7 s interval itself passes in fake time).
        for (var i = 0; i < 10; i++) {
          await beat(tester, ms: 50);
        }
        // The interval passes (fake time).
        await tester.pump(
          MagazineCoverPager.rotationInterval - const Duration(milliseconds: 1),
        );
        final perFrame = <int>[];
        var coverBuilds = 0;
        var widgetBuilds = 0;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          widgetBuilds++;
          if (element.widget is MagazineCoverView) coverBuilds++;
        };
        frameCost.clear();
        log('\n## Automatic turn $from -> $to (${chosen[to].kind})');
        final start = binding.watch.elapsedMilliseconds;
        String? lastState;
        var firstFullFrame = -1;
        for (var f = 0; f < 60; f++) {
          paints.clear();
          await beat(tester);
          perFrame.add(paints.values.fold(0, (a, b) => a + b));
          // Mid-turn the parent rebuilds the pager, as Home does when the
          // pager's active flag flips (fresh callbacks each time).
          if (f == 10 || f == 12) {
            await tester.pumpWidget(app(issue, insights, active: f != 10));
          }
          if (f > 2 && perFrame.last > 20) {
            final top = paints.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));
            log(
              '    frame ${f + 1} repaints: '
              '${top.take(8).map((e) => '${e.key} ${e.value}').join(', ')}',
            );
          }
          final present = find
              .byKey(ValueKey<String>('magazine-cover-$to'))
              .evaluate()
              .isNotEmpty;
          if (!present) continue;
          final state = imageState(to);
          if (state != lastState) {
            log(
              '  frame ${f + 1} (+${binding.watch.elapsedMilliseconds - start}'
              ' ms real, ${(f + 1) * 16} ms fake): $state',
            );
            lastState = state;
          }
          if (firstFullFrame < 0 && allPixels(to)) firstFullFrame = f + 1;
        }
        await tester.runAsync(insights.pending);
        await tester.pumpAndSettle();
        log(
          '  next cover complete on frame $firstFullFrame '
          '(the turn takes ${MagazineCoverPager.turnDuration.inMilliseconds}'
          ' ms = ~${MagazineCoverPager.turnDuration.inMilliseconds ~/ 16} '
          'frames)',
        );
        debugOnRebuildDirtyWidget = null;
        log('  render objects painted per frame: $perFrame');
        log(
          '  rebuilds during the turn (incl. two parent rebuilds, active '
          'off then on): MagazineCoverView $coverBuilds, all widgets '
          '$widgetBuilds',
        );
        final costs = [for (final c in frameCost) (c / 1000).round()];
        final worst = [...frameCost]..sort();
        log(
          '  UI frame cost (real ms, debug JIT): $costs; worst '
          '${(worst.last / 1000).toStringAsFixed(1)} ms',
        );
        final added = binding.decodes.sublist(before);
        log('  decodes during the turn: ${added.length}');
        for (final d in added) {
          log('    $d');
        }
        log('  ${cacheStats()}');
      }

      await turn(0);
      await settled(1);
      await turn(1);
      await settled(2);
      final cycleStart = binding.decodes.length;
      for (var i = 0; i < 6; i++) {
        await turn((2 + i) % 3);
      }
      log(
        '\n## After 6 more turns (two cycles): '
        '${binding.decodes.length - cycleStart} new decodes; ${cacheStats()}',
      );

      // ---- leave and return (tab switch: the pager is rebuilt)
      final leave = binding.decodes.length;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(issue, insights));
      for (var i = 0; i < 20; i++) {
        await beat(tester);
      }
      log(
        '\n## Leave and return: ${binding.decodes.length - leave} new '
        'decodes; first frame state ${imageState(0)}; ${cacheStats()}',
      );
      log('total decodes: ${binding.decodes.length}');
      await tester.pumpWidget(const SizedBox());
      debugOnProfilePaint = null;
    },
  );

  testWidgets('decode cost per artwork (real time, desktop)', skip: skip, (
    tester,
  ) async {
    log('\n## Decode cost (real ms, desktop CPU; full PNG decode each time)');
    for (final c in cases.take(3)) {
      final times = <String>[];
      for (final width in [48, 64, 705, null]) {
        await tester.runAsync(() async {
          final runs = <int>[];
          for (var i = 0; i < 3; i++) {
            PaintingBinding.instance.imageCache
              ..clear()
              ..clearLiveImages();
            final provider = width == null
                ? MagazineCoverView.artworkProviderFor(c.art, _screen, _ratio)
                : ResizeImage(FileImage(File(c.art)), width: width);
            final sw = Stopwatch()..start();
            final done = Completer<void>();
            final stream = provider.resolve(ImageConfiguration.empty);
            late final ImageStreamListener l;
            l = ImageStreamListener(
              (info, _) {
                stream.removeListener(l);
                done.complete();
              },
              onError: (e, s) {
                stream.removeListener(l);
                done.completeError(e, s);
              },
            );
            stream.addListener(l);
            await done.future;
            runs.add(sw.elapsedMilliseconds);
          }
          runs.sort();
          times.add('${width ?? 'cover'}: ${runs[1]} ms');
        });
      }
      log(
        '  ${c.kind} ${c.art.split('/').last.substring(0, 16)}: '
        '${times.join(', ')}',
      );
    }
  });
}
