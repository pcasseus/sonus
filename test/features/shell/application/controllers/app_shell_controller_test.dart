import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';
import 'package:sonus_next/features/shell/presentation/widgets/sonus_dock.dart';

void main() {
  group('AppShellController', () {
    test('starts on home by default', () {
      final controller = AppShellController();

      expect(controller.currentDestination, AppDestination.home);
      expect(controller.currentIndex, 0);
    });

    test('can start on another destination', () {
      final controller = AppShellController(
        initialDestination: AppDestination.library,
      );

      expect(controller.currentDestination, AppDestination.library);
      expect(controller.currentIndex, 2, reason: 'third in the dock');
    });

    test('a restored destination that is not a page (Settings, which left '
        'the dock in 1.7, N1) starts on Home instead', () {
      for (final pages in [
        AppDestination.primary,
        SonusDockSeven.destinations,
      ]) {
        final controller = AppShellController(
          initialDestination: AppDestination.settings,
          pages: pages,
        );
        addTearDown(controller.dispose);

        expect(controller.currentDestination, AppDestination.home);
        expect(controller.currentIndex, 0);
      }
    });

    test('selectDestination changes the active destination', () {
      final controller = AppShellController();

      controller.selectDestination(AppDestination.insights);

      expect(controller.currentDestination, AppDestination.insights);
      expect(controller.currentIndex, 3);
    });

    test('a destination More opens never becomes current (B4)', () {
      final controller = AppShellController();
      var notificationCount = 0;
      controller.addListener(() => notificationCount++);

      for (final destination in AppDestination.secondary) {
        controller.selectDestination(destination);
      }

      expect(controller.currentDestination, AppDestination.home);
      expect(notificationCount, 0);
    });

    test('the primary destinations are the dock, in order (B4, NV-02)', () {
      expect(AppDestination.primary, [
        AppDestination.home,
        AppDestination.hot100,
        AppDestination.library,
        AppDestination.insights,
      ]);
      expect(AppDestination.secondary, [
        AppDestination.tracks,
        AppDestination.playlists,
        AppDestination.settings,
      ]);
      expect(
        {...AppDestination.primary, ...AppDestination.secondary},
        AppDestination.values.toSet(),
        reason: 'every destination stays reachable',
      );
    });

    test('selectIndex changes the active destination', () {
      final controller = AppShellController();

      controller.selectIndex(2);

      expect(controller.currentDestination, AppDestination.library);
      expect(controller.currentIndex, 2);
    });

    test('requestDestination goes through the attached shell', () {
      final controller = AppShellController();
      final requested = <AppDestination>[];
      void navigate(AppDestination destination) => requested.add(destination);
      controller.attachNavigator(navigate);

      controller.requestDestination(AppDestination.settings);

      expect(requested, [AppDestination.settings]);
      controller.detachNavigator(navigate);
      controller.requestDestination(AppDestination.library);
      expect(controller.currentDestination, AppDestination.library);
    });

    test('notifies listeners when the destination changes', () {
      final controller = AppShellController();
      var notificationCount = 0;

      controller.addListener(() {
        notificationCount++;
      });

      controller.selectDestination(AppDestination.hot100);

      expect(notificationCount, 1);
    });

    test('does not notify when selecting the current destination', () {
      final controller = AppShellController();
      var notificationCount = 0;

      controller.addListener(() {
        notificationCount++;
      });

      controller.selectDestination(AppDestination.home);

      expect(notificationCount, 0);
    });

    test('rejects an index below the destination range', () {
      final controller = AppShellController();

      expect(() => controller.selectIndex(-1), throwsRangeError);
    });

    test('rejects an index above the destination range', () {
      final controller = AppShellController();

      expect(
        () => controller.selectIndex(AppDestination.primary.length),
        throwsRangeError,
      );
    });
  });
}
