import 'package:flutter/foundation.dart';

import '../../domain/models/app_destination.dart';

class AppShellController extends ChangeNotifier {
  AppShellController({AppDestination initialDestination = AppDestination.home})
    : _currentDestination = initialDestination;

  AppDestination _currentDestination;

  AppDestination get currentDestination => _currentDestination;

  int get currentIndex => _currentDestination.index;

  void selectDestination(AppDestination destination) {
    if (_currentDestination == destination) {
      return;
    }

    _currentDestination = destination;
    notifyListeners();
  }

  void selectIndex(int index) {
    if (index < 0 || index >= AppDestination.values.length) {
      throw RangeError.range(
        index,
        0,
        AppDestination.values.length - 1,
        'index',
      );
    }

    selectDestination(AppDestination.values[index]);
  }

  // App Update 1.4 Phase 4 (NAV-HOMECOMING-1): a page may ask the shell to
  // show another destination. The shell attaches its own navigation, which
  // moves the tab bar, the pages and the current destination together.
  void Function(AppDestination destination)? _navigator;

  /// Whether a shell is attached to carry out [requestDestination].
  bool get canNavigate => _navigator != null;

  void attachNavigator(void Function(AppDestination destination) navigate) {
    _navigator = navigate;
  }

  void detachNavigator(void Function(AppDestination destination) navigate) {
    if (_navigator == navigate) _navigator = null;
  }

  /// Shows [destination] through the attached shell, as a tab tap does;
  /// without one, only the current destination changes.
  void requestDestination(AppDestination destination) {
    final navigate = _navigator;
    if (navigate != null) {
      navigate(destination);
    } else {
      selectDestination(destination);
    }
  }
}
