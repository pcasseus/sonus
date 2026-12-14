import 'package:flutter/foundation.dart';

import '../../domain/models/app_destination.dart';

/// The shell's current primary destination.
///
/// App Update 1.5 Expression, B4: only the four primary destinations
/// (Home, Sonus 100, Library, Insights) can be current; Tracks, Playlists
/// and Settings open as pushed pages and leave it unchanged.
///
/// The dock candidates without More (EXPR-1.5-ACCEPTANCE-CLOSURE
/// navigation amendment) pass every dock destination as [pages]: each is
/// then a page of the shell and can be current.
///
/// App Update 1.7 (N1, D1): Settings is never a page of the shell; it opens
/// as a pushed page from the header. A requested [initialDestination] that
/// is not one of [pages] (such as a remembered `settings` from before 1.7)
/// starts on the first page, Home, instead.
class AppShellController extends ChangeNotifier {
  AppShellController({
    AppDestination initialDestination = AppDestination.home,
    this.pages = AppDestination.primary,
  }) : assert(pages.isNotEmpty),
       _currentDestination = pages.contains(initialDestination)
           ? initialDestination
           : pages.first;

  /// The destinations that are pages of the shell, in page order.
  final List<AppDestination> pages;

  AppDestination _currentDestination;

  AppDestination get currentDestination => _currentDestination;

  /// The current destination's position among the primary destinations,
  /// which is its page in the shell.
  int get currentIndex => pages.indexOf(_currentDestination);

  /// Makes [destination] current. A destination More opens is not a page
  /// of the shell, so it never becomes current.
  void selectDestination(AppDestination destination) {
    if (!pages.contains(destination) || _currentDestination == destination) {
      return;
    }

    _currentDestination = destination;
    notifyListeners();
  }

  /// Makes the primary destination at [index] current.
  void selectIndex(int index) {
    if (index < 0 || index >= pages.length) {
      throw RangeError.range(index, 0, pages.length - 1, 'index');
    }

    selectDestination(pages[index]);
  }

  // App Update 1.4 Phase 4 (NAV-HOMECOMING-1): a page may ask the shell to
  // show another destination. The shell attaches its own navigation, which
  // moves the dock, the pages and the current destination together (and
  // pushes a destination More opens).
  void Function(AppDestination destination)? _navigator;

  /// Whether a shell is attached to carry out [requestDestination].
  bool get canNavigate => _navigator != null;

  void attachNavigator(void Function(AppDestination destination) navigate) {
    _navigator = navigate;
  }

  void detachNavigator(void Function(AppDestination destination) navigate) {
    if (_navigator == navigate) _navigator = null;
  }

  /// Shows [destination] through the attached shell, as a dock tap does;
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
