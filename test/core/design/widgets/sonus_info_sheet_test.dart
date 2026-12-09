// EXPR-1.5-ACCEPTANCE items 14 and 39: the shared information button and
// sheet.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/design/widgets/sonus_info_sheet.dart';

Widget _app({
  SonusAppearanceSpec spec = const SonusAppearanceSpec(),
  double textScale = 1,
  List<SonusInfoSection>? sections,
}) => MaterialApp(
  theme: SonusThemeFactory.build(spec),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SonusInfoButton(
        key: const ValueKey<String>('info'),
        topic: 'folder structure',
        sheetKey: const ValueKey<String>('sheet'),
        sections:
            sections ??
            const [
              SonusInfoSection(title: 'Rules', body: 'Only album folders.'),
              SonusInfoSection(
                body: 'Like this:',
                child: Text('diagram', key: ValueKey<String>('diagram')),
              ),
            ],
      ),
    ),
  ),
);

void main() {
  testWidgets('a round 48 dp button labelled "About <topic>"', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app());

    final size = tester.getSize(find.byKey(const ValueKey<String>('info')));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
    expect(find.byTooltip('About folder structure'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(IconButton)),
      matchesSemantics(
        label: 'About folder structure',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isEnabled: true,
        hasEnabledState: true,
        isFocusable: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('opens a sheet with its title and sections', (tester) async {
    await tester.pumpWidget(_app());

    await tester.tap(find.byKey(const ValueKey<String>('info')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey<String>('sheet'));
    expect(sheet, findsOneWidget);
    for (final text in [
      'About folder structure',
      'Rules',
      'Only album folders.',
      'Like this:',
    ]) {
      expect(find.descendant(of: sheet, matching: find.text(text)), findsOne);
    }
    expect(
      find.descendant(
        of: sheet,
        matching: find.byKey(const ValueKey<String>('diagram')),
      ),
      findsOneWidget,
    );

    // Dismissed like any modal sheet.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  });

  testWidgets('long help scrolls at 2x text without overflowing, in High '
      'Contrast', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _app(
        spec: const SonusAppearanceSpec(highContrast: true),
        textScale: 2,
        sections: [
          for (var i = 0; i < 12; i++)
            SonusInfoSection(
              title: 'Section $i',
              body: 'A paragraph long enough to wrap over several lines.',
            ),
        ],
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('info')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('Section 11'),
      200,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey<String>('sheet')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Section 11'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens without animation when motion is reduced', (tester) async {
    await tester.pumpWidget(
      _app(spec: const SonusAppearanceSpec(reduceMotion: true)),
    );

    await tester.tap(find.byKey(const ValueKey<String>('info')));
    // One frame, no time passing: the sheet is already in place.
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('sheet')), findsOneWidget);
    final screen = tester.getRect(find.byType(Scaffold));
    final title = tester.getRect(find.text('About folder structure'));
    expect(title.bottom, lessThan(screen.bottom));
    expect(title.top, greaterThan(screen.top));
  });
}
