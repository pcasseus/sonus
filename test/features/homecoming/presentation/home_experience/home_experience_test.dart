// App Update 1.4 production Home: the Living Magazine is the default for
// new and updating installs (the development preview's stored choice is
// ignored); Legacy Home is chosen in Settings › Home, kept on the device,
// and switches the Home tab in place; Legacy Home's data is read only once
// it is chosen; the development-only Developer selector is gone.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/homecoming/presentation/home_experience/home_experience.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/home_settings_page.dart';
import 'package:sonus_next/features/settings/presentation/pages/settings_page.dart';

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
    expect(HomeExperience.fromStorageId('legacy'), HomeExperience.legacy);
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

    test('a stored Legacy Home is kept', () async {
      final controller = HomeExperienceController(store: _Store('legacy'));
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.experience, HomeExperience.legacy);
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

  testWidgets('Home shows nothing until the choice is read, so Legacy Home '
      'never flashes the magazine first', (tester) async {
    final store = _Store('legacy');
    await tester.pumpWidget(_app(store, const SizedBox()));
    expect(
      find.byKey(const ValueKey('home-experience-settling')),
      findsOneWidget,
    );
    expect(find.text('living magazine'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('legacy home'), findsOneWidget);
  });

  testWidgets('Settings › Home chooses the Home experience; the Home tab '
      'switches in place and the choice is kept', (tester) async {
    final semantics = tester.ensureSemantics();
    final store = _Store();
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
    expect(find.text(HomeExperienceCopy.experienceHeading), findsOneWidget);

    final legacy = find.byKey(const ValueKey('home-experience-legacy'));
    final magazine = find.byKey(
      const ValueKey('home-experience-living_magazine'),
    );
    expect(
      tester.getSemantics(magazine).flagsCollection.isChecked.toString(),
      contains('isTrue'),
    );
    await tester.tap(legacy);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(legacy).flagsCollection.isChecked.toString(),
      contains('isTrue'),
    );
    expect(store.calls, ['read', 'write legacy']);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('legacy home'), findsOneWidget);
    expect(
      find.descendant(of: tile, matching: find.text('Legacy Home')),
      findsOneWidget,
    );
    semantics.dispose();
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
