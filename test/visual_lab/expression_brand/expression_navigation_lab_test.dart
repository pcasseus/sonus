// App Update 1.5 Expression, Checkpoint B1: bottom-navigation CONCEPT.
// Home, Sonus 100, Library, Insights and More (Tracks, Playlists,
// Settings); a compact header in place of the tab row; lateral swipes kept
// across all seven destinations. Lab only: the app's shell (a protected
// screen) is untouched, and this is not approval of the structure.
//
// Boards: --dart-define=SONUS_LAB_OUT=<folder> (outside the repository).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';

const _systemTop = 40.0;
const _systemBottom = 48.0;

/// A seven-page shell: compact header, swipeable pages, floating dock.
class _ConceptShell extends StatefulWidget {
  const _ConceptShell({
    required this.tokens,
    this.initial = ConceptDestination.home,
    this.playing = true,
    this.dock = DockStyle.unified,
    this.tucked = false,
    this.moreOpen = false,
  });

  final BrandTokens tokens;
  final ConceptDestination initial;
  final bool playing;
  final DockStyle dock;
  final bool tucked;
  final bool moreOpen;

  @override
  State<_ConceptShell> createState() => _ConceptShellState();
}

class _ConceptShellState extends State<_ConceptShell> {
  late final _pages = PageController(initialPage: widget.initial.index);
  late ConceptDestination _current = widget.initial;
  late bool _moreOpen = widget.moreOpen;

  void _go(ConceptDestination d) {
    setState(() {
      _current = d;
      _moreOpen = false;
    });
    _pages.jumpToPage(d.index);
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
    final reserve = ConceptDock.reserve(widget.dock, widget.playing,
        tucked: widget.tucked);
    return ColoredBox(
      color: t.background,
      child: Stack(children: [
        Column(children: [
          const SizedBox(height: _systemTop),
          ConceptHeader(tokens: t, fonts: fonts,
              title: _current == ConceptDestination.home ? null : _current.label),
          Expanded(child: PageView(
            key: const ValueKey<String>('concept-pages'),
            controller: _pages,
            onPageChanged: (i) => setState(() => _current = ConceptDestination.values[i]),
            children: [
              for (final d in ConceptDestination.values)
                d == ConceptDestination.sonus100
                    ? SampleChartContent(tokens: t, fonts: fonts, bottomReserve: reserve)
                    : _Placeholder(d, t, reserve),
            ],
          )),
          const SizedBox(height: _systemBottom),
        ]),
        Positioned(
          left: 0, right: 0, bottom: _systemBottom,
          child: ConceptDock(
            tokens: t, fonts: fonts, style: widget.dock,
            selected: _current.entry, onSelect: _select,
            playing: widget.playing, tucked: widget.tucked,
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
  final file = File('test/visual_baselines/goldens/navigation/$name');
  if (!file.existsSync()) return null;
  return tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
    return (await codec.getNextFrame()).image;
  });
}

void main() {
  setUpAll(loadHomecomingTestFonts);
  const t = PaletteDirections.a;

  testWidgets('every destination stays reachable, swipes keep their order',
      (tester) async {
    await capture(tester, const _ConceptShell(tokens: t,
        initial: ConceptDestination.insights));
    // Lateral swipe from Insights reaches Tracks, which lights More.
    await tester.fling(find.byKey(const ValueKey('concept-pages')),
        const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Tracks'), findsWidgets);
    final more = tester.widget<Semantics>(find.ancestor(
        of: find.byKey(const ValueKey('concept-nav-more')),
        matching: find.byType(Semantics)).first);
    expect(more.properties.selected, isTrue);
    // More opens the sheet; Settings is one tap away.
    await tester.tap(find.byKey(const ValueKey('concept-nav-more')));
    await tester.pump();
    expect(find.byKey(const ValueKey('concept-more-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('concept-more-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsWidgets);
    // A primary entry jumps straight to its page.
    await tester.tap(find.byKey(const ValueKey('concept-nav-library')));
    await tester.pumpAndSettle();
    expect(find.text('Library'), findsWidgets);
    // Targets: every entry at least 48 × 48 dp.
    for (final e in NavEntry.values) {
      final size = tester.getSize(find.byKey(ValueKey('concept-nav-${e.name}')));
      expect(size.width, greaterThanOrEqualTo(48), reason: e.name);
      expect(size.height, greaterThanOrEqualTo(48), reason: e.name);
    }
  });

  testWidgets('no overflow at 1.3x and 2.0x text or on 360 dp', (tester) async {
    for (final device in [s26Text13, s26Text20, narrow]) {
      await capture(tester, const _ConceptShell(tokens: t,
          initial: ConceptDestination.sonus100), device: device);
      expect(tester.takeException(), isNull, reason: device.label);
    }
  });

  testWidgets('N01-N03 navigation boards and vertical space report',
      (tester) async {
    final states = <BoardCell>[
      BoardCell('Home · nothing playing', await capture(tester,
          const _ConceptShell(tokens: t, playing: false))),
      BoardCell('Home · playing · unified dock', await capture(tester,
          const _ConceptShell(tokens: t))),
      BoardCell('Sonus 100 · playing · stacked bars', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.sonus100,
              dock: DockStyle.stacked))),
      BoardCell('Sonus 100 · scrolled: navigation tucked', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.sonus100,
              tucked: true))),
      BoardCell('More open (Tracks · Playlists · Settings)', await capture(tester,
          const _ConceptShell(tokens: t, initial: ConceptDestination.tracks,
              moreOpen: true))),
    ];
    await board(tester, 'navigation/N01_bottom_navigation_states.png',
        'B1 · N01 · Bottom navigation concept on the S26 (proposal, not approval)',
        [states]);

    final access = <BoardCell>[
      for (final device in [s26Text13, s26Text20, narrow])
        BoardCell(device.label, await capture(tester, const _ConceptShell(
            tokens: t, initial: ConceptDestination.sonus100), device: device)),
    ];
    await board(tester, 'navigation/N02_large_text_and_narrow.png',
        'B1 · N02 · Large text (labels give way to icons above 1.3×) and 360 dp',
        [access]);

    final today = await _golden(tester, 's26_track.png');
    final todayIdle = await _golden(tester, 's26_no_track.png');
    await board(tester, 'navigation/N03_today_vs_concept.png',
        'B1 · N03 · Today (protected golden, Concrete & Spray) vs concept', [
      [
        if (todayIdle != null) BoardCell('Today · nothing playing', todayIdle),
        states[0],
        if (today != null) BoardCell('Today · playing', today),
        states[1],
        states[3],
      ],
    ]);

    // Clear content height on the S26 (832 dp): from below the header to
    // the top of whatever covers the bottom. Today's numbers are the
    // protected navigation geometry (pages rect).
    const top = _systemTop + ConceptHeader.height;
    double clear(DockStyle s, bool playing, {bool tucked = false}) =>
        832 - _systemBottom - top - ConceptDock.reserve(s, playing, tucked: tucked);
    final b = StringBuffer('# B1 navigation: clear content height on the S26\n\n'
        '| Arrangement | Nothing playing | Playing |\n|---|---|---|\n'
        '| Today: header 56 + tab row 46, mini-player 70 (protected geometry) | 640 | 570 |\n')
      ..writeln('| Concept, unified dock | ${clear(DockStyle.unified, false)} | '
          '${clear(DockStyle.unified, true)} |')
      ..writeln('| Concept, stacked bars | ${clear(DockStyle.stacked, false)} | '
          '${clear(DockStyle.stacked, true)} |')
      ..writeln('| Concept, scrolled (navigation tucked) | '
          '${clear(DockStyle.unified, false, tucked: true)} | '
          '${clear(DockStyle.unified, true, tucked: true)} |')
      ..writeln('\nThe dock floats over scrolling content, which stays '
          'visible (blurred) behind it; lists pad their end by the dock '
          'height so nothing is ever unreachable.');
    writeReport('navigation/VERTICAL_SPACE.md', b.toString());
  });
}
