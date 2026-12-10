// App Update 1.5 Expression, Checkpoint B1: five proposed theme families,
// two sketch variations each, on the sample Sonus 100 screen; and an
// Appearance preview concept (draft, Apply, Cancel, Reset). Lab only;
// names, counts and legacy mappings are NOT proposed for approval yet.
//
// Boards: --dart-define=SONUS_LAB_OUT=<folder> (outside the repository).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/homecoming/support/homecoming_test_fonts.dart';
import '../support/lab_board.dart';
import 'support/brand_proposal.dart';
import 'support/expression_capture.dart';
import 'support/expression_surfaces.dart';

/// The Appearance page concept: a live preview of the draft theme above
/// the family picker, with Apply, Cancel and Reset.
class _AppearanceConcept extends StatelessWidget {
  const _AppearanceConcept({required this.current, required this.draft});
  final BrandTokens current;
  final BrandTokens draft;

  @override
  Widget build(BuildContext context) {
    const fonts = RoleFonts();
    final t = current;
    final changed = !identical(current, draft);
    return ColoredBox(
      color: t.background,
      child: Column(children: [
        const SizedBox(height: 40),
        SizedBox(
          height: 52,
          child: Row(children: [
            IconButton(onPressed: () {}, tooltip: 'Back',
                icon: Icon(Icons.arrow_back_rounded, color: t.text)),
            Text('Appearance', style: roleStyle(fonts.display, 22, t.text,
                weight: fonts.displayWeight)),
          ]),
        ),
        Expanded(child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          children: [
            Text('PREVIEW', style: roleStyle(fonts.interface, 11,
                t.secondaryText, weight: 700, letterSpacing: 1.2)),
            const SizedBox(height: 8),
            // The draft drawn as the real layout, scaled: navigation, chart
            // rows, a headline, the mini-player and controls.
            Center(child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                width: 200,
                height: 433,
                child: FittedBox(child: SizedBox(
                  width: 384,
                  height: 832,
                  child: SampleScreen(tokens: draft, systemTop: 8, systemBottom: 8),
                )),
              ),
            )),
            const SizedBox(height: 6),
            Center(child: Text(draft.name, style: roleStyle(fonts.interface, 13,
                t.text, weight: 600))),
            const SizedBox(height: 14),
            Text('THEME FAMILY', style: roleStyle(fonts.interface, 11,
                t.secondaryText, weight: 700, letterSpacing: 1.2)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final f in ThemeFamilies.families)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: draft.name.startsWith(f.split(' ').first)
                        ? t.primary.withValues(alpha: 0.18) : null,
                    border: Border.all(color: draft.name.startsWith(f.split(' ').first)
                        ? t.primary : t.divider),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(f, style: roleStyle(fonts.interface, 13, t.text,
                      weight: 600)),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              for (final v in ThemeFamilies.all.where((v) =>
                  draft.name.startsWith(v.family.split(' ').first)))
                Expanded(child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Container(
                    height: 64,
                    decoration: BoxDecoration(
                      color: v.tokens.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: identical(v.tokens, draft)
                          ? t.primary : t.divider, width: identical(v.tokens, draft) ? 2 : 1),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v.tokens.name.split('· ').last, maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: roleStyle(fonts.interface, 12, v.tokens.text, weight: 600)),
                      const Spacer(),
                      Row(children: [
                        for (final c in [v.tokens.primary, v.tokens.secondary, v.tokens.raised])
                          Container(width: 16, height: 16, margin: const EdgeInsets.only(right: 4),
                              decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                      ]),
                    ]),
                  ),
                )),
            ]),
          ],
        )),
        // Apply and Cancel only appear while a draft differs; Reset returns
        // to the Sonus default.
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 58),
          decoration: BoxDecoration(
            color: t.surface,
            border: Border(top: BorderSide(color: t.divider)),
          ),
          child: Row(children: [
            TextButton(onPressed: () {}, child: Text('Reset',
                style: roleStyle(fonts.interface, 14, t.secondaryText, weight: 600))),
            const Spacer(),
            if (changed) OutlinedButton(
              onPressed: () {},
              style: OutlinedButton.styleFrom(side: BorderSide(color: t.divider)),
              child: Text('Cancel', style: roleStyle(fonts.interface, 14, t.text, weight: 600)),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: changed ? () {} : null,
              style: FilledButton.styleFrom(backgroundColor: t.primary,
                  foregroundColor: t.onPrimary),
              child: Text('Apply', style: roleStyle(fonts.interface, 14,
                  t.onPrimary, weight: 600)),
            ),
          ]),
        ),
      ]),
    );
  }
}

void main() {
  setUpAll(loadHomecomingTestFonts);

  test('every family variation passes its contrast checks', () {
    final report = StringBuffer('# B1 theme families: contrast\n\n'
        'Sketch variations only: names, counts and legacy mappings are not '
        'proposed for approval.\n\n');
    for (final v in ThemeFamilies.all) {
      report
        ..writeln('## ${v.tokens.name}\n')
        ..writeln('${v.tokens.summary}\n')
        ..writeln(contrastTable(v.tokens));
      for (final c in v.tokens.checks) {
        expect(c.passes, isTrue, reason: '${v.tokens.name}: ${c.label} ${c.ratio}');
      }
    }
    writeReport('families/CONTRAST.md', report.toString());
  });

  testWidgets('F01 families and F02 Appearance preview concept', (tester) async {
    final first = <BoardCell>[], second = <BoardCell>[];
    for (final family in ThemeFamilies.families) {
      final variations = ThemeFamilies.all.where((v) => v.family == family).toList();
      first.add(BoardCell(variations[0].tokens.name,
          await capture(tester, SampleScreen(tokens: variations[0].tokens))));
      second.add(BoardCell(variations[1].tokens.name,
          await capture(tester, SampleScreen(tokens: variations[1].tokens,
              playing: false, selected: NavEntry.home))));
      expect(tester.takeException(), isNull);
    }
    await board(tester, 'families/F01_theme_families.png',
        'B1 · F01 · Five theme families, two sketch variations each '
        '(top: playing; bottom: idle) — proposal', [first, second],
        cellHeight: 900);

    final a = PaletteDirections.a;
    final concepts = <BoardCell>[
      BoardCell('No draft: Apply disabled, no Cancel',
          await capture(tester, _AppearanceConcept(current: a, draft: a))),
      for (final name in ['Editorial · Newsprint Night', 'Electric · Voltage',
          'Atmospheric · Dusk'])
        BoardCell('Draft: $name',
            await capture(tester, _AppearanceConcept(current: a,
                draft: ThemeFamilies.all.firstWhere((v) => v.tokens.name == name).tokens))),
    ];
    expect(tester.takeException(), isNull);
    await board(tester, 'families/F02_appearance_preview_concept.png',
        'B1 · F02 · Appearance preview concept: live draft, Apply / Cancel / '
        'Reset (proposal)', [concepts]);
  });
}
