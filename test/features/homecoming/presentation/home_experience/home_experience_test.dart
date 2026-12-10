// App Update 1.4 production Home: the Living Magazine is the default for
// new and updating installs (the development preview's stored choice is
// ignored); the development-only Developer selector is gone.
//
// App Update 1.5 (EXPR-1.5-ACCEPTANCE item 18): Legacy Home is no longer
// offered. Settings › Home has no Home Experience choice, the failed-cover
// fallback has no "Use Legacy Home" link, and a stored Legacy Home choice
// shows the Living Magazine (the stored value is read, never rewritten).
// The tests that used to choose Legacy Home in Settings now check it is not
// offered.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/home_experience/home_experience.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/home_settings_page.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/homecoming_section_copy.dart';
import 'package:sonus_next/features/settings/presentation/pages/settings_page.dart';

import '../../support/homecoming_page_fixtures.dart';
import '../../support/homecoming_page_harness.dart';
import '../../support/homecoming_playback_fakes.dart';

class _Store implements HomeExperienceStore {
  _Store([this.value]);
  String? value;
  final List<String> calls = [];
  bool failRead = false;

  @override
  Future<String?> read() async {
    calls.add('read');
    if (failRead) throw StateError('unreadable');
    return value;
  }

  @override
  Future<void> write(String storageId) async {
    calls.add('write $storageId');
    value = storageId;
  }
}

const _legacy = Text('legacy home');
const _magazine = Text('living magazine');

// As in the app: the scope sits above MaterialApp, so pushed Settings
// pages see it.
Widget _app(_Store store, Widget body) => HomeExperienceScope(
  store: store,
  child: MaterialApp(
    theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
    home: Scaffold(
      body: Column(
        children: [
          Expanded(child: body),
          const SizedBox(
            height: 40,
            child: HomeDestination(legacy: _legacy, livingMagazine: _magazine),
          ),
        ],
      ),
    ),
  ),
);

void main() {
  test('the production default is the Living Magazine', () {
    expect(HomeExperience.productionDefault, HomeExperience.livingMagazine);
    expect(PreferencesHomeExperienceStore.key, 'home.experience');
    // Unknown or old values fall back to the default.
    expect(
      HomeExperience.fromStorageId('original'),
      HomeExperience.livingMagazine,
    );
    // Parsing still knows the value...
    expect(HomeExperience.fromStorageId('legacy'), HomeExperience.legacy);
  });

  test('a stored choice resolves to an offered Home: Legacy Home and '
      'unknown values give the Living Magazine, never an error', () {
    expect(HomeExperience.legacy.isOffered, isFalse);
    expect(HomeExperience.livingMagazine.isOffered, isTrue);
    for (final stored in <Object?>[
      'legacy',
      'living_magazine',
      'original',
      '',
      null,
      42,
      'LEGACY',
    ]) {
      expect(
        HomeExperience.resolveStored(stored),
        HomeExperience.livingMagazine,
        reason: '$stored',
      );
    }
  });

  group('the controller', () {
    test(
      'nothing stored: the Living Magazine, settled after the read',
      () async {
        final store = _Store();
        final controller = HomeExperienceController(store: store);
        addTearDown(controller.dispose);
        expect(controller.hasLoaded, isFalse);
        await controller.load();
        expect(controller.hasLoaded, isTrue);
        expect(controller.experience, HomeExperience.livingMagazine);
        expect(store.calls, ['read']);
      },
    );

    test('a stored Legacy Home shows the Living Magazine; the stored value '
        'is only read, never rewritten', () async {
      final store = _Store('legacy');
      final controller = HomeExperienceController(store: store);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.hasLoaded, isTrue);
      expect(controller.experience, HomeExperience.livingMagazine);
      expect(store.calls, ['read']);
      expect(store.value, 'legacy');
    });

    test('an unknown stored value settles on the Living Magazine', () async {
      final controller = HomeExperienceController(store: _Store('mystery'));
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.experience, HomeExperience.livingMagazine);
    });

    test('an unreadable choice settles on the default', () async {
      final store = _Store('legacy')..failRead = true;
      final controller = HomeExperienceController(store: store);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.hasLoaded, isTrue);
      expect(controller.experience, HomeExperience.livingMagazine);
    });

    test('a choice made before the read finishes wins', () async {
      final store = _Store('legacy');
      final controller = HomeExperienceController(store: store);
      addTearDown(controller.dispose);
      final loading = controller.load();
      await controller.select(HomeExperience.livingMagazine);
      await loading;
      expect(controller.experience, HomeExperience.livingMagazine);
    });
  });

  testWidgets('Home shows nothing until the choice is read, then the Living '
      'Magazine, also for a stored Legacy Home', (tester) async {
    final store = _Store('legacy');
    await tester.pumpWidget(_app(store, const SizedBox()));
    expect(
      find.byKey(const ValueKey('home-experience-settling')),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    expect(find.text('living magazine'), findsOneWidget);
    expect(find.text('legacy home'), findsNothing);
  });

  testWidgets('Settings › Home no longer offers Legacy Home; Edit Home and '
      'the Cover Archive stay', (tester) async {
    final store = _Store('legacy');
    await tester.pumpWidget(_app(store, const SettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('living magazine'), findsOneWidget);

    // No development-only selector any more.
    expect(find.byKey(const ValueKey('settings-developer')), findsNothing);
    expect(find.text('Home preview'), findsNothing);

    final tile = find.byKey(const ValueKey('settings-home'));
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(of: tile, matching: find.text('Living Magazine')),
      findsOneWidget,
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(HomeSettingsPage), findsOneWidget);

    expect(find.text(HomeExperienceCopy.experienceHeading), findsNothing);
    expect(find.byKey(const ValueKey('home-experience-legacy')), findsNothing);
    expect(
      find.byKey(const ValueKey('home-experience-living_magazine')),
      findsNothing,
    );
    expect(find.text(HomeExperienceCopy.legacy), findsNothing);
    expect(find.text(HomeExperienceCopy.legacyDetail), findsNothing);
    expect(find.text(HomeExperienceCopy.editHomeLegacyNote), findsNothing);
    expect(
      find.byKey(const ValueKey('home-settings-edit-home')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home-settings-cover-archive')),
      findsOneWidget,
    );
    expect(store.calls, ['read'], reason: 'nothing written');
  });

  testWidgets('a failed cover no longer offers "Use Legacy Home"', (
    tester,
  ) async {
    final sources = HomePageSources()..coverError = StateError('no covers');
    final homecoming = sources.controller();
    addTearDown(homecoming.dispose);
    await homecoming.load();
    await tester.pumpWidget(
      HomeExperienceScope(
        store: _Store(),
        child: MaterialApp(
          theme: homecomingTheme(),
          home: Scaffold(
            body: ChangeNotifierProvider<HomecomingController?>.value(
              value: homecoming,
              child: HomecomingPage(
                actions: RecordingActions(),
                now: () => DateTime.utc(2026, 12, 4, 21),
                toLocal: (instant) => instant.toUtc(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(HomecomingSectionCopy.coverFailed), findsOneWidget);
    expect(
      find.byKey(const ValueKey('homecoming-use-legacy-home')),
      findsNothing,
    );
    expect(find.text(HomeExperienceCopy.useLegacyHome), findsNothing);
  });

  testWidgets('without a scope the Home tab shows the Living Magazine', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeDestination(legacy: _legacy, livingMagazine: _magazine),
      ),
    );
    expect(find.text('living magazine'), findsOneWidget);
  });
}
