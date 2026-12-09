import '../../../charts/domain/entities/chart_entry.dart';
import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/models/sonus100_week.dart';
import '../models/hot100_bulletin.dart';
import '../sources/current_chart_week.dart';

/// Maps weekly-streams charts to This Week's Top 10 (EXPR-1.5-ACCEPTANCE
/// item 8). Pure: it reads the snapshots it is given and never loads,
/// finalizes or writes a chart.
///
/// Only weekly-reset Songs charts are ever shown: the lifetime Sonus 100
/// (its week closes) is never read here, so no figure is a lifetime total.
///
/// Which week (see docs/expression/design/HOMECOMING_WEEKLY_TOP10.md):
///
/// 1. The week in progress, once at least [minimumCurrentWeekSongs] songs
///    are ranked in it.
/// 2. Otherwise the previous week's finalized chart, labelled "Last week".
/// 3. Otherwise the week in progress with the songs it has (one to four).
/// 4. Otherwise nothing (the empty state).
///
/// Without a [CurrentChartWeek] (no current-week source) the latest
/// finalized week is shown with its own dates.
abstract final class Hot100BulletinAdapter {
  /// The week in progress takes over from last week's final chart once it
  /// can fill the collapsed Top 5.
  static const int minimumCurrentWeekSongs = Hot100Bulletin.collapsedLength;

  /// This Week's Top 10 from the finalized weekly Songs charts in
  /// [finalized] and the week in progress [current], or null when there is
  /// nothing to show. Rows are the official entries (ranks 1-100) in rank
  /// order, at most 10.
  ///
  /// [artwork] maps song ids to their library artwork (see
  /// `FinalizedChartWeeks.bulletinArtwork`); a song not in it shows the
  /// standard placeholder. Artwork never changes a row's facts.
  static Hot100Bulletin? weeklyTopTen(
    Iterable<ChartSnapshot> finalized, {
    CurrentChartWeek? current,
    Map<String, String> artwork = const {},
  }) {
    final selection = _select(finalized, current);
    if (selection == null) return null;
    final (snapshot, basis, showsMovement) = selection;
    return Hot100Bulletin(
      snapshotId: snapshot.id,
      weekStartUtc: snapshot.weekStartUtc,
      weekEndUtc: snapshot.weekEndUtc,
      finalizedAt: snapshot.finalizedAt,
      provenance: snapshot.provenance,
      basis: basis,
      showsMovement: showsMovement,
      rows: List.unmodifiable([
        for (final entry in _shown(snapshot))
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

  /// The latest finalized weekly Songs chart in [history] (no week in
  /// progress known), or null when there is none.
  static Hot100Bulletin? latest(
    Iterable<ChartSnapshot> history, {
    Map<String, String> artwork = const {},
  }) => weeklyTopTen(history, artwork: artwork);

  /// The song ids [weeklyTopTen] would show, in rank order: exactly the
  /// songs whose artwork it needs (at most 10).
  static List<String> shownSongIds(
    Iterable<ChartSnapshot> finalized, {
    CurrentChartWeek? current,
  }) {
    final selection = _select(finalized, current);
    if (selection == null) return const [];
    return [for (final entry in _shown(selection.$1)) entry.entity.entityId];
  }

  static (ChartSnapshot, WeeklyTopTenBasis, bool)? _select(
    Iterable<ChartSnapshot> history,
    CurrentChartWeek? current,
  ) {
    final weekly = [
      for (final snapshot in history)
        if (snapshot.chartType == ChartType.songs &&
            snapshot.isFinalized &&
            !Sonus100WeekSnapshot.isLifetime(snapshot))
          snapshot,
    ];
    if (current == null) {
      ChartSnapshot? latest;
      for (final snapshot in weekly) {
        if (latest == null ||
            snapshot.weekStartUtc.isAfter(latest.weekStartUtc)) {
          latest = snapshot;
        }
      }
      if (latest == null) return null;
      return (latest, WeeklyTopTenBasis.finalWeek, true);
    }

    final start = current.week.startUtc.toUtc();
    final live = switch (current.snapshot) {
      final ChartSnapshot s
          when s.chartType == ChartType.songs &&
              !s.isFinalized &&
              s.weekStartUtc.toUtc() == start =>
        s,
      _ => null,
    };
    final previous = weekly
        .where((s) => s.weekEndUtc.toUtc() == start)
        .firstOrNull;
    // Movement in the week in progress compares with the previous week's
    // finalized chart; it is defined once that week is stored, or when it
    // had no listening (so there is no chart to compare with).
    final comparable = previous != null || !current.previousWeekHadListening;
    final liveSongs = live?.officialEntries.length ?? 0;

    if (live != null && liveSongs >= minimumCurrentWeekSongs) {
      return (live, WeeklyTopTenBasis.thisWeekSoFar, comparable);
    }
    if (previous != null && previous.officialEntries.isNotEmpty) {
      return (previous, WeeklyTopTenBasis.lastWeek, true);
    }
    if (live != null && liveSongs > 0) {
      return (live, WeeklyTopTenBasis.thisWeekSoFar, comparable);
    }
    return null;
  }

  /// The official entries in rank order, at most [Hot100Bulletin.expandedLength].
  static Iterable<ChartEntry> _shown(ChartSnapshot snapshot) =>
      ([...snapshot.officialEntries]..sort((a, b) => a.rank.compareTo(b.rank)))
          .take(Hot100Bulletin.expandedLength);
}
