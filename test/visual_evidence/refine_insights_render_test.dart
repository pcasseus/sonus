// Render evidence for the Insights (Sonus Pulse) editorial presentation,
// as finalised (EXPR-1.5-REFINEMENT, owner-approved direction 2026-12-09):
// standalone artwork in the ranking rails, circular artist portraits, the
// rank on the artwork, no section containers; at large text the artwork
// keeps its size and only the words widen. Real page, fixture listening
// (pulse_rails_fixtures), long real-style titles. The owner's phone: Y2K
// Replay with Editorial typography, drawn in real faces
// (deviceFaithfulTheme).
//
// Artwork: with --dart-define=SONUS_EVIDENCE_ART=<folder> the local cover
// and portrait files there (never copied into the repo); without it, the
// generated baseline art. Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden, and asserts
// only that nothing overflows.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period_data.dart';
import 'package:sonus_next/features/analytics/application/services/pulse/pulse_entity_directory.dart';
import 'package:sonus_next/features/analytics/presentation/controllers/pulse_insights_controller.dart';
import 'package:sonus_next/features/analytics/presentation/pages/pulse_insights_page.dart';

import '../features/analytics/presentation/support/pulse_rails_fixtures.dart';
import '../support/bundled_fonts.dart';
import '../support/device_faithful_theme.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _art = String.fromEnvironment('SONUS_EVIDENCE_ART');

/// Release slots r1..r6: (title, local cover file).
const List<(String, String)> _releases = [
  ('Locket', 'album_locket'),
  ('So Close To What (Deluxe)', 'album_so_close_to_what_deluxe'),
  ('Housewife', 'album_housewife'),
  ('U Me My Ego', 'album_u_me_my_ego'),
  ('Life Support', 'album_life_support'),
  ('Cowboy Carter', 'album_cowboy_carter'),
];

/// Artist slots a1..a6: (name, local portrait file or null for initials).
const List<(String, String?)> _artists = [
  ('Madison Beer', 'artist_madison_portrait'),
  ('Tate McRae', 'artist_tate_portrait'),
  ('Chxrry', 'artist_chxrry_portrait'),
  ('Cardi B', 'artist_cardib_portrait'),
  ('Kai Reverie', null),
  ('Nova Ashby', null),
];

/// Long real-style titles, to show the clamp (two lines, three from 1.3x)
/// and its ellipsis.
const Map<String, String> _trackTitles = {
  't2': 'Everything I Never Said on the Last Train Home (Acoustic Version)',
  't3': 'Overpass at Dawn (Extended Midnight Version)',
};

/// Long artist lists on some tracks.
const Map<String, String> _trackArtists = {
  't2': 'Tate McRae Ft. Chxrry, Cardi B & Madison Beer',
  't5': 'Cardi B Ft. Tate McRae',
};

String? _local(String? name) {
  if (_art.isEmpty || name == null) return null;
  final file = File('$_art/$name.png');
  return file.existsSync() ? file.path : null;
}

/// The rails fixture's ids and rankings, with fixture names that match the
/// covers. (Names are fixture labels: the artist-to-release pairing follows
/// the fixture's listening, not the real discographies.)
class _Directory implements PulseDirectoryLoader {
  _Directory(this.generated);

  final BaselineArtworkFiles generated;

  String? _cover(int i) => _art.isEmpty
      ? generated.coverFor(i)
      : _local(_releases[i % _releases.length].$2);

  String? _portrait(int i) => _art.isEmpty
      ? generated.portraitFor(i)
      : _local(_artists[i % _artists.length].$2);

  @override
  Future<PulseEntityDirectory> load(PulsePeriodData data) async {
    final releaseIds = railsReleases.keys.toList();
    final artistIds = railsArtists.keys.toList();
    String artist(String id) => _artists[artistIds.indexOf(id)].$1;
    String release(String id) => _releases[releaseIds.indexOf(id)].$1;
    return PulseEntityDirectory({
      for (final t in railsTracks)
        (PulseEntityKind.track, t.id): PulseEntityInfo(
          kind: PulseEntityKind.track,
          id: t.id,
          title: _trackTitles[t.id] ?? t.title,
          subtitle: _trackArtists[t.id] ?? artist(t.artist),
          artworkPath: _cover(releaseIds.indexOf(t.release)),
          status: PulseEntityStatus.current,
          artistId: t.artist,
          albumId: t.release,
        ),
      for (final id in artistIds)
        (PulseEntityKind.artist, id): PulseEntityInfo(
          kind: PulseEntityKind.artist,
          id: id,
          title: artist(id),
          subtitle: '',
          artworkPath: _portrait(artistIds.indexOf(id)),
          status: PulseEntityStatus.current,
          artistId: id,
        ),
      for (final MapEntry(key: id, value: r) in railsReleases.entries)
        (PulseEntityKind.release, id): PulseEntityInfo(
          kind: PulseEntityKind.release,
          id: id,
          title: release(id),
          subtitle: [artist(r.$2), ?r.$3].join(' · '),
          artworkPath: _cover(releaseIds.indexOf(id)),
          status: PulseEntityStatus.current,
          artistId: r.$2,
          albumId: id,
        ),
    });
  }
}

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// Artwork decodes outside the fake clock.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle();
}

/// The owner's phone: Y2K Replay with Editorial typography.
const SonusAppearanceSpec _y2k = SonusAppearanceSpec(
  themeId: SonusThemeId.y2kReplay,
  typography: SonusTypographyPreset.editorial,
);

Future<PulseInsightsController> _pump(
  WidgetTester tester, {
  SonusAppearanceSpec spec = _y2k,
  double textScale = 1,
}) async {
  final controller = PulseInsightsController(
    loader: RailsPulseLoader(),
    directory: _Directory(BaselineArtworkFiles.ensure()),
    nowLocal: () => railsNow,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: deviceFaithfulTheme(spec),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          highContrast: spec.highContrast,
          disableAnimations: spec.reduceMotion,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: SafeArea(
          child: ChangeNotifierProvider<PulseInsightsController?>.value(
            value: controller,
            child: PulseInsightsPage(nowLocal: () => railsNow),
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(controller.initialize);
  await _settle(tester);
  return controller;
}

final Finder _pageScroll = find
    .descendant(
      of: find.byKey(const ValueKey('pulse-page')),
      matching: find.byType(Scrollable),
    )
    .first;

/// Scrolls the ranking titled [title] to just under the top of the screen.
Future<void> _scrollToCard(WidgetTester tester, String title) async {
  final kind = switch (title) {
    'Top artists' => 'artist',
    'Top tracks' => 'track',
    _ => 'release',
  };
  final card = find.byKey(ValueKey('pulse-card-$kind'));
  final heading = find.descendant(of: card, matching: find.text(title));
  await tester.scrollUntilVisible(card, 300, scrollable: _pageScroll);
  await tester.scrollUntilVisible(heading, 300, scrollable: _pageScroll);
  await tester.pumpAndSettle();
  await tester.runAsync(
    () => Scrollable.ensureVisible(
      tester.element(heading),
      alignment: 0.0,
      duration: Duration.zero,
    ),
  );
  await tester.drag(_pageScroll, const Offset(0, 30));
  await _settle(tester);
}

Future<void> _rankings(WidgetTester tester, String tag) async {
  await _scrollToCard(tester, 'Top artists');
  await _shot(tester, '${tag}_2_artists');
  await _scrollToCard(tester, 'Top tracks');
  await _shot(tester, '${tag}_3_tracks');
  await _scrollToCard(tester, 'Top albums & EPs');
  await _shot(tester, '${tag}_4_albums');
}

/// The whole page, a screen at a time (an eighth of a screen overlaps).
Future<void> _scrollSequence(WidgetTester tester, String tag) async {
  final position = tester.state<ScrollableState>(_pageScroll).position;
  final step = position.viewportDimension * 0.875;
  var i = 0;
  var offset = 0.0;
  while (true) {
    position.jumpTo(offset.clamp(0.0, position.maxScrollExtent));
    await _settle(tester);
    await _shot(tester, '${tag}_scroll${(i + 1).toString().padLeft(2, '0')}');
    if (offset >= position.maxScrollExtent || i >= 15) break;
    offset += step;
    i++;
  }
}

String _scaleTag(double scale) =>
    scale == 1.3 ? '1.3' : scale.toStringAsFixed(0);

void main() {
  setUpAll(() async {
    await loadRealRoboto();
    await loadBundledSonusFonts();
  });

  const devices = [
    ('s26', s26UltraSize, s26UltraRatio),
    ('w360', Size(360, 780), 3.0),
    ('w320', Size(320, 700), 3.0),
  ];

  for (final (device, size, ratio) in devices) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('final: rankings, $device, text $scale', (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await _pump(tester, textScale: scale);
        await _rankings(tester, 'final_${device}_text${_scaleTag(scale)}');
      });
    }
  }

  for (final scale in const [1.0, 2.0]) {
    testWidgets('final: rankings, high contrast, s26, text $scale', (
      tester,
    ) async {
      setDevice(tester);
      await _pump(
        tester,
        spec: const SonusAppearanceSpec(
          themeId: SonusThemeId.y2kReplay,
          typography: SonusTypographyPreset.editorial,
          highContrast: true,
        ),
        textScale: scale,
      );
      await _rankings(tester, 'final_s26_hc_text${_scaleTag(scale)}');
    });
  }

  for (final (tag, spec) in const [
    ('y2k', _y2k),
    ('dusk', SonusAppearanceSpec(themeId: SonusThemeId.dusk)),
  ]) {
    testWidgets('final: artwork tint, $tag, an item open', (tester) async {
      setDevice(tester);
      await _pump(tester, spec: spec);
      await _scrollToCard(tester, 'Top artists');
      await tester.tap(find.byKey(const ValueKey('pulse-row-artist-a1')));
      await _settle(tester);
      await _shot(tester, 'final_s26_${tag}_tint_artist_open');
      await _scrollToCard(tester, 'Top tracks');
      await tester.tap(find.byKey(const ValueKey('pulse-row-track-t3')));
      await _settle(tester);
      await _scrollToCard(tester, 'Top tracks');
      await _shot(tester, 'final_s26_${tag}_tint_track_open');
    });
  }

  testWidgets('final: Minutes ranking and Top 10', (tester) async {
    setDevice(tester);
    await _pump(tester);
    await _scrollToCard(tester, 'Top tracks');
    await tester.tap(find.byKey(const ValueKey('pulse-metric-track')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Minutes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pulse-top-track-10')));
    await _settle(tester);
    await _shot(tester, 'final_s26_tracks_minutes_top10');
  });

  testWidgets('final: keyboard focus on a tile', (tester) async {
    setDevice(tester);
    await _pump(tester);
    await _scrollToCard(tester, 'Top tracks');
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    final tile = find.byKey(const ValueKey('pulse-row-track-t2'));
    Focus.of(
      tester.element(
        find.descendant(of: tile, matching: find.byType(Column)).first,
      ),
    ).requestFocus();
    await _settle(tester);
    await _shot(tester, 'final_s26_tracks_keyboard_focus');
  });

  for (final (tag, spec, scale) in const [
    ('s26_text1', _y2k, 1.0),
    ('s26_text1.3', _y2k, 1.3),
    ('s26_text2', _y2k, 2.0),
    (
      's26_hc',
      SonusAppearanceSpec(
        themeId: SonusThemeId.y2kReplay,
        typography: SonusTypographyPreset.editorial,
        highContrast: true,
      ),
      1.0,
    ),
  ]) {
    testWidgets('final: year page, scroll sequence, $tag', (tester) async {
      setDevice(tester);
      await _pump(tester, spec: spec, textScale: scale);
      await tester.tap(find.text('Year'));
      await _settle(tester);
      await _scrollSequence(tester, 'final_year_$tag');
    });
  }

  for (final (device, size, ratio) in devices.take(2)) {
    testWidgets('final: month page, scroll sequence, $device', (tester) async {
      setDevice(tester, size: size, ratio: ratio);
      await _pump(tester);
      await _scrollSequence(tester, 'final_month_${device}_text1');
    });
  }
}
