// Render evidence for the 2026-12-09 dock refinement (labels and
// proportions): today's seven-destination dock (ShellChrome
// .sevenSelectedLabel, the default) beside two opt-in candidates,
// 1 = ShellChrome.sevenCompactLabels (every destination labelled) and
// 2 = ShellChrome.sevenRefinedSelectedLabel (selected label only, slimmer,
// equal slots). Real shell, playback host, dock and mini-player; Home is
// the real Homecoming page, the other destinations plain stand-ins (the
// dock is the subject).
//
// The mini-player's cover is a real album cover read from
// --dart-define=SONUS_EVIDENCE_ART=<folder> (local only, never committed):
// album_locket (light) and album_life_support (near black). Without the
// define, generated baseline art stands in. The theme is the owner's phone's,
// Y2K Replay with Editorial typography (SONUS_EVIDENCE_THEME=default renders
// the app's default theme instead).
//
// Writes PNGs and refine_dock_metrics.jsonl only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden, and it asserts
// only that nothing throws or overflows.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_artwork_palette.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_typography.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/presentation/controllers/lyrics_controller.dart';
import 'package:sonus_next/features/player/presentation/controllers/playback_state_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/pages/app_shell_page.dart';
import 'package:sonus_next/features/shell/presentation/widgets/playback_host.dart';
import 'package:sonus_next/features/shell/presentation/widgets/shell_top_inset.dart';

import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/homecoming/support/homecoming_playback_fakes.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');
const String _art = String.fromEnvironment('SONUS_EVIDENCE_ART');

/// The appearance rendered: the owner's phone (Y2K Replay with Editorial
/// typography) unless --dart-define=SONUS_EVIDENCE_THEME=default asks for
/// the app's default theme.
const String _theme = String.fromEnvironment('SONUS_EVIDENCE_THEME');

SonusAppearanceSpec _spec({required bool highContrast}) => _theme == 'default'
    ? SonusAppearanceSpec(highContrast: highContrast)
    : SonusAppearanceSpec(
        themeId: SonusThemeId.y2kReplay,
        typography: SonusTypographyPreset.editorial,
        highContrast: highContrast,
      );

const Map<String, ShellChrome> _chromes = {
  'before': ShellChrome.sevenSelectedLabel,
  'opt1': ShellChrome.sevenCompactLabels,
  'opt2': ShellChrome.sevenRefinedSelectedLabel,
};

/// (name, logical size, device pixel ratio).
const Map<String, (Size, double)> _devices = {
  's26': (s26UltraSize, s26UltraRatio),
  'w360': (Size(360, 780), 3),
  'w320': (Size(320, 700), 3),
};

/// The mini-player's cover: a light one and a near-black one.
String _cover(String name) {
  if (_art.isNotEmpty) {
    final file = switch (name) {
      'light' => 'album_locket',
      _ => 'album_life_support',
    };
    return '$_art/$file.png';
  }
  final art = BaselineArtworkFiles.ensure();
  return art.path(
    name == 'light' ? BaselineArtwork.warmCover : BaselineArtwork.coolCover,
  );
}

/// A stand-in page: the theme background and a heading.
class _StandIn extends StatelessWidget {
  const _StandIn(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        children: [
          Text(title, style: theme.textTheme.headlineMedium),
          const SizedBox(height: 16),
          for (var i = 1; i <= 12; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text('$i')),
              title: Text('Stand-in row $i'),
            ),
        ],
      ),
    );
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required ShellChrome chrome,
  required String device,
  required String cover,
  double textScale = 1,
  bool highContrast = false,
}) async {
  final art = BaselineArtworkFiles.ensure();
  final library = BaselineLibrary(art);
  final (size, ratio) = _devices[device]!;
  setDevice(tester, size: size, ratio: ratio);
  final coverPath = _cover(cover);
  await tester.runAsync(() async {
    for (final path in {...art.allPaths, coverPath}) {
      await SonusArtworkPalette.shared.colorsFor(
        path,
        brightness: Brightness.dark,
      );
    }
  });
  final track = PlaybackTrack(
    songId: 'song-0',
    title: cover == 'light' ? 'Glass Horizon' : 'Night Bus',
    artistId: library.artists[0].artistId,
    artistName: library.artists[0].name,
    albumId: library.albums[0].albumId,
    albumTitle: library.albums[0].title,
    filePath: 'C:/Music/song-0.mp3',
    duration: const Duration(minutes: 3, seconds: 30),
    artworkPath: coverPath,
  );
  final engine = FixtureEngine(track);
  final coordinator = PlaybackCoordinator(engine: engine);
  final playback = PlaybackStateController(coordinator: coordinator);
  addTearDown(engine.dispose);

  final sources = HomePageSources()
    ..issue = issueOf([
      artistCover(artworkPath: art.path(BaselineArtwork.warmPortrait)),
      songCover(artworkPath: art.path(BaselineArtwork.coolCover)),
      albumCover(artworkPath: art.path(BaselineArtwork.neutralCover)),
    ]);
  final home = sources.controller();
  addTearDown(home.dispose);
  await tester.runAsync(home.load);

  final navigatorKey = GlobalKey<NavigatorState>();
  final routes = PlaybackHostRouteObserver();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<PlaybackCoordinator>.value(value: coordinator),
        ChangeNotifierProvider<PlaybackStateController>.value(value: playback),
        ChangeNotifierProvider<LyricsController?>.value(value: null),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: baselineTheme(_spec(highContrast: highContrast)),
        themeAnimationDuration: Duration.zero,
        navigatorKey: navigatorKey,
        navigatorObservers: [routes],
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: PlaybackHost(
            navigatorKey: navigatorKey,
            routes: routes,
            child: navigator!,
          ),
        ),
        home: AppShellPage(
          chrome: chrome,
          homeFullBleed: true,
          pageBuilder: (destination) => switch (destination) {
            AppDestination.home =>
              ChangeNotifierProvider<HomecomingController?>.value(
                value: home,
                child: HomecomingPage(
                  actions: RecordingActions(),
                  now: () => DateTime.utc(2026, 12, 4, 21),
                  toLocal: (instant) => instant.toUtc(),
                ),
              ),
            _ => _StandIn(destination.label),
          },
        ),
      ),
    ),
  );
  await settleArtwork(tester);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await settleArtwork(tester);
}

Future<void> _go(WidgetTester tester, AppDestination destination) async {
  final entry = byKey('dock-destination-${destination.name}');
  if (byKey('dock-seven-scroll').evaluate().isNotEmpty) {
    await Scrollable.ensureVisible(tester.element(entry), alignment: 0.5);
    await _settle(tester);
  }
  await tester.tap(entry);
  await _settle(tester);
}

Future<void> _shot(
  WidgetTester tester,
  String name,
  AppDestination selected,
) async {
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
  _measure(tester, name, selected);
}

/// The dock's measurements for one shot, appended to
/// refine_dock_metrics.jsonl: the dock, the mini-player and the navigation
/// row heights (dp), every entry's target, which labels show, and whether
/// any label runs outside the dock.
void _measure(WidgetTester tester, String name, AppDestination selected) {
  Map<String, double> rect(Rect r) => {
    'l': r.left,
    't': r.top,
    'w': r.width,
    'h': r.height,
  };
  final view = tester.view;
  final dock = tester.getRect(byKey('shell-dock-surface'));
  final nav = tester.getRect(byKey('shell-dock-navigation').first);
  final bar = tester.getRect(byKey('playback-host-bar'));
  final entries = <String, Map<String, double>>{};
  final labels = <String, Map<String, double>>{};
  var labelOutside = false;
  for (final d in AppDestination.values) {
    final f = byKey('dock-destination-${d.name}');
    if (f.evaluate().isNotEmpty) entries[d.name] = rect(tester.getRect(f));
    final l = byKey('dock-destination-${d.name}-label');
    if (l.evaluate().isNotEmpty) {
      final r = tester.getRect(l);
      labels[d.name] = rect(r);
      if (r.left < dock.left || r.right > dock.right || r.bottom > dock.bottom) {
        labelOutside = true;
      }
    }
  }
  final targets = entries.values;
  final record = {
    'name': name,
    'screen': {
      'w': view.physicalSize.width / view.devicePixelRatio,
      'h': view.physicalSize.height / view.devicePixelRatio,
      'ratio': view.devicePixelRatio,
    },
    'selected': selected.name,
    'dock': rect(dock),
    'dock_h': dock.height,
    'mini_h': bar.height,
    'nav_h': nav.height,
    'nav_visible_w': dock.width,
    'nav_row_w': nav.width,
    'scrolls': byKey('dock-seven-scroll').evaluate().isNotEmpty,
    'min_target_w': targets.map((r) => r['w']!).reduce((a, b) => a < b ? a : b),
    'min_target_h': targets.map((r) => r['h']!).reduce((a, b) => a < b ? a : b),
    'labels_shown': labels.keys.toList(),
    'label_outside_dock': labelOutside,
    'entries': entries,
    'labels': labels,
  };
  File('$_out/refine_dock_metrics.jsonl')
    ..createSync(recursive: true)
    ..writeAsStringSync('${jsonEncode(record)}\n', mode: FileMode.append);
}

/// Shift+Tab round the page into the dock until [target]'s tab has focus.
Future<void> _focus(WidgetTester tester, AppDestination target) async {
  final tab = byKey('dock-destination-${target.name}');
  var focused = false;
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
  for (var i = 0; i < 40 && !focused; i++) {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final context = FocusManager.instance.primaryFocus?.context;
    final element = tab.evaluate().single;
    context?.visitAncestorElements((e) {
      if (e == element) focused = true;
      return !focused;
    });
  }
  expect(focused, isTrue, reason: 'Shift+Tab reaches the ${target.name} tab');
  await _settle(tester);
}

String _scaleName(double scale) => 'text${(scale * 100).round()}';

void main() {
  // The full matrix with the light cover (and 1.15x on the S26 and at
  // 360 dp); the dark cover at every text size on the S26 and at 1.0x on
  // the narrow phones.
  final scenes = <(String, String, double)>[
    for (final device in _devices.keys)
      for (final scale in const [1.0, 1.3, 2.0]) ('light', device, scale),
    // Android's 1.15x step: where candidate 1 stops labelling every entry.
    ('light', 's26', 1.15),
    ('light', 'w360', 1.15),
    for (final scale in const [1.0, 1.3, 2.0]) ('dark', 's26', scale),
    ('dark', 'w360', 1.0),
    ('dark', 'w320', 1.0),
  ];

  for (final MapEntry(key: candidate, value: chrome) in _chromes.entries) {
    for (final (cover, device, scale) in scenes) {
      final scene = '${device}_${_scaleName(scale)}_$cover';
      testWidgets('dock $candidate $scene', (tester) async {
        await _pump(
          tester,
          chrome: chrome,
          device: device,
          cover: cover,
          textScale: scale,
        );
        final full = device == 's26' && scale == 1.0 && cover == 'light';
        final destinations = [
          if (full) AppDestination.home,
          AppDestination.hot100,
          if (full) AppDestination.library,
          AppDestination.settings,
        ];
        for (final destination in destinations) {
          if (destination != AppDestination.home) {
            await _go(tester, destination);
          }
          await _shot(
            tester,
            '${scene}__${destination.name}__$candidate',
            destination,
          );
        }
      });
    }

    // High Contrast.
    for (final (device, scale) in const [
      ('s26', 1.0),
      ('s26', 2.0),
      ('w360', 1.3),
    ]) {
      final scene = '${device}_${_scaleName(scale)}_hc_dark';
      testWidgets('dock $candidate $scene', (tester) async {
        await _pump(
          tester,
          chrome: chrome,
          device: device,
          cover: 'dark',
          textScale: scale,
          highContrast: true,
        );
        for (final destination in const [
          AppDestination.hot100,
          AppDestination.settings,
        ]) {
          await _go(tester, destination);
          await _shot(
            tester,
            '${scene}__${destination.name}__$candidate',
            destination,
          );
        }
      });
    }

    // Keyboard focus: Library's tab focused with Sonus 100 selected, and the
    // selected tab itself focused.
    for (final (device, scale, highContrast, target) in const [
      ('s26', 1.0, false, AppDestination.library),
      ('s26', 1.0, true, AppDestination.library),
      ('s26', 2.0, false, AppDestination.library),
      ('w360', 1.0, false, AppDestination.library),
      ('w320', 1.0, false, AppDestination.library),
      ('s26', 1.0, false, AppDestination.hot100),
    ]) {
      final scene =
          '${device}_${_scaleName(scale)}${highContrast ? '_hc' : ''}_light';
      testWidgets('dock $candidate focus $scene ${target.name}', (
        tester,
      ) async {
        await _pump(
          tester,
          chrome: chrome,
          device: device,
          cover: 'light',
          textScale: scale,
          highContrast: highContrast,
        );
        await _go(tester, AppDestination.hot100);
        await _focus(tester, target);
        await _shot(
          tester,
          'focus_${scene}__${target.name}__$candidate',
          AppDestination.hot100,
        );
      });
    }
  }
}
