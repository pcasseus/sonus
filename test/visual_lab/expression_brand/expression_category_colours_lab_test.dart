// App Update 1.5 Expression, Checkpoint B1: Living Magazine category
// colour candidates (Artist red, Song blue, Album gold) on the real cover
// pager. Lab only, never a protected baseline; proposal, not approval.
//
// The cover's accent is a constant in production, and B1 changes no app
// code, so each candidate is painted onto the production render:
//
// 1. The cover is rendered twice through the real pager: once with its
//    artwork, once with a greyscale copy of that artwork. Layout is checked
//    to be identical.
// 2. In the greyscale render the accent is the only saturated colour, so
//    its saturation gives an exact mask of where (and how strongly) the
//    accent was drawn, including anti-aliased edges and the blended
//    masthead.
// 3. Inside the mask, the colour render's hue is moved to the candidate's
//    and its saturation and brightness scaled by candidate / current.
//
// Solid accent areas therefore come out at the candidate's exact value.
// The screen-blended masthead is an approximation of how the candidate
// would blend over that artwork (within a few levels); B2 renders the
// chosen values for real.
//
// Boards: --dart-define=SONUS_LAB_OUT=<folder>. Real artwork (private,
// never committed): --dart-define=SONUS_LAB_REAL_ART=<folder> holding the
// Homecoming real-art spec.json; its 'main' Artist, Song and Album cases
// are drawn too.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';

import '../../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../support/device_layout.dart';
import '../homecoming_covers/support/cover_artwork.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';

const String _realArt = String.fromEnvironment('SONUS_LAB_REAL_ART');
const _captureKey = ValueKey<String>('expression-category-capture');

/// The S26 Ultra's cover slot inside Home, control strip included
/// (2026-12-05 device calibration).
const _slot = Size(384, 502);
const _ratio = 2.8125;

enum _Template {
  artist(0),
  song(1),
  album(2);

  const _Template(this.page);
  final int page;

  Color get current => switch (this) {
    _Template.artist => MagazineCoverColors.artist,
    _Template.song => MagazineCoverColors.song,
    _Template.album => MagazineCoverColors.album,
  };
}

class _Case {
  const _Case(this.label, this.template, this.cover, this.art, this.grey);
  final String label;
  final _Template template;
  final MagazineCover Function(String? art) cover;
  final String? art;
  final String? grey;
}

/// A rendered cover: RGBA bytes plus size and its layout summary.
class _Render {
  _Render(this.rgba, this.width, this.height, this.layout);
  final Uint8List rgba;
  final int width;
  final int height;
  final String layout;
}

// ---------------------------------------------------------------- colour

(double, double, double) _hsv(int r, int g, int b) {
  final rf = r / 255, gf = g / 255, bf = b / 255;
  final mx = math.max(rf, math.max(gf, bf)), mn = math.min(rf, math.min(gf, bf));
  final d = mx - mn;
  var h = 0.0;
  if (d > 0) {
    if (mx == rf) {
      h = 60 * (((gf - bf) / d) % 6);
    } else if (mx == gf) {
      h = 60 * ((bf - rf) / d + 2);
    } else {
      h = 60 * ((rf - gf) / d + 4);
    }
  }
  if (h < 0) h += 360;
  return (h, mx == 0 ? 0 : d / mx, mx);
}

(int, int, int) _rgb(double h, double s, double v) {
  final c = v * s, x = c * (1 - ((h / 60) % 2 - 1).abs()), m = v - c;
  final (r, g, b) = switch (h ~/ 60) {
    0 => (c, x, 0.0),
    1 => (x, c, 0.0),
    2 => (0.0, c, x),
    3 => (0.0, x, c),
    4 => (x, 0.0, c),
    _ => (c, 0.0, x),
  };
  int q(double f) => ((f + m) * 255).round().clamp(0, 255);
  return (q(r), q(g), q(b));
}

double _hueGap(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
}

double _smooth(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Per-pixel accent coverage (0..1) from the greyscale-artwork render.
Float32List _mask(_Render grey, Color accent) {
  final (ah, _, _) = _hsv(
    (accent.r * 255).round(),
    (accent.g * 255).round(),
    (accent.b * 255).round(),
  );
  final px = grey.width * grey.height;
  final out = Float32List(px);
  for (var i = 0; i < px; i++) {
    final o = i * 4;
    final (h, s, _) = _hsv(grey.rgba[o], grey.rgba[o + 1], grey.rgba[o + 2]);
    if (s < 0.08 || _hueGap(h, ah) > 45) continue;
    out[i] = _smooth(0.08, 0.32, s);
  }
  return out;
}

Uint8List _recolour(_Render colour, Float32List mask, Color from, Color to) {
  int c(double v) => (v * 255).round();
  final (_, fs, fv) = _hsv(c(from.r), c(from.g), c(from.b));
  final (th, ts, tv) = _hsv(c(to.r), c(to.g), c(to.b));
  final out = Uint8List.fromList(colour.rgba);
  for (var i = 0; i < mask.length; i++) {
    final k = mask[i];
    if (k == 0) continue;
    final o = i * 4;
    final r = out[o], g = out[o + 1], b = out[o + 2];
    final (_, s, v) = _hsv(r, g, b);
    final (nr, ng, nb) = _rgb(
      th,
      (s * ts / fs).clamp(0.0, 1.0),
      (v * tv / fv).clamp(0.0, 1.0),
    );
    out[o] = (r + (nr - r) * k).round();
    out[o + 1] = (g + (ng - g) * k).round();
    out[o + 2] = (b + (nb - b) * k).round();
  }
  return out;
}

Future<ui.Image> _image(Uint8List rgba, int w, int h) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

// ---------------------------------------------------------------- artwork

Future<String> _greyCopy(String path, Directory dir) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  final frame = (await codec.getNextFrame()).image;
  final data = (await frame.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!;
  final px = data.buffer.asUint8List();
  for (var o = 0; o < px.length; o += 4) {
    final y = (0.2126 * px[o] + 0.7152 * px[o + 1] + 0.0722 * px[o + 2]).round();
    px[o] = px[o + 1] = px[o + 2] = y;
  }
  final grey = await _image(px, frame.width, frame.height);
  final png = await grey.toByteData(format: ui.ImageByteFormat.png);
  final name = path.split(RegExp(r'[\\/]')).last;
  final file = File('${dir.path}/grey_$name')
    ..writeAsBytesSync(png!.buffer.asUint8List());
  return file.path;
}

Future<String> _paint(CoverArt kind, Directory dir) async {
  final recorder = ui.PictureRecorder();
  CoverArtPainter(kind).paint(Canvas(recorder), const Size(1000, 1000));
  final image = await recorder.endRecording().toImage(1000, 1000);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${dir.path}/${kind.name}.png')
    ..writeAsBytesSync(png!.buffer.asUint8List());
  return file.path;
}

Future<void> _decode(ImageProvider provider) {
  final done = Completer<void>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (_, _) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.complete();
    },
    onError: (e, s) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.completeError(e, s);
    },
  );
  stream.addListener(listener);
  return done.future;
}

/// The cover [c] in its own place of an Artist/Song/Album issue (the other
/// two have no artwork and are never on screen).
MagazineIssueSnapshot _issue(_Case c, String? art) {
  final covers = <MagazineCover>[
    for (final t in _Template.values)
      t == c.template
          ? c.cover(art)
          : switch (t) {
              _Template.artist => artistCover(),
              _Template.song => songCover(),
              _Template.album => albumCover(),
            },
  ];
  return MagazineIssueSnapshot(
    issue: MagazineIssue(month: december),
    covers: covers,
    outcomes: const [],
  );
}

Future<_Render> _render(WidgetTester tester, _Case c, String? art) async {
  tester.view.physicalSize = _slot * _ratio;
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  final insights = CoverArtworkInsights();
  String? layout;
  await tester.runAsync(() async {
    if (art == null) return;
    for (final visible in const [0.45, 1.0]) {
      await insights.analyse(art, visibleWidth: visible);
    }
    await _decode(MagazineCoverView.artworkProviderFor(art, _slot, _ratio));
  });
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: realRobotoFamily,
      ),
      home: RepaintBoundary(
        key: _captureKey,
        child: SizedBox.fromSize(
          size: _slot,
          child: Material(
            type: MaterialType.transparency,
            child: MagazineCoverPager(
              issue: _issue(c, art),
              initialPage: c.template.page,
              inside: const {},
              insights: insights,
              onImportMusic: () {},
              onShuffleLibrary: () {},
              onLayout: (i, l) {
                if (i == c.template.page) layout = '$l';
              },
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  }
  expect(tester.takeException(), isNull, reason: c.label);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  final render = (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _ratio);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    return _Render(data!.buffer.asUint8List(), image.width, image.height, layout ?? '?');
  }))!;
  await tester.pumpWidget(const SizedBox());
  return render;
}

List<CategoryShade> _shades(_Template t) => switch (t) {
  _Template.artist => [CategoryShades.artistCurrent, ...CategoryShades.artist],
  _Template.song => [CategoryShades.songCurrent, ...CategoryShades.song],
  _Template.album => [CategoryShades.albumCurrent, ...CategoryShades.album],
};

/// Renders [c] in every candidate shade of its template.
Future<Map<CategoryShade, ui.Image>> _variants(
  WidgetTester tester,
  _Case c,
  StringBuffer report,
) async {
  final colour = await _render(tester, c, c.art);
  final grey = await _render(tester, c, c.grey);
  expect(grey.layout, colour.layout,
      reason: '${c.label}: greyscale artwork must not change the layout');
  final mask = _mask(grey, c.template.current);
  final covered = mask.fold<double>(0, (a, b) => a + b);
  expect(covered, greaterThan(500), reason: '${c.label}: accent not found');
  report.writeln('- ${c.label}: layout `${colour.layout}`, accent mask '
      '${(covered / mask.length * 100).toStringAsFixed(2)} % of pixels');
  final out = <CategoryShade, ui.Image>{};
  await tester.runAsync(() async {
    for (final shade in _shades(c.template)) {
      final rgba = shade.current
          ? colour.rgba
          : _recolour(colour, mask, c.template.current, shade.color);
      out[shade] = await _image(rgba, colour.width, colour.height);
    }
  });
  return out;
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  test('every category candidate is legible on the cover ink', () {
    final b = StringBuffer('# B1 Living Magazine category colours: contrast\n\n'
        'Against the cover ink ${hex(CategoryShades.ink)} (accent text, stat '
        'values, rules) and white (accent fields under white text). 4.5 is '
        'the minimum for small text, 3.0 for large text and graphics.\n\n'
        '| Category | Candidate | Hex | On ink | White on it | Small text on ink |\n'
        '|---|---|---|---|---|---|\n');
    for (final (category, shades) in [
      ('Artist', [CategoryShades.artistCurrent, ...CategoryShades.artist]),
      ('Song', [CategoryShades.songCurrent, ...CategoryShades.song]),
      ('Album', [CategoryShades.albumCurrent, ...CategoryShades.album]),
    ]) {
      for (final s in shades) {
        final onInk = contrast(s.color, CategoryShades.ink);
        final white = contrast(const Color(0xFFFFFFFF), s.color);
        b.writeln('| $category | ${s.label} | ${hex(s.color)} | '
            '${onInk.toStringAsFixed(2)} | ${white.toStringAsFixed(2)} | '
            '${onInk >= 4.5 ? 'yes' : 'large text only'} |');
        expect(onInk, greaterThanOrEqualTo(3.0), reason: s.label);
      }
    }
    writeReport('category/CONTRAST.md', b.toString());
  });

  testWidgets('C01-C04 candidates on the production covers', (tester) async {
    final dir = Directory.systemTemp.createTempSync('expression_category_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final cases = <_Case>[];
    await tester.runAsync(() async {
      Future<_Case> painted(String label, _Template t, CoverArt art,
          MagazineCover Function(String?) cover) async {
        final path = await _paint(art, dir);
        return _Case(label, t, cover, path, await _greyCopy(path, dir));
      }

      cases
        ..add(await painted('Artist · painted night portrait', _Template.artist,
            CoverArt.artistNight, (a) => artistCover(artworkPath: a)))
        ..add(await painted('Artist · painted studio portrait', _Template.artist,
            CoverArt.artistFaceHigh, (a) => artistCover(artworkPath: a)))
        ..add(await painted('Song · painted neon street', _Template.song,
            CoverArt.songNeon, (a) => songCover(artworkPath: a)))
        ..add(await painted('Song · painted figure', _Template.song,
            CoverArt.figureFull, (a) => songCover(artworkPath: a)))
        ..add(await painted('Album · painted charcoal', _Template.album,
            CoverArt.albumCharcoal, (a) => albumCover(artworkPath: a)))
        ..add(await painted('Album · painted near-white', _Template.album,
            CoverArt.bright, (a) => albumCover(artworkPath: a)));

      if (_realArt.isNotEmpty) {
        final spec = jsonDecode(File('$_realArt/spec.json').readAsStringSync())
            as Map<String, Object?>;
        for (final entry in (spec['cases']! as List).cast<Map<String, Object?>>()) {
          if (entry['board'] != 'main' || entry['device'] == 'tall') continue;
          final path = '$_realArt/${entry['art']}';
          if (!File(path).existsSync()) continue;
          final title = entry['title']! as String;
          final artist = (entry['artist'] as String?) ?? '';
          final streams = (entry['streams'] as num?)?.toInt() ?? 24;
          final (t, MagazineCover Function(String?) make) = switch (entry['kind']) {
            'artist' => (_Template.artist, (String? a) =>
                artistCover(name: title, streams: streams, artworkPath: a)),
            'song' => (_Template.song, (String? a) => songCover(title: title,
                artistName: artist, streams: streams,
                peak: (entry['peak'] as num?)?.toInt(),
                weeksAtOne: (entry['weeksAtOne'] as num?)?.toInt() ?? 0,
                length: Duration(seconds: (entry['seconds'] as num?)?.toInt() ?? 200),
                artworkPath: a)),
            _ => (_Template.album, (String? a) => albumCover(title: title,
                artistName: artist, streams: streams,
                peak: (entry['peak'] as num?)?.toInt(),
                trackCount: (entry['tracks'] as num?)?.toInt() ?? 12,
                genre: entry['genre'] as String?, artworkPath: a)),
          };
          if (cases.any((c) => c.label.startsWith('Real ${t.name}'))) continue;
          cases.add(_Case('Real ${t.name} · ${entry['label']}', t, make, path,
              await _greyCopy(path, dir)));
        }
      }
    });

    final report = StringBuffer('# B1 category colour renders\n\n');
    final byTemplate = <_Template, List<List<BoardCell>>>{};
    final firstVariants = <_Template, Map<CategoryShade, ui.Image>>{};
    for (final c in cases) {
      final variants = await _variants(tester, c, report);
      firstVariants.putIfAbsent(c.template, () => variants);
      byTemplate.putIfAbsent(c.template, () => []).add([
        for (final MapEntry(key: shade, value: image) in variants.entries)
          BoardCell('${shade.label} ${hex(shade.color)} · ${c.label}', image),
      ]);
    }
    writeReport('category/RENDER_NOTES.md', report.toString());

    await board(tester, 'category/C01_artist_reds.png',
        'B1 · C01 · Artist Headliner: current pink and four reds (proposal)',
        byTemplate[_Template.artist]!, cellHeight: 900);
    await board(tester, 'category/C02_song_blues.png',
        'B1 · C02 · Top Song: current cyan and four blues (proposal)',
        byTemplate[_Template.song]!, cellHeight: 900);
    await board(tester, 'category/C03_album_golds.png',
        'B1 · C03 · Top Album: current gold and two alternatives (proposal)',
        byTemplate[_Template.album]!, cellHeight: 900);

    // C04: the three categories side by side, as an issue reads them.
    final a = firstVariants[_Template.artist]!;
    final s = firstVariants[_Template.song]!;
    final g = firstVariants[_Template.album]!;
    CategoryShade pick(Map<CategoryShade, ui.Image> m, String prefix) =>
        m.keys.firstWhere((k) => k.label.startsWith(prefix));
    final trios = [
      ('Current', 'Current', 'Current', 'Current'),
      ('Pairing 1', 'R1', 'B1', 'Current'),
      ('Pairing 2', 'R2', 'B3', 'G2'),
      ('Pairing 3', 'R3', 'B2', 'G1'),
    ];
    await board(tester, 'category/C04_category_trios.png',
        'B1 · C04 · The three categories together (proposal)', [
      for (final (name, r, b, gold) in trios)
        [
          for (final (m, p) in [(a, r), (s, b), (g, gold)])
            BoardCell('$name · ${pick(m, p).label} ${hex(pick(m, p).color)}',
                m[pick(m, p)]!),
        ],
    ], cellHeight: 900);
  });
}
