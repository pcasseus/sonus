import 'package:flutter/foundation.dart';

/// App Update 1.4 Phase 4 (NAV-HOMECOMING-1): the Home-only collapsing
/// title-and-actions row.
///
/// The Living Magazine reports how far its title row should collapse (0
/// expanded, 1 collapsed) from its own scroll position. The shell scales it
/// by how much of Home is on screen, so other destinations always have the
/// full header and a tab gesture between Home and its neighbour blends the
/// two. The original Home never reports, so its header never moves. The tab
/// bar never collapses.
class ShellHeaderCollapse extends ChangeNotifier {
  double _requested = 0;
  double _applied = 0;
  double _extent = 0;

  /// What Home asked for, 0–1.
  double get requested => _requested;

  /// How far the title row is collapsed in the frame being built, 0–1
  /// (written by the shell as it builds the header).
  double get applied => _applied;

  /// The full height of the collapsible title row, in logical pixels.
  double get extent => _extent;

  /// Logical pixels the page's viewport grew by in the frame being built.
  double get appliedExtent => _applied * _extent;

  Object? _owner;
  bool _disposed = false;

  /// From Home: collapse the title row by [fraction] (clamped to 0–1).
  /// [owner] identifies the page asking, for [release].
  void request(double fraction, {Object? owner}) {
    if (_disposed) return;
    _owner = owner;
    final next = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    if (next == _requested) return;
    _requested = next;
    notifyListeners();
  }

  /// From Home, when the page that asked goes away: expand again, unless
  /// another page has asked since.
  void release(Object owner) {
    if (_disposed || !identical(_owner, owner)) return;
    request(0);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// From the shell, while building the header: what it applied and the
  /// row's full height. Never notifies.
  void recordApplied({required double fraction, required double extent}) {
    _applied = fraction;
    _extent = extent;
  }
}

/// App Update 1.4 Phase 4 (NAV-HOMECOMING-1): whether the shell's pages are
/// settled on one destination, or moving between two (a swipe or a tab
/// slide). The magazine cover only turns while settled on Home.
class ShellTransition extends ChangeNotifier {
  /// A page offset closer than this to a whole page counts as settled
  /// (well under one logical pixel on a phone).
  static const double tolerance = 0.001;

  bool _settled = true;

  bool get settled => _settled;

  /// From the shell: the pages' current position, in pages.
  void update(double page) {
    final settled = (page - page.roundToDouble()).abs() < tolerance;
    if (settled == _settled) return;
    _settled = settled;
    notifyListeners();
  }
}
