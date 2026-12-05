// App Update 1.4 Homecoming, Phase 2: the implemented magazine covers
// rendered through the real pager at phone sizes, with the bundled Fraunces
// font.
//
// Lab only, never a protected baseline. Each test checks the layout rules
// (no shortened names, stacking at large text, adaptive masthead, side-line
// suppression, no overflow). Boards are written only with
// --dart-define=SONUS_LAB_OUT=<folder>. Artwork is painted stand-in art;
// every name and number is the fixture's own.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

import '../../support/device_layout.dart';
import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/lab_board.dart';
import 'support/cover_artwork.dart';

const String _out = String.fromEnvironment('SONUS_LAB_OUT');
const _captureKey = ValueKey<String>('homecoming-production-capture');

class _Device {
  const _Device(this.label, this.size, this.ratio, [this.textScale = 1]);
  final String label;
  final Size size;
  final double ratio;
  final double textScale;
}

const _phone = _Device('393×852', Size(393, 852), 2.75);
const _narrow = _Device('320×693', Size(320, 693), 2.0);
const _largeText = _Device('393×852 · text 2.0', Size(393, 852), 2.75, 2.0);

/// The cover as it sits in the Living Magazine on the S26 Ultra (device
/// review 2026-12-05): 384 dp wide, 502 dp from the tabs to the peek.
const _inPage = _Device('S26 in page 384×502', Size(384, 502), 2.8125);
const _inPageNarrow = _Device('320×420 in page', Size(320, 420), 2.0);
const _inPageText = _Device(
  'S26 in page · text 2.0',
  Size(384, 502),
  2.8125,
  2.0,
);

/// Which stage of the 2026-12-05 refinement a board shows (file suffix).
const String _stage = String.fromEnvironment(
  'SONUS_LAB_STAGE',
  defaultValue: 'current',
);

final _december = MagazineMonth(2026, 12);
final _november = MagazineMonth(2026, 11);
final _issue = MagazineIssue(month: _december);

MagazineCoverFact _fact(
  MagazineFactKind kind, {
  int? count,
  Duration? duration,
  MagazineCoverSubject? subject,
  MagazineMonth? month,
}) => MagazineCoverFact(
  kind: kind,
  source: switch (kind) {
    MagazineFactKind.periodListeningTime =>
      MagazineFactSource.listeningSegments,
    MagazineFactKind.hot100Peak || MagazineFactKind.hot100WeeksAtNumberOne =>
      MagazineFactSource.finalizedHot100,
    MagazineFactKind.albumsChartPeak ||
    MagazineFactKind.albumsChartWeeksAtNumberOne =>
      MagazineFactSource.finalizedAlbumsChart,
    _ => MagazineFactSource.qualifiedPlays,
  },
  month: month ?? _december,
  status: (month ?? _december) == _december
      ? MagazinePeriodStatus.monthToDate
      : MagazinePeriodStatus.completedMonth,
  count: count,
  duration: duration,
  subject: subject,
);

RankedMagazineCover _ranked(
  MagazineCoverTemplate template,
  MagazineCoverSubject subject, {
  int streams = 312,
  List<MagazineCoverFact> extra = const [],
  MagazineMonth? month,
  bool outright = true,
}) {
  final m = month ?? _december;
  return RankedMagazineCover(
    template: template,
    featuredMonth: m,
    status: m == _december
        ? MagazinePeriodStatus.monthToDate
        : MagazinePeriodStatus.completedMonth,
    eligibility: m == _december
        ? MagazineCoverEligibility.currentMonth
        : MagazineCoverEligibility.previousMonthFallback,
    subject: subject,
    qualifiedStreams: streams,
    isOutrightLeader: outright,
    facts: [
      _fact(MagazineFactKind.periodStreams, count: streams, month: m),
      ...extra,
    ],
  );
}

class _Art {
  _Art(this.dir);
  final Directory dir;
  final paths = <CoverArt, String>{};
  String? operator [](CoverArt art) => art == CoverArt.none ? null : paths[art];
}

Future<_Art> _paintArtwork(WidgetTester tester) async {
  final art = _Art(Directory.systemTemp.createTempSync('homecoming_art_'));
  await tester.runAsync(() async {
    for (final kind in CoverArt.values) {
      if (kind == CoverArt.none) continue;
      final recorder = ui.PictureRecorder();
      const size = Size(1000, 1000);
      CoverArtPainter(kind).paint(Canvas(recorder), size);
      final image = await recorder.endRecording().toImage(1000, 1000);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${art.dir.path}/${kind.name}.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());
      art.paths[kind] = file.path;
    }
  });
  return art;
}

/// Artwork measured in real time, before any widget asks: a future made
/// under the test's fake clock would never finish inside `runAsync`. Covers
/// measure full-bleed artwork at 0.45 of its width (a square in a portrait
/// cover) and release artwork whole.
final _insightsByArt = Expando<CoverArtworkInsights>();

Future<CoverArtworkInsights> _measured(WidgetTester tester, _Art art) async {
  final known = _insightsByArt[art];
  if (known != null) return known;
  final insights = CoverArtworkInsights();
  await tester.runAsync(() async {
    for (final path in art.paths.values) {
      for (final visible in const [0.45, 1.0]) {
        await insights.analyse(path, visibleWidth: visible);
      }
    }
  });
  return _insightsByArt[art] = insights;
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
  late _Art art;
  final report = StringBuffer();

  setUpAll(loadHomecomingTestFonts);

  tearDownAll(() {
    if (_out.isNotEmpty) {
      File('$_out/layout_report.txt')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(report.toString());
    }
  });

  MagazineCoverSubject artistSubject(
    CoverArt a, {
    String name = 'Mira Solenne',
  }) => MagazineCoverSubject(
    entityId: 'artist-mira',
    title: name,
    artistId: 'artist-mira',
    artistName: name,
    artworkPath: art[a],
  );
  MagazineCoverSubject songSubject(CoverArt a, {String title = 'Glass Hour'}) =>
      MagazineCoverSubject(
        entityId: 'song-glass',
        title: title,
        artistId: 'artist-mira',
        artistName: 'Mira Solenne',
        artworkPath: art[a],
        duration: const Duration(minutes: 3, seconds: 12),
      );
  MagazineCoverSubject albumSubject(
    CoverArt a, {
    String title = 'Nightglass',
    ReleaseFormat format = ReleaseFormat.album,
  }) => MagazineCoverSubject(
    entityId: 'album-nightglass',
    title: title,
    artistId: 'artist-mira',
    artistName: 'Mira Solenne',
    artworkPath: art[a],
    releaseFormat: format,
    trackCount: 12,
    duration: const Duration(minutes: 45, seconds: 22),
    genre: 'Electronic',
  );

  final topSong = MagazineCoverSubject(
    entityId: 'song-glass',
    title: 'Glass Hour',
  );

  RankedMagazineCover artistCover(
    CoverArt a, {
    String? name,
    MagazineMonth? month,
  }) => _ranked(
    MagazineCoverTemplate.artist,
    artistSubject(a, name: name ?? 'Mira Solenne'),
    streams: 1204,
    month: month,
    extra: [
      _fact(
        MagazineFactKind.periodListeningTime,
        duration: const Duration(hours: 6, minutes: 12),
        month: month,
      ),
      _fact(
        MagazineFactKind.artistTopSong,
        count: 210,
        subject: topSong,
        month: month,
      ),
    ],
  );
  RankedMagazineCover songCover(
    CoverArt a, {
    String? title,
    MagazineMonth? month,
  }) => _ranked(
    MagazineCoverTemplate.song,
    songSubject(a, title: title ?? 'Glass Hour'),
    month: month,
    extra: [
      _fact(MagazineFactKind.hot100Peak, count: 1, month: month),
      _fact(MagazineFactKind.hot100WeeksAtNumberOne, count: 2, month: month),
    ],
  );
  RankedMagazineCover albumCover(
    CoverArt a, {
    String? title,
    ReleaseFormat format = ReleaseFormat.album,
  }) => _ranked(
    MagazineCoverTemplate.album,
    albumSubject(a, title: title ?? 'Nightglass', format: format),
    streams: 486,
    extra: [_fact(MagazineFactKind.albumsChartPeak, count: 4)],
  );

  MagazineIssueSnapshot issueOf(List<MagazineCover> covers) =>
      MagazineIssueSnapshot(issue: _issue, covers: covers, outcomes: const []);

  Future<(ui.Image, MagazineCoverLayout)> render(
    WidgetTester tester,
    String caption,
    MagazineIssueSnapshot issue, {
    int page = 0,
    _Device device = _phone,
    Set<MagazineInsideSection> inside = const {
      MagazineInsideSection.heavyRotation,
      MagazineInsideSection.hot100Bulletin,
      MagazineInsideSection.continueListening,
    },
  }) async {
    tester.view.physicalSize = device.size * device.ratio;
    tester.view.devicePixelRatio = device.ratio;
    addTearDown(tester.view.reset);
    final insights = await _measured(tester, art);
    final layouts = <int, MagazineCoverLayout>{};
    Widget app() => MaterialApp(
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
                  issue: issue,
                  initialPage: page,
                  inside: inside,
                  insights: insights,
                  onImportMusic: () {},
                  onShuffleLibrary: () {},
                  onLayout: (i, layout) => layouts[i] = layout,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // Decode each artwork in real time before any cover asks for it: a
    // load started under the fake clock would never finish here.
    await tester.runAsync(() async {
      for (final path in art.paths.values) {
        await _decode(
          MagazineCoverView.artworkProviderFor(path, device.size, device.ratio),
        );
      }
    });
    await tester.pumpWidget(app());
    // Files decode outside fake time; pumping delivers the results.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
    }
    expect(tester.takeException(), isNull, reason: caption);
    final layout = layouts[page]!;
    report.writeln('$caption: $layout');
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = (await tester.runAsync(
      () => boundary.toImage(pixelRatio: device.ratio),
    ))!;
    // Stop the rotation timer before the next render.
    await tester.pumpWidget(const SizedBox());
    return (image, layout);
  }

  Future<void> board(
    WidgetTester tester,
    String file,
    String title,
    List<List<BoardCell>> rows, {
    double cellHeight = 1040,
  }) async {
    if (_out.isEmpty) return;
    await writeBoard(
      tester,
      '$_out/$file',
      title,
      rows,
      cellHeight: cellHeight,
    );
  }

  Future<void> save(String file, ui.Image image, WidgetTester tester) async {
    if (_out.isEmpty) return;
    await tester.runAsync(() async {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/covers/$file')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('the five covers at 393 dp', (tester) async {
    art = await _paintArtwork(tester);
    final main = issueOf([
      artistCover(CoverArt.artistNight),
      songCover(CoverArt.songNeon),
      albumCover(CoverArt.albumCharcoal),
    ]);
    final cells = <BoardCell>[];
    for (final (i, name) in ['artist', 'song', 'album'].indexed) {
      final (image, layout) = await render(tester, '393 $name', main, page: i);
      expect(layout.nameEllipsized, isFalse);
      expect(layout.nameInFraunces, isTrue);
      await save('393_$name.png', image, tester);
      cells.add(BoardCell('$name · 393×852', image));
    }
    final library = issueOf([
      LibraryMagazineCover(
        songCount: 2418,
        artistCount: 312,
        releaseCount: 268,
        newestRelease: albumSubject(CoverArt.albumCharcoal),
      ),
    ]);
    final (libraryImage, _) = await render(tester, '393 library', library);
    await save('393_library.png', libraryImage, tester);
    cells.add(BoardCell('library · 393×852', libraryImage));

    final welcome = issueOf([const WelcomeMagazineCover()]);
    final (welcomeImage, _) = await render(tester, '393 welcome', welcome);
    await save('393_welcome.png', welcomeImage, tester);
    cells.add(BoardCell('welcome · 393×852', welcomeImage));

    await board(
      tester,
      'P01_covers_393.png',
      'Implemented covers at 393×852 (Fraunces, adaptive masthead) · '
          'illustrative fixture and stand-in artwork',
      [cells],
    );
  });

  testWidgets('device refinement: the covers at the in-page size', (
    tester,
  ) async {
    art = await _paintArtwork(tester);
    final main = issueOf([
      artistCover(CoverArt.artistFaceHigh, name: 'Mira Vale'),
      songCover(
        CoverArt.songNeon,
        title: 'Paper Satellites [Leak This Edition]',
      ),
      albumCover(CoverArt.albumCharcoal),
    ]);
    final rows = <List<BoardCell>>[];
    for (final device in [_inPage, _inPageNarrow, _inPageText]) {
      final cells = <BoardCell>[];
      for (final (i, name) in ['artist', 'song', 'album'].indexed) {
        final (image, layout) = await render(
          tester,
          '${device.label} $name ($_stage)',
          main,
          page: i,
          device: device,
        );
        expect(layout.nameEllipsized, isFalse);
        cells.add(BoardCell('$name · ${device.label}', image));
      }
      // A bright, busy album: the backdrop must stay restrained.
      final (bright, _) = await render(
        tester,
        '${device.label} bright album ($_stage)',
        issueOf([albumCover(CoverArt.busy, title: 'Kaleidoscope')]),
        device: device,
      );
      cells.add(BoardCell('bright album · ${device.label}', bright));
      rows.add(cells);
    }
    await board(
      tester,
      'R01_device_covers_$_stage.png',
      'Covers at the S26 in-page size · $_stage · stand-in artwork, '
          'fixture names',
      rows,
      cellHeight: 760,
    );
  });

  testWidgets('narrow phones, long names and large text', (tester) async {
    art = await _paintArtwork(tester);
    final long = issueOf([
      artistCover(
        CoverArt.artistNight,
        name: 'The Velvet Cartographers & Friends',
      ),
      songCover(
        CoverArt.songNeon,
        title: 'Everything I Never Said Out Loud (Acoustic Version)',
      ),
      albumCover(
        CoverArt.albumCharcoal,
        title: 'Live at the Örebro Konserthus',
      ),
    ]);
    final narrowCells = <BoardCell>[];
    for (final (i, name) in ['artist', 'song', 'album'].indexed) {
      final (image, layout) = await render(
        tester,
        '320 long $name',
        long,
        page: i,
        device: _narrow,
      );
      expect(layout.nameEllipsized, isFalse, reason: '320 long $name');
      expect(layout.leftSideLine || layout.rightSideLine, isFalse);
      await save('320_long_$name.png', image, tester);
      narrowCells.add(BoardCell('$name · 320×693 · long name', image));
    }
    final main = issueOf([
      artistCover(CoverArt.artistNight),
      songCover(CoverArt.songNeon),
      albumCover(CoverArt.albumCharcoal),
    ]);
    final largeCells = <BoardCell>[];
    for (final (i, name) in ['artist', 'song', 'album'].indexed) {
      final (image, layout) = await render(
        tester,
        'text 2.0 $name',
        main,
        page: i,
        device: _largeText,
      );
      expect(layout.stacked, isTrue, reason: 'text 2.0 $name');
      await save('text2_$name.png', image, tester);
      largeCells.add(BoardCell('$name · text size 2.0', image));
    }
    await board(
      tester,
      'P02_narrow_and_large_text.png',
      'Approved small-screen fixes: 320 dp with long names (top) and text '
          'size 2.0 (bottom)',
      [narrowCells, largeCells],
    );
  });

  testWidgets('difficult artwork, fallbacks and variants', (tester) async {
    art = await _paintArtwork(tester);
    final cells = <BoardCell>[];

    final (bright, brightLayout) = await render(
      tester,
      'bright artist',
      issueOf([artistCover(CoverArt.bright)]),
    );
    expect(brightLayout.masthead, MastheadTreatment.overlaid);
    expect(brightLayout.leftSideLine || brightLayout.rightSideLine, isFalse);
    cells.add(BoardCell('near-white artwork · overlaid masthead', bright));

    final (busy, busyLayout) = await render(
      tester,
      'busy song',
      issueOf([songCover(CoverArt.busy)]),
    );
    expect(busyLayout.masthead, MastheadTreatment.overlaid);
    expect(busyLayout.leftSideLine || busyLayout.rightSideLine, isFalse);
    cells.add(BoardCell('busy artwork · overlaid masthead', busy));

    final (noArt, noArtLayout) = await render(
      tester,
      'no artwork artist',
      issueOf([artistCover(CoverArt.none)]),
    );
    expect(noArtLayout.masthead, MastheadTreatment.overlaid);
    cells.add(BoardCell('no artwork · artwork-safe field', noArt));

    final (lastMonth, _) = await render(
      tester,
      'last month song',
      issueOf([songCover(CoverArt.songNeon, month: _november)]),
    );
    cells.add(BoardCell('last month (fallback) · song', lastMonth));

    final (ep, _) = await render(
      tester,
      'EP album',
      issueOf([
        albumCover(
          CoverArt.albumCharcoal,
          title: 'Afterlight',
          format: ReleaseFormat.ep,
        ),
      ]),
    );
    cells.add(BoardCell('EP (verified format)', ep));

    final (cyrillic, cyrillicLayout) = await render(
      tester,
      'name Fraunces cannot draw',
      issueOf([artistCover(CoverArt.artistNight, name: 'Алина Морозова')]),
    );
    expect(cyrillicLayout.nameInFraunces, isFalse);
    cells.add(BoardCell('name in the fallback font (whole name)', cyrillic));

    final (libraryNoArt, _) = await render(
      tester,
      'library without artwork',
      issueOf([
        const LibraryMagazineCover(
          songCount: 1,
          artistCount: 1,
          releaseCount: 1,
        ),
      ]),
    );
    cells.add(BoardCell('library · no artwork', libraryNoArt));

    await board(
      tester,
      'P03_difficult_art_and_variants.png',
      'Adaptive masthead on difficult artwork, the artwork-safe field, and '
          'variants (last month, EP, fallback font, library)',
      [cells.sublist(0, 4), cells.sublist(4)],
    );
  });

  // ------------------------------------------------ cover revision (12-05)
  //
  // The Song and Album revisions under comparison, after the S26 Ultra
  // screenshots of preview 2: each variant drawn through the real pager at
  // the in-page size, with the same copy. The approved layout is the first
  // column. Nothing here changes what production draws.

  const s26 = _Device('S26 384×504', Size(384, 504), 2.8125);
  const s26Text = _Device('S26 · text 2.0', Size(384, 504), 2.8125, 2.0);
  const narrow420 = _Device('320×420', Size(320, 420), 2.0);

  Future<ui.Image> revised(
    WidgetTester tester,
    String caption,
    MagazineIssueSnapshot issue,
    CoverRevision? revision, {
    _Device device = s26,
  }) async {
    MagazineCoverView.debugRevision = revision;
    addTearDown(() => MagazineCoverView.debugRevision = null);
    final (image, layout) = await render(
      tester,
      caption,
      issue,
      device: device,
    );
    expect(layout.nameEllipsized, isFalse, reason: caption);
    MagazineCoverView.debugRevision = null;
    final file = caption
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    await save('revision/$file.png', image, tester);
    return image;
  }

  const compactCover = CoverRevision(compact: true);
  const songVariants = <(String, CoverRevision?)>[
    ('S0 approved (cover)', null),
    ('S1 cover, tighter text', compactCover),
    (
      'S2 contain',
      CoverRevision(songFit: SongArtworkFit.contain, compact: true),
    ),
    (
      'S3 contain over blur',
      CoverRevision(songFit: SongArtworkFit.containOverBackdrop, compact: true),
    ),
    (
      'S4 limited crop ≤20 %',
      CoverRevision(songFit: SongArtworkFit.limitedCrop, compact: true),
    ),
  ];

  testWidgets('cover revision: Song framing comparison', (tester) async {
    art = await _paintArtwork(tester);
    final cases = <(String, CoverArt, String, _Device)>[
      (
        'medium title',
        CoverArt.figureFull,
        'Paper Satellites [Leak This Edition]',
        s26,
      ),
      ('short title', CoverArt.figureFull, 'Glass Hour', s26),
      (
        'long title',
        CoverArt.songNeon,
        'Everything I Never Said Out Loud (Acoustic Version)',
        s26,
      ),
      ('bright artwork', CoverArt.bright, 'Paper Satellites', s26),
      (
        'type at the edges',
        CoverArt.edgeType,
        'Paper Satellites [Leak This Edition]',
        s26,
      ),
      (
        '320 dp',
        CoverArt.figureFull,
        'Paper Satellites [Leak This Edition]',
        narrow420,
      ),
      (
        'text 2.0',
        CoverArt.figureFull,
        'Paper Satellites [Leak This Edition]',
        s26Text,
      ),
    ];
    final rows = <List<BoardCell>>[];
    for (final (label, artwork, title, device) in cases) {
      final issue = issueOf([songCover(artwork, title: title)]);
      rows.add([
        for (final (name, revision) in songVariants)
          BoardCell(
            '$name · $label',
            await revised(
              tester,
              '$name $label',
              issue,
              revision,
              device: device,
            ),
          ),
      ]);
    }
    await board(
      tester,
      'C01_song_framing_comparison.png',
      'Song cover · framing comparison at the S26 in-page size (384×504) · '
          'stand-in artwork, fixture names',
      rows,
      cellHeight: 760,
    );
  });

  const albumVariants = <(String, CoverRevision?)>[
    ('A0 approved', null),
    (
      'A1 larger square, tighter text',
      CoverRevision(compact: true, albumArtLed: true),
    ),
    (
      'A2 A1 + integrated blur',
      CoverRevision(
        compact: true,
        albumArtLed: true,
        albumBlend: AlbumArtworkBlend.integrated,
      ),
    ),
    (
      'A3 A2 + feathered edge',
      CoverRevision(
        compact: true,
        albumArtLed: true,
        albumBlend: AlbumArtworkBlend.feathered,
      ),
    ),
    (
      'A4 A2, square 54 %',
      CoverRevision(
        compact: true,
        albumArtLed: true,
        albumArtShare: 0.54,
        albumBlend: AlbumArtworkBlend.integrated,
      ),
    ),
  ];

  testWidgets('cover revision: Album size and blending comparison', (
    tester,
  ) async {
    art = await _paintArtwork(tester);
    final cases = <(String, CoverArt, String, _Device)>[
      ('two-line title', CoverArt.figureSmall, 'So Close To Morning', s26),
      ('short title', CoverArt.albumCharcoal, 'Nightglass', s26),
      (
        'long title',
        CoverArt.albumCharcoal,
        'Live at the Örebro Konserthus',
        s26,
      ),
      ('busy artwork', CoverArt.busy, 'Kaleidoscope', s26),
      ('type at the edges', CoverArt.edgeType, 'Northern Atlas', s26),
      ('320 dp', CoverArt.figureSmall, 'So Close To Morning', narrow420),
      ('text 2.0', CoverArt.figureSmall, 'So Close To Morning', s26Text),
    ];
    final rows = <List<BoardCell>>[];
    for (final (label, artwork, title, device) in cases) {
      final issue = issueOf([albumCover(artwork, title: title)]);
      rows.add([
        for (final (name, revision) in albumVariants)
          BoardCell(
            '$name · $label',
            await revised(
              tester,
              '$name $label',
              issue,
              revision,
              device: device,
            ),
          ),
      ]);
    }
    await board(
      tester,
      'C02_album_size_and_blend_comparison.png',
      'Album cover · size and blending comparison at the S26 in-page size '
          '(384×504) · stand-in artwork, fixture names',
      rows,
      cellHeight: 760,
    );
  });
}
