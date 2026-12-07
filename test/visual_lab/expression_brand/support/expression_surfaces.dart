// App Update 1.5 Expression, Checkpoint B1: lab-only sample surfaces.
//
// Stand-ins drawn from proposal tokens, NOT the app's widgets: the theme
// factory only builds catalog themes, so unapproved palettes cannot go
// through production code without changing it. Layouts follow the current
// screens closely enough to judge colour, type and navigation.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:sonus_next/core/design/widgets/sonus_brand_mark.dart';

import '../../../support/device_layout.dart';
import 'brand_proposal.dart';

/// The fonts a sample screen uses for each role.
class RoleFonts {
  const RoleFonts({
    this.display = 'Fraunces',
    this.editorial = 'Fraunces',
    this.interface = realRobotoFamily,
    this.accent = 'sans-serif-condensed',
    this.displayWeight = 800,
  });

  final String display;
  final String editorial;
  final String interface;
  final String accent;
  final double displayWeight;
}

TextStyle roleStyle(
  String family,
  double size,
  Color color, {
  double weight = 400,
  double? height,
  double letterSpacing = 0,
  FontStyle? style,
}) => TextStyle(
  fontFamily: family,
  fontSize: size,
  color: color,
  height: height,
  letterSpacing: letterSpacing,
  fontStyle: style,
  fontWeight: FontWeight.values[((weight / 100).round() - 1).clamp(0, 8)],
  fontVariations: [FontVariation('wght', weight)],
);

/// Placeholder artwork: a soft two-colour square, seeded per item.
class StandInArt extends StatelessWidget {
  const StandInArt({super.key, required this.seed, this.size = 44, this.radius = 6});
  final int seed;
  final double size;
  final double radius;

  static const _pairs = [
    (Color(0xFF2B3A67), Color(0xFFE76F51)),
    (Color(0xFF1D3557), Color(0xFFA8DADC)),
    (Color(0xFF3D2C8D), Color(0xFFFFB4A2)),
    (Color(0xFF283618), Color(0xFFDDA15E)),
    (Color(0xFF22223B), Color(0xFFC9ADA7)),
    (Color(0xFF6D597A), Color(0xFFEAAC8B)),
  ];

  @override
  Widget build(BuildContext context) {
    final (a, b) = _pairs[seed % _pairs.length];
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [a, b],
              begin: Alignment(-1 + seed % 3 * 0.4, -1),
              end: const Alignment(1, 1),
            ),
          ),
        ),
      ),
    );
  }
}

/// The five proposed bottom-navigation entries.
enum NavEntry {
  home('Home', Icons.home_rounded, Icons.home_outlined),
  sonus100('Sonus 100', Icons.leaderboard_rounded, Icons.leaderboard_outlined),
  library('Library', Icons.grid_view_rounded, Icons.grid_view_outlined),
  insights('Insights', Icons.insights_rounded, Icons.insights_outlined),
  more('More', Icons.more_horiz_rounded, Icons.more_horiz_rounded);

  const NavEntry(this.label, this.selectedIcon, this.icon);
  final String label;
  final IconData selectedIcon;
  final IconData icon;
}

/// Every destination today, in the proposed swipe order: the four primary
/// entries in bar order, then More's three. Each maps to the bar entry it
/// lights up.
enum ConceptDestination {
  home('Home', NavEntry.home),
  sonus100('Sonus 100', NavEntry.sonus100),
  library('Library', NavEntry.library),
  insights('Insights', NavEntry.insights),
  tracks('Tracks', NavEntry.more),
  playlists('Playlists', NavEntry.more),
  settings('Settings', NavEntry.more);

  const ConceptDestination(this.label, this.entry);
  final String label;
  final NavEntry entry;
}

/// How the mini-player and the bar share the bottom of the screen.
enum DockStyle {
  /// One floating glass dock: mini-player row over the navigation row.
  unified('Unified dock'),

  /// A slim mini-player bar resting on a separate navigation pill.
  stacked('Stacked bars');

  const DockStyle(this.label);
  final String label;
}

class ConceptNavBar extends StatelessWidget {
  const ConceptNavBar({
    super.key,
    required this.tokens,
    required this.fonts,
    required this.selected,
    required this.onSelect,
    this.flat = false,
  });

  final BrandTokens tokens;
  final RoleFonts fonts;
  final NavEntry selected;
  final ValueChanged<NavEntry> onSelect;

  /// Drawn inside a dock that already has its own surface.
  final bool flat;

  static const double rowHeight = 60;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Labels hide above 1.3x text: icons keep their 48 dp targets and the
    // label moves into the tooltip/semantics instead of overflowing.
    final showLabels = scaler.scale(10) <= 13.0;
    final row = Row(
      children: [
        for (final entry in NavEntry.values)
          Expanded(
            child: Semantics(
              selected: entry == selected,
              button: true,
              label: entry.label,
              excludeSemantics: true,
              child: InkResponse(
                key: ValueKey<String>('concept-nav-${entry.name}'),
                onTap: () => onSelect(entry),
                child: SizedBox(
                  height: rowHeight,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: Duration.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                        decoration: BoxDecoration(
                          color: entry == selected
                              ? tokens.primary.withValues(alpha: 0.18)
                              : null,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          entry == selected ? entry.selectedIcon : entry.icon,
                          size: 24,
                          color: entry == selected
                              ? tokens.primary
                              : tokens.secondaryText,
                        ),
                      ),
                      if (showLabels) ...[
                        const SizedBox(height: 3),
                        Text(
                          entry.label,
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                          textScaler: TextScaler.linear(
                            math.min(scaler.scale(10) / 10, 1.3),
                          ),
                          style: roleStyle(
                            fonts.interface,
                            10.5,
                            entry == selected ? tokens.text : tokens.secondaryText,
                            weight: entry == selected ? 600 : 500,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (flat) return row;
    return _Glass(tokens: tokens, radius: tokens.navRadius, child: row);
  }
}

class _Glass extends StatelessWidget {
  const _Glass({required this.tokens, required this.radius, required this.child});
  final BrandTokens tokens;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
        if (tokens.glow > 0)
          BoxShadow(
            color: tokens.primary.withValues(alpha: tokens.glow * 0.25),
            blurRadius: 30,
          ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: _GlassFill(tokens: tokens, radius: radius, child: child),
      ),
    ),
  );
}

class _GlassFill extends StatelessWidget {
  const _GlassFill({required this.tokens, required this.radius, required this.child});
  final BrandTokens tokens;
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: tokens.navSurface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: tokens.text.withValues(alpha: 0.08)),
    ),
    child: child,
  );
}

class ConceptMiniPlayer extends StatelessWidget {
  const ConceptMiniPlayer({
    super.key,
    required this.tokens,
    required this.fonts,
    this.flat = false,
  });

  final BrandTokens tokens;
  final RoleFonts fonts;
  final bool flat;

  static const double height = 58;

  @override
  Widget build(BuildContext context) {
    // Dock text is capped at 1.3x so the dock keeps its height; larger
    // text sizes are served by the full player and by semantics labels.
    // (A proposal: see the decision register.)
    final scaler = MediaQuery.textScalerOf(context);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(math.min(scaler.scale(14) / 14, 1.3)),
      ),
      child: Builder(builder: _build),
    );
  }

  Widget _build(BuildContext context) {
    final body = SizedBox(
      height: height,
      child: Row(
        children: [
          const SizedBox(width: 10),
          const StandInArt(seed: 2, size: 40, radius: 8),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Glass Hour', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: roleStyle(fonts.interface, 14, tokens.text, weight: 600)),
                Text('Mira Solenne', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: roleStyle(fonts.interface, 12, tokens.secondaryText)),
              ],
            ),
          ),
          IconButton(
            onPressed: () {},
            tooltip: 'Pause',
            icon: Icon(Icons.pause_rounded, color: tokens.text),
          ),
          IconButton(
            onPressed: () {},
            tooltip: 'Next',
            icon: Icon(Icons.skip_next_rounded, color: tokens.text),
          ),
          const SizedBox(width: 2),
        ],
      ),
    );
    final progress = Align(
      alignment: Alignment.bottomLeft,
      child: FractionallySizedBox(
        widthFactor: 0.36,
        child: Container(height: 2, color: tokens.primary),
      ),
    );
    final content = Stack(children: [body, Positioned.fill(child: progress)]);
    if (flat) return content;
    return _Glass(tokens: tokens, radius: tokens.controlRadius + 4, child: ClipRRect(
      borderRadius: BorderRadius.circular(tokens.controlRadius + 4),
      child: content,
    ));
  }
}

/// The floating bottom area: navigation, with or without the mini-player.
class ConceptDock extends StatelessWidget {
  const ConceptDock({
    super.key,
    required this.tokens,
    required this.fonts,
    required this.style,
    required this.selected,
    required this.onSelect,
    required this.playing,
    this.tucked = false,
    this.flush = false,
  });

  final BrandTokens tokens;
  final RoleFonts fonts;
  final DockStyle style;
  final NavEntry selected;
  final ValueChanged<NavEntry> onSelect;
  final bool playing;

  /// Docked flat to the bottom edge without the floating margins: the
  /// Library, whose protected roster needs the height (B1 refinement).
  final bool flush;

  /// Scrolled down: the navigation row has slid away; only the
  /// mini-player stays (nothing at all when nothing is playing). Scrolling
  /// up, or reaching the end, brings it back.
  final bool tucked;

  static const double margin = 10;

  /// Height the dock covers above the system navigation area: content
  /// must pad its scroll end by this much.
  static double reserve(DockStyle style, bool playing,
      {bool tucked = false, bool flush = false}) {
    if (tucked) return playing ? margin * 2 + ConceptMiniPlayer.height : 0;
    return (flush ? 0 : margin * 2) +
        ConceptNavBar.rowHeight +
        (playing ? ConceptMiniPlayer.height + (style == DockStyle.stacked ? 8 : 1) : 0);
  }

  @override
  Widget build(BuildContext context) {
    if (tucked) {
      return playing
          ? Padding(
              key: const ValueKey<String>('concept-dock'),
              padding: const EdgeInsets.all(margin),
              child: ConceptMiniPlayer(key: const ValueKey<String>('concept-mini-player'), tokens: tokens, fonts: fonts),
            )
          : const SizedBox.shrink(key: ValueKey<String>('concept-dock'));
    }
    final nav = ConceptNavBar(
      tokens: tokens,
      fonts: fonts,
      selected: selected,
      onSelect: onSelect,
      flat: style == DockStyle.unified && playing,
    );
    final Widget dock;
    if (!playing) {
      dock = nav;
    } else if (style == DockStyle.unified) {
      dock = _Glass(
        tokens: tokens,
        radius: tokens.navRadius,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConceptMiniPlayer(key: const ValueKey<String>('concept-mini-player'), tokens: tokens, fonts: fonts, flat: true),
            Container(height: 1, color: tokens.text.withValues(alpha: 0.07)),
            nav,
          ],
        ),
      );
    } else {
      dock = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: ConceptMiniPlayer(key: const ValueKey<String>('concept-mini-player'), tokens: tokens, fonts: fonts),
          ),
          const SizedBox(height: 8),
          nav,
        ],
      );
    }
    return Padding(
      key: const ValueKey<String>('concept-dock'),
      padding: EdgeInsets.all(flush ? 0 : margin),
      child: dock,
    );
  }
}

/// A compact header: mark, wordmark, search and import. No tab row.
class ConceptHeader extends StatelessWidget {
  const ConceptHeader({super.key, required this.tokens, required this.fonts, this.title});
  final BrandTokens tokens;
  final RoleFonts fonts;
  final String? title;

  static const double height = 52;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Row(
      children: [
        const SizedBox(width: 14),
        const SonusBrandMark(concept: SonusBrandConcept.waveformS, size: 28),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title ?? 'Sonus',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: roleStyle(fonts.display, 22, tokens.text, weight: fonts.displayWeight),
          ),
        ),
        IconButton(onPressed: () {}, tooltip: 'Search',
            icon: Icon(Icons.search_rounded, color: tokens.text)),
        IconButton(onPressed: () {}, tooltip: 'Import music',
            icon: Icon(Icons.add_rounded, color: tokens.text)),
        const SizedBox(width: 4),
      ],
    ),
  );
}

/// The Sonus 100 page as sample content: heading, rows, a headline, the
/// standard controls.
class SampleChartContent extends StatelessWidget {
  const SampleChartContent({
    super.key,
    required this.tokens,
    required this.fonts,
    required this.bottomReserve,
  });

  final BrandTokens tokens;
  final RoleFonts fonts;
  final double bottomReserve;

  static const _rows = [
    (1, 'Glass Hour', 'Mira Solenne', 0, '2 wks No. 1'),
    (2, 'Velvet Static', 'The Lanterns', 3, 'Up 3'),
    (3, 'Northbound', 'Ari Vale', -1, 'Down 1'),
    (4, 'Paper Moons', 'Juno & The Tide', 6, 'Up 6'),
    (5, 'Afterlight', 'Sera Quinn', 0, 'New'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    Widget rule() => t.rules
        ? Container(height: 1, color: t.text.withValues(alpha: 0.5))
        : const SizedBox.shrink();
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, bottomReserve + 12),
      children: [
        Text('YOUR PERSONAL CHART', style: roleStyle(fonts.accent, 12,
            t.secondary, weight: 700, letterSpacing: 1.6)),
        const SizedBox(height: 4),
        Text('Sonus 100', style: roleStyle(fonts.display, 40, t.text,
            weight: fonts.displayWeight, height: 1.0)),
        const SizedBox(height: 6),
        Text('Career standings · Week of Dec 6–12',
            style: roleStyle(fonts.interface, 13, t.secondaryText)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip('Songs', true), _chip('Albums & EPs', false), _chip('This week', false),
        ]),
        const SizedBox(height: 10),
        rule(),
        for (final (rank, title, artist, move, note) in _rows) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
              SizedBox(
                width: 34,
                child: Text('$rank', style: roleStyle(fonts.display, 22,
                    rank == 1 ? t.primary : t.text, weight: fonts.displayWeight)),
              ),
              StandInArt(seed: rank),
              const SizedBox(width: 12),
              Expanded(child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: roleStyle(fonts.interface, 15, t.text, weight: 600)),
                  Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: roleStyle(fonts.interface, 13, t.secondaryText)),
                ],
              )),
              Icon(
                move > 0 ? Icons.arrow_drop_up_rounded
                    : move < 0 ? Icons.arrow_drop_down_rounded
                    : Icons.remove_rounded,
                color: move > 0 ? t.up : move < 0 ? t.down : t.secondaryText,
              ),
              SizedBox(width: 74, child: Text(note, textAlign: TextAlign.end,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: roleStyle(fonts.interface, 12, t.secondaryText))),
            ])),
          ),
          Container(height: 1, color: t.divider),
        ],
        const SizedBox(height: 18),
        _headline(),
        const SizedBox(height: 18),
        Wrap(spacing: 10, runSpacing: 10, children: [
          FilledButton(
            onPressed: () {},
            style: FilledButton.styleFrom(
              backgroundColor: t.primary,
              foregroundColor: t.onPrimary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(t.controlRadius)),
            ),
            child: Text('Play chart', style: roleStyle(fonts.interface, 14,
                t.onPrimary, weight: 600)),
          ),
          OutlinedButton(
            onPressed: () {},
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: t.divider),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(t.controlRadius)),
            ),
            child: Text('Share', style: roleStyle(fonts.interface, 14, t.text,
                weight: 600)),
          ),
          Switch(value: true, onChanged: (_) {}, activeTrackColor: t.primary),
        ]),
      ],
    );
  }

  Widget _chip(String label, bool on) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: on ? tokens.primary.withValues(alpha: 0.18) : null,
      border: Border.all(color: on ? tokens.primary : tokens.divider),
      borderRadius: BorderRadius.circular(tokens.controlRadius + 6),
    ),
    child: Text(label, style: roleStyle(fonts.interface, 13,
        on ? tokens.text : tokens.secondaryText, weight: 600)),
  );

  Widget _headline() {
    final t = tokens;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.rules ? null : t.surface,
        border: t.rules
            ? Border(top: BorderSide(color: t.text.withValues(alpha: 0.5)))
            : null,
        borderRadius: t.rules ? null : BorderRadius.circular(t.cardRadius),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('PULSEPOP', style: roleStyle(fonts.accent, 11, t.secondary,
              weight: 700, letterSpacing: 1.4)),
          const SizedBox(height: 6),
          Text('Glass Hour holds No. 1 for a second straight week',
              style: roleStyle(fonts.editorial, 19, t.text, weight: 600, height: 1.2)),
          const SizedBox(height: 6),
          Text('Mira Solenne keeps the top spot as Velvet Static climbs three.',
              style: roleStyle(fonts.interface, 13, t.secondaryText, height: 1.35)),
        ])),
        const SizedBox(width: 12),
        const StandInArt(seed: 1, size: 64, radius: 8),
      ]),
    );
  }
}

/// A full sample screen at phone size: header, content, floating dock.
class SampleScreen extends StatelessWidget {
  const SampleScreen({
    super.key,
    required this.tokens,
    this.fonts = const RoleFonts(),
    this.dock = DockStyle.unified,
    this.playing = true,
    this.selected = NavEntry.sonus100,
    this.systemTop = 40,
    this.systemBottom = 48,
  });

  final BrandTokens tokens;
  final RoleFonts fonts;
  final DockStyle dock;
  final bool playing;
  final NavEntry selected;
  final double systemTop;
  final double systemBottom;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    final reserve = ConceptDock.reserve(dock, playing);
    return ColoredBox(
      color: t.background,
      child: Stack(children: [
        if (t.atmosphere != null)
          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.6, -1.1),
              radius: 1.2,
              colors: [t.atmosphere!.withValues(alpha: 0.55), t.background.withValues(alpha: 0)],
            ),
          ))),
        Column(children: [
          SizedBox(height: systemTop),
          ConceptHeader(tokens: t, fonts: fonts),
          Expanded(child: SampleChartContent(tokens: t, fonts: fonts,
              bottomReserve: reserve)),
          SizedBox(height: systemBottom),
        ]),
        Positioned(
          left: 0, right: 0, bottom: systemBottom,
          child: ConceptDock(tokens: t, fonts: fonts, style: dock,
              selected: selected, onSelect: (_) {}, playing: playing),
        ),
        Positioned(left: 0, right: 0, bottom: 0, height: systemBottom,
            child: ColoredBox(color: t.background)),
      ]),
    );
  }
}
