import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/homecoming/application/models/home_layout.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';

void main() {
  late Map<String, String> storage;
  late HomeLayoutPreferencesStore store;

  setUp(() {
    storage = {};
    store = HomeLayoutPreferencesStore.forTesting(
      getString: (key) async => storage[key],
      setString: (key, value) async => storage[key] = value,
    );
  });

  group('HomeLayout', () {
    test('default order is the approved one, all shown', () {
      expect(HomeLayout.defaults.order, [
        HomeSectionId.continueListening,
        HomeSectionId.hot100Bulletin,
        HomeSectionId.heavyRotation,
        HomeSectionId.headlines,
      ]);
      expect(HomeLayout.defaults.hidden, isEmpty);
      expect(HomeLayout.defaults.isDefault, isTrue);
    });

    test('storage ids are stable', () {
      expect(
        [for (final s in HomeSectionId.values) s.storageId],
        [
          'continue_listening',
          'hot100_bulletin',
          'heavy_rotation',
          'headlines',
        ],
      );
    });

    test(
      'the cover is not a section: it cannot be stored, hidden or moved',
      () {
        expect(HomeSectionId.fromStorageId('cover'), isNull);
        expect(HomeSectionId.fromStorageId('magazine_cover'), isNull);
      },
    );

    test('duplicates are dropped and missing sections restored', () {
      final layout = HomeLayout(
        order: [
          HomeSectionId.headlines,
          HomeSectionId.headlines,
          HomeSectionId.continueListening,
        ],
      );
      expect(layout.order.toSet(), HomeSectionId.values.toSet());
      expect(layout.order, hasLength(4));
      expect(layout.order.first, HomeSectionId.headlines);
    });

    test('hide, show, move and visible order', () {
      final layout = HomeLayout.defaults
          .withHidden(HomeSectionId.hot100Bulletin, hidden: true)
          .moved(HomeSectionId.headlines, 0);
      expect(layout.order.first, HomeSectionId.headlines);
      expect(layout.visible, [
        HomeSectionId.headlines,
        HomeSectionId.continueListening,
        HomeSectionId.heavyRotation,
      ]);
      expect(
        layout.withHidden(HomeSectionId.hot100Bulletin, hidden: false).hidden,
        isEmpty,
      );
      expect(
        layout.moved(HomeSectionId.headlines, 99).order.last,
        HomeSectionId.headlines,
      );
    });

    test('everything can be hidden; the cover still leads Home', () {
      var layout = HomeLayout.defaults;
      for (final s in HomeSectionId.values) {
        layout = layout.withHidden(s, hidden: true);
      }
      expect(layout.visible, isEmpty);
    });
  });

  group('store', () {
    test('nothing stored gives the default layout without issues', () async {
      final snapshot = await store.load();
      expect(snapshot.layout, HomeLayout.defaults);
      expect(snapshot.issues, isEmpty);
    });

    test('round trip', () async {
      final layout = HomeLayout.defaults
          .moved(HomeSectionId.heavyRotation, 0)
          .withHidden(HomeSectionId.headlines, hidden: true);
      await store.save(layout);

      expect(jsonDecode(storage[HomeLayoutPreferencesStore.key]!), {
        'version': 1,
        'order': [
          'heavy_rotation',
          'continue_listening',
          'hot100_bulletin',
          'headlines',
        ],
        'hidden': ['headlines'],
      });
      expect((await store.load()).layout, layout);
    });

    test('corrupt JSON falls back to the default and is reported', () async {
      storage[HomeLayoutPreferencesStore.key] = '{not json';
      final snapshot = await store.load();
      expect(snapshot.layout, HomeLayout.defaults);
      expect(snapshot.issues, ['layout: unreadable']);
    });

    test('a non-object document falls back to the default', () async {
      storage[HomeLayoutPreferencesStore.key] = '[1, 2]';
      expect((await store.load()).layout, HomeLayout.defaults);
    });

    test('a future version is reported and left untouched', () async {
      const future = '{"version":2,"order":["headlines"],"hidden":[]}';
      storage[HomeLayoutPreferencesStore.key] = future;
      final snapshot = await store.load();
      expect(snapshot.layout, HomeLayout.defaults);
      expect(snapshot.issues.single, contains('unsupported version 2'));
      expect(storage[HomeLayoutPreferencesStore.key], future);
    });

    test(
      'unknown ids (including a stored cover) are ignored and reported',
      () async {
        storage[HomeLayoutPreferencesStore.key] = jsonEncode({
          'version': 1,
          'order': ['cover', 'headlines', 'lyrics', 'continue_listening'],
          'hidden': ['cover', 'hot100_bulletin'],
        });
        final snapshot = await store.load();
        expect(snapshot.layout.order.first, HomeSectionId.headlines);
        expect(snapshot.layout.order, hasLength(4));
        expect(snapshot.layout.hidden, {HomeSectionId.hot100Bulletin});
        expect(snapshot.issues, hasLength(3));
      },
    );

    test('a wrongly typed field falls back for that field only', () async {
      storage[HomeLayoutPreferencesStore.key] = jsonEncode({
        'version': 1,
        'order': 'headlines',
        'hidden': ['headlines'],
      });
      final snapshot = await store.load();
      expect(snapshot.layout.order, HomeLayout.defaultOrder);
      expect(snapshot.layout.hidden, {HomeSectionId.headlines});
      expect(snapshot.issues, ['order: not a list']);
    });

    test('loading never writes', () async {
      var writes = 0;
      final readOnly = HomeLayoutPreferencesStore.forTesting(
        getString: (key) async => '{"version":9}',
        setString: (key, value) async => writes++,
      );
      await readOnly.load();
      expect(writes, 0);
    });
  });
}
