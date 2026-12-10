// App Update 1.5 Expression, B1 refinement: the destinations every theme
// renders through. One implementation; themes only change tokens.
//
// Ownership contracts shown here:
// - the Living Magazine cover keeps its fixed category inks (never themed);
// - Now Playing and Artist heroes take their atmosphere from the artwork;
//   the theme only supplies type, controls and surfaces around it;
// - Library is not drawn here: its design is locked (see the nav lab).
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'brand_proposal.dart';
import 'expression_surfaces.dart';
import 'lab_titles.dart';
import 'theme_library.dart';

enum Destination { home, sonus100, nowPlaying, insights, artist }

RoleFonts roleFontsFor(ResolvedType type) => RoleFonts(
  display: type.display.labFamily,
  editorial: type.editorial.labFamily,
  interface: type.interface.labFamily,
  accent: type.accent.labFamily,
  displayWeight: type.display.heavy,
);

class ThemedScreen extends StatelessWidget {
  const ThemedScreen({super.key, required this.spec, required this.type,
      required this.destination, required this.titles, this.artistArt, this.albumArt,
      this.systemTop = 40, this.systemBottom = 48});

  final ThemeSpec spec;
  final ResolvedType type;
  final Destination destination;
  final LabTitles titles;
  final ui.Image? artistArt;
  final ui.Image? albumArt;
  final double systemTop;
  final double systemBottom;

  @override
  Widget build(BuildContext context) {
    final t = spec.tokens;
    final fonts = roleFontsFor(type);
    if (destination == Destination.nowPlaying) return _nowPlaying(t);
    final reserve = ConceptDock.reserve(DockStyle.unified, true);
    final selected = switch (destination) {
      Destination.sonus100 => NavEntry.sonus100,
      Destination.insights => NavEntry.insights,
      Destination.artist => NavEntry.library,
      _ => NavEntry.home,
    };
    final body = switch (destination) {
      Destination.home => _home(t, reserve),
      Destination.sonus100 => _chart(t, reserve),
      Destination.insights => _insights(t, reserve),
      Destination.artist => _artist(t, reserve),
      Destination.nowPlaying => const SizedBox(),
    };
    return Stack(children: [
      Positioned.fill(child: ThemeBackdrop(spec)),
      Column(children: [
        SizedBox(height: systemTop),
        if (destination != Destination.artist)
          ConceptHeader(tokens: t, fonts: fonts, title: switch (destination) {
            Destination.sonus100 => 'Sonus 100',
            Destination.insights => 'Insights',
            _ => null,
          }),
        Expanded(child: body),
        SizedBox(height: systemBottom),
      ]),
      if (spec.decoration == ThemeDecoration.letterbox) ...[
        Positioned(left: 0, right: 0, top: systemTop + 52, height: 10,
            child: const ColoredBox(color: Colors.black)),
      ],
      Positioned(left: 0, right: 0, bottom: systemBottom, child: ConceptDock(
        tokens: t, fonts: fonts, style: DockStyle.unified, selected: selected,
        onSelect: (_) {}, playing: true)),
    ]);
  }

  Widget _kicker(String s, Color c) => Text(s, style: type.a(12, c, letterSpacing: 1.3));

  Widget _home(BrandTokens t, double reserve) => ListView(
    padding: EdgeInsets.only(bottom: reserve + 8),
    children: [
      MagazineCoverStandIn(titles: titles, art: artistArt),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
        child: ThemeTitle('Continue Listening', spec: spec, type: type, size: 24, maxLines: 1),
      ),
      SizedBox(height: 150, child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final (n, r) in titles.releases.take(3).indexed)
            Padding(
              padding: const EdgeInsets.only(right: 12, top: 8),
              child: SizedBox(width: 128, child: ThemeCard(spec: spec,
                padding: const EdgeInsets.all(8),
                decorate: n == 0,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ClipRRect(borderRadius: BorderRadius.circular(t.cardRadius / 2),
                      child: SizedBox(height: 70, width: 112,
                          child: LabArt(image: n == 0 ? albumArt : null, seed: n + 1))),
                  const SizedBox(height: 6),
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: type.i(13, t.text, weight: 600)),
                  Text(r.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: type.i(11.5, t.secondaryText)),
                ]),
              )),
            ),
        ],
      )),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: ThemeCard(spec: spec, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kicker('SONUS 100 BULLETIN', t.secondary),
            const SizedBox(height: 6),
            Text('${titles.song.title} holds No. 1 for a second straight week',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: type.e(19, t.text)),
          ],
        )),
      ),
    ],
  );

  Widget _chart(BrandTokens t, double reserve) {
    final rows = [titles.song, ...titles.releases.take(4)];
    const moves = ['—', '▲ 3', '▼ 1', '▲ 6', 'NEW'];
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, reserve + 8),
      children: [
        _kicker('YOUR PERSONAL CHART', t.secondary),
        ThemeTitle('Sonus 100', spec: spec, type: type, size: 46, maxLines: 1),
        const SizedBox(height: 2),
        Text('Career standings · Week of Dec 6–12', style: type.i(13, t.secondaryText)),
        const SizedBox(height: 12),
        for (final (n, r) in rows.indexed)
          Container(
            height: 62,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(
                color: t.divider.withValues(alpha: 0.8)))),
            child: Row(children: [
              SizedBox(width: 34, child: Text('${n + 1}', style: type.d(24,
                  n == 0 ? t.primary : t.text))),
              ClipRRect(borderRadius: BorderRadius.circular(t.cardRadius / 3),
                  child: SizedBox.square(dimension: 44,
                      child: LabArt(image: n == 0 ? albumArt : null, seed: n))),
              const SizedBox(width: 12),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: type.i(15, t.text, weight: 600)),
                Text(r.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: type.i(12.5, t.secondaryText)),
              ])),
              if (moves[n].startsWith('▲') || moves[n].startsWith('▼'))
                Icon(moves[n].startsWith('▲') ? Icons.arrow_drop_up_rounded
                    : Icons.arrow_drop_down_rounded,
                    color: moves[n].startsWith('▲') ? t.up : t.down, size: 22),
              Text(moves[n].replaceAll(RegExp('[▲▼] '), ''), style: type.i(12,
                  moves[n].startsWith('N') ? t.secondary : t.secondaryText, weight: 700)),
            ]),
          ),
        const SizedBox(height: 16),
        ThemeCard(spec: spec, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kicker('PULSEPOP', t.secondary),
            const SizedBox(height: 6),
            Text('${titles.song.title} holds No. 1 for a second straight week',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: type.e(19, t.text)),
            const SizedBox(height: 6),
            Text('${titles.artist} keeps the top spot as the Top 10 reshuffles.',
                maxLines: 2, style: type.i(13, t.secondaryText)),
          ],
        )),
      ],
    );
  }

  Widget _insights(BrandTokens t, double reserve) => ListView(
    padding: EdgeInsets.fromLTRB(16, 4, 16, reserve + 8),
    children: [
      _kicker('THIS WEEK', t.secondary),
      ThemeTitle('12h 40m', spec: spec, type: type, size: 52, maxLines: 1),
      Text('of listening · up 18% on last week', style: type.e(16, t.secondaryText)),
      const SizedBox(height: 14),
      ThemeCard(spec: spec, child: SizedBox(height: 130, child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (n, h) in [0.4, 0.7, 0.55, 0.9, 0.62, 1.0, 0.48].indexed)
            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              Container(height: 92 * h, margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: n == 5 ? t.primary : t.primary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(t.cardRadius > 8 ? 6 : 0))),
              const SizedBox(height: 6),
              Text('MTWTFSS'[n], style: type.i(11, t.secondaryText)),
            ])),
        ],
      ))),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: ThemeCard(spec: spec, decorate: false, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kicker('TOP ARTIST', t.secondaryText),
            const SizedBox(height: 6),
            Text(titles.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: type.d(22, t.text)),
            Text('24 streams', style: type.i(12.5, t.secondaryText)),
          ],
        ))),
        const SizedBox(width: 12),
        Expanded(child: ThemeCard(spec: spec, decorate: false, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kicker('NEW FINDS', t.secondaryText),
            const SizedBox(height: 6),
            Text('14', style: type.d(26, t.secondary)),
            Text('first plays', style: type.i(12.5, t.secondaryText)),
          ],
        ))),
      ]),
    ],
  );

  Widget _artist(BrandTokens t, double reserve) => ListView(
    padding: EdgeInsets.only(bottom: reserve + 8),
    children: [
      SizedBox(height: 420, child: Stack(fit: StackFit.expand, children: [
        LabArt(image: artistArt),
        // The artwork owns this atmosphere: a neutral scrim, never a theme tint.
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0.4, 1],
          colors: [Color(0x00000000), Color(0xE6000000)]))),
        Positioned(left: 16, right: 16, bottom: 14, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kicker('ARTIST · No. 1 THIS WEEK', Colors.white70),
            ThemeTitle(titles.artist, spec: spec, type: type, size: 52, color: Colors.white),
          ],
        )),
      ])),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(color: t.primary,
                borderRadius: BorderRadius.circular(t.cardRadius)),
            child: Text('Play', style: type.i(15, t.onPrimary, weight: 700)),
          ),
          const SizedBox(width: 12),
          Text('Shuffle', style: type.i(15, t.text, weight: 600)),
          const Spacer(),
          Text('24 streams · Peak No. 1', style: type.i(12.5, t.secondaryText)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: ThemeCard(spec: spec, child: Text(
            '${titles.song.title} spent two weeks at No. 1 and leads ${titles.artist}\'s '
            'career run.', maxLines: 3, style: type.e(17, t.text))),
      ),
    ],
  );

  Widget _nowPlaying(BrandTokens t) {
    final art = albumArt;
    return Stack(fit: StackFit.expand, children: [
      // Artwork-owned atmosphere: the cover itself, blurred, behind a
      // neutral scrim. The theme does not tint it.
      ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
          child: LabArt(image: art, seed: 2)),
      const ColoredBox(color: Color(0x99000000)),
      Padding(
        padding: EdgeInsets.fromLTRB(24, systemTop + 16, 24, systemBottom + 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 30),
            const Spacer(),
            _kicker('NOW PLAYING', Colors.white70),
            const Spacer(),
            const Icon(Icons.more_horiz_rounded, color: Colors.white),
          ]),
          const SizedBox(height: 22),
          ClipRRect(borderRadius: BorderRadius.circular(t.cardRadius),
              child: SizedBox.square(dimension: 336, child: LabArt(image: art, seed: 2))),
          const SizedBox(height: 24),
          ThemeTitle(titles.song.title, spec: spec, type: type, size: 30,
              color: Colors.white),
          const SizedBox(height: 4),
          Text(titles.song.artist, style: type.i(16, Colors.white70)),
          const Spacer(),
          ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(
              value: 0.38, minHeight: 4, color: t.primary,
              backgroundColor: Colors.white24)),
          const SizedBox(height: 6),
          Row(children: [
            Text('1:38', style: type.i(12, Colors.white70)),
            const Spacer(),
            Text('4:17', style: type.i(12, Colors.white70)),
          ]),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            const Icon(Icons.shuffle_rounded, color: Colors.white70),
            const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 40),
            Container(
              width: 72, height: 72,
              decoration: BoxDecoration(color: t.primary, shape: BoxShape.circle),
              child: Icon(Icons.pause_rounded, color: t.onPrimary, size: 40),
            ),
            const Icon(Icons.skip_next_rounded, color: Colors.white, size: 40),
            const Icon(Icons.repeat_rounded, color: Colors.white70),
          ]),
        ]),
      ),
    ]);
  }
}

/// The Living Magazine cover, drawn as a stand-in with its FIXED inks: the
/// theme never recolours the masthead or category marks.
class MagazineCoverStandIn extends StatelessWidget {
  const MagazineCoverStandIn({super.key, required this.titles, this.art});
  final LabTitles titles;
  final ui.Image? art;

  static const mastheadKey = ValueKey<String>('magazine-masthead');
  static const categoryKey = ValueKey<String>('magazine-category');

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 400,
    child: Stack(fit: StackFit.expand, children: [
      LabArt(image: art),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [0.5, 1],
        colors: [Color(0x00000000), Color(0xCC0B0B0F)]))),
      Positioned(left: 16, top: 6, child: Text('SONUS', key: mastheadKey,
          textScaler: TextScaler.noScaling,
          style: const TextStyle(fontFamily: 'Fraunces', fontSize: 74, height: 1,
              color: FixedColours.artist, fontWeight: FontWeight.w900,
              fontVariations: [FontVariation('wght', 900)]))),
      Positioned(left: 16, bottom: 16, right: 16, child: Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(key: categoryKey, color: FixedColours.artist,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: const Text('ARTIST OF THE WEEK', textScaler: TextScaler.noScaling,
                  style: TextStyle(fontFamily: 'sans-serif-condensed', fontSize: 12,
                      color: FixedColours.coverInk, fontWeight: FontWeight.w700))),
          const SizedBox(height: 6),
          Text(titles.artist, textScaler: TextScaler.noScaling,
              style: const TextStyle(fontFamily: 'Fraunces', fontSize: 40,
                  color: Colors.white, fontWeight: FontWeight.w800, height: 1,
                  fontVariations: [FontVariation('wght', 800)])),
          const Text('Living Magazine · fixed category inks', textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 11, color: Colors.white60)),
        ],
      )),
    ]),
  );
}
