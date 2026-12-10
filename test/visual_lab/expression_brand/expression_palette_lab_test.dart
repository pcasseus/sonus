// App Update 1.5 Expression, Checkpoint B1: three brand palette directions
// from the Waveform S, their contrast, and each on a sample Sonus 100
// screen. Lab only (never a protected baseline); proposal, not approval.
//
// Boards: --dart-define=SONUS_LAB_OUT=<folder> (outside the repository).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/widgets/sonus_brand_mark.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../../support/device_layout.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';

class _TokenSheet extends StatelessWidget {
  const _TokenSheet(this.t);
  final BrandTokens t;

  @override
  Widget build(BuildContext context) {
    TextStyle s(double size, Color c, [FontWeight w = FontWeight.w400]) =>
        TextStyle(fontFamily: realRobotoFamily, fontSize: size, color: c, fontWeight: w);
    final failing = t.checks.where((c) => !c.passes).length;
    return ColoredBox(
      color: t.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 44, 18, 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const SonusBrandMark(concept: SonusBrandConcept.waveformS, size: 40),
            const SizedBox(width: 12),
            Expanded(child: Text(t.name, style: s(20, t.text, FontWeight.w700))),
          ]),
          const SizedBox(height: 8),
          Text(t.summary, style: s(13, t.secondaryText)),
          const SizedBox(height: 16),
          Text('LOGO REFERENCE', style: s(11, t.secondaryText, FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: const [
            Swatch('Logo blue', LogoReference.blue, width: 82),
            Swatch('Logo pink', LogoReference.pink, width: 82),
            Swatch('Charcoal', LogoReference.charcoal, width: 82),
            Swatch('Light text', LogoReference.text, width: 82),
          ]),
          const SizedBox(height: 14),
          Text('TOKENS', style: s(11, t.secondaryText, FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            Swatch('Background', t.background, width: 112),
            Swatch('Surface', t.surface, width: 112),
            Swatch('Raised', t.raised, width: 112),
            Swatch('Text', t.text, width: 112),
            Swatch('Secondary text', t.secondaryText, width: 112),
            Swatch('Divider', t.divider, width: 112),
            Swatch('Blue role', t.primary, width: 112),
            Swatch('Pink role', t.secondary, width: 112),
            Swatch('On blue', t.onPrimary, width: 112),
          ]),
          const SizedBox(height: 14),
          Text('CONTRAST (WCAG)', style: s(11, t.secondaryText, FontWeight.w700)),
          const SizedBox(height: 4),
          for (final c in t.checks)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Row(children: [
                Expanded(child: Text(c.label, maxLines: 1,
                    overflow: TextOverflow.ellipsis, style: s(11.5, t.text))),
                Text('${c.ratio.toStringAsFixed(2)} : 1  ',
                    style: s(11.5, t.text, FontWeight.w600)),
                Text(c.passes ? '≥ ${c.minimum}' : 'FAILS ${c.minimum}',
                    style: s(11.5, c.passes ? t.up : t.down, FontWeight.w700)),
              ]),
            ),
          const Spacer(),
          Text(failing == 0 ? 'All ${t.checks.length} pairs pass.'
              : '$failing pairs fail.', style: s(12, t.secondaryText)),
        ]),
      ),
    );
  }
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  test('every palette direction passes its contrast checks', () {
    final report = StringBuffer('# B1 palette directions: contrast\n\n'
        'WCAG 2.x ratios. Minimum 4.5 for text, 3.0 for large text, icons '
        'and control boundaries. Glass is composited over the background.\n\n');
    for (final t in PaletteDirections.all) {
      report
        ..writeln('## ${t.name}\n')
        ..writeln('${t.summary}\n')
        ..writeln(contrastTable(t));
      for (final c in t.checks) {
        expect(c.passes, isTrue, reason: '${t.name}: ${c.label} ${c.ratio}');
      }
    }
    report.writeln('## Logo reference\n');
    report.writeln('| Pair | Ratio |\n|---|---|');
    for (final (label, a, b) in [
      ('Logo blue on charcoal', LogoReference.blue, LogoReference.charcoal),
      ('Logo pink on charcoal', LogoReference.pink, LogoReference.charcoal),
      ('Light text on charcoal', LogoReference.text, LogoReference.charcoal),
    ]) {
      report.writeln('| $label | ${contrast(a, b).toStringAsFixed(2)} |');
    }
    writeReport('palettes/CONTRAST.md', report.toString());
  });

  testWidgets('P01 token sheets and P02 sample screens', (tester) async {
    final sheets = <BoardCell>[];
    final screens = <BoardCell>[];
    for (final t in PaletteDirections.all) {
      sheets.add(BoardCell(t.name, await capture(tester, _TokenSheet(t))));
      screens.add(BoardCell('${t.name} · Sonus 100, playing',
          await capture(tester, SampleScreen(tokens: t))));
      expect(tester.takeException(), isNull);
    }
    await board(tester, 'palettes/P01_token_sheets.png',
        'B1 · P01 · Palette directions: tokens and contrast (proposal)', [sheets]);
    await board(tester, 'palettes/P02_sample_screens.png',
        'B1 · P02 · Palette directions on a sample Sonus 100 screen (proposal)',
        [screens]);

    // The same three, idle (no mini-player) and with the stacked dock, so
    // the palette is judged on more than one arrangement.
    final idle = <BoardCell>[];
    for (final t in PaletteDirections.all) {
      idle.add(BoardCell('${t.name} · nothing playing', await capture(tester,
          SampleScreen(tokens: t, playing: false, selected: NavEntry.sonus100))));
    }
    await board(tester, 'palettes/P03_sample_screens_idle.png',
        'B1 · P03 · Palette directions, nothing playing (proposal)', [idle]);
  });
}
