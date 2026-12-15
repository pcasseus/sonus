import '../transitions/playback_handoff.dart';
import '../transitions/playback_transition_planner.dart';
import '../transitions/playback_transition_settings.dart';
import '../transitions/transition_plan.dart';

/// Sonus 1.7 F4-2, F4-3 and F5: a player that can play windows and
/// overlapping transitions. Only the native mix player is one; with
/// just_audio these settings are not offered and nothing changes.
abstract interface class PlaybackTransitions {
  /// Where windows and plans come from (the planners, once merged).
  void attachTransitionPlanner(PlaybackTransitionPlanner planner);

  /// The queue's recording durations by index, as the engine knows them,
  /// for the engine's own plan checks (R-13, §7.2).
  void attachQueueDurations(Duration? Function(int index) durationAt);

  /// The listener's settings. A change applies from the next transition:
  /// an overlap that has started keeps its plan (D3 R-14).
  Future<void> setTransitionSettings(PlaybackTransitionSettings settings);

  /// Whether listening accounting records ending kinds (any setting on).
  bool get transitionAccounting;

  /// The window the entry at [index] plays with, or null for the whole
  /// file.
  PlaybackWindow? windowAt(int index);

  /// The handoff that moved the player to the entry at [index], once: the
  /// engine takes it when it reports that change of entry.
  PlaybackHandoff? takeHandoff(int index);
}
