import '../services/chart_ranking_engine.dart';
import '../services/stream_milestone_cadence.dart';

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
  ///
  /// The thresholds are the listed [thresholds], or with [isThreshold]
  /// instead every total it accepts, without an upper limit (the
  /// open-ended cadence, see [atMilestones]).
  static Map<String, Map<int, StreamThresholdReach>> of({
    required Iterable<ChartRankingEvent> events,
    Iterable<int>? thresholds,
    bool Function(int total)? isThreshold,
  }) {
    assert(
      (thresholds == null) != (isThreshold == null),
      'Give either thresholds or isThreshold.',
    );
    final listed = thresholds?.toSet();
    final wanted = isThreshold ?? (int total) => listed!.contains(total);
    final ordered = events.toList(growable: false)
      ..sort(ChartRankingEvent.chronological);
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
      // Every total above the highest yet, up to this play's, is reached
      // here: one at a time for a play, several after a correction raised
      // the total (each still timed to this real play).
      final from = state.highest + 1;
      state.highest = state.count;
      for (var total = from; total <= state.count; total++) {
        if (!wanted(total)) continue;
        reaches
            .putIfAbsent(event.entityId, () => {})
            .putIfAbsent(
              total,
              () => StreamThresholdReach(
                songId: event.entityId,
                threshold: total,
                playId: event.sourceEventId ?? '${event.entityId}@$at',
                reachedAt: at,
                firstPlayAt: state.firstPlayAt!,
              ),
            );
      }
    }
    return reaches;
  }

  /// Every song's reaches of the open-ended song cadence (25, 50, 100,
  /// 150, 200, 250, … every 50, without end; EXPR-1.5-ACCEPTANCE-CLOSURE
  /// item 12), as album-edition milestones and artist records count them.
  static Map<String, Map<int, StreamThresholdReach>> atMilestones(
    Iterable<ChartRankingEvent> events,
  ) => of(
    events: events,
    isThreshold: StreamMilestoneCadence.isOpenEndedSongMilestone,
  );
}

class _Count {
  int count = 0;
  int highest = 0;
  DateTime? firstPlayAt;
}
