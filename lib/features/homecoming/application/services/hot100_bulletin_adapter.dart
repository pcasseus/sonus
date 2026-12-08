import '../../../charts/domain/entities/chart_entry.dart';
import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/models/sonus100_week.dart';
import '../models/hot100_bulletin.dart';

/// Maps stored chart history to the Hot 100 Bulletin. Pure: it reads the
/// snapshots it is given and never loads, finalizes or writes a chart.
abstract final class Hot100BulletinAdapter {
  /// The latest finalized Sonus Hot 100 in [history], or null when there is
  /// none. Live (unfinalized) weeks and other chart types are ignored.
  /// Rows are the official entries (ranks 1-100) in rank order, at most 10.
  ///
  /// [artwork] maps song ids to their library artwork (see
  /// `FinalizedChartWeeks.bulletinArtwork`); a song not in it shows the
  /// standard placeholder. Artwork never changes a row's facts.
  static Hot100Bulletin? latest(
    Iterable<ChartSnapshot> history, {
    Map<String, String> artwork = const {},
  }) {
    final latest = _latestFinalized(history);
    if (latest == null) return null;

    return Hot100Bulletin(
      snapshotId: latest.id,
      weekStartUtc: latest.weekStartUtc,
      weekEndUtc: latest.weekEndUtc,
      finalizedAt: latest.finalizedAt!,
      provenance: latest.provenance,
      lifetime: Sonus100WeekSnapshot.isLifetime(latest),
      rows: List.unmodifiable([
        for (final entry in _shown(latest))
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
            artworkPath: artwork[entry.entity.entityId],
          ),
      ]),
    );
  }

  /// The song ids [latest] would show, in rank order: exactly the songs
  /// whose artwork the Bulletin needs (at most 10).
  static List<String> shownSongIds(Iterable<ChartSnapshot> history) {
    final latest = _latestFinalized(history);
    if (latest == null) return const [];
    return [for (final entry in _shown(latest)) entry.entity.entityId];
  }

  static ChartSnapshot? _latestFinalized(Iterable<ChartSnapshot> history) {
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
    return latest;
  }

  /// The official entries in rank order, at most [Hot100Bulletin.expandedLength].
  static Iterable<ChartEntry> _shown(ChartSnapshot snapshot) =>
      ([...snapshot.officialEntries]..sort((a, b) => a.rank.compareTo(b.rank)))
          .take(Hot100Bulletin.expandedLength);
}
