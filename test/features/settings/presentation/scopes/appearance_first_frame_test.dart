// App Update 1.5 B2 closure: the app's first themed frame is already the
// right theme. main() preloads the AppearanceController and hands it to
// SonusApp; the scope then uses it as it is. Fresh installs, existing
// installations and restarts.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_catalog.dart';
import 'package:sonus_next/core/design/sonus_theme_id.dart';
import 'package:sonus_next/core/design/sonus_tokens.dart';
import 'package:sonus_next/features/settings/application/controllers/appearance_controller.dart';
import 'package:sonus_next/features/settings/data/appearance_install_marker.dart';
import 'package:sonus_next/features/settings/data/appearance_preferences_store.dart';
import 'package:sonus_next/features/settings/domain/models/appearance_preferences.dart';
import 'package:sonus_next/features/settings/presentation/scopes/appearance_scope.dart';

Color _background(SonusThemeId id) => SonusThemeCatalog.of(id).palette.background;

AppearancePreferencesStore _store(Map<String, String> storage) =>
    AppearancePreferencesStore.forTesting(
      getString: (key) async => storage[key],
      setString: (key, value) async => storage[key] = value,
    );

/// The marker a launch's classifier writes.
void _marker(Map<String, String> storage, AppearanceInstallKind kind) {
  storage[AppearanceInstallClassifier.markerKey] = AppearanceInstallMarker(
    kind: kind,
    reason: kind == AppearanceInstallKind.fresh
        ? AppearanceInstallReason.noEarlierData
        : AppearanceInstallReason.database,
    decidedAt: DateTime.utc(2026, 12, 8),
  ).encode();
}

void main() {
  /// Every background the app was built with, frame by frame, and the
  /// theme animation durations.
  final backgrounds = <Color>[];
  final durations = <Duration>[];

  setUp(() {
    backgrounds.clear();
    durations.clear();
  });

  Widget app(AppearanceController? controller) {
    final builder = SonusThemedAppBuilder(
      builder: (context, theme, duration) {
        backgrounds.add(theme.extension<SonusColors>()!.background);
        durations.add(duration);
        return MaterialApp(
          theme: theme,
          themeAnimationDuration: duration,
          home: const Scaffold(body: Text('content')),
        );
      },
    );
    return AppearanceScope(controller: controller, child: builder);
  }

  /// One launch as main() does it: preload, then the first frame.
  Future<AppearanceController> launch(
    WidgetTester tester,
    Map<String, String> storage,
  ) async {
    final controller = await tester.runAsync(
      () => AppearanceController.preload(store: _store(storage)),
    );
    addTearDown(controller!.dispose);
    await tester.pumpWidget(app(controller));
    await tester.pump();
    return controller;
  }

  testWidgets('a fresh installation opens directly in Sonus Signal',
      (tester) async {
    final storage = <String, String>{};
    _marker(storage, AppearanceInstallKind.fresh);

    final controller = await launch(tester, storage);

    expect(controller.isLoaded, isTrue);
    expect(backgrounds.first, _background(SonusThemeId.sonusSignal));
    expect(backgrounds.toSet(), {_background(SonusThemeId.sonusSignal)},
        reason: 'no other theme is ever built: no flash');
    expect(durations.first, Duration.zero);
  });

  testWidgets('an existing installation on the default opens in Concrete & '
      'Spray', (tester) async {
    final storage = <String, String>{};
    _marker(storage, AppearanceInstallKind.existing);

    await launch(tester, storage);

    expect(backgrounds.toSet(), {_background(SonusThemeId.concreteSpray)});
  });

  testWidgets('an existing installation opens directly in its chosen theme',
      (tester) async {
    for (final chosen in [SonusThemeId.haze2017, SonusThemeId.monochrome]) {
      // A new process each time: a new widget tree.
      await tester.pumpWidget(const SizedBox());
      backgrounds.clear();
      final storage = <String, String>{};
      _marker(storage, AppearanceInstallKind.existing);
      await tester.runAsync(
        () => _store(storage).savePreferences(
          AppearancePreferences(theme: chosen),
        ),
      );

      await launch(tester, storage);

      expect(backgrounds.toSet(), {_background(chosen)},
          reason: chosen.storageKey);
    }
  });

  testWidgets('a restart opens in the theme chosen in the last session',
      (tester) async {
    final storage = <String, String>{};
    _marker(storage, AppearanceInstallKind.fresh);
    final first = await launch(tester, storage);
    await tester.runAsync(() => first.selectTheme(SonusThemeId.kickflip));

    // The next process: a new widget tree and a new controller.
    await tester.pumpWidget(const SizedBox());
    backgrounds.clear();
    await launch(tester, storage);

    expect(backgrounds.toSet(), {_background(SonusThemeId.kickflip)});
  });

  testWidgets('without the preload a fresh installation would show the '
      'default first (the flash this fixes)', (tester) async {
    final storage = <String, String>{};
    _marker(storage, AppearanceInstallKind.fresh);
    final controller = AppearanceController(store: _store(storage));
    addTearDown(controller.dispose);

    await tester.pumpWidget(app(controller));
    expect(backgrounds.first, _background(SonusThemeId.concreteSpray));

    await tester.runAsync(controller.load);
    await tester.pump();
    expect(backgrounds.last, _background(SonusThemeId.sonusSignal));
  });

  test('a slow device is not held up: preload returns unloaded and the '
      'theme follows when loading finishes', () async {
    final storage = <String, String>{};
    _marker(storage, AppearanceInstallKind.fresh);
    final gate = Completer<void>();
    final store = AppearancePreferencesStore.forTesting(
      getString: (key) async {
        await gate.future;
        return storage[key];
      },
      setString: (key, value) async => storage[key] = value,
    );

    final controller = await AppearanceController.preload(
      store: store,
      timeout: const Duration(milliseconds: 20),
    );
    addTearDown(controller.dispose);

    expect(controller.isLoaded, isFalse);
    expect(controller.spec.themeId, SonusThemeId.concreteSpray);

    gate.complete();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(controller.isLoaded, isTrue);
    expect(controller.spec.themeId, SonusThemeId.sonusSignal);
  });
}
