// Phase 4 (NAV-HOMECOMING-1): shell navigation requests and the Home
// coordination notifiers.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/shell/application/controllers/app_shell_controller.dart';
import 'package:sonus_next/features/shell/application/controllers/shell_home_coordination.dart';
import 'package:sonus_next/features/shell/domain/models/app_destination.dart';

void main() {
  group('AppShellController.requestDestination', () {
    test('without a shell attached it only changes the destination', () {
      final controller = AppShellController();
      addTearDown(controller.dispose);
      expect(controller.canNavigate, isFalse);
      controller.requestDestination(AppDestination.hot100);
      expect(controller.currentDestination, AppDestination.hot100);
    });

    test('with a shell attached the shell carries it out', () {
      final controller = AppShellController();
      addTearDown(controller.dispose);
      final requested = <AppDestination>[];
      void navigate(AppDestination destination) => requested.add(destination);
      controller.attachNavigator(navigate);
      expect(controller.canNavigate, isTrue);
      controller.requestDestination(AppDestination.hot100);
      expect(requested, [AppDestination.hot100]);
      expect(
        controller.currentDestination,
        AppDestination.home,
        reason: 'the shell selects it as it moves',
      );

      controller.detachNavigator((_) {});
      expect(controller.canNavigate, isTrue, reason: 'not the attached one');
      controller.detachNavigator(navigate);
      expect(controller.canNavigate, isFalse);
    });
  });

  group('ShellHeaderCollapse', () {
    test('clamps, ignores NaN and notifies only on change', () {
      final collapse = ShellHeaderCollapse();
      addTearDown(collapse.dispose);
      var notified = 0;
      collapse.addListener(() => notified++);
      collapse.request(0.4);
      collapse.request(0.4);
      expect(collapse.requested, 0.4);
      collapse.request(3);
      expect(collapse.requested, 1);
      collapse.request(-2);
      expect(collapse.requested, 0);
      collapse.request(double.nan);
      expect(collapse.requested, 0);
      expect(notified, 3);
    });

    test('release expands only for the page that asked last', () {
      final collapse = ShellHeaderCollapse();
      addTearDown(collapse.dispose);
      final first = Object();
      final second = Object();
      collapse.request(1, owner: first);
      collapse.request(0.5, owner: second);
      collapse.release(first);
      expect(collapse.requested, 0.5);
      collapse.release(second);
      expect(collapse.requested, 0);
    });

    test('records what the shell applied without notifying', () {
      final collapse = ShellHeaderCollapse();
      addTearDown(collapse.dispose);
      var notified = 0;
      collapse.addListener(() => notified++);
      collapse.recordApplied(fraction: 0.5, extent: 56);
      expect(collapse.applied, 0.5);
      expect(collapse.extent, 56);
      expect(collapse.appliedExtent, 28);
      expect(notified, 0);
    });

    test('ignores requests once disposed', () {
      final collapse = ShellHeaderCollapse()..dispose();
      collapse.request(1);
      collapse.release(Object());
      expect(collapse.requested, 0);
    });
  });

  group('ShellTransition', () {
    test('settled only within a thousandth of a page; notifies on change', () {
      final transition = ShellTransition();
      addTearDown(transition.dispose);
      var notified = 0;
      transition.addListener(() => notified++);
      expect(transition.settled, isTrue);
      transition.update(0.0005);
      expect(transition.settled, isTrue);
      transition.update(0.3);
      expect(transition.settled, isFalse);
      transition.update(0.7);
      expect(transition.settled, isFalse);
      transition.update(1);
      expect(transition.settled, isTrue);
      transition.update(0.9995);
      expect(transition.settled, isTrue);
      expect(notified, 2);
    });
  });
}
