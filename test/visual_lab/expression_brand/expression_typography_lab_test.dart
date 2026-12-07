// App Update 1.5 Expression, Checkpoint B1: the four-role typography
// framework (Display, Editorial, Interface, Accent) and a font shortlist,
// rendered as specimens and pairings. Lab only; proposal, not approval.
//
// The shortlist is NOT bundled: the fonts are read at test time from
// --dart-define=SONUS_LAB_FONTS=<folder> (downloaded, unmodified, from
// google/fonts into the ignored _internal folder). Without it the
// specimen tests are skipped. Boards: --dart-define=SONUS_LAB_OUT=<folder>.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../support/device_layout.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';

const _card = LabDevice('specimen 384×300', Size(384, 300), 2.0);

class _Specimen extends StatelessWidget {
  const _Specimen(this.font, this.role, {this.kb});
  final FontCandidate font;
  final TypeRole role;
  final int? kb;

  @override
  Widget build(BuildContext context) {
    const t = PaletteDirections.a;
    final f = font.labFamily;
    final heavy = font.variable ? 800.0 : 400.0;
    final medium = font.variable ? 600.0 : 400.0;
    final sample = switch (role) {
      TypeRole.display => [
        Text('Sonus 100', maxLines: 1, style: roleStyle(f, 46, t.text,
            weight: heavy, height: 1.05)),
        Text('Mira Solenne', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: roleStyle(f, 32, t.text, weight: heavy, height: 1.1)),
        Text('Glass Hour · Nightglass · 1 2 3 10 100', maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: roleStyle(f, 18, t.secondaryText, weight: medium)),
      ],
      TypeRole.editorial => [
        Text('PULSEPOP', style: roleStyle(realRobotoFamily, 11, t.secondary,
            weight: 700, letterSpacing: 1.4)),
        Text('Glass Hour holds No. 1 for a second straight week',
            maxLines: 2, style: roleStyle(f, 22, t.text, weight: medium, height: 1.18)),
        Text('Mira Solenne keeps the top spot as Velvet Static climbs three '
            'places and Afterlight debuts inside the Top 10.', maxLines: 3,
            style: roleStyle(f, 14, t.secondaryText, height: 1.4)),
      ],
      TypeRole.interface => [
        Text('Glass Hour', style: roleStyle(f, 16, t.text, weight: medium)),
        Text('Mira Solenne · Nightglass · 3:12', style: roleStyle(f, 13, t.secondaryText)),
        Text('312 streams · 45:22 · 1,204 · 08 tracks',
            style: roleStyle(f, 13, t.secondaryText).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()])),
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: t.primary,
                borderRadius: BorderRadius.circular(12)),
            child: Text('Play', style: roleStyle(f, 14, t.onPrimary, weight: medium)),
          ),
          const SizedBox(width: 8),
          Text('Settings  ·  Edit Home  ·  Sort A–Z',
              style: roleStyle(f, 13, t.text, weight: medium)),
        ]),
      ],
      TypeRole.accent => [
        Text('No. 1', maxLines: 1, style: roleStyle(f, 40, t.secondary,
            weight: heavy, height: 1.05)),
        Text('DEBUT · ON REPEAT', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: roleStyle(f, 22, t.text, weight: heavy, letterSpacing: 1)),
        Text('#1 · 2 WKS · 312', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: roleStyle(f, 16, t.primary, weight: medium, letterSpacing: 0.5)),
      ],
    };
    return ColoredBox(
      color: t.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in sample) Padding(
            padding: const EdgeInsets.only(bottom: 6), child: w),
          const Spacer(),
          Container(height: 1, color: t.divider),
          const SizedBox(height: 6),
          Text('${font.family}${font.bundled ? ' (bundled)' : ''} · '
              '${kb == null ? '?' : '$kb KB'} · OFL 1.1'
              '${font.reservedName == null ? '' : ' · RFN "${font.reservedName}"'}'
              '${font.variable ? ' · variable' : ' · single style'}',
              style: roleStyle(realRobotoFamily, 11, t.secondaryText)),
        ]),
      ),
    );
  }
}

void main() {
  var loaded = false;
  setUpAll(() async {
    await loadHomecomingTestFonts();
    loaded = await loadSpecimenFonts();
  });

  test('the shortlist is complete and licensed', () {
    if (!loaded) {
      markTestSkipped('SONUS_LAB_FONTS not set');
      return;
    }
    final b = StringBuffer('# B1 font shortlist\n\n'
        'All SIL Open Font License 1.1 (google/fonts METADATA.pb + OFL.txt). '
        'Sizes are the unmodified files (variable fonts include every '
        'weight). RFN: a Reserved Font Name, so a modified copy (for '
        'example a subset) must be renamed.\n\n'
        '| Family | Roles | KB | Variable | RFN | Character |\n|---|---|---|---|---|---|\n');
    var total = 0;
    for (final font in FontShortlist.all) {
      final bytes = fontBytes(font);
      total += font.bundled ? 0 : bytes;
      expect(font.roles, isNotEmpty);
      b.writeln('| ${font.family}${font.bundled ? ' (bundled today)' : ''} | '
          '${font.roles.map((r) => r.label).join(', ')} | ${(bytes / 1024).round()} | '
          '${font.variable ? 'yes' : 'no'} | ${font.reservedName ?? '-'} | '
          '${font.character} |');
    }
    b.writeln('\nShortlist total (excluding bundled Fraunces): '
        '${(total / 1024 / 1024).toStringAsFixed(2)} MB. Not bundled in B1.');
    for (final role in TypeRole.values) {
      expect(FontShortlist.all.where((f) => f.roles.contains(role)).length,
          greaterThanOrEqualTo(4), reason: role.label);
    }
    writeReport('typography/FONTS.md', b.toString());
  });

  testWidgets('T01-T04 specimens by role', (tester) async {
    if (!loaded) {
      markTestSkipped('SONUS_LAB_FONTS not set');
      return;
    }
    for (final (i, role) in TypeRole.values.indexed) {
      final cells = <BoardCell>[];
      for (final font in FontShortlist.all.where((f) => f.roles.contains(role))) {
        cells.add(BoardCell(font.family, await capture(tester,
            _Specimen(font, role, kb: (fontBytes(font) / 1024).round()),
            device: _card, ratio: 2)));
        expect(tester.takeException(), isNull, reason: font.family);
      }
      final rows = [
        for (var r = 0; r < cells.length; r += 4)
          cells.sublist(r, r + 4 > cells.length ? cells.length : r + 4),
      ];
      await board(tester, 'typography/T0${i + 1}_${role.name}.png',
          'B1 · T0${i + 1} · ${role.label} role candidates — ${role.purpose} '
          '(proposal)', rows, cellHeight: 600);
    }
  });

  testWidgets('T05 role pairings and T06 long names at large text',
      (tester) async {
    if (!loaded) {
      markTestSkipped('SONUS_LAB_FONTS not set');
      return;
    }
    String fam(String name) =>
        FontShortlist.all.firstWhere((f) => f.family == name).labFamily;
    final pairings = [
      ('P1 Today (Fraunces + Roboto)', const RoleFonts()),
      ('P2 Magazine', RoleFonts(
          display: fam('Playfair Display'), editorial: fam('Newsreader'),
          interface: fam('Inter'), accent: fam('Bebas Neue'), displayWeight: 800)),
      ('P3 Chart board', RoleFonts(
          display: fam('Anton'), editorial: fam('Source Serif 4'),
          interface: fam('DM Sans'), accent: fam('Space Mono'), displayWeight: 400)),
      ('P4 Campaign', RoleFonts(
          display: fam('Syne'), editorial: fam('Instrument Serif'),
          interface: fam('Manrope'), accent: fam('Unbounded'), displayWeight: 800)),
      ('P5 Editorial quiet',
          RoleFonts(editorial: fam('Literata'), interface: fam('Plus Jakarta Sans'),
              accent: fam('Big Shoulders'))),
    ];
    final cells = <BoardCell>[];
    for (final (label, fonts) in pairings) {
      cells.add(BoardCell(label, await capture(tester,
          SampleScreen(tokens: PaletteDirections.a, fonts: fonts))));
      expect(tester.takeException(), isNull, reason: label);
    }
    await board(tester, 'typography/T05_role_pairings.png',
        'B1 · T05 · Four roles paired on one screen; only the roles change '
        '(proposal)', [cells], cellHeight: 900);

    // Long names must wrap, never overflow, at 2.0x text on 360 dp.
    const long = 'The Midnight Orchestra of Saint-Laurent-du-Var';
    final stress = <BoardCell>[];
    for (final font in FontShortlist.all.where((f) => f.roles.contains(TypeRole.display))) {
      stress.add(BoardCell(font.family, await capture(tester, ColoredBox(
        color: PaletteDirections.a.background,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(long, style: roleStyle(font.labFamily, 34,
                PaletteDirections.a.text, weight: font.variable ? 800 : 400,
                height: 1.08)),
          ]),
        ),
      ), device: const LabDevice('360×780 · text 2.0', Size(360, 780), 2, 2.0),
          ratio: 1.5)));
      expect(tester.takeException(), isNull, reason: font.family);
    }
    await board(tester, 'typography/T06_long_names_text_2x.png',
        'B1 · T06 · Display candidates: a long artist name at 2.0× text on '
        '360 dp (wraps, never clips)', [
      for (var r = 0; r < stress.length; r += 6)
        stress.sublist(r, r + 6 > stress.length ? stress.length : r + 6),
    ], cellHeight: 760);
  });
}
