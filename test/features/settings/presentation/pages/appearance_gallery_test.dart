// App Update 1.5 Expression, B3 S5: the Appearance gallery. Search with a
// "why it matched" note, family filters, favourites and recents, a live
// preview under a local theme (Cancel changes nothing, Apply commits
// once), per-role fonts (bundled only, Interface text-safe only),
// decoration, motion, Reset to theme, and accessibility.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_theme_treatment.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/core/design/sonus_type_roles.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/application/services/appearance_schedule_resolver.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/presentation/pages/appearance_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/scopes/appearance_scope.dart';
import 'package:sonus_next/features/settings/presentation/widgets/appearance/theme_gallery_search.dart';

import '../../application/services/appearance_test_time_zones.dart';

ValueKey<String> _key(String value) => ValueKey<String>(value);

void main() {
  late Map<String, String> storage;

  setUp(() => storage = {});

  Future<AppearanceController> pumpPage(
    WidgetTester tester, {
    Size size = const Size(420, 3200),
    double textScale = 1,
    Future<void> Function(AppearanceController)? before,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppearanceController(
      store: AppearancePreferencesStore.forTesting(
        getString: (key) async => storage[key],
        setString: (key, value) async => storage[key] = value,
      ),
      resolver: const AppearanceScheduleResolver(
        timeZone: FixedTestZone(Duration.zero),
      ),
      now: () => DateTime.utc(2026, 12, 7, 12),
    );
    addTearDown(controller.dispose);
    await controller.load();
    await before?.call(controller);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppearanceController>.value(
        value: controller,
        child: SonusThemedAppBuilder(
          builder: (context, theme, duration) => MaterialApp(
            theme: theme,
            themeAnimationDuration: Duration.zero,
            builder: (context, child) => MediaQuery.withClampedTextScaling(
              minScaleFactor: textScale,
              maxScaleFactor: textScale,
              child: child!,
            ),
            home: const AppearanceSettingsPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Map<String, Object?>? saved() {
    final raw = storage[AppearancePreferencesStore.preferencesKey];
    return raw == null ? null : jsonDecode(raw) as Map<String, Object?>;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder tile(SonusThemeId id) =>
      find.byKey(_key('appearance-theme-${id.storageKey}'));

  group('search and filters', () {
    test('matches name, family, mood, look and font, saying why', () {
      String? why(String q, SonusThemeId id) =>
          SonusThemeSearch.search(q).firstWhere((m) => m.id == id).reason;
      expect(why('volt', SonusThemeId.voltage), isNull); // the name
      expect(why('electric', SonusThemeId.voltage), 'Family: Electric & Pop');
      expect(why('cassette', SonusThemeId.tapeDeck), 'Mood: cassette');
      expect(why('glass', SonusThemeId.sonusSignal), 'Look: Glass');
      expect(why('anton', SonusThemeId.voltage), 'Font: Anton');
      expect(SonusThemeSearch.search('zzzz'), isEmpty);
    });

    testWidgets('typing filters the grid and explains each match', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.enterText(
        find.byKey(_key('appearance-theme-search')),
        'cassette',
      );
      await tester.pumpAndSettle();
      expect(tile(SonusThemeId.tapeDeck), findsOneWidget);
      expect(tile(SonusThemeId.voltage), findsNothing);
      expect(find.byKey(_key('appearance-match-tape_deck')), findsOneWidget);

      await tester.enterText(find.byKey(_key('appearance-theme-search')), 'qq');
      await tester.pumpAndSettle();
      expect(find.byKey(_key('appearance-theme-no-match')), findsOneWidget);
    });

    testWidgets('a family chip shows that family only', (tester) async {
      await pumpPage(tester);
      await tapVisible(tester, find.byKey(_key('appearance-family-retro')));
      for (final id in SonusThemeId.values) {
        final retro =
            id == SonusThemeId.tapeDeck || id == SonusThemeId.y2kReplay;
        expect(
          tile(id),
          retro ? findsOneWidget : findsNothing,
          reason: id.label,
        );
      }
      await tapVisible(tester, find.byKey(_key('appearance-family-all')));
      expect(tile(SonusThemeId.voltage), findsOneWidget);
    });
  });

  group('favourites and recents', () {
    testWidgets('a favourite is saved, labelled and offered as a shortcut', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPage(tester);
      await tapVisible(tester, find.byKey(_key('appearance-favourite-dusk')));

      expect(saved()!['favouriteThemes'], ['dusk']);
      expect(
        tester.getSemantics(tile(SonusThemeId.dusk)).label,
        'Dusk theme, Atmospheric & Cinematic, favourite',
      );
      expect(
        find.byKey(_key('appearance-favourite-chip-dusk')),
        findsOneWidget,
      );
      semantics.dispose();
    });

    testWidgets('an applied theme joins Recently used', (tester) async {
      await pumpPage(tester);
      expect(find.byKey(_key('appearance-recent-chip-voltage')), findsNothing);
      await tapVisible(tester, tile(SonusThemeId.voltage));
      await tapVisible(tester, find.byKey(_key('appearance-preview-apply')));
      expect(
        find.byKey(_key('appearance-recent-chip-voltage')),
        findsOneWidget,
      );
      expect(saved()!['recentThemes'], ['voltage']);
    });
  });

  group('preview', () {
    testWidgets('previewing is local; Cancel leaves everything as it was', (
      tester,
    ) async {
      final controller = await pumpPage(tester);
      final before = controller.preferences;
      await tapVisible(tester, tile(SonusThemeId.voltage));

      // The app keeps its theme (Concrete & Spray); only the preview box
      // is Voltage.
      final page = tester.element(
        find.byKey(_key('appearance-theme-preview-page')),
      );
      expect(
        Theme.of(page).extension<SonusColors>()!.background,
        const Color(0xFF17191D),
      );
      expect(
        Theme.of(page).extension<SonusThemeTreatment>()!.typeRoles.display,
        'Permanent Marker',
      );
      final preview = tester.element(
        find.byKey(_key('appearance-theme-preview')),
      );
      expect(
        Theme.of(preview).extension<SonusColors>()!.background,
        const Color(0xFF070A14),
      );

      await tapVisible(
        tester,
        find.byKey(_key('appearance-preview-decoration-expressive')),
      );
      await tapVisible(tester, find.byKey(_key('appearance-preview-cancel')));

      expect(find.byKey(_key('appearance-theme-preview-page')), findsNothing);
      expect(controller.preferences, before);
      expect(storage, isEmpty);
    });

    testWidgets('fonts, decoration and motion apply together, once', (
      tester,
    ) async {
      final controller = await pumpPage(tester);
      await tapVisible(tester, tile(SonusThemeId.dusk));
      await tapVisible(
        tester,
        find.byKey(_key('appearance-preview-role-display')),
      );
      await tapVisible(
        tester,
        find.byKey(_key('appearance-font-display-Anton')),
      );
      await tapVisible(
        tester,
        find.byKey(_key('appearance-preview-decoration-subtle')),
      );
      // Motion on: Dusk's drift now animates for as long as it is shown,
      // so the test pumps fixed frames from here.
      await tester.ensureVisible(find.byKey(_key('appearance-preview-motion')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_key('appearance-preview-motion')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.binding.hasScheduledFrame, isTrue);
      expect(storage, isEmpty);

      await tester.tap(find.byKey(_key('appearance-preview-apply')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(controller.spec.themeId, SonusThemeId.dusk);
      expect(controller.preferences.roleFonts.display, 'Anton');
      expect(
        controller.preferences.decoration,
        SonusDecorationIntensity.subtle,
      );
      expect(controller.preferences.decorativeMotion, isTrue);
      expect(saved()!['roleFonts'], {'display': 'Anton'});
    });

    testWidgets('Reset to theme clears the staged customisation', (
      tester,
    ) async {
      final controller = await pumpPage(
        tester,
        before: (c) => c.setRoleFont(SonusTypeRole.display, 'Anton'),
      );
      await tapVisible(tester, tile(SonusThemeId.voltage));
      expect(find.textContaining('Anton'), findsWidgets);
      await tapVisible(tester, find.byKey(_key('appearance-preview-reset')));
      // Staged only: the saved choice stays until Apply.
      expect(controller.preferences.roleFonts.display, 'Anton');
      await tapVisible(tester, find.byKey(_key('appearance-preview-apply')));
      expect(controller.preferences.roleFonts.isEmpty, isTrue);
    });

    testWidgets('back with unapplied changes asks before discarding', (
      tester,
    ) async {
      final controller = await pumpPage(tester);
      await tapVisible(tester, tile(SonusThemeId.voltage));
      await tapVisible(
        tester,
        find.byKey(_key('appearance-preview-decoration-off')),
      );

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.byKey(_key('appearance-preview-discard-dialog')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(_key('appearance-preview-keep-editing')));
      await tester.pumpAndSettle();
      expect(find.byKey(_key('appearance-theme-preview-page')), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_key('appearance-preview-discard')));
      await tester.pumpAndSettle();
      expect(find.byKey(_key('appearance-theme-preview-page')), findsNothing);
      expect(
        controller.preferences.decoration,
        SonusDecorationIntensity.standard,
      );
      expect(storage, isEmpty);
    });

    testWidgets('the four samples switch', (tester) async {
      await pumpPage(tester);
      await tapVisible(tester, tile(SonusThemeId.tapeDeck));
      for (final kind in ['nowPlaying', 'chart', 'insights', 'home']) {
        await tapVisible(
          tester,
          find.descendant(
            of: find.byKey(_key('appearance-theme-preview')),
            matching: find.byKey(_key('appearance-preview-kind-$kind')),
          ),
        );
      }
      await tapVisible(
        tester,
        find.descendant(
          of: find.byKey(_key('appearance-theme-preview')),
          matching: find.byKey(_key('appearance-preview-kind-chart')),
        ),
      );
      expect(find.byKey(_key('appearance-preview-chart')), findsOneWidget);
    });
  });

  group('font picker', () {
    testWidgets('Interface offers text-safe bundled faces only', (
      tester,
    ) async {
      await pumpPage(tester);
      await tapVisible(tester, tile(SonusThemeId.voltage));
      await tapVisible(
        tester,
        find.byKey(_key('appearance-preview-role-interface')),
      );
      expect(
        find.byKey(_key('appearance-font-interface-Inter')),
        findsOneWidget,
      );
      expect(find.byKey(_key('appearance-font-interface-Anton')), findsNothing);
      expect(
        find.byKey(_key('appearance-font-interface-Gloock')),
        findsNothing,
      );

      await tester.enterText(find.byKey(_key('appearance-font-search')), 'xyz');
      await tester.pumpAndSettle();
      expect(find.byKey(_key('appearance-font-no-match')), findsOneWidget);
    });

    testWidgets('Bold text explains why Interface stays on the system font', (
      tester,
    ) async {
      await pumpPage(tester, before: (c) => c.setBoldText(true));
      await tapVisible(tester, tile(SonusThemeId.voltage));
      await tapVisible(
        tester,
        find.byKey(_key('appearance-preview-role-interface')),
      );
      expect(
        find.byKey(_key('appearance-font-interface-locked')),
        findsOneWidget,
      );
    });
  });

  group('accessibility', () {
    testWidgets('motion is disabled, with the reason, under Reduce motion', (
      tester,
    ) async {
      await pumpPage(tester, before: (c) => c.setReduceMotion(true));
      await tapVisible(tester, tile(SonusThemeId.voltage));
      final motion = tester.widget<SwitchListTile>(
        find.byKey(_key('appearance-preview-motion')),
      );
      expect(motion.onChanged, isNull);
      expect(find.text('Off while Reduce motion is on.'), findsOneWidget);
      // No animated preview: nothing keeps scheduling frames.
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('tiles follow High contrast', (tester) async {
      await pumpPage(tester, before: (c) => c.setHighContrast(true));
      final element = tester.element(
        find.descendant(
          of: tile(SonusThemeId.voltage),
          matching: find.byType(InkWell),
        ),
      );
      final treatment = Theme.of(element).extension<SonusThemeTreatment>()!;
      expect(treatment.atmosphere, isNull);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('gallery, preview and picker at 320 dp with ${scale}x '
          'text', (tester) async {
        await pumpPage(tester, size: const Size(320, 7000), textScale: scale);
        expect(tester.takeException(), isNull);
        await tapVisible(tester, tile(SonusThemeId.newsprintNight));
        expect(tester.takeException(), isNull);
        for (final kind in ['nowPlaying', 'chart', 'insights']) {
          await tapVisible(
            tester,
            find.descendant(
              of: find.byKey(_key('appearance-theme-preview')),
              matching: find.byKey(_key('appearance-preview-kind-$kind')),
            ),
          );
          expect(tester.takeException(), isNull, reason: kind);
        }
        await tapVisible(
          tester,
          find.byKey(_key('appearance-preview-role-display')),
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
