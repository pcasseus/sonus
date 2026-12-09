/// Which stream totals are worth a milestone story, by the instant of the
/// play that reached them (App Update 1.5 Expression, acceptance item 29).
///
/// A total reached by a play before [openEndedFromUtc] (or with no start
/// recorded) is a milestone only when it is one of the [earlier] totals:
/// stories already told, and totals that were never stories under the
/// earlier cadence, stay exactly as they were. From the start on, a total
/// is a milestone when it is one of the [firsts] or a whole multiple of
/// [every], without an upper limit.
class StreamMilestoneCadence {
  const StreamMilestoneCadence({
    required this.earlier,
    this.firsts = const [],
    this.every,
    this.openEndedFromUtc,
  }) : assert(every == null || every > 0);

  /// Song milestones: [earlier] (today's song milestones) before the
  /// recorded start; 25, 50, then every 50 from it (25, 50, 100, 150,
  /// 200, 250, …).
  const StreamMilestoneCadence.songs({
    required List<int> earlier,
    DateTime? openEndedFromUtc,
  }) : this(
         earlier: earlier,
         firsts: songFirsts,
         every: songEvery,
         openEndedFromUtc: openEndedFromUtc,
       );

  /// The first song milestones under the open-ended cadence.
  static const List<int> songFirsts = [25];

  /// After [songFirsts], a song milestone every this many streams.
  static const int songEvery = 50;

  /// Whether [total] is a milestone of the open-ended song cadence at any
  /// instant: 25, 50, 100, 150, 200, 250, … every 50, without an upper
  /// limit. Album-edition track milestones and artist fastest-to-threshold
  /// records count these totals (EXPR-1.5-ACCEPTANCE-CLOSURE item 12):
  /// each one is also a song milestone from the song cadence's start.
  static bool isOpenEndedSongMilestone(int total) =>
      total > 0 && (songFirsts.contains(total) || total % songEvery == 0);

  /// The milestones before the start, as first published.
  final List<int> earlier;

  /// From the start, milestones below the first multiple of [every].
  final List<int> firsts;

  /// From the start, every whole multiple of this is a milestone; null
  /// keeps [earlier] at every instant.
  final int? every;

  /// Where the open-ended cadence starts on this install; null: never.
  final DateTime? openEndedFromUtc;

  /// Whether a play at [at] that brings the total to [total] reaches a
  /// milestone.
  bool reaches(int total, DateTime at) {
    if (total <= 0) return false;
    if (!isOpenEnded(at)) return earlier.contains(total);
    final step = every!;
    return firsts.contains(total) || total % step == 0;
  }

  /// Whether a play at [at] follows the open-ended cadence.
  bool isOpenEnded(DateTime at) {
    final from = openEndedFromUtc;
    return every != null && from != null && !at.toUtc().isBefore(from.toUtc());
  }
}
