import 'package:flutter/foundation.dart';

import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_movement.dart';

/// One row of This Week's Top 10: a song's rank by qualified streams in
/// the week shown.
@immutable
class Hot100BulletinRow {
  const Hot100BulletinRow({
    required this.rank,
    required this.songId,
    required this.title,
    required this.artistName,
    required this.qualifiedStreams,
    required this.movement,
    required this.peakRank,
    required this.weeksOnChart,
    this.artistId,
    this.previousRank,
    this.artworkPath,
  });

  final int rank;
  final String songId;
  final String title;
  final String artistName;
  final String? artistId;

  /// Qualified streams in the week shown (never a lifetime total).
  final int qualifiedStreams;
  final ChartMovement movement;

  /// The previous week's weekly-streams rank, if it charted.
  final int? previousRank;
  final int peakRank;
  final int weeksOnChart;

  /// The song's usual library artwork, as the Sonus 100 page shows it;
  /// null when the song has none, is no longer in the library or the
  /// lookup failed (the row then shows the standard placeholder).
  final String? artworkPath;
}

/// Which week This Week's Top 10 shows (EXPR-1.5-ACCEPTANCE item 8; see
/// docs/expression/design/HOMECOMING_WEEKLY_TOP10.md).
enum WeeklyTopTenBasis {
  /// The week in progress (Sunday 00:00 local to the next Sunday), ranked
  /// in memory from the qualified streams so far. Changes as you listen.
  thisWeekSoFar,

  /// The previous week's finalized weekly chart, shown while the week in
  /// progress has too few songs ranked: "Last week".
  lastWeek,

  /// The latest finalized weekly chart, when the week in progress is not
  /// known (no current-week source): labelled with its own dates.
  finalWeek,
}

/// This Week's Top 10 (EXPR-1.5-ACCEPTANCE item 8): the Top 10 songs by
/// qualified streams in one chart week, resetting each week. Home shows
/// the Top 5 and expands to the Top 10. Identifiers keep their Hot 100
/// Bulletin names (stored layout keys never change).
@immutable
class Hot100Bulletin {
  const Hot100Bulletin({
    required this.snapshotId,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.provenance,
    required this.rows,
    this.basis = WeeklyTopTenBasis.finalWeek,
    this.finalizedAt,
    this.showsMovement = true,
  });

  static const int collapsedLength = 5;
  static const int expandedLength = 10;

  final String snapshotId;
  final DateTime weekStartUtc;
  final DateTime weekEndUtc;

  /// When the week was finalized; null for the week in progress.
  final DateTime? finalizedAt;
  final ChartSnapshotProvenance? provenance;

  /// Which week is shown, and so how it is labelled.
  final WeeklyTopTenBasis basis;

  /// Whether movement against the previous week's weekly-streams chart is
  /// defined: always for a finalized week (its stored movement); for the
  /// week in progress only once the previous week is finalized, or when it
  /// had no listening (so every song is new or back). Otherwise the rows
  /// show no movement rather than a wrong one.
  final bool showsMovement;

  /// Entries in rank order, at most [expandedLength].
  final List<Hot100BulletinRow> rows;

  bool get isFinal => basis != WeeklyTopTenBasis.thisWeekSoFar;

  List<Hot100BulletinRow> get topFive =>
      rows.take(collapsedLength).toList(growable: false);

  List<Hot100BulletinRow> get topTen => rows;

  bool get canExpand => rows.length > collapsedLength;
}
