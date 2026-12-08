import 'package:flutter/foundation.dart';

import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_movement.dart';

/// One row of the latest finalized Sonus Hot 100, as stored.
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
  final int qualifiedStreams;
  final ChartMovement movement;

  /// The previous finalized week's official rank, if it charted.
  final int? previousRank;
  final int peakRank;
  final int weeksOnChart;

  /// The song's usual library artwork, as the Hot 100 page shows it; null
  /// when the song has none, is no longer in the library or the lookup
  /// failed (the row then shows the standard placeholder).
  final String? artworkPath;
}

/// The Hot 100 Bulletin: the Top 10 of the latest finalized week. Home
/// shows the Top 5 and expands to the Top 10.
@immutable
class Hot100Bulletin {
  const Hot100Bulletin({
    required this.snapshotId,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.finalizedAt,
    required this.provenance,
    required this.rows,
    this.lifetime = false,
  });

  static const int collapsedLength = 5;
  static const int expandedLength = 10;

  final String snapshotId;
  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final DateTime finalizedAt;
  final ChartSnapshotProvenance? provenance;

  /// The lifetime Sonus 100 at the week's close (App Update 1.5): stream
  /// counts are lifetime totals then, not the week's own streams.
  final bool lifetime;

  /// Official entries in rank order, at most [expandedLength].
  final List<Hot100BulletinRow> rows;

  List<Hot100BulletinRow> get topFive =>
      rows.take(collapsedLength).toList(growable: false);

  List<Hot100BulletinRow> get topTen => rows;

  bool get canExpand => rows.length > collapsedLength;
}
