import '../services/chart_ranking_engine.dart';

/// The play at which a song's stream total first reached [threshold]
/// (App Update 1.5 Expression, acceptance items 30 to 32).
class StreamThresholdReach {
  const StreamThresholdReach({
    required this.songId,
    required this.threshold,
    required this.playId,
    required this.reachedAt,
    required this.firstPlayAt,
  });

  final String songId;
  final int threshold;

  /// The qualified play that reached it: never a correction.
  final String playId;

  /// That play's own instant (its `qualifiedAt`).
  final DateTime reachedAt;

  /// The song's first qualified play.
  final DateTime firstPlayAt;

  /// How long the song took from its first qualified play.
  Duration get elapsed => reachedAt.difference(firstPlayAt);
}

/// When each song first reached each threshold, counted as the lifetime
/// Sonus 100 and song stream milestones count it (AllTimeHistoryReplay):
/// chart count corrections (B7) change the total at their own instant, and
/// a play reaches a threshold only when it brings the total past its
/// highest yet.
///
/// So a correction never reaches a threshold itself, a total lowered by
/// one never un-reaches it, and a total brought back up never reaches it
/// a second time. Corrections apply only from their own instant, so a
/// threshold reached before one keeps its play.
abstract final class StreamThresholdReaches {
  /// Every song's reaches, by song id and then threshold. [events] are the
  /// song chart's events: qualified plays and count corrections.
  static Map<String, Map<int, StreamThresholdReach>> of({
    required Iterable<ChartRankingEvent> events,
    required Iterable<int> thresholds,
  }) {
    final ordered = events.toList(growable: false)
      ..sort(ChartRankingEvent.chronological);
    final wanted = thresholds.toSet().toList()..sort();
    final states = <String, _Count>{};
    final reaches = <String, Map<int, StreamThresholdReach>>{};

    for (final event in ordered) {
      final state = states.putIfAbsent(event.entityId, _Count.new);
      final at = event.qualifiedAt.toUtc();
      if (event.isCorrection) {
        final next = state.count + event.countDelta;
        state.count = next < 0 ? 0 : next;
        continue;
      }
      state.firstPlayAt ??= at;
      state.count += 1;
      if (state.count <= state.highest) continue;
      state.highest = state.count;
      final reached = reaches.putIfAbsent(event.entityId, () => {});
      for (final threshold in wanted) {
        if (threshold > state.count) break;
        reached.putIfAbsent(
          threshold,
          () => StreamThresholdReach(
            songId: event.entityId,
            threshold: threshold,
            playId: event.sourceEventId ?? '${event.entityId}@$at',
            reachedAt: at,
            firstPlayAt: state.firstPlayAt!,
          ),
        );
      }
    }
    return reaches;
  }
}

class _Count {
  int count = 0;
  int highest = 0;
  DateTime? firstPlayAt;
}
