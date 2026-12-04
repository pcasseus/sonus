import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../models/hot100_bulletin.dart';

/// Maps stored chart history to the Hot 100 Bulletin. Pure: it reads the
/// snapshots it is given and never loads, finalizes or writes a chart.
abstract final class Hot100BulletinAdapter {
  /// The latest finalized Sonus Hot 100 in [history], or null when there is
  /// none. Live (unfinalized) weeks and other chart types are ignored.
  /// Rows are the official entries (ranks 1-100) in rank order, at most 10.
  static Hot100Bulletin? latest(Iterable<ChartSnapshot> history) {
    ChartSnapshot? latest;
    for (final snapshot in history) {
      if (snapshot.chartType != ChartType.songs || !snapshot.isFinalized) {
        continue;
      }
      if (latest == null ||
          snapshot.weekStartUtc.isAfter(latest.weekStartUtc)) {
        latest = snapshot;
      }
    }
    if (latest == null) return null;

    final official = [...latest.officialEntries]
      ..sort((a, b) => a.rank.compareTo(b.rank));

    return Hot100Bulletin(
      snapshotId: latest.id,
      weekStartUtc: latest.weekStartUtc,
      weekEndUtc: latest.weekEndUtc,
      finalizedAt: latest.finalizedAt!,
      provenance: latest.provenance,
      rows: List.unmodifiable([
        for (final entry in official.take(Hot100Bulletin.expandedLength))
          Hot100BulletinRow(
            rank: entry.rank,
            songId: entry.entity.entityId,
            title: entry.entity.title,
            artistName: entry.entity.artistName,
            artistId: entry.entity.artistId,
            qualifiedStreams: entry.qualifiedStreamCount,
            movement: entry.movement,
            previousRank: entry.previousFinalRank,
            peakRank: entry.peakRank,
            weeksOnChart: entry.weeksOnChart,
          ),
      ]),
    );
  }
}
