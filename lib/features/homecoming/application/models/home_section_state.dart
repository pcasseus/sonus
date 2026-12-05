import 'package:flutter/foundation.dart';

/// Where one Home section is.
enum HomeSectionPhase {
  /// The first read has not finished.
  loading,

  /// There is something to show.
  ready,

  /// Read successfully, with nothing to show yet.
  empty,

  /// The section's source does not exist here (for example no shared
  /// Moments source). Nothing is invented in its place.
  unavailable,

  /// The read failed and nothing earlier is kept.
  failed,
}

/// One section's state. Each section loads on its own, so one failing or
/// slow source never blanks the others.
@immutable
class HomeSectionState<T> {
  const HomeSectionState._(this.phase, this.value, {this.refreshing = false});

  const HomeSectionState.loading() : this._(HomeSectionPhase.loading, null);

  const HomeSectionState.ready(T value) : this._(HomeSectionPhase.ready, value);

  const HomeSectionState.empty([T? value])
    : this._(HomeSectionPhase.empty, value);

  const HomeSectionState.unavailable()
    : this._(HomeSectionPhase.unavailable, null);

  const HomeSectionState.failed() : this._(HomeSectionPhase.failed, null);

  final HomeSectionPhase phase;

  /// Present when [phase] is [HomeSectionPhase.ready] (and possibly
  /// [HomeSectionPhase.empty], for its labels).
  final T? value;

  /// A reload is running while this state stays on screen, so a refresh
  /// never flashes a placeholder.
  final bool refreshing;

  bool get isReady => phase == HomeSectionPhase.ready;
  bool get isLoading => phase == HomeSectionPhase.loading;
  bool get isEmpty => phase == HomeSectionPhase.empty;
  bool get isUnavailable => phase == HomeSectionPhase.unavailable;
  bool get hasFailed => phase == HomeSectionPhase.failed;

  HomeSectionState<T> asRefreshing() =>
      HomeSectionState._(phase, value, refreshing: true);

  @override
  bool operator ==(Object other) =>
      other is HomeSectionState<T> &&
      other.phase == phase &&
      other.value == value &&
      other.refreshing == refreshing;

  @override
  int get hashCode => Object.hash(phase, value, refreshing);

  @override
  String toString() =>
      'HomeSectionState<$T>(${phase.name}'
      '${refreshing ? ', refreshing' : ''})';
}
