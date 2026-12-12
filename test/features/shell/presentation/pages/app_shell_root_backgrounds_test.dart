// EXPR-1.5-REFINEMENT (owner-approved direction, 2026-12-09): each root
// destination's own background reaches up behind the shell's floating
// controls to the screen's top edge, with no strip of the shell's backdrop
// above it and no seam where the page begins, while every page's content
// stays exactly where it was.
//
// Device defect (S26 Ultra, build 20c4247): on Library a full-width purple
// strip (the shell route's backdrop) sat behind the floating controls, with
// a hard edge where the roster's artwork atmosphere began, because the
// shell placed every page, background and all, below the controls.
//
// The real shell, dock, mini-player and the seven real destinations
// (test/support/root_shell_harness.dart) at the S26 Ultra's 384 x 832 dp,
// at text 1.0 and 2.0. The content positions pinned below were measured at
// 20c4247, before the fix (SHELL_GEOMETRY_RECORD=<file> writes them again).
// The Sonus 100 dateline reads the harness clock (Nov 16, 2026), not the
// machine's, so this test passes on any day (EXPR-1.5-FINAL).
// The text-1.0 Home-scrolled, Library and Tracks pins were re-measured when
// the navigation row regained its 52 dp floor, 2 dp taller (EXPR-1.5-FINAL).
// The Playlists pins were re-measured for App Update 1.6's playlist rows:
// the header is unchanged; each row's text now starts beside its sleeve.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/widgets/sonus_artwork_backdrop.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../../../../support/device_layout.dart';
import '../../../../support/root_shell_harness.dart';
import '../../../../visual_baselines/support/baseline_app.dart';

const String _record = String.fromEnvironment('SHELL_GEOMETRY_RECORD');

/// The shell's controls: the status bar (40 dp) and the 52 dp header band.
const double _inset = 92;

/// The roster's layout, by key.
const List<String> _rosterKeys = [
  'artist-roster',
  'roster-find',
  'roster-sort',
  'roster-featured-name',
  'roster-featured-frame',
  'roster-featured-stats',
  'roster-pages',
  'roster-page-indicator',
  'roster-select',
];

String _rect(Rect r) =>
    '${r.left.toStringAsFixed(2)},${r.top.toStringAsFixed(2)},'
    '${r.width.toStringAsFixed(2)}x${r.height.toStringAsFixed(2)}';

/// The first [count] lines of text on screen in [page], top to bottom, with
/// where they are.
List<String> _texts(WidgetTester tester, Finder page, {int count = 6}) {
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  final height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final found = <(Rect, String)>[];
  for (final element
      in find
          .descendant(of: page, matching: find.byType(RichText))
          .evaluate()) {
    final box = element.renderObject! as RenderParagraph;
    if (!box.attached || !box.hasSize || box.size.isEmpty) continue;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    if (rect.left < -0.5 || rect.right > width + 0.5) continue;
    if (rect.bottom <= 0 || rect.top >= height) continue;
    final text = box.text.toPlainText().trim();
    if (text.isEmpty) continue;
    found.add((rect, text));
  }
  found.sort((a, b) {
    final top = a.$1.top.compareTo(b.$1.top);
    return top != 0 ? top : a.$1.left.compareTo(b.$1.left);
  });
  return [
    for (final (rect, text) in found.take(count))
      '${text.length > 24 ? text.substring(0, 24) : text}@${_rect(rect)}',
  ];
}

List<String> _roster(WidgetTester tester) => [
  for (final key in _rosterKeys)
    if (byKey(key).evaluate().isNotEmpty)
      '$key@${_rect(tester.getRect(byKey(key).first))}',
];

/// The whole screen's pixels (RGBA) and its width in pixels.
Future<(ByteData, int)> _pixels(WidgetTester tester) async {
  final element = tester.element(find.byType(MaterialApp));
  return (await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData();
    final width = image.width;
    image.dispose();
    return (bytes!, width);
  }))!;
}

/// How different the screen is just above and just below the top of the
/// page area (the controls' bottom edge, [_inset]): the median over the
/// screen's width of the largest channel difference. A full-width strip
/// with an edge there differs everywhere; one continuous background barely
/// changes over 6 dp.
Future<int> _seam(WidgetTester tester) async {
  final ratio = tester.view.devicePixelRatio;
  final (bytes, width) = await _pixels(tester);
  final above = ((_inset - 3) * ratio).round();
  final below = ((_inset + 3) * ratio).round();
  final differences = <int>[];
  for (var x = 2; x < width - 2; x += 3) {
    var most = 0;
    for (var channel = 0; channel < 3; channel++) {
      final a = bytes.getUint8((above * width + x) * 4 + channel);
      final b = bytes.getUint8((below * width + x) * 4 + channel);
      most = math.max(most, (a - b).abs());
    }
    differences.add(most);
  }
  differences.sort();
  return differences[differences.length ~/ 2];
}

/// Content positions at 20c4247, before the fix; the Home cover's
/// re-pinned for UI polish 2026-12-11 (no boxed kicker, fixed headline,
/// streams and listening time together).
const Map<String, List<String>> _pinned = {
  's26_t10_home_rest': [
    'DECEMBER 2026 ISSUE@19.54,103.73,344.92x15.00',
    'SONUS@19.54,120.68,296.63x59.62',
    'Mira Solenne@19.54,332.60,344.92x92.00',
    'HEADLINER OF THE MONTH@19.54,432.41,344.92x34.00',
    '1,204 streams@19.54,474.23,181.08x18.00',
    '6 hr 12 min listened@19.54,492.23,278.59x18.00',
  ],
  's26_t10_home_scrolled': [
    '1,204 streams@19.54,-10.01,181.08x18.00',
    '6 hr 12 min listened@19.54,7.99,278.59x18.00',
    'Most played: Glass Hour@19.54,25.99,320.38x18.00',
    '󰁓@340.00,69.76,24.00x24.00',
    'TOP ARTIST@26.27,75.82,95.90x11.89',
    'TOP SONG@141.19,75.82,76.72x11.89',
  ],
  's26_t10_hot100_rest': [
    'THE LIFETIME CHART@20.00,114.00,295.20x20.00',
    'Sonus 100@20.00,137.00,270.36x30.00',
    'As of Nov 16, 2026@20.00,175.00,253.80x20.00',
    'Every qualified stream s@20.00,195.00,344.00x48.00',
    'Charts@74.70,293.00,84.60x20.00',
    'Moments@239.65,293.00,98.70x20.00',
  ],
  's26_t10_hot100_scrolled': [
    'Current standings@68.00,94.84,200.00x48.00',
    '@32.00,140.84,24.00x24.00',
    '󰛈@280.00,140.84,24.00x24.00',
    '@328.00,140.84,24.00x24.00',
    'LIVE@143.60,152.84,48.80x16.00',
    'Updates as you listen.@68.00,178.84,200.00x32.00',
  ],
  's26_t10_library_rest': [
    '󰄽@24.00,108.00,24.00x24.00',
    '@260.70,108.00,24.00x24.00',
    'Sort: Most Played@81.00,110.00,179.70x20.00',
    'A–Z@317.70,110.00,42.30x20.00',
    'SELECT AN ARTIST@84.80,152.00,214.40x16.00',
    'MADISON BEER@16.00,170.00,352.00x30.14',
    'artist-roster@0.00,92.00,384.00x570.00',
    'roster-find@12.00,96.00,48.00x48.00',
    'roster-sort@68.00,96.00,229.70x48.00',
    'roster-featured-name@16.00,170.00,352.00x30.14',
    'roster-featured-frame@12.00,230.14,182.00x186.84',
    'roster-featured-stats@204.00,224.56,168.00x198.00',
    'roster-pages@32.00,422.98,320.00x145.02',
    'roster-page-indicator@231.60,572.00,136.40x16.00',
    'roster-select@49.00,598.00,286.00x56.00',
  ],
  's26_t10_insights_rest': [
    'Sonus Pulse@20.00,104.00,344.00x39.00',
    'Month@81.75,167.00,70.50x20.00',
    'Year@260.80,167.00,56.40x20.00',
    '@55.75,168.00,18.00x18.00',
    '@234.80,168.00,18.00x18.00',
    'November 2026@68.00,207.00,248.00x60.00',
  ],
  's26_t10_insights_scrolled': [
    '2,439@152.63,192.82,78.75x19.10',
    'minutes listened@138.88,211.93,106.24x9.32',
    'The longest spoke is 27 @20.00,391.03,344.00x40.00',
    'Show as list@118.40,445.03,169.20x20.00',
    '@92.40,446.03,18.00x18.00',
    'vs previous month@34.00,506.03,242.25x22.00',
  ],
  's26_t10_tracks_rest': [
    '#@364.25,108.89,11.50x11.00',
    'Tracks@20.00,112.00,176.64x39.00',
    'A@364.25,128.79,11.50x11.00',
    'B@364.25,148.68,11.50x11.00',
    'C@364.25,168.57,11.50x11.00',
    '30 songs in your library@20.00,171.00,334.00x40.00',
  ],
  's26_t10_tracks_scrolled': [
    'Afterglow@82.00,43.84,148.50x24.00',
    '@318.00,52.84,24.00x24.00',
    '3:01@256.40,56.84,49.60x16.00',
    'Ben Vale · Ember Season@82.00,69.84,164.40x16.00',
    '#@364.25,110.75,11.50x11.00',
    'Slow Motion@82.00,111.84,164.40x24.00',
  ],
  's26_t10_playlists_rest': [
    'Playlists@20.00,112.00,227.70x33.52',
    'New@297.70,151.52,42.30x20.00',
    '@271.70,152.52,18.00x18.00',
    '12 playlists@20.00,165.52,171.00x20.00',
    'Car@106.80,216.52,49.50x24.00',
    '@328.00,225.52,24.00x24.00',
  ],
  's26_t10_playlists_scrolled': [
    'Car@106.80,86.16,49.50x24.00',
    '@328.00,95.16,24.00x24.00',
    '󰃐@36.24,95.40,23.52x23.52',
    '298 songs · Manual@106.80,112.16,209.20x16.00',
    'Chart Filler@106.80,162.16,198.00x24.00',
    '@328.00,171.16,24.00x24.00',
  ],
  's26_t10_settings_rest': [
    'Settings@20.00,112.00,235.52x39.00',
    'Account@24.00,183.00,340.00x20.00',
    'Account & Cloud@76.00,219.00,224.00x48.00',
    '@36.00,261.00,24.00x24.00',
    '@316.00,261.00,24.00x24.00',
    'Sign-in is not configure@76.00,267.00,224.00x60.00',
  ],
  's26_t10_settings_scrolled': [
    'Account@24.00,52.64,340.00x20.00',
    'Account & Cloud@76.00,88.64,224.00x48.00',
    '@36.00,130.64,24.00x24.00',
    '@316.00,130.64,24.00x24.00',
    'Sign-in is not configure@76.00,136.64,224.00x60.00',
    'Experience@24.00,228.64,340.00x20.00',
  ],
  's26_t20_home_rest': [
    'DECEMBER 2026 ISSUE@19.54,103.73,344.92x31.00',
    'SONUS@19.54,136.68,296.63x59.62',
    'Mira Solenne@19.54,416.93,344.92x78.00',
    'HEADLINER OF THE MONTH@19.54,502.74,344.92x135.00',
    '󰁓@340.00,516.60,24.00x24.00',
    'TOP ARTIST@26.27,522.66,95.90x11.89',
  ],
  's26_t20_home_scrolled': [
    'Mira Solenne@19.54,46.20,344.92x78.00',
    'HEADLINER OF THE MONTH@19.54,132.01,344.92x135.00',
    '1,204 streams@19.54,274.83,344.92x72.00',
    '6 hr 12 min listened@19.54,346.83,344.92x72.00',
    'Most played: Glass Hour@19.54,418.83,344.92x72.00',
    '󰁓@340.00,516.60,24.00x24.00',
  ],
  's26_t20_hot100_rest': [
    'THE LIFETIME CHART@20.00,114.00,344.00x120.00',
    'Sonus 100@20.00,237.00,344.00x120.00',
    'As of Nov 16, 2026@20.00,365.00,344.00x80.00',
    'Every qualified stream s@20.00,445.00,344.00x160.00',
    '󰉲@332.00,572.60,24.00x24.00',
  ],
  's26_t20_hot100_scrolled': [
    'Sonus 100@20.00,-89.16,344.00x120.00',
    'As of Nov 16, 2026@20.00,38.84,344.00x80.00',
    'Every qualified stream s@20.00,118.84,344.00x160.00',
    'Charts@46.00,314.84,142.00x80.00',
    'Moments@200.00,314.84,156.00x80.00',
    '@24.00,345.84,18.00x18.00',
  ],
  's26_t20_library_rest': [
    'A–Z@177.85,100.00,84.30x40.00',
    '󰄽@24.00,108.00,24.00x24.00',
    'Sort: Most Played@25.00,156.00,310.00x40.00',
    '@335.00,164.00,24.00x24.00',
    'SELECT AN ARTIST@16.00,208.00,352.00x32.00',
    'MADISON BEER@16.00,242.00,352.00x29.50',
    'artist-roster@0.00,92.00,384.00x532.60',
    'roster-find@12.00,96.00,48.00x48.00',
    'roster-sort@12.00,152.00,360.00x48.00',
    'roster-featured-name@16.00,242.00,352.00x29.50',
    'roster-featured-frame@68.80,589.66,246.40x246.40',
    'roster-featured-stats@16.00,848.06,352.00x308.00',
    'roster-pages@32.00,397.50,320.00x148.16',
    'roster-page-indicator@99.60,549.66,268.40x32.00',
    'roster-select@49.00,560.60,286.00x56.00',
  ],
  's26_t20_library_scrolled': [
    '#1 ARTIST RANK@98.67,-52.67,210.67x120.00',
    '@74.67,-2.67,20.00x20.00',
    'EP@294.95,91.64,50.09x33.47',
    '@1.00,130.41,30.00x30.00',
    '@353.00,130.41,30.00x30.00',
    'JS@294.95,165.72,50.09x33.47',
  ],
  's26_t20_insights_rest': [
    'Sonus Pulse@20.00,104.00,344.00x156.00',
    'Month@46.75,274.00,140.50x40.00',
    'Year@221.80,274.00,112.40x40.00',
    '@24.75,285.00,18.00x18.00',
    'November 2026@68.00,324.00,248.00x78.00',
    '@32.00,351.00,24.00x24.00',
  ],
  's26_t20_insights_scrolled': [
    'Month@46.75,-17.97,140.50x40.00',
    'Year@221.80,-17.97,112.40x40.00',
    '@24.75,-6.97,18.00x18.00',
    'November 2026@68.00,32.03,248.00x78.00',
    '@32.00,59.03,24.00x24.00',
    '@328.00,59.03,24.00x24.00',
  ],
  's26_t20_tracks_rest': [
    'Tracks@20.00,100.00,334.00x72.75',
    '#@364.25,107.56,11.50x11.00',
    'A@364.25,126.11,11.50x11.00',
    'B@364.25,144.67,11.50x11.00',
    'C@364.25,163.23,11.50x11.00',
    'D@364.25,181.79,11.50x11.00',
  ],
  's26_t20_tracks_scrolled': [
    'Glass Horizon@82.00,90.59,264.00x96.00',
    '#@364.25,109.77,11.50x11.00',
    'A@364.25,130.54,11.50x11.00',
    '@32.00,150.59,24.00x24.00',
    'B@364.25,151.31,11.50x11.00',
    'C@364.25,172.09,11.50x11.00',
  ],
  's26_t20_playlists_rest': [
    'Playlists@20.00,112.00,209.70x30.45',
    '12 playlists@20.00,162.45,209.70x80.00',
    'New@267.70,198.45,84.30x40.00',
    '@245.70,209.45,18.00x18.00',
    'Car@106.80,264.45,97.50x48.00',
    '@328.00,309.45,24.00x24.00',
  ],
  's26_t20_playlists_scrolled': [
    'Playlists@20.00,-18.36,209.70x30.45',
    '12 playlists@20.00,32.10,209.70x80.00',
    'New@267.70,68.10,84.30x40.00',
    '@245.70,79.10,18.00x18.00',
    'Car@106.80,134.10,97.50x48.00',
    '@328.00,179.10,24.00x24.00',
  ],
  's26_t20_settings_rest': [
    'Settings@20.00,112.00,344.00x56.20',
    'Account@24.00,200.20,340.00x40.00',
    'Account & Cloud@76.00,256.20,224.00x144.00',
    'Sign-in is not configure@76.00,400.20,224.00x240.00',
    '@36.00,436.20,24.00x24.00',
    '@316.00,436.20,24.00x24.00',
  ],
  's26_t20_settings_scrolled': [
    'Account@24.00,69.84,340.00x40.00',
    'Account & Cloud@76.00,125.84,224.00x144.00',
    'Sign-in is not configure@76.00,269.84,224.00x240.00',
    '@36.00,305.84,24.00x24.00',
    '@316.00,305.84,24.00x24.00',
    'Experience@24.00,541.84,340.00x40.00',
  ],
};

void main() {
  final recorded = <String, Object>{};

  tearDownAll(() {
    if (_record.isEmpty) return;
    File(
      _record,
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(recorded));
  });

  for (final scale in const [1.0, 2.0]) {
    final scene = 's26_t${(scale * 10).round()}';

    testWidgets('$scene: root pages keep their content where it was and '
        'paint their own background up to the top edge', (tester) async {
      await pumpRootShell(
        tester,
        theme: SonusThemeFactory.build,
        size: s26UltraSize,
        ratio: s26UltraRatio,
        textScale: scale,
      );
      final seams = <String, int>{};
      for (final destination in rootShellOrder) {
        if (destination != AppDestination.home) {
          await goToRootDestination(tester, destination);
        }
        final page = find.byType(rootShellPageType(destination));
        final name = '${scene}_${destination.name}';
        final rest = [
          ..._texts(tester, page),
          if (destination == AppDestination.library) ..._roster(tester),
        ];
        seams['${name}_rest'] = await _seam(tester);

        if (destination == AppDestination.library) {
          // The roster's artwork atmosphere starts at the screen's top edge
          // and runs to the page's bottom, behind the floating controls.
          final backdrop = tester.getRect(
            find.descendant(
              of: page,
              matching: find.byType(SonusArtworkBackdrop),
            ),
          );
          final roster = tester.getRect(byKey('artist-roster'));
          recorded['${name}_backdrop'] = _rect(backdrop);
          if (_record.isEmpty) {
            expect(backdrop.top, 0, reason: '$name backdrop top');
            expect(backdrop.bottom, roster.bottom, reason: name);
          }
        }

        List<String>? scrolled;
        final distance = rootShellScrolls[destination];
        if (distance != null && await dragRootPage(tester, page, distance)) {
          scrolled = _texts(tester, page);
          seams['${name}_scrolled'] = await _seam(tester);
          await dragRootPage(tester, page, -distance - 400);
        }

        recorded['${name}_rest'] = rest;
        if (scrolled != null) recorded['${name}_scrolled'] = scrolled;
        if (_record.isEmpty) {
          expect(rest, _pinned['${name}_rest'], reason: '$name at rest');
          if (scrolled != null) {
            expect(
              scrolled,
              _pinned['${name}_scrolled'],
              reason: '$name scrolled',
            );
          }
        }
      }
      recorded['${scene}_seams'] = seams;
      if (_record.isEmpty) {
        for (final MapEntry(:key, :value) in seams.entries) {
          expect(value, lessThanOrEqualTo(_seamLimit), reason: key);
        }
      }
      expect(tester.takeException(), isNull);
    });
  }
}

/// The most a continuous background may change over the 6 dp around the
/// controls' bottom edge.
const int _seamLimit = 8;
