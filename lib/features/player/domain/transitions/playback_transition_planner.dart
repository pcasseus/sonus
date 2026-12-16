import 'playback_transition_settings.dart';
import 'transition_plan.dart';

/// A song as the engine knows it when it asks for a window or a plan.
class TransitionSong {
  const TransitionSong({
    required this.songId,
    this.duration,
    this.source,
    this.entry,
    this.gainDb,
  });

  final String songId;

  /// The recording's duration when the engine already knows it.
  final Duration? duration;

  /// The file the engine plays (a path or `content://` URI), when known.
  final String? source;

  /// The queue entry the engine plays it as. Two songs with the same entry
  /// are one entry repeating (a one-song Repeat All queue).
  final int? entry;

  /// The loudness-levelling gain the engine applies to this song (0 when
  /// levelling is off), or null while it is still being looked up. Fusion
  /// predicts heard levels with it.
  final double? gainDb;

  @override
  bool operator ==(Object other) =>
      other is TransitionSong &&
      other.songId == songId &&
      other.duration == duration &&
      other.source == source &&
      other.entry == entry &&
      other.gainDb == gainDb;

  @override
  int get hashCode => Object.hash(songId, duration, source, entry, gainDb);
}

/// Sonus 1.7: the seam where the planners plug into the native engine
/// (S-A6 `SilenceWindowPolicy`, F4-2 `CrossfadePlanner`, F5
/// `FusionPlanner`; built separately). The engine asks only while a
/// setting is on; with every setting off it asks nothing and plays exactly
/// as before (D3 R-12).
///
/// Contract for implementations:
/// - Only [TransitionPlan]s that respect D3 and the owner's limits: one
///   credited song at a time (C inside the overlap), never more than a third
///   of either song overlapped and nothing overlapped for a song shorter
///   than 30 s (R-13), dropped content within [fusionDropCeiling] for Fusion
///   and none for crossfade (§7.2), continuous albums gapless.
/// - Answer quickly from cached analysis; never wait for analysis to run.
///   Unknown means the full file and no overlap.
/// - Never throw for an ordinary song; the engine treats an error as "no
///   window, no plan".
abstract interface class PlaybackTransitionPlanner {
  /// The window [song] is played with. [PlaybackWindow.full] when silence
  /// handling is off, or the song is not eligible or protected.
  Future<PlaybackWindow> windowFor(
    TransitionSong song,
    PlaybackTransitionSettings settings,
  );

  /// The transition from [outgoing] to [incoming], adjacent in the actual
  /// play order (shuffle included), or null for plain gapless playback.
  Future<TransitionPlan?> planFor({
    required TransitionSong outgoing,
    required PlaybackWindow outgoingWindow,
    required TransitionSong incoming,
    required PlaybackWindow incomingWindow,
    required PlaybackTransitionSettings settings,
  });
}

/// The planner until the real planners are merged: full files, no plans.
/// The engine then plays exactly as it does with every setting off.
class NoTransitionPlanner implements PlaybackTransitionPlanner {
  const NoTransitionPlanner();

  @override
  Future<PlaybackWindow> windowFor(
    TransitionSong song,
    PlaybackTransitionSettings settings,
  ) async => const PlaybackWindow.full();

  @override
  Future<TransitionPlan?> planFor({
    required TransitionSong outgoing,
    required PlaybackWindow outgoingWindow,
    required TransitionSong incoming,
    required PlaybackWindow incomingWindow,
    required PlaybackTransitionSettings settings,
  }) async => null;
}

/// The engine's own check of a plan before it is executed: a plan that
/// breaks D3 or the owner's limits is never played; the songs then follow
/// each other gaplessly. Planners are expected to pass every check; this
/// only stops a faulty or stale plan from reaching the listener.
abstract final class TransitionPlanGuard {
  /// Overlap is never planned for a song shorter than this (R-13).
  static const Duration shortSong = Duration(seconds: 30);

  /// Why [plan] cannot be executed, or null when it can.
  static String? rejection(
    TransitionPlan plan, {
    required PlaybackTransitionSettings settings,
    Duration? outgoingDuration,
    Duration? incomingDuration,
  }) {
    if (plan.outgoingFadeStart < Duration.zero ||
        plan.incomingEntry < Duration.zero ||
        plan.crossoverOffset < Duration.zero ||
        plan.droppedContent < Duration.zero) {
      return 'negative time';
    }
    if (plan.outgoingExit < plan.outgoingFadeStart) return 'exit before fade';
    final overlapping =
        plan.kind == TransitionKind.fade || plan.kind == TransitionKind.blend;
    if (overlapping != plan.overlaps) return 'kind and overlap disagree';
    if (!plan.overlaps) {
      return plan.crossoverOffset == Duration.zero ? null : 'C without overlap';
    }
    if (plan.crossoverOffset > plan.overlap) return 'C outside the overlap';
    // A plan made under other settings is stale (R-14 applies only once
    // the overlap has started).
    if (settings.origin != plan.origin) return 'origin not enabled';
    for (final duration in [outgoingDuration, incomingDuration]) {
      if (duration == null || duration <= Duration.zero) continue;
      if (duration < shortSong) return 'short song overlapped';
      if (plan.overlap * 3 > duration) return 'overlap above a third';
    }
    switch (plan.origin) {
      case TransitionOrigin.crossfade:
        if (plan.droppedContent > Duration.zero) return 'crossfade drops';
      case TransitionOrigin.fusion:
        final ceiling = fusionDropCeiling(
          settings.fusionPersonality,
          outgoingDuration,
        );
        if (plan.droppedContent > ceiling) return 'drop above the ceiling';
    }
    return null;
  }
}
