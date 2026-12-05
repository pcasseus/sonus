// App Update 1.4 Homecoming: the three covers drawn with the owner's real
// artwork, through the real pager, at the S26 Ultra in-page size, so Song
// and Album can be judged beside the approved Artist cover on the artwork
// they will actually carry.
//
// Lab only, never a protected baseline, and it ships nothing: it runs only
// with --dart-define=SONUS_REAL_ART=<folder>, a private folder (never
// committed) holding the artwork files and a spec.json naming each case:
//
//   {"cases": [{"label": "...", "kind": "artist|song|album",
//               "title": "...", "artist": "...", "art": "<file in folder>",
//               "streams": 24, "peak": 3, "weeksAtOne": 0, "tracks": 16,
//               "seconds": 257, "genre": "Pop",
//               "device": "s26|narrow|text|tall",
//               "board": "main|songs|albums"}, ...]}
//
// Boards are written to SONUS_LAB_OUT (default: the spec folder's
// renders/). Without SONUS_REAL_ART every test is skipped.
//
// Adaptive framing, before the artwork analysis measures it: set
// SONUS_LAB_FRAMING=<quietTop>,<focusX>,<focusY> to treat every artwork as
// confidently measured with those values, or SONUS_LAB_FRAMING_FILE=<json>
// ({"<art file name>": {"quietTop": 0.3, "focusX": 0.5, "focusY": 0.6}})
// for per-artwork values (artwork not listed stays unmeasured).
//
// SONUS_LAB_SONG=crop|canvas|adaptive draws the Song in that composition
// (default: production's).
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

import '../../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../../support/device_layout.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/lab_board.dart';

const String _realArt = String.fromEnvironment('SONUS_REAL_ART');
const String _labOut = String.fromEnvironment('SONUS_LAB_OUT');
const String _tag = String.fromEnvironment('SONUS_LAB_TAG');
const String _framingAll = String.fromEnvironment('SONUS_LAB_FRAMING');
const String _framingFile = String.fromEnvironment('SONUS_LAB_FRAMING_FILE');
const String _song = String.fromEnvironment('SONUS_LAB_SONG');

/// Lab only: the real analysis with a stated framing in place of the
/// measured one (see SONUS_LAB_FRAMING above).
class _FramedInsights extends CoverArtworkInsights {
  _FramedInsights(this.framingFor);

  final ArtworkFraming? Function(String path) framingFor;

  CoverArtworkAnalysis? _framed(String path, CoverArtworkAnalysis? value) {
    final framing = framingFor(path);
    if (value == null || framing == null) return value;
    return CoverArtworkAnalysis(
      mastheadBand: value.mastheadBand,
      leftSide: value.leftSide,
      rightSide: value.rightSide,
      baseColor: value.baseColor,
      framing: framing,
    );
  }

  @override
  CoverArtworkAnalysis? cached(String key) =>
      _framed(key.substring(0, key.lastIndexOf('@')), super.cached(key));

  @override
  Future<CoverArtworkAnalysis?> analyse(
    String path, {
    double visibleWidth = 1,
  }) => super
      .analyse(path, visibleWidth: visibleWidth)
      .then((value) => _framed(path, value));
}

ArtworkFraming? Function(String path) _labFraming() {
  ArtworkFraming read(Map<String, Object?> json) => ArtworkFraming(
    quietTop: (json['quietTop']! as num).toDouble(),
    focusX: (json['focusX'] as num?)?.toDouble() ?? 0.5,
    focusY: (json['focusY'] as num?)?.toDouble() ?? 0.5,
    confident: true,
  );
  if (_framingAll.isNotEmpty) {
    final v = [for (final s in _framingAll.split(',')) double.parse(s)];
    final all = read({'quietTop': v[0], 'focusX': v[1], 'focusY': v[2]});
    return (_) => all;
  }
  if (_framingFile.isNotEmpty) {
    final map =
        jsonDecode(File(_framingFile).readAsStringSync())
            as Map<String, Object?>;
    return (path) {
      final entry = map[path.split('/').last];
      return entry == null ? null : read(entry as Map<String, Object?>);
    };
  }
  return (_) => null;
}

/// The Album composition to draw: crop, canvas or adaptive (default: the
/// shipped one).
const String _albumComposition = String.fromEnvironment(
  'SONUS_ALBUM_COMPOSITION',
);

final _captureKey = GlobalKey();

class _Device {
  const _Device(this.label, this.size, this.ratio, [this.textScale = 1]);
  final String label;
  final Size size;
  final double ratio;
  final double textScale;
}

/// The S26 Ultra's cover slot inside the Home page (1080×2340 at 2.8125):
/// 502 dp measured on the phone (2026-12-05 calibration), of which the
/// pager's control strip takes 56 dp whenever the issue has more than one
/// cover - as it always does on the phone. Also the narrowest supported
/// cover, and the S26 cover at text size 2.0.
const _s26 = _Device('S26 384×502', Size(384, 502), 2.8125);
const _narrow = _Device('320×420', Size(320, 420), 2.0);
const _s26Text = _Device('S26 text 2.0', Size(384, 502), 2.8125, 2.0);

/// The S26 Ultra's cover slot with no mini player showing (2026-12-05
/// device capture): 572 dp, of which the control strip takes 56 dp, so the
/// cover is about 516 dp tall. The device board draws every case at this
/// geometry too ("device": "tall" draws a case only here).
const _s26Tall = _Device('S26 tall 384×572', Size(384, 572), 2.8125);

/// Set SONUS_LAB_SINGLE=true to draw a cover alone (no control strip), as
/// the lab did before the device calibration; never what the phone shows.
const bool _single = bool.fromEnvironment('SONUS_LAB_SINGLE');

class _Case {
  _Case(Map<String, Object?> json, String folder)
    : label = json['label']! as String,
      kind = json['kind']! as String,
      title = json['title']! as String,
      artist = (json['artist'] as String?) ?? '',
      art = json['art'] == null ? null : '$folder/${json['art']}',
      streams = (json['streams'] as num?)?.toInt() ?? 24,
      peak = (json['peak'] as num?)?.toInt(),
      weeksAtOne = (json['weeksAtOne'] as num?)?.toInt() ?? 0,
      tracks = (json['tracks'] as num?)?.toInt() ?? 12,
      length = Duration(seconds: (json['seconds'] as num?)?.toInt() ?? 200),
      genre = json['genre'] as String?,
      board = (json['board'] as String?) ?? 'main',
      device = switch (json['device']) {
        'narrow' => _narrow,
        'text' => _s26Text,
        'tall' => _s26Tall,
        _ => _s26,
      };

  /// [c] at another [device], its label marking the geometry.
  _Case.at(_Case c, this.device, String suffix)
    : label = '${c.label} $suffix',
      kind = c.kind,
      title = c.title,
      artist = c.artist,
      art = c.art,
      streams = c.streams,
      peak = c.peak,
      weeksAtOne = c.weeksAtOne,
      tracks = c.tracks,
      length = c.length,
      genre = c.genre,
      board = c.board;

  final String label;
  final String kind;
  final String title;
  final String artist;
  final String? art;
  final int streams;
  final int? peak;
  final int weeksAtOne;
  final int tracks;
  final Duration length;
  final String? genre;
  final String board;
  final _Device device;

  MagazineCover get cover => switch (kind) {
    'artist' => artistCover(
      name: title,
      streams: streams,
      listening: const Duration(hours: 1),
      artworkPath: art,
    ),
    'song' => songCover(
      title: title,
      artistName: artist,
      streams: streams,
      peak: peak,
      weeksAtOne: weeksAtOne,
      length: length,
      artworkPath: art,
    ),
    _ => albumCover(
      title: title,
      artistName: artist,
      streams: streams,
      peak: peak,
      weeksAtOne: weeksAtOne,
      trackCount: tracks,
      length: length,
      genre: genre,
      artworkPath: art,
    ),
  };
}

int _pageFor(_Case c) => switch (c.kind) {
  'artist' => 0,
  'song' => 1,
  _ => 2,
};

/// Artist, Song and Album, with the case's own cover in its place; the
/// other two are artwork-less stand-ins that are never on screen.
List<MagazineCover> _issueFor(_Case c) {
  final covers = <MagazineCover>[artistCover(), songCover(), albumCover()];
  covers[_pageFor(c)] = c.cover;
  return covers;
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
    onError: (error, stack) {
      stream.removeListener(listener);
      if (!done.isCompleted) done.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  return done.future;
}

void main() {
  setUpAll(loadHomecomingTestFonts);
  final shipped = MagazineCoverView.debugAlbumComposition;
  setUpAll(() {
    MagazineCoverView.debugAlbumComposition = switch (_albumComposition) {
      'crop' => AlbumComposition.fullBleedCrop,
      'canvas' => AlbumComposition.extendedCanvas,
      'adaptive' => AlbumComposition.adaptive,
      _ => shipped,
    };
  });
  tearDownAll(() => MagazineCoverView.debugAlbumComposition = shipped);
  MagazineCoverView.debugSongComposition = switch (_song) {
    'crop' => SongComposition.fullBleedCrop,
    'canvas' => SongComposition.extendedCanvas,
    'adaptive' => SongComposition.adaptive,
    _ => null,
  };
  tearDownAll(() => MagazineCoverView.debugSongComposition = null);

  final skip = _realArt.isEmpty
      ? 'needs --dart-define=SONUS_REAL_ART=<private folder>'
      : null;
  final cases = <_Case>[];
  if (_realArt.isNotEmpty) {
    final spec =
        jsonDecode(File('$_realArt/spec.json').readAsStringSync())
            as Map<String, Object?>;
    for (final entry in spec['cases']! as List<Object?>) {
      cases.add(_Case(entry! as Map<String, Object?>, _realArt));
    }
  }
  final out = _labOut.isNotEmpty ? _labOut : '$_realArt/renders';
  final insights = _FramedInsights(_labFraming());
  final report = StringBuffer();

  Future<(ui.Image, MagazineCoverLayout)> render(
    WidgetTester tester,
    _Case c,
  ) async {
    final device = c.device;
    tester.view.physicalSize = device.size * device.ratio;
    tester.view.devicePixelRatio = device.ratio;
    addTearDown(tester.view.reset);
    final art = c.art;
    CoverArtworkAnalysis? analysis;
    // Measure and decode in real time, before any cover asks: work started
    // under the fake clock would never finish here.
    if (art != null) {
      await tester.runAsync(() async {
        final visible = c.kind == 'album'
            ? 1.0
            : ((device.size.width / device.size.height).clamp(0.0, 1.0) * 20)
                      .round() /
                  20;
        analysis = await insights.analyse(art, visibleWidth: visible);
        await _decode(
          MagazineCoverView.artworkProviderFor(art, device.size, device.ratio),
        );
        // The blurred backdrop decodes the artwork tiny; without this the
        // first cover of a run can be captured before it arrives.
        await _decode(ResizeImage(FileImage(File(art)), width: 64));
      });
    }
    MagazineCoverLayout? layout;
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
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(device.textScale)),
            child: RepaintBoundary(
              key: _captureKey,
              child: SizedBox.fromSize(
                size: device.size,
                child: Material(
                  type: MaterialType.transparency,
                  child: MagazineCoverPager(
                    // The case's cover on its own page of a three-cover
                    // issue, so the control strip is reserved as on the
                    // phone (the pager drops it for a single cover).
                    issue: issueOf(_single ? [c.cover] : _issueFor(c)),
                    initialPage: _single ? 0 : _pageFor(c),
                    insights: insights,
                    onImportMusic: () {},
                    onShuffleLibrary: () {},
                    onLayout: (i, value) => layout = value,
                  ),
                ),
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
    final artFinder = find.byKey(MagazineCoverView.artworkKey);
    final artRect = artFinder.evaluate().isEmpty
        ? null
        : tester.getRect(artFinder);
    final kicker = find.textContaining(RegExp('^TOP '));
    report.writeln(
      '${c.board} · ${c.label} (${device.label}): $layout'
      '${artRect == null ? '' : '; artwork ${artRect.left.toStringAsFixed(1)},'
                '${artRect.top.toStringAsFixed(1)} '
                '${artRect.width.toStringAsFixed(1)}×'
                '${artRect.height.toStringAsFixed(1)}'}'
      '${kicker.evaluate().isEmpty ? '' : '; text from ${tester.getRect(kicker.first).top.toStringAsFixed(1)}'}'
      '${analysis == null ? '' : '; framing ${analysis!.framing}'}',
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = (await tester.runAsync(
      () => boundary.toImage(pixelRatio: device.ratio),
    ))!;
    await tester.pumpWidget(const SizedBox());
    return (image, layout!);
  }

  Future<void> boardFor(WidgetTester tester, String board, String title) async {
    final chosen = cases.where((c) => c.board == board).toList();
    // The device board also shows each phone case with no mini player.
    if (board == 'device') {
      chosen.addAll([
        for (final c in chosen.toList())
          if (c.device != _s26Tall) _Case.at(c, _s26Tall, 'tall 516'),
      ]);
    }
    if (chosen.isEmpty) return;
    final cells = <BoardCell>[];
    for (final c in chosen) {
      final (image, layout) = await render(tester, c);
      expect(layout.nameEllipsized, isFalse, reason: c.label);
      cells.add(BoardCell(c.label, image));
      final file =
          '${_tag.isEmpty ? '' : '${_tag}_'}$board'
          '_${c.label.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_')}.png';
      await tester.runAsync(() async {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/covers/$file')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    // The device board: the in-page row above the no-mini-player row.
    final perRow = board == 'device' ? 3 : 4;
    final rows = <List<BoardCell>>[
      for (var i = 0; i < cells.length; i += perRow)
        cells.sublist(i, (i + perRow).clamp(0, cells.length)),
    ];
    await writeBoard(
      tester,
      '$out/${_tag.isEmpty ? '' : '${_tag}_'}$board.png',
      '$title${_tag.isEmpty ? '' : ' · $_tag'}',
      rows,
      cellHeight: 760,
    );
    File('$out/${_tag.isEmpty ? '' : '${_tag}_'}layout_report.txt')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(report.toString());
  }

  testWidgets(
    'real artwork: Artist, Song and Album side by side',
    skip: skip != null,
    (tester) async {
      await boardFor(
        tester,
        'main',
        'Artist (approved benchmark) · Song · Album, real artwork, S26 in page',
      );
    },
  );

  testWidgets('real artwork: Song cases', skip: skip != null, (tester) async {
    await boardFor(tester, 'songs', 'Song cover, real artwork and titles');
  });

  testWidgets('real artwork: Album cases', skip: skip != null, (tester) async {
    await boardFor(tester, 'albums', 'Album cover, real artwork and titles');
  });

  testWidgets(
    'real artwork: the three covers as the phone shows them now',
    skip: skip != null,
    (tester) async {
      await boardFor(tester, 'device', 'Artist · Song · Album, phone data');
    },
  );
}
