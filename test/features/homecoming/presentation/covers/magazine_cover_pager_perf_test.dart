// Performance regressions for the cover pager (App Update 1.4 Homecoming,
// perf pass B, 2026-12-05): a turn must not rebuild the covers, and the
// covers either side of the one shown are decoded and measured before they
// slide in.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/cover_artwork_analysis.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_pager.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_cover_copy.dart';

import '../../support/homecoming_cover_fixtures.dart';

Widget _app(
  MagazineIssueSnapshot issue, {
  bool active = true,
  VoidCallback? onImportMusic,
  VoidCallback? onShuffleLibrary,
  CoverArtworkInsights? insights,
}) => MaterialApp(
  theme: ThemeData(brightness: Brightness.dark),
  home: Scaffold(
    body: MagazineCoverPager(
      issue: issue,
      active: active,
      insights: insights,
      onImportMusic: onImportMusic,
      onShuffleLibrary: onShuffleLibrary,
    ),
  ),
);

void _phone(WidgetTester tester, {double width = 393}) {
  tester.view.physicalSize = Size(width, 852) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
}

/// Counts cover builds while [body] runs.
Future<int> _coverBuilds(Future<void> Function() body) async {
  var builds = 0;
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is MagazineCoverView) builds++;
  };
  try {
    await body();
  } finally {
    debugOnRebuildDirtyWidget = null;
  }
  return builds;
}

Future<String> _png(Directory dir, String name, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final image = await recorder.endRecording().toImage(96, 96);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final file = File('${dir.path}/$name.png')
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
  return file.path;
}

void main() {
  testWidgets('a turn does not rebuild the covers: only the cover sliding '
      'in is built', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(threeCoverIssue()));
    // At rest the next cover is already built (App Update 1.4 final
    // release), so the turn builds only the cover entering the cache.
    await tester.pumpAndSettle();
    final state = tester.state<MagazineCoverPagerState>(
      find.byType(MagazineCoverPager),
    );
    final builds = await _coverBuilds(() async {
      state.showCover(1);
      await tester.pumpAndSettle();
    });
    // Before: each turn rebuilt (and re-measured) every built cover when
    // the page changed, mid-turn.
    expect(builds, 1, reason: 'only the cover entering the cache is built');
    // A full round later every cover is kept: no turn builds one.
    state.showCover(2);
    await tester.pumpAndSettle();
    final later = await _coverBuilds(() async {
      state.showCover(0);
      await tester.pumpAndSettle();
      state.showCover(1);
      await tester.pumpAndSettle();
    });
    expect(later, 0, reason: 'kept covers are not rebuilt');
  });

  testWidgets('the parent rebuilding the pager (fresh callbacks, active '
      'flipping) does not rebuild the covers, and the covers still call '
      'the newest callbacks', (tester) async {
    _phone(tester);
    final issue = issueOf([
      const LibraryMagazineCover(
        songCount: 2418,
        artistCount: 312,
        releaseCount: 268,
      ),
      artistCover(),
    ]);
    final calls = <String>[];
    await tester.pumpWidget(
      _app(issue, onShuffleLibrary: () => calls.add('first')),
    );
    await tester.pumpAndSettle();
    final builds = await _coverBuilds(() async {
      await tester.pumpWidget(
        _app(issue, active: false, onShuffleLibrary: () => calls.add('old')),
      );
      await tester.pumpWidget(
        _app(issue, onShuffleLibrary: () => calls.add('newest')),
      );
    });
    expect(builds, 0);
    await tester.tap(find.byType(FilledButton));
    expect(calls, ['newest']);

    // A callback appearing or going away does rebuild: the cover's button
    // depends on it.
    final withoutAction = await _coverBuilds(() async {
      await tester.pumpWidget(_app(issue));
    });
    expect(withoutAction, greaterThan(0));
  });

  testWidgets('the newest action runs after a parent rebuild', (tester) async {
    _phone(tester);
    final issue = issueOf([const WelcomeMagazineCover()]);
    final calls = <String>[];
    await tester.pumpWidget(_app(issue, onImportMusic: () => calls.add('a')));
    await tester.pumpWidget(_app(issue, onImportMusic: () => calls.add('b')));
    await tester.tap(find.byType(FilledButton));
    expect(calls, ['b']);
  });

  testWidgets('the covers either side of the one shown are decoded and '
      'measured before a turn brings them in', (tester) async {
    // Wide enough for four indicator labels.
    _phone(tester, width: 480);
    final dir = Directory.systemTemp.createTempSync('sonus_cover_prepare');
    addTearDown(() => dir.deleteSync(recursive: true));
    final paths = (await tester.runAsync(
      () async => [
        await _png(dir, 'artist', const Color(0xFF223344)),
        await _png(dir, 'song', const Color(0xFF884422)),
        await _png(dir, 'album', const Color(0xFF226644)),
        await _png(dir, 'far', const Color(0xFF666666)),
      ],
    ))!;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final insights = CoverArtworkInsights();
    final issue = issueOf([
      artistCover(artworkPath: paths[0]),
      songCover(artworkPath: paths[1]),
      albumCover(artworkPath: paths[2]),
      artistCover(name: 'Far Away', artworkPath: paths[3]),
    ]);
    await tester.pumpWidget(_app(issue, insights: insights));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.runAsync(insights.pending);

    final context = tester.element(find.byType(MagazineCoverPager));
    final size = tester.getSize(find.byType(MagazineCoverPager));
    Future<bool> cached(ImageProvider provider) async {
      final key = await provider.obtainKey(ImageConfiguration.empty);
      return PaintingBinding.instance.imageCache.containsKey(key);
    }

    // Shown: cover 0. Either side: 1 and 3 (the issue wraps). Not cover 2.
    for (final (index, kind, expected) in [
      (1, MagazineCoverKind.song, true),
      (3, MagazineCoverKind.artist, true),
      (2, MagazineCoverKind.album, false),
    ]) {
      final path = paths[index];
      expect(
        await cached(MagazineCoverView.artworkProvider(path, context)),
        expected,
        reason: 'artwork of cover $index',
      );
      expect(
        await cached(MagazineCoverView.backdropProvider(path)),
        expected,
        reason: 'small copy of cover $index',
      );
      final key = CoverArtworkInsights.keyFor(
        path,
        MagazineCoverView.visibleWidthFor(kind, size),
      );
      expect(
        insights.cached(key) != null,
        expected,
        reason: 'measurements of cover $index',
      );
    }
    await tester.pumpWidget(const SizedBox());
  });
}
