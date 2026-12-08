// Phase 5, Edit Home: the cover fixed first; the four sections reordered
// (drag, or Move up / Move down) and shown or hidden, or the default
// restored; saved on this device through the Phase 1 store; Home following
// at once; hidden, empty and unavailable sections handled consistently;
// reachable from Settings › Home (App Update 1.4: the button at the end of
// Home moved there).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/home_layout.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/edit_home_page.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/home_settings_page.dart';
import 'package:sonus_next/features/homecoming/presentation/home_experience/home_experience.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_section_fixtures.dart';
import '../../support/homecoming_test_fonts.dart';

Finder _key(String key) => find.byKey(ValueKey<String>(key));

const _continue = HomeSectionId.continueListening;
const _bulletin = HomeSectionId.hot100Bulletin;
const _heavy = HomeSectionId.heavyRotation;
const _headlines = HomeSectionId.headlines;

String _id(HomeSectionId section) => section.storageId;

List<String> _rowOrder(WidgetTester tester) {
  final rows =
      find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                RegExp(
                  r'^edit-home-(continue_listening|hot100_bulletin|heavy_rotation|headlines)$',
                ).hasMatch((w.key! as ValueKey<String>).value),
          )
          .evaluate()
          .map(
            (e) => (
              (e.widget.key! as ValueKey<String>).value.substring(10),
              tester.getTopLeft(find.byWidget(e.widget)).dy,
            ),
          )
          .toList()
        ..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final row in rows) row.$1];
}

HomeLayout _stored(HomePageSources sources) =>
    HomeLayoutPreferencesStore.decode(sources.storedLayout).layout;

void main() {
  setUpAll(loadHomecomingTestFonts);

  Future<(HomePageSources, HomecomingController)> pumpEditor(
    WidgetTester tester, {
    HomePageSources? sources,
    bool loaded = false,
    Size size = const Size(393, 852),
    double textScale = 1,
  }) async {
    setPhone(tester, size: size);
    final s = sources ?? HomePageSources();
    final controller = s.controller();
    addTearDown(controller.dispose);
    if (loaded) await controller.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: homecomingTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: EditHomePage(controller: controller),
      ),
    );
    await tester.pump();
    await tester.pump();
    return (s, controller);
  }

  group('the controller', () {
    test(
      'an edit shows at once and is saved through the Phase 1 store',
      () async {
        final sources = HomePageSources();
        final controller = sources.controller();
        addTearDown(controller.dispose);
        var notified = 0;
        controller.addListener(() => notified++);
        final next = HomeLayout.defaults
            .moved(_headlines, 0)
            .withHidden(_bulletin, hidden: true);
        await controller.updateLayout(next);
        expect(controller.layout, next);
        expect(notified, 1);
        expect(_stored(sources), next);
        expect(sources.layoutWrites.single, contains('"version":1'));

        await controller.restoreDefaultLayout();
        expect(controller.layout, HomeLayout.defaults);
        expect(_stored(sources), HomeLayout.defaults);
      },
    );

    test('ensureLayoutLoaded reads the layout only, once', () async {
      final sources = HomePageSources()
        ..storedLayout = storedLayout(
          order: [_id(_heavy), _id(_continue), _id(_bulletin), _id(_headlines)],
          hidden: [_id(_headlines)],
        );
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.ensureLayoutLoaded();
      await controller.ensureLayoutLoaded();
      expect(controller.layout.order.first, _heavy);
      expect(controller.layout.hidden, {_headlines});
      expect(sources.layoutReads, 1);
      expect(controller.hasStarted, isFalse);
      expect(
        sources.coverLoads + sources.continueLoads + sources.heavyLoads,
        0,
      );
    });

    test('an edit made while the stored layout is being read wins', () async {
      final sources = HomePageSources()
        ..storedLayout = storedLayout(order: [_id(_headlines)])
        ..layoutReadHold = Completer<void>();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      final reading = controller.ensureLayoutLoaded();
      final edit = HomeLayout.defaults.withHidden(_heavy, hidden: true);
      await controller.updateLayout(edit);
      sources.layoutReadHold!.complete();
      await reading;
      expect(controller.layout, edit);
    });

    test(
      'after an edit, loading Home does not read the layout again',
      () async {
        final sources = HomePageSources();
        final controller = sources.controller();
        addTearDown(controller.dispose);
        final edit = HomeLayout.defaults.moved(_bulletin, 3);
        await controller.updateLayout(edit);
        sources.storedLayout = null; // a save not yet on disk
        await controller.load();
        await controller.refresh();
        expect(controller.layout, edit);
        expect(sources.layoutReads, 0);
      },
    );

    test('a failed save keeps the edit for this session', () async {
      final sources = HomePageSources()..layoutSaveError = StateError('full');
      final controller = sources.controller();
      addTearDown(controller.dispose);
      final edit = HomeLayout.defaults.withHidden(_continue, hidden: true);
      await controller.updateLayout(edit);
      expect(controller.layout, edit);
    });
  });

  group('Edit Home', () {
    testWidgets('the cover is fixed first; the four sections follow in '
        'layout order', (tester) async {
      final sources = HomePageSources()
        ..storedLayout = storedLayout(
          order: [_id(_headlines), _id(_continue), _id(_bulletin), _id(_heavy)],
        );
      await pumpEditor(tester, sources: sources);
      expect(find.text(HomecomingSectionCopy.editHome), findsOneWidget);
      expect(find.text(HomecomingSectionCopy.editHomeHelp), findsOneWidget);
      expect(find.text(HomecomingSectionCopy.coverRowTitle), findsOneWidget);
      expect(find.text(HomecomingSectionCopy.coverRowNote), findsOneWidget);
      expect(_rowOrder(tester), [
        _id(_headlines),
        _id(_continue),
        _id(_bulletin),
        _id(_heavy),
      ]);
      expect(
        tester.getTopLeft(_key('edit-home-cover')).dy,
        lessThan(tester.getTopLeft(_key('edit-home-${_id(_headlines)}')).dy),
      );
      // The cover cannot be moved or hidden.
      expect(
        find.descendant(
          of: _key('edit-home-cover'),
          matching: find.byType(Switch),
        ),
        findsNothing,
      );
    });

    testWidgets('Move up and Move down reorder and save; the ends are '
        'disabled', (tester) async {
      final (sources, controller) = await pumpEditor(tester);
      TextButton button(String key) => tester.widget<TextButton>(_key(key));
      expect(button('edit-home-up-${_id(_continue)}').onPressed, isNull);
      expect(button('edit-home-down-${_id(_headlines)}').onPressed, isNull);

      await tester.tap(_key('edit-home-down-${_id(_continue)}'));
      await tester.pumpAndSettle();
      expect(_rowOrder(tester).take(2), [_id(_bulletin), _id(_continue)]);

      await tester.ensureVisible(_key('edit-home-up-${_id(_headlines)}'));
      await tester.tap(_key('edit-home-up-${_id(_headlines)}'));
      await tester.pumpAndSettle();
      expect(controller.layout.order, [
        _bulletin,
        _continue,
        _headlines,
        _heavy,
      ]);
      expect(_stored(sources).order, controller.layout.order);
    });

    testWidgets('dragging a handle reorders', (tester) async {
      final (_, controller) = await pumpEditor(tester);
      final handle = _key('edit-home-handle-${_id(_continue)}');
      final rowHeight = tester
          .getSize(_key('edit-home-${_id(_continue)}'))
          .height;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 50));
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, rowHeight * 2.4 / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.layout.order, [
        _bulletin,
        _heavy,
        _continue,
        _headlines,
      ]);
    });

    testWidgets('a switch hides and shows a section', (tester) async {
      final (sources, controller) = await pumpEditor(tester);
      final status = _key('edit-home-status-${_id(_bulletin)}');
      expect(
        tester.widget<Text>(status).data,
        HomecomingSectionCopy.sectionShown,
      );
      await tester.tap(_key('edit-home-show-${_id(_bulletin)}'));
      await tester.pump();
      expect(controller.layout.hidden, {_bulletin});
      expect(_stored(sources).hidden, {_bulletin});
      expect(
        tester.widget<Text>(status).data,
        HomecomingSectionCopy.sectionHidden,
      );
      await tester.tap(_key('edit-home-show-${_id(_bulletin)}'));
      await tester.pump();
      expect(controller.layout.hidden, isEmpty);
    });

    testWidgets('Restore default layout: only when changed; restores and '
        'says so', (tester) async {
      final (sources, controller) = await pumpEditor(tester);
      TextButton restore() =>
          tester.widget<TextButton>(_key('edit-home-restore'));
      expect(restore().onPressed, isNull);
      await controller.updateLayout(
        HomeLayout.defaults
            .moved(_heavy, 0)
            .withHidden(_continue, hidden: true),
      );
      await tester.pump();
      expect(restore().onPressed, isNotNull);
      await tester.ensureVisible(_key('edit-home-restore'));
      await tester.tap(_key('edit-home-restore'));
      await tester.pump();
      expect(controller.layout, HomeLayout.defaults);
      expect(_stored(sources), HomeLayout.defaults);
      expect(
        find.text(HomecomingSectionCopy.defaultLayoutRestored),
        findsOneWidget,
      );
      await tester.pump();
      expect(restore().onPressed, isNull);
    });

    testWidgets('screen readers: named move buttons, a named switch, and the '
        'list\'s own reorder actions', (tester) async {
      final semantics = tester.ensureSemantics();
      final (_, controller) = await pumpEditor(tester);
      final up = tester.getSemantics(_key('edit-home-up-${_id(_bulletin)}'));
      expect(up.label, 'Move Sonus 100 Bulletin up');
      expect(up.flagsCollection.isButton, isTrue);
      final first = tester.getSemantics(_key('edit-home-up-${_id(_continue)}'));
      expect(first.flagsCollection.isEnabled.toString(), contains('isFalse'));

      final toggle = find.semantics.byLabel('Show Heavy Rotation');
      expect(toggle, findsOne);
      expect(
        toggle
            .evaluate()
            .single
            .getSemanticsData()
            .flagsCollection
            .isToggled
            .toString(),
        contains('isTrue'),
      );

      // Activating the move button through semantics moves the section.
      tester.semantics.tap(
        find.semantics.byLabel('Move Sonus 100 Bulletin up'),
      );
      await tester.pumpAndSettle();
      expect(controller.layout.order.first, _bulletin);
      semantics.dispose();
    });

    testWidgets('a shown section with nothing in it now says so', (
      tester,
    ) async {
      final sources = HomePageSources()
        ..continueListening = ContinueListeningSnapshot(
          items: const [],
          windowStartUtc: homeNow.toUtc(),
        );
      sources.moments.value = PublishedMoments.unavailable;
      await pumpEditor(tester, sources: sources, loaded: true);
      Text status(HomeSectionId section) =>
          tester.widget<Text>(_key('edit-home-status-${_id(section)}'));
      expect(status(_continue).data, HomecomingSectionCopy.sectionShownEmpty);
      expect(
        status(_headlines).data,
        HomecomingSectionCopy.sectionShownUnavailable,
      );
      expect(status(_bulletin).data, HomecomingSectionCopy.sectionShown);
    });

    for (final size in const [Size(320, 693), Size(393, 852)]) {
      for (final scale in const [1.0, 2.0]) {
        testWidgets('lays out at ${size.width.toInt()} dp, ${scale}x', (
          tester,
        ) async {
          await pumpEditor(tester, size: size, textScale: scale);
          expect(tester.takeException(), isNull);
          final up = tester.getSize(_key('edit-home-up-${_id(_bulletin)}'));
          expect(up.height, greaterThanOrEqualTo(48));
        });
      }
    }
  });

  group('Home follows the layout', () {
    testWidgets('hidden sections are not shown and the numbers close up; '
        'no Edit Home button at the end of Home (it is in Settings)', (
      tester,
    ) async {
      final sources = HomePageSources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      await controller.updateLayout(
        HomeLayout.defaults
            .withHidden(_bulletin, hidden: true)
            .moved(_heavy, 0),
      );
      await pumpHomecomingPage(tester, controller: controller);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await tester.pump();
      expect(_key('homecoming-section-bulletin'), findsNothing);
      expect(_key('homecoming-edit-home'), findsNothing);
      expect(find.text(HomecomingSectionCopy.editHome), findsNothing);
    });

    testWidgets('the numbers follow the shown order', (tester) async {
      final sources = HomePageSources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      await controller.updateLayout(
        HomeLayout.defaults
            .withHidden(_continue, hidden: true)
            .moved(_headlines, 0),
      );
      await pumpHomecomingPage(tester, controller: controller);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      for (final (number, key) in [
        ('01', 'homecoming-section-headlines'),
        ('02', 'homecoming-section-bulletin'),
        ('03', 'homecoming-section-heavy'),
      ]) {
        for (var i = 0; _key(key).evaluate().isEmpty; i++) {
          if (i > 40) fail('never built: $key');
          position.jumpTo(position.pixels + 300);
          await tester.pump();
        }
        expect(
          find.descendant(
            of: _key(key),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  w.data == number &&
                  w.style?.fontStyle == FontStyle.italic,
            ),
          ),
          findsOneWidget,
          reason: key,
        );
      }
    });

    testWidgets('every section hidden: the cover and a notice saying where '
        'to show them again', (tester) async {
      final sources = HomePageSources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      var layout = HomeLayout.defaults;
      for (final section in HomeLayout.defaultOrder) {
        layout = layout.withHidden(section, hidden: true);
      }
      await controller.updateLayout(layout);
      await pumpHomecomingPage(tester, controller: controller);
      expect(_key('homecoming-cover'), findsOneWidget);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(_key('homecoming-all-hidden'), findsOneWidget);
      expect(
        find.text(HomecomingSectionCopy.allSectionsHiddenWhere),
        findsOneWidget,
      );
      expect(_key('homecoming-edit-home'), findsNothing);
      for (final key in [
        'homecoming-section-continue',
        'homecoming-section-bulletin',
        'homecoming-section-heavy',
        'homecoming-section-headlines',
      ]) {
        expect(_key(key), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('Settings › Home', () {
    Future<_MemoryExperienceStore> pumpSettings(
      WidgetTester tester, {
      required HomeExperience experience,
      HomecomingController? controller,
    }) async {
      final store = _MemoryExperienceStore(experience.storageId);
      await tester.pumpWidget(
        MaterialApp(
          theme: homecomingTheme(),
          home: HomeExperienceScope(
            store: store,
            child: ChangeNotifierProvider<HomecomingController?>.value(
              value: controller,
              child: const HomeSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return store;
    }

    testWidgets('Edit Home opens the editor while the Living Magazine is '
        'the Home', (tester) async {
      final controller = HomePageSources().controller();
      addTearDown(controller.dispose);
      await pumpSettings(
        tester,
        experience: HomeExperience.livingMagazine,
        controller: controller,
      );
      expect(_key('home-settings-edit-home'), findsOneWidget);
      expect(find.text(HomeExperienceCopy.editHomeLegacyNote), findsNothing);
      await tester.tap(_key('home-settings-edit-home'));
      await tester.pumpAndSettle();
      expect(find.byType(EditHomePage), findsOneWidget);
    });

    testWidgets('with Legacy Home, Edit Home is shown disabled and says it '
        'applies to the Living Magazine; choosing the Living Magazine '
        'enables it', (tester) async {
      final controller = HomePageSources().controller();
      addTearDown(controller.dispose);
      final store = await pumpSettings(
        tester,
        experience: HomeExperience.legacy,
        controller: controller,
      );
      expect(find.text(HomeExperienceCopy.editHomeLegacyNote), findsOneWidget);
      await tester.tap(_key('home-settings-edit-home'));
      await tester.pumpAndSettle();
      expect(find.byType(EditHomePage), findsNothing);

      await tester.tap(_key('home-experience-living_magazine'));
      await tester.pumpAndSettle();
      expect(store.value, HomeExperience.livingMagazine.storageId);
      expect(find.text(HomeExperienceCopy.editHomeLegacyNote), findsNothing);
      await tester.tap(_key('home-settings-edit-home'));
      await tester.pumpAndSettle();
      expect(find.byType(EditHomePage), findsOneWidget);
    });
  });
}

class _MemoryExperienceStore implements HomeExperienceStore {
  _MemoryExperienceStore(this.value);
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String storageId) async => value = storageId;
}
