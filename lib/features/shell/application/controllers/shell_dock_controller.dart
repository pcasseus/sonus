import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../domain/models/app_destination.dart';

/// What the shell gives the floating dock's navigation row (App Update 1.5
/// Expression, B4, NV-01).
@immutable
class ShellDockNavigation {
  const ShellDockNavigation({
    required this.selected,
    required this.onSelect,
    required this.onMore,
    this.covered,
    this.autoHide = true,
    this.onSearch,
    this.tray,
    this.sevenLayout,
    this.backdrop,
  });

  /// The colour of the area around the floating dock while the shell is on
  /// screen, or null for the page background (EXPR-1.5-REFINEMENT): the
  /// Library's atmosphere ends in its own colour, and the area below it
  /// continues it, so there is no band above the dock. The dock surface
  /// itself keeps its look. Pushed pages fold back to the page background
  /// with [covered].
  final ValueListenable<Color?>? backdrop;

  /// The seven-destination candidates (EXPR-1.5-ACCEPTANCE-CLOSURE
  /// navigation amendment): how the dock arranges all seven destinations,
  /// with no More. Null keeps the four primary destinations and More.
  final SonusSevenDockLayout? sevenLayout;

  /// Option B (EXPR-1.5-ACCEPTANCE), the expanded dock: the entries of the
  /// second row More has unfolded inside the dock. Null while it is folded
  /// (and always in the other options).
  final List<ShellDockTrayItem>? tray;

  /// Option A (EXPR-1.5-FINAL-POLISH): Search as its own dock entry,
  /// before More. Null keeps Search out of the dock.
  final VoidCallback? onSearch;

  /// The current primary destination.
  final AppDestination selected;

  /// A dock tap on a primary destination.
  final ValueChanged<AppDestination> onSelect;

  /// A tap on More.
  final VoidCallback onMore;

  /// How far a pushed route covers the shell (the shell route's secondary
  /// animation): the navigation row folds away in step with it, so pushed
  /// pages (Tracks, profiles, Studios, Settings) show only the mini-player
  /// and their own back control.
  final Animation<double>? covered;

  /// Whether scrolling may tuck the row away on the current destination.
  /// Off on the Library, whose roster sizes itself from the height left
  /// (NV-05).
  final bool autoHide;
}

/// How a dock with all seven destinations and no More arranges them
/// (EXPR-1.5-ACCEPTANCE-CLOSURE navigation amendment candidates).
enum SonusSevenDockLayout {
  /// A: one row, icon first; only the current destination labelled when
  /// the labels do not all fit.
  selectedLabel,

  /// B: one row, every label shown; it scrolls sideways when they do not
  /// fit.
  scroll,

  /// C: two rows, every label shown.
  twoTier,

  /// The default (EXPR-1.5-REFINEMENT): one compact row with every
  /// destination labelled while all seven labels fit whole at the user's
  /// text size; otherwise the refined selected-label row (equal slots, only
  /// the current destination labelled). The choice depends only on the
  /// row's width and the text size.
  compactLabels,
}

/// One entry of the expanded dock's second row.
@immutable
class ShellDockTrayItem {
  const ShellDockTrayItem({
    required this.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String key;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// The floating dock's state, shared by the playback host (which draws the
/// dock below every route) and the shell (which owns the navigation).
///
/// The mini-player never depends on this: it shows whenever something is
/// queued, whether or not the navigation row is tucked (NV-03).
class ShellDockController extends ChangeNotifier {
  ShellDockNavigation? _navigation;
  Object? _owner;
  bool _tucked = false;
  bool _disposed = false;

  /// The navigation row's content, or null when no shell is attached.
  ShellDockNavigation? get navigation => _navigation;

  /// Whether scrolling has tucked the navigation row away. Always false
  /// while the current destination does not allow it.
  bool get tucked => _tucked && (_navigation?.autoHide ?? false);

  /// From the shell: shows [navigation] in the dock. [owner] identifies the
  /// shell for [detach].
  void attach(ShellDockNavigation navigation, {required Object owner}) {
    if (_disposed) return;
    final changed =
        !identical(_owner, owner) ||
        _navigation?.selected != navigation.selected ||
        _navigation?.autoHide != navigation.autoHide ||
        _navigation?.covered != navigation.covered ||
        _navigation?.sevenLayout != navigation.sevenLayout ||
        (_navigation?.tray == null) != (navigation.tray == null);
    _owner = owner;
    _navigation = navigation;
    if (changed) _notify();
  }

  /// From the shell, when it goes away.
  void detach(Object owner) {
    if (_disposed || !identical(_owner, owner)) return;
    _owner = null;
    _navigation = null;
    _tucked = false;
    _notify();
  }

  /// Scrolling forward through content: tuck the navigation row away.
  void tuck() => _setTucked(true);

  /// Scrolling back, reaching the end, or changing destination: bring the
  /// navigation row back.
  void reveal() => _setTucked(false);

  void _setTucked(bool value) {
    if (_disposed || _tucked == value) return;
    _tucked = value;
    _notify();
  }

  bool _notifyScheduled = false;

  /// The shell attaches while it builds, and scroll notifications can come
  /// during layout; the dock is drawn by an ancestor (the playback host),
  /// so a change made mid-frame is announced once the frame is done.
  void _notify() {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase != SchedulerPhase.persistentCallbacks &&
        phase != SchedulerPhase.midFrameMicrotasks) {
      notifyListeners();
      return;
    }
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
