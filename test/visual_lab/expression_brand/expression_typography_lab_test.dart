// App Update 1.5 Expression, B1 refinement: the typography library.
// A curated 60-family catalog (four roles, fourteen aesthetics), theme
// default combinations, artist and album overrides, a font picker concept,
// and the title-fitting and readable-fallback rules. Lab only; proposal,
// not approval; nothing is bundled.
//
// The catalog fonts are read at test time from
// --dart-define=SONUS_LAB_FONTS=<folder> (unmodified google/fonts files in
// the ignored _internal folder); without it the specimen tests are skipped.
// SONUS_LAB_REAL_ART adds real titles and artwork; SONUS_LAB_OUT writes
// the boards.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../support/device_layout.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';
import 'support/fitted_title.dart';
import 'support/lab_titles.dart';
import 'support/typography_catalog.dart';

const _t = PaletteDirections.a;
const _card = LabDevice('catalog card 384×300', Size(384, 300), 2.0);
const _screen = LabDevice('S26 384×832', Size(384, 832), 2.8125);

final _measure = () {
  final f = File('$labFonts/../measure.json');
  if (labFonts.isEmpty || !f.existsSync()) return <String, dynamic>{};
  return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
}();

int _kb(FontCandidate f, String key) {
  final m = _measure[f.bundled ? 'fraunces' : f.folder];
  return m == null ? 0 : ((m[key] as num) / 1024).round();
}

TextStyle _s(FontCandidate f, double size, Color color,
        {double? weight, double? height, double letterSpacing = 0}) {
  final w = weight == null ? 400.0 : (weight > f.heavy ? f.heavy : weight);
  return TextStyle(
    fontFamily: f.labFamily, fontSize: size, color: color, height: height,
    letterSpacing: letterSpacing,
    fontWeight: FontWeight.values[((w / 100).round() - 1).clamp(0, 8)],
    fontVariations: [if (f.variable && f.hasWeightAxis) FontVariation('wght', w)],
  );
}

final _readable = FontCatalog.byFamily('Atkinson Hyperlegible Next');

class _Chip extends StatelessWidget {
  const _Chip(this.label, {this.color, this.filled = false});
  final String label;
  final Color? color;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(right: 4, bottom: 4),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: filled ? (color ?? _t.primary).withValues(alpha: 0.2) : null,
      border: Border.all(color: (color ?? _t.divider).withValues(alpha: 0.9)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(label, style: roleStyle(realRobotoFamily, 10, color ?? _t.secondaryText,
        weight: 600)),
  );
}

/// One catalog entry, previewed with real titles.
class _CatalogCard extends StatelessWidget {
  const _CatalogCard(this.font, this.titles);
  final FontCandidate font;
  final LabTitles titles;

  @override
  Widget build(BuildContext context) {
    final rfn = font.reservedNames;
    return ColoredBox(
      color: _t.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(children: [
            for (final a in font.aesthetics) _Chip(a.label),
            _Chip(font.readability.label, color: font.readability == Readability.showpiece
                ? const Color(0xFFFFB86B) : _t.up),
          ]),
          const SizedBox(height: 4),
          FittedTitle(titles.artist, font: font, fallback: _readable, size: 44,
              color: _t.text, maxLines: 1, showpieceMaxChars: 40),
          const SizedBox(height: 4),
          FittedTitle(titles.album.title, font: font, fallback: _readable, size: 24,
              color: _t.secondaryText, weight: font.medium, maxLines: 2,
              height: 1.15, showpieceMaxChars: 40),
          const SizedBox(height: 6),
          Text('No. 1 · Sonus 100 · ${titles.song.title}', maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _s(font, 15, _t.primary, weight: font.medium)),
          const Spacer(),
          Container(height: 1, color: _t.divider),
          const SizedBox(height: 5),
          Text('${font.family}${font.bundled ? ' (bundled today)' : ''} · '
              '${font.licence}${rfn.isEmpty ? '' : ' · RFN ${rfn.map((r) => '"$r"').join(', ')}'}',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: roleStyle(realRobotoFamily, 11, _t.text, weight: 600)),
          Text('${_kb(font, 'full')} KB full · ${_kb(font, 'latin')} KB Latin · '
              '${_kb(font, 'latin_one_weight')} KB one weight · ${font.tier.label}',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: roleStyle(realRobotoFamily, 10.5, _t.secondaryText)),
        ]),
      ),
    );
  }
}

/// A theme's default four-role combination.
class _Combo {
  const _Combo(this.name, this.theme, this.display, this.editorial, this.interface,
      this.accent, {this.upperDisplay = false});
  final String name;
  final String theme;
  final String display, editorial, accent;
  final String? interface; // null: Roboto (system)
  final bool upperDisplay;
  FontCandidate get d => FontCatalog.byFamily(display);
  FontCandidate get e => FontCatalog.byFamily(editorial);
  FontCandidate? get i => interface == null ? null : FontCatalog.byFamily(interface!);
  FontCandidate get a => FontCatalog.byFamily(accent);
}

const _combos = [
  _Combo('Magazine', 'Editorial · Newsprint Night', 'Playfair Display', 'Newsreader', null, 'Bebas Neue'),
  _Combo('Couture', 'Editorial · Gallery', 'Bodoni Moda', 'Cormorant', 'Manrope', 'Italiana'),
  _Combo('Premiere', 'Atmospheric · Dusk', 'Cinzel', 'Instrument Serif', 'Figtree', 'Oswald', upperDisplay: true),
  _Combo('Arena', 'Electric · Voltage', 'Anton', 'DM Serif Display', 'Plus Jakarta Sans', 'Big Shoulders', upperDisplay: true),
  _Combo('Pop Sugar', 'Electric · Rose Signal', 'Fredoka', 'Instrument Serif', 'Outfit', 'Dancing Script'),
  _Combo('Club Flyer', 'Electric · Strobe', 'Syne', 'Space Grotesk', 'DM Sans', 'Unbounded'),
  _Combo('Chrome 2001', 'Retro · Chrome Era', 'Michroma', 'Sora', 'Sora', 'Audiowide', upperDisplay: true),
  _Combo('Tape Deck', 'Retro · Tape Deck', 'Shrikhand', 'Young Serif', 'Space Grotesk', 'Space Mono'),
  _Combo('Arcade', 'Retro · Arcade', 'Press Start 2P', 'Space Grotesk', 'Space Grotesk', 'VT323', upperDisplay: true),
  _Combo('Set List', 'Minimal · Graphite', 'Permanent Marker', 'Newsreader', 'Figtree', 'Caveat'),
  _Combo('Quiet', 'Minimal · Mono', 'Outfit', 'Literata', 'Inter', 'Space Mono'),
  _Combo('Readable', 'Any theme · Readable display text', 'Atkinson Hyperlegible Next', 'Atkinson Hyperlegible Next', 'Atkinson Hyperlegible Next', 'Atkinson Hyperlegible Next'),
];

TextStyle _iface(_Combo c, double size, Color color, {double weight = 400}) =>
    c.i == null ? roleStyle(realRobotoFamily, size, color, weight: weight)
        : _s(c.i!, size, color, weight: weight);

/// An Artist (or Album) profile hero with four roles; the artwork owns the
/// atmosphere, never the theme.
class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.combo, required this.titles, this.art,
      this.album = false, this.overrideNote, this.readableDisplay = false});
  final _Combo combo;
  final LabTitles titles;
  final ui.Image? art;
  final bool album;
  final String? overrideNote;
  final bool readableDisplay;

  @override
  Widget build(BuildContext context) {
    final name = album ? titles.album.title : titles.artist;
    final shown = combo.upperDisplay ? name.toUpperCase() : name;
    return ColoredBox(
      color: _t.background,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 470,
          child: Stack(fit: StackFit.expand, children: [
            LabArt(image: art, seed: album ? 1 : 0),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              stops: [0.35, 1], colors: [Color(0x00000000), Color(0xF2111318)]))),
            Positioned(
              left: 18, right: 18, bottom: 16,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (overrideNote != null) Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _Chip(overrideNote!, color: _t.primary, filled: true)),
                Text(album ? 'ALBUM · ${titles.album.artist.toUpperCase()}'
                    : 'ARTIST · No. 1 THIS WEEK', maxLines: 1,
                    style: _s(combo.a, 15, _t.secondary, weight: combo.a.heavy,
                        letterSpacing: 1.2)),
                const SizedBox(height: 2),
                FittedTitle(shown, font: combo.d, fallback: _readable, size: 58,
                    color: const Color(0xFFF7F4EE), maxLines: 2,
                    readableDisplay: readableDisplay),
                const SizedBox(height: 6),
                Text(album
                    ? '${titles.album.title} returns to the Top 10 in its sixth week'
                    : '${titles.song.title} holds the top spot for a second week',
                    maxLines: 2, style: _s(combo.e, 18, const Color(0xFFE9E4DA),
                        weight: combo.e.medium, height: 1.2)),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
          child: Text(album ? '16 songs · 45:43 · Pop · 9 streams'
              : '24 streams · 3 albums · 41 songs · Peak No. 1',
              style: _iface(combo, 13, _t.secondaryText)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(color: _t.primary,
                  borderRadius: BorderRadius.circular(14)),
              child: Text('Play', style: _iface(combo, 15, _t.onPrimary, weight: 600)),
            ),
            const SizedBox(width: 10),
            Text('Shuffle', style: _iface(combo, 15, _t.text, weight: 600)),
          ]),
        ),
        for (final (n, r) in titles.releases.take(3).indexed)
          SizedBox(height: 56, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(children: [
              SizedBox(width: 26, child: Text('${n + 1}',
                  style: _s(combo.a, 20, _t.primary, weight: combo.a.heavy))),
              StandInArt(seed: n, size: 40),
              const SizedBox(width: 12),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: _iface(combo, 15, _t.text, weight: 600)),
                Text(r.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: _iface(combo, 12.5, _t.secondaryText)),
              ])),
            ]),
          )),
      ]),
    );
  }
}

/// Appearance › Typography: per-role picker with search, aesthetic filters,
/// delivery badges and a live preview.
class _FontPicker extends StatelessWidget {
  const _FontPicker({required this.titles, required this.role, required this.query,
      required this.filter, required this.selected, required this.fonts,
      this.forArtist = false});
  final LabTitles titles;
  final TypeRole role;
  final String query;
  final FontAesthetic? filter;
  final String selected;
  final List<FontCandidate> fonts;
  final bool forArtist;

  @override
  Widget build(BuildContext context) {
    final sel = FontCatalog.byFamily(selected);
    final ui = realRobotoFamily;
    Widget row(FontCandidate f) {
      final chosen = f.family == selected;
      final pack = f.tier == DeliveryTier.pack;
      return Container(
        height: 66,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: chosen ? _t.primary.withValues(alpha: 0.12) : null,
          border: Border(bottom: BorderSide(color: _t.divider.withValues(alpha: 0.6))),
        ),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(titles.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: _s(f, 24, _t.text, weight: f.heavy, height: 1.1)),
            Text('${f.family} · ${f.aesthetics.map((a) => a.label).join(', ')}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: roleStyle(ui, 11.5, _t.secondaryText)),
          ])),
          if (f.readability == Readability.showpiece)
            const Padding(padding: EdgeInsets.only(right: 6),
                child: Icon(Icons.visibility_outlined, size: 16, color: Color(0xFFFFB86B))),
          if (pack)
            _Chip('${_kb(f, 'latin_woff2')} KB', color: _t.primary)
          else
            Icon(chosen ? Icons.check_circle_rounded : Icons.star_border_rounded,
                color: chosen ? _t.primary : _t.secondaryText, size: 20),
        ]),
      );
    }

    return ColoredBox(
      color: _t.background,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 40),
        SizedBox(height: 52, child: Row(children: [
          IconButton(onPressed: () {}, icon: Icon(Icons.close_rounded, color: _t.text)),
          Expanded(child: Text(forArtist ? 'Typeface for ${titles.artist}' : 'Typography',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: roleStyle('Fraunces', 21, _t.text, weight: 800))),
        ])),
        // Live preview of the draft.
        Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _t.surface, borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _t.primary.withValues(alpha: 0.5))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('PREVIEW · ${role.label.toUpperCase()}',
                style: roleStyle(ui, 10.5, _t.secondaryText, weight: 700, letterSpacing: 1.1)),
            const SizedBox(height: 4),
            FittedTitle(titles.artist, font: sel, fallback: _readable, size: 40,
                color: _t.text, maxLines: 1),
            Text(titles.album.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: _s(sel, 18, _t.secondaryText, weight: sel.medium)),
          ]),
        ),
        if (!forArtist) SizedBox(height: 40, child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final r in TypeRole.values) Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text(r.label), selected: r == role,
                  onSelected: (_) {}, visualDensity: VisualDensity.compact),
            ),
          ],
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: _t.raised, borderRadius: BorderRadius.circular(21)),
            child: Row(children: [
              Icon(Icons.search_rounded, color: _t.secondaryText, size: 20),
              const SizedBox(width: 8),
              Text(query.isEmpty ? 'Search 60 typefaces' : query,
                  style: roleStyle(ui, 14, query.isEmpty ? _t.secondaryText : _t.text)),
            ]),
          ),
        ),
        SizedBox(height: 34, child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            _Chip('Favourites', color: filter == null && query.isEmpty ? _t.primary : null),
            for (final a in FontAesthetic.values)
              _Chip(a.label, color: a == filter ? _t.primary : null, filled: a == filter),
          ],
        )),
        Expanded(child: ListView(padding: EdgeInsets.zero, children: [
          for (final f in fonts) row(f),
        ])),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 52),
          decoration: BoxDecoration(color: _t.surface,
              border: Border(top: BorderSide(color: _t.divider))),
          child: Row(children: [
            TextButton(onPressed: () {}, child: Text(forArtist ? 'Default' : 'Reset',
                style: roleStyle(ui, 14, _t.secondaryText, weight: 600))),
            const Spacer(),
            OutlinedButton(onPressed: () {}, child: Text('Cancel',
                style: roleStyle(ui, 14, _t.text, weight: 600))),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {},
              style: FilledButton.styleFrom(backgroundColor: _t.primary),
              child: Text(forArtist ? 'Apply to artist' : 'Apply',
                  style: roleStyle(ui, 14, _t.onPrimary, weight: 600)),
            ),
          ]),
        ),
      ]),
    );
  }
}

void main() {
  var loaded = false;
  final titles = LabTitles.load();
  setUpAll(() async {
    await loadHomecomingTestFonts();
    loaded = await loadSpecimenFonts();
  });

  test('the catalog is complete, licensed and searchable', () {
    expect(FontCatalog.all.length, inInclusiveRange(40, 60));
    expect({for (final f in FontCatalog.all) f.family}.length, FontCatalog.all.length);
    for (final a in FontAesthetic.values) {
      expect(FontCatalog.all.where((f) => f.aesthetics.contains(a)), isNotEmpty,
          reason: a.label);
    }
    for (final r in TypeRole.values) {
      expect(FontCatalog.all.where((f) => f.roles.contains(r)).length,
          greaterThanOrEqualTo(8), reason: r.label);
    }
    expect(FontCatalog.all.where((f) => f.accessible), isNotEmpty);
    for (final f in FontCatalog.all) {
      expect(['OFL-1.1', 'Apache-2.0'], contains(f.licence), reason: f.family);
    }
    if (!loaded) return;
    // The register's licences and Reserved Font Names match the catalog.
    for (final f in FontCatalog.all.where((f) => !f.bundled)) {
      final m = _measure[f.folder] as Map<String, dynamic>?;
      if (m == null) continue;
      expect(m['license'], f.licence == 'OFL-1.1' ? 'OFL' : 'APACHE2', reason: f.family);
      expect((m['reserved_names'] as List).toSet(), f.reservedNames.toSet(), reason: f.family);
    }

    int sum(Iterable<FontCandidate> fs, String key) =>
        fs.fold(0, (s, f) => s + (f.bundled ? 0 : (_measure[f.folder]?[key] as num? ?? 0).toInt()));
    String mb(int b) => '${(b / 1048576).toStringAsFixed(2)} MB';
    final b = StringBuffer('# B1 refinement: typography catalog (${FontCatalog.all.length} families)\n\n'
        'Licences and Reserved Font Names are read per family from google/fonts '
        '(`font_specimens/LICENSE_REGISTER.md`) and asserted equal to the catalog. '
        'Sizes: *full* = unmodified file(s); *Latin* = subset to Basic Latin, Latin-1, '
        'Latin Extended-A/B and common punctuation, all OpenType features kept; '
        '*one weight* = variable fonts instanced at their display weight, then subset; '
        '*APK* ≈ deflate-compressed; *download* = WOFF2 of the Latin subset.\n\n'
        '| Family | Roles | Aesthetics | Readability | Tier | Licence | RFN | Full KB | Latin KB | One weight KB |\n'
        '|---|---|---|---|---|---|---|---|---|---|\n');
    for (final f in FontCatalog.all) {
      b.writeln('| ${f.family}${f.bundled ? ' (bundled)' : ''} | ${f.roles.map((r) => r.label).join(', ')} | '
          '${f.aesthetics.map((a) => a.label).join(', ')} | ${f.readability.label} | ${f.tier.name} | '
          '${f.licence} | ${f.reservedNames.join(', ').isEmpty ? '-' : f.reservedNames.join(', ')} | '
          '${_kb(f, 'full')} | ${_kb(f, 'latin')} | ${_kb(f, 'latin_one_weight')} |');
    }
    b.writeln('\n## Delivery options (excluding Fraunces, already bundled)\n');
    b.writeln('| Set | Families | Full files | Full, APK (deflate) | Latin subset | Latin, APK | One weight + Latin | One weight, APK | Download (WOFF2 Latin) |');
    b.writeln('|---|---|---|---|---|---|---|---|---|');
    final sets = {
      'Core tier': FontCatalog.all.where((f) => f.tier == DeliveryTier.core && !f.bundled),
      'Core + Standard': FontCatalog.all.where((f) => f.tier != DeliveryTier.pack && !f.bundled),
      'Expansion packs': FontCatalog.all.where((f) => f.tier == DeliveryTier.pack),
      'Whole catalog': FontCatalog.all.where((f) => !f.bundled),
    };
    for (final MapEntry(key: name, value: fs) in sets.entries) {
      b.writeln('| $name | ${fs.length} | ${mb(sum(fs, 'full'))} | ${mb(sum(fs, 'full_deflate'))} | '
          '${mb(sum(fs, 'latin'))} | ${mb(sum(fs, 'latin_deflate'))} | ${mb(sum(fs, 'latin_one_weight'))} | '
          '${mb(sum(fs, 'latin_one_weight_deflate'))} | ${mb(sum(fs, 'latin_woff2'))} |');
    }
    b.writeln('\nFor scale: the App Update 1.4 RC2 release APK is 82.9 MB (79.05 MiB).');
    writeReport('typography/CATALOG.md', b.toString());
  });

  testWidgets('TY01-TY05 catalog cards with real titles', (tester) async {
    if (!loaded) {
      markTestSkipped('SONUS_LAB_FONTS not set');
      return;
    }
    final cells = <BoardCell>[];
    for (final f in FontCatalog.all) {
      cells.add(BoardCell(f.family, await capture(tester, _CatalogCard(f, titles),
          device: _card, ratio: 2)));
      expect(tester.takeException(), isNull, reason: f.family);
    }
    const groups = [
      ('Editorial & luxury serifs', 0, 15),
      ('Bold, condensed, geometric & minimal (1)', 15, 30),
      ('Geometric & minimal (2), retro', 30, 42),
      ('Y2K, futuristic, experimental', 42, 51),
      ('Handwritten, script & playful', 51, 60),
    ];
    for (final (n, (label, from, to)) in groups.indexed) {
      final part = cells.sublist(from, to);
      await board(tester, 'typography/TY0${n + 1}_catalog.png',
          'B1R · TY0${n + 1} · Typography catalog: $label · '
          '${titles.real ? 'your library titles' : 'fixture titles'} (proposal)', [
        for (var r = 0; r < part.length; r += 5)
          part.sublist(r, r + 5 > part.length ? part.length : r + 5),
      ], cellHeight: 600);
    }
  });

  testWidgets('TY06 theme default combinations and TY07 artist/album overrides',
      (tester) async {
    if (!loaded) {
      markTestSkipped('SONUS_LAB_FONTS not set');
      return;
    }
    final artistArt = await loadLabArt(tester, titles.artistArt);
    final albumArt = await loadLabArt(tester, titles.albumArt);
    final cells = <BoardCell>[];
    for (final c in _combos) {
      cells.add(BoardCell('${c.name} — ${c.theme}', await capture(tester,
          _ProfileHero(combo: c, titles: titles, art: artistArt), device: _screen)));
      expect(tester.takeException(), isNull, reason: c.name);
    }
    await board(tester, 'typography/TY06_theme_default_combinations.png',
        'B1R · TY06 · Theme default typography: Display / Editorial / Interface / '
        'Accent on an Artist profile (artwork owns the atmosphere) — proposal',
        [cells.sublist(0, 6), cells.sublist(6)], cellHeight: 1000);

    final over = <BoardCell>[
      BoardCell('Artist profile · theme default (Magazine)', await capture(tester,
          _ProfileHero(combo: _combos[0], titles: titles, art: artistArt), device: _screen)),
      BoardCell('Artist override: Bodoni Moda for this artist', await capture(tester,
          _ProfileHero(combo: const _Combo('o', '', 'Bodoni Moda', 'Newsreader', null, 'Bebas Neue'),
              titles: titles, art: artistArt,
              overrideNote: 'Typeface: Bodoni Moda · this artist only'), device: _screen)),
      BoardCell('Override sheet (search "lux", Luxury)', await capture(tester,
          _FontPicker(titles: titles, role: TypeRole.display, query: 'lux',
              filter: FontAesthetic.luxury, selected: 'Bodoni Moda', forArtist: true,
              fonts: FontCatalog.all.where((f) => f.aesthetics.contains(FontAesthetic.luxury)).toList()),
          device: _screen)),
      BoardCell('Album override: Instrument Serif for this album', await capture(tester,
          _ProfileHero(combo: const _Combo('o', '', 'Instrument Serif', 'Instrument Serif', null, 'Oswald'),
              titles: titles, art: albumArt, album: true,
              overrideNote: 'Typeface: Instrument Serif · this album only'), device: _screen)),
      BoardCell('Readable display text on (accessibility)', await capture(tester,
          _ProfileHero(combo: const _Combo('o', '', 'Bodoni Moda', 'Newsreader', null, 'Bebas Neue'),
              titles: titles, art: artistArt, readableDisplay: true,
              overrideNote: 'Readable display text: on'), device: _screen)),
    ];
    expect(tester.takeException(), isNull);
    await board(tester, 'typography/TY07_artist_album_overrides.png',
        'B1R · TY07 · Artist- and album-specific typefaces, with the readable '
        'override always winning (proposal)', [over], cellHeight: 1000);
  });

  testWidgets('TY08 font picker and TY09 fitting and fallback', (tester) async {
    if (!loaded) {
      markTestSkipped('SONUS_LAB_FONTS not set');
      return;
    }
    final pickers = <BoardCell>[
      BoardCell('Display · all · favourites first', await capture(tester, _FontPicker(
          titles: titles, role: TypeRole.display, query: '', filter: null,
          selected: 'Playfair Display',
          fonts: [for (final n in ['Playfair Display', 'Fraunces', 'Bodoni Moda', 'Anton',
              'Cinzel', 'Syne', 'Gloock', 'Big Shoulders', 'Instrument Serif'])
              FontCatalog.byFamily(n)]), device: _screen)),
      BoardCell('Display · filter Y2K (pack fonts show download size)', await capture(tester,
          _FontPicker(titles: titles, role: TypeRole.display, query: '',
              filter: FontAesthetic.y2k, selected: 'Orbitron',
              fonts: FontCatalog.all.where((f) => f.aesthetics.contains(FontAesthetic.y2k)).toList()),
          device: _screen)),
      BoardCell('Accent · search "script"', await capture(tester, _FontPicker(
          titles: titles, role: TypeRole.accent, query: 'script', filter: FontAesthetic.script,
          selected: 'Dancing Script',
          fonts: FontCatalog.all.where((f) => f.aesthetics.contains(FontAesthetic.script)).toList()),
          device: _screen)),
      BoardCell('Interface · readable faces first', await capture(tester, _FontPicker(
          titles: titles, role: TypeRole.interface, query: '', filter: FontAesthetic.minimalist,
          selected: 'Atkinson Hyperlegible Next',
          fonts: [...FontCatalog.all.where((f) => f.accessible),
              ...FontCatalog.all.where((f) => f.roles.contains(TypeRole.interface) && !f.accessible)]),
          device: _screen)),
    ];
    expect(tester.takeException(), isNull);
    await board(tester, 'typography/TY08_font_picker.png',
        'B1R · TY08 · Typography picker: roles, search, aesthetic filters, '
        'favourites, delivery badges, live preview, Apply / Cancel / Reset (proposal)',
        [pickers], cellHeight: 1000);

    // Fitting: long real titles, difficult faces, 1.0x and 2.0x on 360 dp.
    final report = StringBuffer('# B1 refinement: title fitting\n\n'
        'Rule: readable fallback (when asked, or a showpiece face with a long '
        'title), then shrink to the face\'s minimum, then wrap to the line '
        'limit, then ellipsis. Never overflows, never breaks inside a word.\n\n'
        '| Title | Face | Text scale | Result |\n|---|---|---|---|\n');
    final fit = <BoardCell>[];
    final faces = ['Bodoni Moda', 'Anton', 'Unbounded', 'Monoton', 'Great Vibes',
        'Press Start 2P', 'Climate Crisis', 'Cinzel'];
    for (final scale in [1.0, 2.0]) {
      final device = LabDevice('360 dp · text $scale', Size(360, scale > 1 ? 1180 : 780), 2, scale);
      for (final name in faces) {
        final f = FontCatalog.byFamily(name);
        final outcomes = <FitOutcome>[];
        fit.add(BoardCell('$name · ${scale}x', await capture(tester, ColoredBox(
          color: _t.background,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final title in [titles.artist, titles.longAlbum.title,
                  titles.longSong.title, 'Beyoncé · Sigur Rós · Mötley Crüe'])
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: FittedTitle(title, font: f, fallback: _readable, size: 44,
                      color: _t.text, maxLines: 3, onFit: outcomes.add),
                ),
            ]),
          ),
        ), device: device, ratio: 1.5)));
        expect(tester.takeException(), isNull, reason: '$name $scale');
        for (final (i, o) in outcomes.take(4).indexed) {
          final title = [titles.artist, titles.longAlbum.title, titles.longSong.title,
              'Beyoncé · Sigur Rós · Mötley Crüe'][i];
          report.writeln('| $title | $name | ${scale}x | ${o.family}: $o |');
        }
      }
    }
    writeReport('typography/FITTING.md', report.toString());
    await board(tester, 'typography/TY09_fitting_and_fallback.png',
        'B1R · TY09 · Long titles in difficult faces at 1.0× (top) and 2.0× '
        '(bottom) text on 360 dp: fit, wrap, fallback — never clipped', [
      fit.sublist(0, 8), fit.sublist(8),
    ], cellHeight: 900);
  });
}
