/// A lifetime chart entry's journey (App Update 1.5 Expression,
/// EXPR-1.5-ACCEPTANCE item 20), from the live standings: each fact keeps
/// its own baseline, never folded into one movement number.
///
/// A song begins its chart journey at its first ranked position, even
/// outside the Hot 100 (say #199); entering the Hot 100 is a separate
/// milestone, not a reset. Positions are observed on the song's own plays
/// only: a fall (others passing it) is never recorded, so it never appears
/// as an observation. Nothing here is stored; it is replayed from plays.
class ChartJourneyFacts {
  const ChartJourneyFacts({
    required this.currentRank,
    this.entryRank,
    this.debutRank,
    this.debutAt,
    this.firstHot100EverAt,
    this.observedRank,
    this.observedAt,
    this.priorObservedRank,
    this.priorObservedAt,
    this.comparisonStartUtc,
  });

  /// The current lifetime position.
  final int currentRank;

  /// Where it entered the standings after [comparisonStartUtc], when it
  /// held no place at the comparison start (a debut or re-entry this
  /// period).
  final int? entryRank;

  /// Its first-ever ranked position (Top 200) and when.
  final int? debutRank;
  final DateTime? debutAt;

  /// When it first reached the Hot 100, at any time.
  final DateTime? firstHot100EverAt;

  /// The latest position observed on its own play, and the one before.
  final int? observedRank;
  final DateTime? observedAt;
  final int? priorObservedRank;
  final DateTime? priorObservedAt;

  /// When this period's movement is measured from.
  final DateTime? comparisonStartUtc;

  /// Positions gained since it entered this period (positive is up).
  int? get sinceEntry => entryRank == null ? null : entryRank! - currentRank;

  /// Positions gained since its first-ever ranked position.
  int? get sinceDebut => debutRank == null ? null : debutRank! - currentRank;

  /// Positions gained at its latest observed move (positive is up).
  int? get lastMove => priorObservedRank == null || observedRank == null
      ? null
      : priorObservedRank! - observedRank!;

  /// Whether it reached the Hot 100 for the first time this period.
  bool get enteredHot100ThisPeriod =>
      firstHot100EverAt != null &&
      comparisonStartUtc != null &&
      !firstHot100EverAt!.toUtc().isBefore(comparisonStartUtc!.toUtc());
}
