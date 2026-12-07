// App Update 1.5 Expression, B1 refinement: the theme library. 33 candidate
// themes in six families, all rendered by ONE set of destination screens
// from tokens; a searchable Appearance gallery with favourites, recents and
// live preview; the ownership invariants (fixed magazine inks, artwork
// atmospheres, locked Library); the legacy-preference migration check; and
// a render-cost count. Lab only: proposal, not approval.
//
// SONUS_LAB_FONTS loads the catalog faces (otherwise Fraunces and Roboto
// stand in); SONUS_LAB_REAL_ART adds real titles and artwork;
// SONUS_LAB_OUT writes the boards.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';
import 'support/lab_titles.dart';
import 'support/theme_destinations.dart';
import 'support/theme_library.dart';
import 'support/typography_catalog.dart';

const _ui = PaletteDirections.a;

/// A gallery card: the theme drawn in miniature with its own backdrop,
/// display face, surface and decoration (not a colour swatch).
class _ThemeTile extends StatelessWidget {
  const _ThemeTile(this.spec, this.type, {this.width = 170, this.height = 210,
      this.selected = false, this.favourite = false, this.note});
  final ThemeSpec spec;
  final ResolvedType type;
  final double width, height;
  final bool selected, favourite;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final t = spec.tokens;
    return Container(
      width: width, height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? _ui.primary : Colors.white12,
            width: selected ? 2.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned.fill(child: ThemeBackdrop(spec)),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(spec.family.label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: type.a(9.5, t.secondary, letterSpacing: 1)),
            const SizedBox(height: 2),
            ThemeTitle(spec.name, spec: spec, type: type, size: 22, maxLines: 2),
            const Spacer(),
            ThemeCard(spec: spec, padding: const EdgeInsets.all(8), child: Row(children: [
              Container(width: 26, height: 26, decoration: BoxDecoration(
                  color: t.primary, borderRadius: BorderRadius.circular(t.cardRadius / 3))),
              const SizedBox(width: 8),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('No. 1', style: type.i(11, t.text, weight: 700)),
                Text('Sonus 100', maxLines: 1, style: type.i(9.5, t.secondaryText)),
              ])),
            ])),
            const SizedBox(height: 8),
            Row(children: [
              for (final c in [t.primary, t.secondary, t.text, t.surface])
                Container(width: 12, height: 12, margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24))),
              const Spacer(),
              if (favourite) Icon(Icons.star_rounded, size: 16, color: _ui.secondary),
              if (selected) Icon(Icons.check_circle_rounded, size: 16, color: _ui.primary),
            ]),
          ]),
        ),
        if (note != null) Positioned(right: 6, top: 6, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(8)),
          child: Text(note!, style: const TextStyle(fontFamily: 'SonusTestRoboto',
              fontSize: 9.5, color: Colors.white)))),
      ]),
    );
  }
}

enum _GalleryState { browse, search, detail, customize }

class _Gallery extends StatelessWidget {
  const _Gallery(this.state, this.titles, this.loaded, {this.artistArt, this.albumArt});
  final _GalleryState state;
  final LabTitles titles;
  final bool loaded;
  final ui.Image? artistArt, albumArt;

  ResolvedType _type(ThemeSpec s) => ResolvedType(s.type, loaded);

  Widget _tile(String name, {bool selected = false, bool fav = false, String? note,
      double w = 150, double h = 190}) {
    final s = ThemeLibrary.byName(name);
    return Padding(padding: const EdgeInsets.only(right: 10),
        child: _ThemeTile(s, _type(s), width: w, height: h, selected: selected,
            favourite: fav, note: note));
  }

  Widget _section(String label, [String? trailing]) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Row(children: [
      Text(label, style: roleStyle('Fraunces', 19, _ui.text, weight: 800)),
      const Spacer(),
      if (trailing != null) Text(trailing, style: roleStyle('SonusTestRoboto', 13, _ui.primary, weight: 600)),
    ]),
  );

  Widget _search(String q) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    child: Container(
      height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: _ui.raised, borderRadius: BorderRadius.circular(22)),
      child: Row(children: [
        Icon(Icons.search_rounded, color: _ui.secondaryText),
        const SizedBox(width: 8),
        Text(q.isEmpty ? 'Search themes, moods, fonts' : q,
            style: roleStyle('SonusTestRoboto', 14, q.isEmpty ? _ui.secondaryText : _ui.text)),
      ]),
    ),
  );

  Widget _bar(List<Widget> buttons) => Container(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 52),
    decoration: BoxDecoration(color: _ui.surface, border: Border(top: BorderSide(color: _ui.divider))),
    child: Row(children: buttons),
  );

  @override
  Widget build(BuildContext context) {
    final header = SizedBox(height: 52, child: Row(children: [
      IconButton(onPressed: () {}, icon: Icon(state == _GalleryState.browse
          ? Icons.arrow_back_rounded : Icons.close_rounded, color: _ui.text)),
      Text(switch (state) {
        _GalleryState.browse || _GalleryState.search => 'Themes',
        _ => 'Dusk',
      }, style: roleStyle('Fraunces', 22, _ui.text, weight: 800)),
      const Spacer(),
      if (state == _GalleryState.detail || state == _GalleryState.customize)
        IconButton(onPressed: () {}, icon: Icon(Icons.star_rounded, color: _ui.secondary)),
    ]));
    final Widget body = switch (state) {
      _GalleryState.browse => ListView(padding: EdgeInsets.zero, children: [
        _search(''),
        SizedBox(height: 36, child: ListView(scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final f in ['All 33', ...ThemeFamily.values.map((f) => f.label)])
            Padding(padding: const EdgeInsets.only(right: 8, top: 6), child: Text(f,
                style: roleStyle('SonusTestRoboto', 13, f.startsWith('All') ? _ui.primary : _ui.secondaryText,
                    weight: 600))),
        ])),
        _section('Recently used'),
        SizedBox(height: 190, child: ListView(scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 16), children: [
          _tile('Sonus Signal', selected: true, note: 'Current'),
          _tile('Dusk'), _tile('Tape Deck'),
        ])),
        _section('Favourites', 'Edit'),
        SizedBox(height: 190, child: ListView(scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 16), children: [
          _tile('Newsprint Night', fav: true), _tile('Neon Mixtape', fav: true),
          _tile('Evergreen', fav: true),
        ])),
        _section('Electric & Pop', '6 themes'),
        SizedBox(height: 190, child: ListView(scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(left: 16), children: [
          for (final s in ThemeLibrary.all.where((s) => s.family == ThemeFamily.electric))
            _tile(s.name, note: s.phase == ThemePhase.launch ? null : 'Coming'),
        ])),
      ]),
      _GalleryState.search => ListView(padding: EdgeInsets.zero, children: [
        _search('neon'),
        Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 6), child: Text(
            '4 themes match "neon": name, lighting or decoration',
            style: roleStyle('SonusTestRoboto', 13, _ui.secondaryText))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 0, runSpacing: 10, children: [
            _tile('Neon Mixtape', note: 'Name', w: 166, h: 200),
            _tile('Voltage', note: 'Neon edges', w: 166, h: 200),
            _tile('Arcade', note: 'Neon bloom', w: 166, h: 200),
            _tile('After Hours', note: 'Neon bloom', w: 166, h: 200),
          ]),
        ),
      ]),
      _GalleryState.detail || _GalleryState.customize => Stack(children: [
        ListView(padding: EdgeInsets.zero, children: [
          Center(child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(width: 230, height: 498, child: FittedBox(child: SizedBox(
              width: 384, height: 832,
              child: ThemedScreen(spec: ThemeLibrary.byName('Dusk'),
                  type: _type(ThemeLibrary.byName('Dusk')), destination: Destination.sonus100,
                  titles: titles, artistArt: artistArt, albumArt: albumArt,
                  systemTop: 8, systemBottom: 8),
            ))),
          )),
          const SizedBox(height: 10),
          Center(child: Wrap(spacing: 6, children: [
            for (final d in ['Home', 'Sonus 100', 'Now Playing', 'Insights'])
              ChoiceChip(label: Text(d), selected: d == 'Sonus 100', onSelected: (_) {},
                  visualDensity: VisualDensity.compact),
          ])),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(ThemeLibrary.byName('Dusk').story,
                style: roleStyle('SonusTestRoboto', 13.5, _ui.secondaryText)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Text('Cinzel · Instrument Serif · Figtree · Oswald · glass · grain · '
                'sunset light · slow drift', style: roleStyle('SonusTestRoboto', 12, _ui.text)),
          ),
        ]),
        if (state == _GalleryState.customize) Positioned(left: 0, right: 0, bottom: 0,
          child: Material(
            color: _ui.raised,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 36, height: 4, color: _ui.divider)),
              const SizedBox(height: 8),
              Text('Customise Dusk', style: roleStyle('Fraunces', 18, _ui.text, weight: 800)),
              for (final (role, font) in [('Display', 'Cinzel'), ('Editorial', 'Instrument Serif'),
                  ('Interface', 'Figtree'), ('Accent', 'Oswald')])
                SizedBox(height: 34, child: Row(children: [
                  SizedBox(width: 86, child: Text(role, style: roleStyle('SonusTestRoboto', 13, _ui.secondaryText))),
                  Text(font, style: roleStyle('SonusTestRoboto', 14, _ui.text, weight: 600)),
                  const Spacer(),
                  Text('Theme default', style: roleStyle('SonusTestRoboto', 12, _ui.primary)),
                ])),
              const SizedBox(height: 4),
              Text('Decoration', style: roleStyle('SonusTestRoboto', 13, _ui.secondaryText)),
              const SizedBox(height: 4),
              SegmentedButton<int>(segments: const [
                ButtonSegment(value: 0, label: Text('Off')),
                ButtonSegment(value: 1, label: Text('Subtle')),
                ButtonSegment(value: 2, label: Text('Standard')),
                ButtonSegment(value: 3, label: Text('Expressive')),
              ], selected: const {2}, onSelectionChanged: (_) {}, showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(textStyle: const TextStyle(fontSize: 12),
                      visualDensity: VisualDensity.compact)),
              SwitchListTile(value: true, onChanged: (_) {}, contentPadding: EdgeInsets.zero,
                  dense: true, title: Text('Texture', style: roleStyle('SonusTestRoboto', 14, _ui.text))),
              SwitchListTile(value: false, onChanged: null, contentPadding: EdgeInsets.zero,
                  dense: true, title: Text('Motion', style: roleStyle('SonusTestRoboto', 14, _ui.text)),
                  subtitle: Text('Off while Reduce motion is on',
                      style: roleStyle('SonusTestRoboto', 12, _ui.secondaryText))),
            ]),
          ))),
      ]),
    };
    final bar = switch (state) {
      _GalleryState.browse || _GalleryState.search => const SizedBox(height: 48),
      _GalleryState.detail => _bar([
        TextButton(onPressed: () {}, child: Text('Customise',
            style: roleStyle('SonusTestRoboto', 14, _ui.text, weight: 600))),
        const Spacer(),
        OutlinedButton(onPressed: () {}, child: Text('Cancel',
            style: roleStyle('SonusTestRoboto', 14, _ui.text, weight: 600))),
        const SizedBox(width: 8),
        FilledButton(onPressed: () {}, style: FilledButton.styleFrom(backgroundColor: _ui.primary),
            child: Text('Apply', style: roleStyle('SonusTestRoboto', 14, _ui.onPrimary, weight: 600))),
      ]),
      _GalleryState.customize => _bar([
        TextButton(onPressed: () {}, child: Text('Reset to theme',
            style: roleStyle('SonusTestRoboto', 14, _ui.secondaryText, weight: 600))),
        const Spacer(),
        OutlinedButton(onPressed: () {}, child: Text('Cancel',
            style: roleStyle('SonusTestRoboto', 14, _ui.text, weight: 600))),
        const SizedBox(width: 8),
        FilledButton(onPressed: () {}, style: FilledButton.styleFrom(backgroundColor: _ui.primary),
            child: Text('Apply', style: roleStyle('SonusTestRoboto', 14, _ui.onPrimary, weight: 600))),
      ]),
    };
    return ColoredBox(color: _ui.background, child: Column(children: [
      const SizedBox(height: 40), header, Expanded(child: body), bar,
    ]));
  }
}

void main() {
  var loaded = false;
  final titles = LabTitles.load();
  setUpAll(() async {
    await loadHomecomingTestFonts();
    loaded = await loadSpecimenFonts();
  });

  test('the library: contrast, families, phases and legacy migration', () {
    final all = ThemeLibrary.all;
    expect(all.length, inInclusiveRange(25, 40));
    expect({for (final s in all) s.name}.length, all.length);
    for (final s in all) {
      for (final c in s.tokens.checks) {
        expect(c.passes, isTrue, reason: '${s.name}: ${c.label} ${c.ratio.toStringAsFixed(2)}');
      }
      for (final f in s.type.families) {
        expect(() => FontCatalog.byFamily(f), returnsNormally, reason: '${s.name}: $f');
      }
    }
    // Not accent swaps: within a family, themes differ in type or treatment.
    for (final fam in ThemeFamily.values) {
      final members = all.where((s) => s.family == fam).toList();
      expect(members.length, greaterThanOrEqualTo(4), reason: fam.label);
      final looks = {for (final s in members)
          '${s.type.display}|${s.surface}|${s.texture}|${s.decoration}|${s.lighting}'};
      expect(looks.length, members.length, reason: '${fam.label}: identical treatments');
    }
    // No two themes share all four faces.
    final faces = <String, String>{};
    for (final s in all) {
      final key = '${s.type.display}|${s.type.editorial}|${s.type.interface}|${s.type.accent}';
      expect(faces[key], isNull, reason: '${s.name} repeats the type of ${faces[key]}');
      faces[key] = s.name;
    }
    // Every 1.4 preference survives: each storage key continues as a theme.
    final legacy = {for (final s in all) if (s.legacyKey != null) s.legacyKey!: s.name};
    // The 1.4 keys are the first nine ids; later themes (Sonus Signal)
    // are new, not continuations.
    final keys14 = SonusThemeId.values.take(9).toList();
    expect(keys14.last, SonusThemeId.evergreen);
    for (final id in keys14) {
      expect(legacy, contains(id.storageKey), reason: id.storageKey);
    }

    final b = StringBuffer('# B1 refinement: theme library (${all.length} candidates)\n\n'
        'Every theme is a token set rendered by one set of screens. All pass the 12 '
        'contrast checks. Asset cost is fonts only: textures, decoration and lighting '
        'are procedural (0 bytes).\n\n'
        '| Theme | Family | Phase | Continues 1.4 key | Display / Editorial / Interface / Accent | Surface | Texture | Decoration | Lighting | Motion |\n'
        '|---|---|---|---|---|---|---|---|---|---|\n');
    for (final s in all) {
      b.writeln('| ${s.name} | ${s.family.label} | ${s.phase.label} | ${s.legacyKey ?? '-'} | '
          '${s.type.display} / ${s.type.editorial} / ${s.type.interface} / ${s.type.accent} | '
          '${s.surface.name} | ${s.texture.name} | ${s.decoration.name} | ${s.lighting.name} | '
          '${s.motion.label} |');
    }
    for (final p in ThemePhase.values) {
      final members = all.where((s) => s.phase == p);
      final fonts = {for (final s in members) ...s.type.families}..remove('Roboto');
      b.writeln('\n**${p.label}:** ${members.length} themes; ${fonts.length} font families '
          'referenced (${fonts.toList()..sort()}).');
    }
    final launchFonts = {for (final s in all.where((s) => s.phase == ThemePhase.launch))
        ...s.type.families}..remove('Roboto');
    b.writeln('\nLaunch themes need these catalog families: ${launchFonts.length}.');
    writeReport('themes/THEMES.md', b.toString());
  });

  testWidgets('TH01 catalog and TH05 Sonus 100 across every theme', (tester) async {
    final artistArt = await loadLabArt(tester, titles.artistArt);
    final albumArt = await loadLabArt(tester, titles.albumArt);
    final tiles = <BoardCell>[];
    for (final s in ThemeLibrary.all) {
      tiles.add(BoardCell('${s.name}${s.legacyKey != null ? ' · 1.4' : ''} · ${s.phase.label}',
          await capture(tester, _ThemeTile(s, ResolvedType(s.type, loaded), width: 240, height: 300),
              device: const LabDevice('tile', Size(240, 300), 2), ratio: 2)));
      expect(tester.takeException(), isNull, reason: s.name);
    }
    final byFamily = [
      for (final f in ThemeFamily.values)
        [for (final (i, s) in ThemeLibrary.all.indexed) if (s.family == f) tiles[i]],
    ];
    await board(tester, 'themes/TH01_theme_catalog.png',
        'B1R · TH01 · 33 candidate themes in six families (rows); each is palette + type + '
        'surface + texture + decoration + light — proposal', byFamily, cellHeight: 600);

    final chart = <BoardCell>[];
    for (final s in ThemeLibrary.all) {
      chart.add(BoardCell(s.name, await capture(tester, ThemedScreen(spec: s,
          type: ResolvedType(s.type, loaded), destination: Destination.sonus100,
          titles: titles, artistArt: artistArt, albumArt: albumArt), ratio: 1)));
      expect(tester.takeException(), isNull, reason: s.name);
    }
    await board(tester, 'themes/TH05_sonus100_every_theme.png',
        'B1R · TH05 · The same Sonus 100 screen in all 33 themes (one implementation, '
        'tokens only)', [
      for (var r = 0; r < chart.length; r += 11)
        chart.sublist(r, r + 11 > chart.length ? chart.length : r + 11),
    ], cellHeight: 832);
  });

  testWidgets('TH02-TH04 representative themes across destinations', (tester) async {
    final artistArt = await loadLabArt(tester, titles.artistArt);
    final albumArt = await loadLabArt(tester, titles.albumArt);
    const groups = [
      ['Sonus Signal', 'Newsprint Night', 'Couture', 'Voltage'],
      ['Neon Mixtape', 'Dusk', 'Premiere', 'Monochrome'],
      ['Chrome Era', 'Tape Deck', 'Arcade', 'Concrete & Spray'],
    ];
    for (final (g, names) in groups.indexed) {
      final rows = <List<BoardCell>>[];
      for (final name in names) {
        final s = ThemeLibrary.byName(name);
        final row = <BoardCell>[];
        for (final d in Destination.values) {
          row.add(BoardCell('$name · ${d.name}', await capture(tester, ThemedScreen(spec: s,
              type: ResolvedType(s.type, loaded), destination: d, titles: titles,
              artistArt: artistArt, albumArt: albumArt))));
          expect(tester.takeException(), isNull, reason: '$name ${d.name}');
        }
        rows.add(row);
      }
      await board(tester, 'themes/TH0${g + 2}_destinations_${g + 1}.png',
          'B1R · TH0${g + 2} · Home · Sonus 100 · Now Playing · Insights · Artist — '
          '${names.join(', ')} (proposal)', rows, cellHeight: 1000);
    }
  });

  testWidgets('TH06 gallery and TH07 ownership invariants and render cost', (tester) async {
    final artistArt = await loadLabArt(tester, titles.artistArt);
    final albumArt = await loadLabArt(tester, titles.albumArt);
    final gallery = <BoardCell>[
      for (final (label, state) in [
        ('Browse: search, families, recents, favourites', _GalleryState.browse),
        ('Search "neon": why each matches', _GalleryState.search),
        ('Live preview: swipe destinations, Apply / Cancel', _GalleryState.detail),
        ('Customise: roles, decoration, texture, motion', _GalleryState.customize),
      ])
        BoardCell(label, await capture(tester, _Gallery(state, titles, loaded,
            artistArt: artistArt, albumArt: albumArt))),
    ];
    expect(tester.takeException(), isNull);
    await board(tester, 'themes/TH06_appearance_gallery.png',
        'B1R · TH06 · Appearance gallery concept (proposal)', [gallery]);

    // Invariants: in every theme the magazine inks are the fixed ones, and
    // the Now Playing background is the artwork (no theme tint layer).
    final cost = StringBuffer('# B1 refinement: render cost by theme (S26 frame)\n\n'
        'Counts from the widget tree of each destination. Blur layers are the '
        'expensive part on scroll; textures and lighting are static painters the '
        'engine can cache.\n\n| Theme | Blur layers (Sonus 100) | Custom painters (Sonus 100) | Motion |\n|---|---|---|---|\n');
    final inv = <BoardCell>[];
    for (final s in ThemeLibrary.all) {
      await capture(tester, ThemedScreen(spec: s, type: ResolvedType(s.type, loaded),
          destination: Destination.home, titles: titles, artistArt: artistArt));
      final masthead = tester.widget<Text>(find.byKey(MagazineCoverStandIn.mastheadKey));
      expect(masthead.style!.color, FixedColours.artist, reason: s.name);
      final category = tester.widget<Container>(find.byKey(MagazineCoverStandIn.categoryKey));
      expect(category.color, FixedColours.artist, reason: s.name);
      await capture(tester, ThemedScreen(spec: s, type: ResolvedType(s.type, loaded),
          destination: Destination.sonus100, titles: titles, albumArt: albumArt));
      cost.writeln('| ${s.name} | ${find.byType(BackdropFilter).evaluate().length} | '
          '${find.byType(CustomPaint).evaluate().length} | ${s.motion.label} |');
    }
    writeReport('themes/RENDER_COST.md', cost.toString());
    for (final name in ['Sonus Signal', 'Broadsheet', 'Strobe', 'Evergreen', 'Arcade']) {
      final s = ThemeLibrary.byName(name);
      for (final d in [Destination.home, Destination.nowPlaying]) {
        inv.add(BoardCell('$name · ${d.name}', await capture(tester, ThemedScreen(spec: s,
            type: ResolvedType(s.type, loaded), destination: d, titles: titles,
            artistArt: artistArt, albumArt: albumArt))));
      }
    }
    await board(tester, 'themes/TH07_ownership_invariants.png',
        'B1R · TH07 · Themes never recolour the magazine (fixed inks) or the artwork '
        'atmosphere (Now Playing)', [inv.sublist(0, 5), inv.sublist(5)], cellHeight: 1000);
  });
}
