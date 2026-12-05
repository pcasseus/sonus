// Phase 4 (D-2): the Home preview exists only in debug and profile builds.
// Unavailable (an ordinary release): no setting, no preference read or
// written, always the original Home. Available: a Developer setting chooses
// Original Home or the Living Magazine, kept on the device, switching the
// Home tab in place. The original Home is the default.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/homecoming/presentation/preview/home_preview.dart';
import 'package:sonus_next/features/homecoming/presentation/preview/home_preview_settings_section.dart';
import 'package:sonus_next/features/settings/presentation/pages/settings_page.dart';

class _Store implements HomeVariantStore {
  _Store([this.value]);
  String? value;
  final List<String> calls = [];

  @override
  Future<String?> read() async {
    calls.add('read');
    return value;
  }

  @override
  Future<void> write(String storageId) async {
    calls.add('write $storageId');
    value = storageId;
  }
}

const _original = Text('original home');
const _magazine = Text('living magazine');

void main() {
  test('the preview is compiled out of release builds, whatever is '
      'defined', () {
    expect(homePreviewAvailable, !kReleaseMode);
    // Tests run in debug mode.
    expect(homePreviewAvailable, isTrue);
  });

  group('unavailable (an ordinary release build)', () {
    test('no store is created, read or written; always the original', () async {
      var created = 0;
      final store = _Store('living_magazine');
      final controller = HomeVariantController(
        available: false,
        store: () {
          created++;
          return store;
        },
      );
      addTearDown(controller.dispose);
      await controller.load();
      await controller.select(HomeVariant.livingMagazine);
      expect(controller.variant, HomeVariant.original);
      expect(created, 0);
      expect(store.calls, isEmpty);
    });

    testWidgets('no Developer setting; the Home tab shows the original', (
      tester,
    ) async {
      final store = _Store('living_magazine');
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          home: HomeVariantScope(
            available: false,
            store: () => store,
            child: const Scaffold(
              body: Column(
                children: [
                  Expanded(child: SettingsPage()),
                  SizedBox(
                    height: 40,
                    child: HomeDestination(
                      original: _original,
                      livingMagazine: _magazine,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-about')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('settings-developer')), findsNothing);
      expect(find.text(HomePreviewSettingsSection.tileTitle), findsNothing);
      expect(find.text('original home'), findsOneWidget);
      expect(store.calls, isEmpty);
    });
  });

  group('available (debug and profile builds)', () {
    test('the original Home is the default', () async {
      final controller = HomeVariantController(store: () => _Store());
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.variant, HomeVariant.original);
    });

    test(
      'a stored choice is restored; an unknown value means original',
      () async {
        final stored = HomeVariantController(
          store: () => _Store('living_magazine'),
        );
        addTearDown(stored.dispose);
        await stored.load();
        expect(stored.variant, HomeVariant.livingMagazine);

        final unknown = HomeVariantController(store: () => _Store('magazine?'));
        addTearDown(unknown.dispose);
        await unknown.load();
        expect(unknown.variant, HomeVariant.original);
      },
    );

    testWidgets('the Developer setting switches the Home tab in place and '
        'keeps the choice', (tester) async {
      final semantics = tester.ensureSemantics();
      final store = _Store();
      await tester.pumpWidget(
        MaterialApp(
          theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
          home: HomeVariantScope(
            store: () => store,
            child: const Scaffold(
              body: Column(
                children: [
                  Expanded(child: SettingsPage()),
                  SizedBox(
                    height: 40,
                    child: HomeDestination(
                      original: _original,
                      livingMagazine: _magazine,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('original home'), findsOneWidget);

      final tile = find.byKey(const ValueKey('settings-home-preview'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text(HomePreviewSettingsSection.sectionTitle),
        findsOneWidget,
      );
      expect(
        find.text(HomePreviewSettingsSection.originalLabel),
        findsOneWidget,
      );
      // The approved wording (Phase 5, A).
      expect(
        find.text(
          'Choose which Home experience to preview. Available in '
          'development builds only.',
        ),
        findsOneWidget,
      );
      expect(find.text('Developer'), findsOneWidget);
      expect(find.text('Home preview'), findsOneWidget);

      expect(
        tester.getSemantics(tile).flagsCollection.isToggled.toString(),
        contains('isFalse'),
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(tile).flagsCollection.isToggled.toString(),
        contains('isTrue'),
      );
      expect(find.text('living magazine'), findsOneWidget);
      expect(
        find.text(HomePreviewSettingsSection.livingMagazineLabel),
        findsOneWidget,
      );
      expect(store.calls, ['read', 'write living_magazine']);

      await tester.tap(
        find.byKey(const ValueKey('settings-home-preview-switch')),
      );
      await tester.pumpAndSettle();
      expect(find.text('original home'), findsOneWidget);
      expect(store.calls.last, 'write original');
      semantics.dispose();
    });
  });

  testWidgets('without a preview scope the Home tab shows the original', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeDestination(original: _original, livingMagazine: _magazine),
      ),
    );
    expect(find.text('original home'), findsOneWidget);
  });
}
