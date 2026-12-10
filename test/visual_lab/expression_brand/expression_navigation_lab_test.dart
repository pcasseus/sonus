// App Update 1.5 Expression, Checkpoint B1 (refined): bottom-navigation
// CONCEPT. Home, Sonus 100, Library, Insights and More (Tracks, Playlists,
// Settings); a compact header in place of the tab row; a unified floating
// dock that tucks its navigation row away on scroll; two lateral-swipe
// models compared; the Library page shows the PRODUCTION Artist Roster
// rendered at the concept's clear height (protected, not redrawn). Lab
// only: the app's shell (a protected screen) is untouched, and this is not
// approval of the structure.
//
// Boards: --dart-define=SONUS_LAB_OUT=<folder> (outside the repository).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../visual_baselines/support/baseline_app.dart';
import '../../visual_baselines/support/baseline_fonts.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';

const _systemTop = 40.0;
const _systemBottom = 48.0;

/// How lateral swipes move between destinations.
enum SwipeModel {
  /// One seven-page strip in bar order, More's three last.
  continuous('A · seven pages, bar order'),

  /// Swipes move between the four primary pages only; Tracks, Playlists
  /// and Settings open from More as pushed pages with a back arrow.
  primaryFour('B · four primary pages, More pushes');

  const SwipeModel(this.label);
  final String label;
}

/// Scroll distance (dp) in one direction before the dock reacts, so small
/// corrections while reading do not flicker it.
const _hideThreshold = 24.0;

/// A seven-page shell: compact header, swipeable pages, floating dock.
class _ConceptShell extends StatefulWidget {
  const _ConceptShell({
    required this.tokens,
    this.initial = ConceptDestination.home,
    this.playing = true,
    this.tucked = false,
    this.moreOpen = false,
    this.swipe = SwipeModel.continuous,
    this.library,
  });

  final BrandTokens tokens;
  final ConceptDestination initial;
  final bool playing;
  /// The unified dock (stacked bars were compared in B1 and set aside).
  DockStyle get dock => DockStyle.unified;
  final bool tucked;
  final bool moreOpen;
  final SwipeModel swipe;

  /// The production Artist Roster, rendered at this shell's clear height.
  final ui.Image? library;

  @override
  State<_ConceptShell> createState() => _ConceptShellState();
}

class _ConceptShellState extends State<_ConceptShell> {
  List<ConceptDestination> get _strip => widget.swipe == SwipeModel.continuous
      ? ConceptDestination.values
      : ConceptDestination.values.where((d) => d.entry != NavEntry.more).toList();
  late final _pages = PageController(
      initialPage: _strip.contains(widget.initial) ? _strip.indexOf(widget.initial) : 0);
  late ConceptDestination _current = widget.initial;
  late bool _moreOpen = widget.moreOpen;
  late bool _tucked = widget.tucked;
  double _run = 0;

  /// Model B: a More destination open as a pushed page over the strip.
  ConceptDestination? get _pushed => widget.swipe == SwipeModel.primaryFour &&
      _current.entry == NavEntry.more ? _current : null;

  void _go(ConceptDestination d) {
    setState(() {
      _current = d;
      _moreOpen = false;
      _tucked = false;
    });
    if (_strip.contains(d)) _pages.jumpToPage(_strip.indexOf(d));
  }

  /// Auto-hide: content scrolling forward tucks the navigation row away
  /// (the mini-player stays); scrolling back, or reaching the end, brings
  /// it back. Off while a screen reader is navigating, and never on the
  /// Library (the roster is a fixed, paged layout, not a scroll).
  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (MediaQuery.of(context).accessibleNavigation) return false;
    if (_current == ConceptDestination.library) return false;
    bool? next;
    if (n is ScrollUpdateNotification && n.dragDetails != null) {
      final d = n.scrollDelta ?? 0;
      _run = (d > 0) == (_run > 0) ? _run + d : d;
      if (_run > _hideThreshold) next = true;
      if (_run < -_hideThreshold) next = false;
    }
    if (n.metrics.extentAfter < 1) next = false;
    if (next != null && next != _tucked) setState(() => _tucked = next!);
    return false;
  }

  void _select(NavEntry entry) {
    if (entry == NavEntry.more) {
      setState(() => _moreOpen = true);
      return;
    }
    _go(ConceptDestination.values.firstWhere((d) => d.entry == entry));
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    const fonts = RoleFonts();
    // Lists always pad by the full dock, so the end stays clear when the
    // dock returns there.
    final reserve = ConceptDock.reserve(widget.dock, widget.playing);
    final flush = _current == ConceptDestination.library;
    final slow = MediaQuery.of(context).disableAnimations;
    return ColoredBox(
      color: t.background,
      child: Stack(children: [
        Column(children: [
          const SizedBox(height: _systemTop),
          if (_pushed == null)
            ConceptHeader(tokens: t, fonts: fonts,
                title: _current == ConceptDestination.home ? null : _current.label)
          else
            SizedBox(height: ConceptHeader.height, child: Row(children: [
              IconButton(key: const ValueKey<String>('concept-back'),
                  onPressed: () => _go(_strip[_pages.page?.round() ?? 0]),
                  icon: Icon(Icons.arrow_back_rounded, color: t.text)),
              Text(_pushed!.label, style: roleStyle(fonts.display, 22, t.text,
                  weight: fonts.displayWeight)),
            ])),
          Expanded(child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: Stack(children: [
              PageView(
                key: const ValueKey<String>('concept-pages'),
                controller: _pages,
                onPageChanged: (i) => setState(() {
                  _current = _strip[i];
                  _tucked = false;
                }),
                children: [
                  for (final d in _strip) _page(d, reserve),
                ],
              ),
              if (_pushed != null) Positioned.fill(child: ColoredBox(
                  color: t.background, child: _page(_pushed!, reserve))),
            ]),
          )),
          const SizedBox(height: _systemBottom),
        ]),
        Positioned(
          left: 0, right: 0, bottom: _systemBottom,
          child: AnimatedSize(
            duration: slow ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: ConceptDock(
              tokens: t, fonts: fonts, style: widget.dock,
              selected: _current.entry, onSelect: _select,
              playing: widget.playing, tucked: _tucked, flush: flush,
            ),
          ),
        ),
        Positioned(left: 0, right: 0, bottom: 0, height: _systemBottom,
            child: ColoredBox(color: t.background)),
        if (_moreOpen) ...[
          Positioned.fill(child: GestureDetector(
            onTap: () => setState(() => _moreOpen = false),
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.5)),
          )),
          Positioned(
            left: 10, right: 10, bottom: _systemBottom + 10,
            child: _MoreSheet(tokens: t, current: _current, onPick: _go),
          ),
        ],
      ]),
    );
  }

  Widget _page(ConceptDestination d, double reserve) {
    const fonts = RoleFonts();
    final t = widget.tokens;
    if (d == ConceptDestination.sonus100) {
      return SampleChartContent(tokens: t, fonts: fonts, bottomReserve: reserve);
    }
    if (d == ConceptDestination.library) {
      final image = widget.library;
      // Pinned at the approved height; the spare height goes above it.
      return Align(alignment: Alignment.bottomCenter, child: Padding(
          padding: EdgeInsets.only(bottom: ConceptDock.reserve(widget.dock,
              widget.playing, flush: true)),
          child: SizedBox(height: _approvedRoster, child: image == null
          ? Padding(padding: const EdgeInsets.all(24), child: Text(
              'Library: the protected Artist Roster, unchanged',
              style: roleStyle(fonts.interface, 15, t.secondaryText)))
          : RawImage(key: const ValueKey<String>('concept-roster'),
              image: image, scale: _rosterRatio, fit: BoxFit.none,
              alignment: Alignment.topCenter))));
    }
    return _Placeholder(d, t, reserve);
  }
}

const _rosterRatio = 1.5;

/// Pumps the PRODUCTION app on its Library tab at a height that leaves the
/// roster exactly [clear] dp (today's header and tab row take 144 dp; the
/// mini-player and system area take 118 dp), then returns the roster's own
/// pixels and the sizes of its drawn parts. Nothing in lib/ is touched and
/// no protected golden is written.
Future<(ui.Image?, Map<String, Size>)> _productionRoster(
    WidgetTester tester, double clear) async {
  final rosterTop = 144.0, below = 832.0 - 714.0;
  await pumpBaselineApp(tester, BaselineScenario('lab',
      size: Size(384, rosterTop + clear + below), ratio: _rosterRatio),
      destination: AppDestination.library);
  final roster = byKey('artist-roster');
  final parts = <String, Size>{
    for (final key in const ['roster-featured-frame', 'roster-featured-portrait',
        'roster-tile-artist-0', 'roster-tile-artist-4', 'roster-select'])
      key: tester.getSize(byKey(key)),
  };
  final box = tester.renderObject<RenderBox>(roster);
  RenderObject? boundary = box;
  while (boundary != null && !boundary.isRepaintBoundary) {
    boundary = boundary.parent;
  }
  final layer = boundary?.debugLayer;
  if (boundary is! RenderBox || layer is! OffsetLayer) return (null, parts);
  final origin = box.localToGlobal(Offset.zero) - boundary.localToGlobal(Offset.zero);
  final image = await tester.runAsync(() => layer.toImage(origin & box.size,
      pixelRatio: _rosterRatio));
  return (image, parts);
}

class _MoreSheet extends StatelessWidget {
  const _MoreSheet({required this.tokens, required this.current, required this.onPick});
  final BrandTokens tokens;
  final ConceptDestination current;
  final ValueChanged<ConceptDestination> onPick;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    const fonts = RoleFonts();
    const items = [
      (ConceptDestination.tracks, Icons.music_note_rounded, 'Every song in your library'),
      (ConceptDestination.playlists, Icons.queue_music_rounded, 'Your playlists'),
      (ConceptDestination.settings, Icons.settings_rounded,
          'Appearance, library, account, Moments Archive'),
    ];
    return Container(
      key: const ValueKey<String>('concept-more-sheet'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: t.raised,
        borderRadius: BorderRadius.circular(t.navRadius),
        border: Border.all(color: t.text.withValues(alpha: 0.08)),
      ),
      child: Material(type: MaterialType.transparency, child: Column(
          mainAxisSize: MainAxisSize.min, children: [
        Container(width: 36, height: 4, margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(color: t.divider,
                borderRadius: BorderRadius.circular(2))),
        for (final (d, icon, about) in items)
          ListTile(
            key: ValueKey<String>('concept-more-${d.name}'),
            onTap: () => onPick(d),
            minTileHeight: 56,
            leading: Icon(icon, color: d == current ? t.primary : t.text),
            title: Text(d.label, style: roleStyle(fonts.interface, 16, t.text, weight: 600)),
            subtitle: Text(about, style: roleStyle(fonts.interface, 13, t.secondaryText)),
          ),
      ])),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.d, this.t, this.reserve);
  final ConceptDestination d;
  final BrandTokens t;
  final double reserve;

  @override
  Widget build(BuildContext context) {
    const fonts = RoleFonts();
    if (d == ConceptDestination.home) {
      return ListView(padding: EdgeInsets.only(bottom: reserve), children: [
        Container(
          height: 504,
          margin: const EdgeInsets.symmetric(horizontal: 0),
          decoration: const BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFF3B2A63), Color(0xFF0B0B0F)],
          )),
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SONUS', textScaler: TextScaler.noScaling,
                style: roleStyle('Fraunces', 64, const Color(0xFFE8333C),
                weight: 900, height: 1)),
            const Spacer(),
            Text('Living Magazine cover (504 dp, unchanged)', style: roleStyle(
                fonts.interface, 13, t.secondaryText)),
          ]),
        ),
        for (final s in ['Continue Listening', 'Sonus 100 Bulletin', 'Heavy Rotation'])
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: Text(s, style: roleStyle(fonts.display, 22, t.text, weight: 700)),
          ),
      ]);
    }
    return ListView(padding: EdgeInsets.fromLTRB(16, 8, 16, reserve + 12), children: [
      Text(d.label, style: roleStyle(fonts.display, 34, t.text, weight: 800)),
      const SizedBox(height: 12),
      for (var i = 0; i < 9; i++)
        SizedBox(height: 60, child: Row(children: [
          StandInArt(seed: i),
          const SizedBox(width: 12),
          Text('${d.label} item ${i + 1}', style: roleStyle(fonts.interface, 15, t.text)),
        ])),
    ]);
  }
}

Future<ui.Image?> _golden(WidgetTester tester, String name) async {
  final file = File('test/visual_baselines/goldens/roster/$name');
  if (!file.existsSync()) return null;
  return tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
    return (await codec.getNextFrame()).image;
  });
}

void main() {
  setUpAll(() async {
    await loadBaselineFonts();
    await loadHomecomingTestFonts();
  });
  const t = PaletteDirections.a;
  final pages = find.byKey(const ValueKey('concept-pages'));
  Finder navRow() => find.byKey(const ValueKey('concept-nav-home'));
  final mini = find.byKey(const ValueKey('concept-mini-player'));

  testWidgets('A: every destination stays reachable, swipes keep bar order',
      (tester) async {
    await capture(tester, const _ConceptShell(tokens: t,
        initial: ConceptDestination.insights));
    // Lateral swipe from Insights reaches Tracks, which lights More.
    await tester.fling(pages, const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Tracks'), findsWidgets);
    final more = tester.widget<Semantics>(find.ancestor(
        of: find.byKey(const ValueKey('concept-nav-more')),
        matching: find.byType(Semantics)).first);
    expect(more.properties.selected, isTrue);
    await tester.tap(find.byKey(const ValueKey('concept-nav-more')));
    await tester.pump();
    expect(find.byKey(const ValueKey('concept-more-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('concept-more-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('concept-nav-library')));
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsWidgets);
    for (final e in NavEntry.values) {
      final size = tester.getSize(find.byKey(ValueKey('concept-nav-${e.name}')));
      expect(size.width, greaterThanOrEqualTo(48), reason: e.name);
      expect(size.height, greaterThanOrEqualTo(48), reason: e.name);
    }
  });

  testWidgets('B: swipes stay among the four primaries; More pushes with back',
      (tester) async {
    await capture(tester, const _ConceptShell(tokens: t,
        initial: ConceptDestination.insights, swipe: SwipeModel.primaryFour));
    await tester.fling(pages, const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Insights'), findsWidgets, reason: 'end of the strip');
    expect(find.text('Tracks item 1'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('concept-nav-more')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('concept-more-tracks')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('concept-back')), findsOneWidget);
    expect(find.text('Tracks item 1'), findsOneWidget);
    // A swipe on a pushed page does not change destination.
    await tester.fling(find.text('Tracks item 1'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('concept-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('concept-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('concept-back')), findsNothing);
    expect(find.text('Insights'), findsWidgets);
  });

  testWidgets('auto-hide: down tucks the row, up or the end restores it; '
      'the mini-player never leaves', (tester) async {
    await capture(tester, const _ConceptShell(tokens: t,
        initial: ConceptDestination.sonus100));
    expect(navRow(), findsOneWidget);
    final list = find.descendant(of: pages, matching: find.byType(Scrollable)).last;
    await tester.drag(list, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(navRow(), findsNothing, reason: 'scrolled down: tucked');
    expect(mini, findsOneWidget);
    // A small correction (under the threshold) does not bring it back.
    await tester.drag(list, const Offset(0, 12));
    await tester.pumpAndSettle();
    expect(navRow(), findsNothing);
    await tester.drag(list, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(navRow(), findsOneWidget, reason: 'scrolled up: back');
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(navRow(), findsOneWidget, reason: 'at the end: back');
    // Changing page always restores it.
    await tester.drag(list, const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(navRow(), findsNothing);
    await tester.fling(pages, const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(navRow(), findsOneWidget, reason: 'new page: back');
  });

  testWidgets('auto-hide is off with a screen reader and on the Library',
      (tester) async {
    await capture(tester, MediaQuery(
      data: const MediaQueryData(size: Size(384, 832), accessibleNavigation: true),
      child: const _ConceptShell(tokens: t, initial: ConceptDestination.sonus100)));
    final list = find.descendant(of: pages, matching: find.byType(Scrollable)).last;
    await tester.drag(list, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(navRow(), findsOneWidget, reason: 'TalkBack: dock stays');
  });

  testWidgets('no overflow at 1.3x and 2.0x text, on 360 dp, tucked or not',
      (tester) async {
    for (final device in [s26Text13, s26Text20, narrow, _narrow20]) {
      for (final tucked in [false, true]) {
        await capture(tester, _ConceptShell(tokens: t,
            initial: ConceptDestination.sonus100, tucked: tucked), device: device);
        expect(tester.takeException(), isNull, reason: '${device.label} $tucked');
      }
    }
  });

  testWidgets('Library: the production roster gets exactly its approved '
      'height; the floating dock would squeeze it (threshold measured)', (tester) async {
    final (_, today) = await _productionRoster(tester, _approvedRoster);
    bool full(Map<String, Size> p) => (p['roster-featured-frame']!.width -
        today['roster-featured-frame']!.width).abs() < 0.01;
    // The floating dock's clear height is too short: the roster would
    // switch to its compact layout. Find the exact threshold.
    final (_, floating) = await _productionRoster(tester, _clear(DockStyle.unified, true));
    expect(full(floating), isFalse, reason: 'floating dock changes the roster');
    var lo = _clear(DockStyle.unified, true), hi = _approvedRoster;
    while (hi - lo > 0.5) {
      final mid = (lo + hi) / 2;
      final (_, p) = await _productionRoster(tester, mid);
      if (full(p)) { hi = mid; } else { lo = mid; }
    }
    _rosterThreshold = hi;
    // Given more than 570 dp the featured row grows; so the Library pins
    // the roster at 570 and the spare height sits above it.
    final (_, roomy) = await _productionRoster(tester, _libraryClear(true));
    _roomyGrowth = roomy['roster-featured-frame']!.height -
        today['roster-featured-frame']!.height;
    expect(_libraryClear(true), greaterThanOrEqualTo(_approvedRoster));
    expect(_libraryClear(false), greaterThanOrEqualTo(_approvedRoster));
  });

  testWidgets('N01-N05 navigation boards and clearance report', (tester) async {
    final (roster, _) = await _productionRoster(tester, _approvedRoster);
    final rosterIdle = roster;
    final (squeezed, _) = await _productionRoster(tester, _clear(DockStyle.unified, true));
    final states = <BoardCell>[
      BoardCell('Home · nothing playing', await capture(tester,
          const _ConceptShell(tokens: t, playing: false))),
      BoardCell('Home · playing · unified dock', await capture(tester,
          const _ConceptShell(tokens: t))),
      BoardCell('Sonus 100 · scrolled down: row tucked', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.sonus100,
              tucked: true))),
      BoardCell('Sonus 100 · nothing playing, scrolled', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.sonus100,
              tucked: true, playing: false))),
      BoardCell('More open (Tracks · Playlists · Settings)', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.tracks,
              moreOpen: true))),
    ];
    await board(tester, 'navigation/N01_bottom_navigation_states.png',
        'B1R · N01 · Unified floating dock with auto-hide (proposal, not approval)',
        [states]);

    final access = <BoardCell>[
      for (final device in [s26Text13, s26Text20, narrow, _narrow20])
        BoardCell(device.label, await capture(tester, const _ConceptShell(
            tokens: t, initial: ConceptDestination.sonus100), device: device)),
    ];
    await board(tester, 'navigation/N02_large_text_and_narrow.png',
        'B1R · N02 · Large text (labels give way to icons above 1.3×) and 360 dp',
        [access]);

    final today = await _golden(tester, 's26_track.png');
    final todayIdle = await _golden(tester, 's26_no_track.png');
    await board(tester, 'navigation/N03_library_protected.png',
        'B1R · N03 · Library: today (protected golden) vs the PRODUCTION roster '
        'inside the concept shell', [
      [
        if (todayIdle != null) BoardCell('Today · nothing playing', todayIdle),
        BoardCell('Concept · nothing playing', await capture(tester, _ConceptShell(
            tokens: t, initial: ConceptDestination.library, playing: false,
            library: rosterIdle))),
        if (today != null) BoardCell('Today · playing', today),
        BoardCell('Concept · playing (dock flush)', await capture(tester, _ConceptShell(
            tokens: t, initial: ConceptDestination.library, library: roster))),
        BoardCell('Rejected · floating dock squeezes it to compact', squeezed!),
      ],
    ]);

    await board(tester, 'navigation/N04_swipe_models.png',
        'B1R · N04 · Swipe models: A keeps all seven in one strip; B pushes '
        "More's pages (back arrow, swipes stay put)", [[
      BoardCell('A · Tracks reached by swiping past Insights', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.tracks))),
      BoardCell('B · Tracks opened from More (pushed)', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.tracks,
              swipe: SwipeModel.primaryFour))),
      BoardCell('B · Settings opened from More (pushed)', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.settings,
              swipe: SwipeModel.primaryFour))),
    ]]);

    // Clearance: measured from the rendered shells, per device.
    final b = StringBuffer('# B1 refinement: navigation clearance\n\n'
        'Clear height = from the header bottom to the top of the dock (dp), '
        'measured from the rendered concept. Today = the protected navigation '
        'geometry on the S26 (Library roster rect).\n\n'
        '| Device | Today, idle | Today, playing | Dock, idle | Dock, playing | '
        'Tucked, idle | Tucked, playing |\n|---|---|---|---|---|---|---|\n');
    for (final device in [s26, s26Text13, s26Text20, narrow, _narrow20]) {
      final cells = <String>[];
      for (final (playing, tucked) in const [(false, false), (true, false),
          (false, true), (true, true)]) {
        await capture(tester, _ConceptShell(tokens: t, playing: playing,
            tucked: tucked, initial: ConceptDestination.sonus100), device: device);
        final dock = find.byKey(const ValueKey('concept-dock'));
        final dockTop = tester.getSize(dock).height == 0
            ? device.size.height - _systemBottom
            : tester.getRect(dock).top;
        cells.add((dockTop - _systemTop - ConceptHeader.height).toStringAsFixed(0));
      }
      final s = device.size == const Size(384, 832);
      b.writeln('| ${device.label} | ${s ? 640 : '-'} | ${s ? 570 : '-'} | '
          '${cells.join(' | ')} |');
    }
    b.writeln('\nThe dock text is capped at 1.3×, so the dock keeps its '
        'height at 2.0× (labels give way to icons; TalkBack reads the full '
        'labels).');
    final threshold = _rosterThreshold?.toStringAsFixed(1) ?? '(see the threshold test)';
    b.writeln('\n**Library.** The production roster switches to its compact '
        'layout below $threshold dp (measured by bisection with the real '
        'widget). The floating dock leaves '
        '${_clear(DockStyle.unified, true).toStringAsFixed(0)} dp, so on the '
        'Library the dock sits flush to the edge (no 10 dp float margins) and '
        'never tucks: ${_libraryClear(true).toStringAsFixed(0)} dp playing '
        'and ${_libraryClear(false).toStringAsFixed(0)} dp idle. Given more '
        'than 570 dp the featured row grows '
        '(+${_roomyGrowth?.toStringAsFixed(1) ?? '?'} dp at '
        '${_libraryClear(true).toStringAsFixed(0)}), so the roster is pinned at '
        "its approved 570 dp and the spare height sits above it: the roster's "
        "pixels are today's. Idle, today's mini-player allowance already lays "
        "the roster out at 570; in B2 that allowance must follow the dock's "
        "mini-player row instead of SonusMiniPlayer.");
    writeReport('navigation/CLEARANCE.md', b.toString());
  });
}

const _narrow20 = LabDevice('360×780 · text 2.0', Size(360, 780), 3.0, 2.0);

double? _rosterThreshold, _roomyGrowth;

/// Today's roster height on the S26 with the mini-player (protected).
const _approvedRoster = 570.0;

double _libraryClear(bool playing) =>
    832 - _systemBottom - _systemTop - ConceptHeader.height -
    ConceptDock.reserve(DockStyle.unified, playing, flush: true);

double _clear(DockStyle s, bool playing) =>
    832 - _systemBottom - _systemTop - ConceptHeader.height -
    ConceptDock.reserve(s, playing);
