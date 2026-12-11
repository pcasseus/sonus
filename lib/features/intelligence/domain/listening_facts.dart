/// Sonus App Update 1.6: the facts Living Playlists, Discovery and Listening
/// Intelligence are decided from. Every value is read from qualified plays
/// (session removals left out, adjustments applied to lifetime totals only)
/// and from finalized weekly charts; nothing here is estimated.
library;

/// The windows (in days, ending now) whose stream counts are kept per song.
abstract final class ListeningWindows {
  static const List<int> days = [7, 14, 30, 90, 365];

  /// How recent "recent" is for a comeback: plays in the last [recentDays]
  /// after a gap before them.
  static const int recentDays = 21;
}

/// One song's listening, worked out from every counted qualified play.
class SongListeningFacts {
  const SongListeningFacts({
    required this.songId,
    required this.lifetimeStreams,
    required this.firstQualifiedAt,
    required this.lastQualifiedAt,
    required this.windowStreams,
    this.lastBeforeRecentAt,
    this.firstRecentAt,
  });

  final String songId;

  /// Counted plays plus any chart adjustment in force, never below 0.
  final int lifetimeStreams;
  final DateTime? firstQualifiedAt;
  final DateTime? lastQualifiedAt;

  /// Streams in each of [ListeningWindows.days], keyed by days.
  final Map<int, int> windowStreams;

  /// The latest play before the recent window ([ListeningWindows.recentDays]).
  final DateTime? lastBeforeRecentAt;

  /// The first play inside the recent window.
  final DateTime? firstRecentAt;

  int streamsInLast(int days) => windowStreams[days] ?? 0;

  /// Days between the last play before the recent window and the first one
  /// in it, or null when the song was not both played before and lately.
  int? get comebackGapDays {
    final before = lastBeforeRecentAt;
    final recent = firstRecentAt;
    if (before == null || recent == null) return null;
    return recent.difference(before).inDays;
  }

  static SongListeningFacts empty(String songId) => SongListeningFacts(
    songId: songId,
    lifetimeStreams: 0,
    firstQualifiedAt: null,
    lastQualifiedAt: null,
    windowStreams: const {},
  );
}

/// One entry of a finalized weekly chart, as it was published.
class FinalizedChartEntry {
  const FinalizedChartEntry({
    required this.entityId,
    required this.rank,
    required this.title,
    this.artistId,
    this.artistName,
    this.albumTitle,
  });

  final String entityId;
  final int rank;
  final String title;
  final String? artistId;
  final String? artistName;
  final String? albumTitle;
}

/// One finalized week of a chart, official positions (1-100) only, ranked.
class FinalizedChartWeek {
  const FinalizedChartWeek({
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.entries,
    this.verified = true,
  });

  final DateTime weekStartUtc;
  final DateTime weekEndUtc;

  /// Rank ascending; one entry per entity.
  final List<FinalizedChartEntry> entries;

  /// False when the week was recalculated after a deletion or merge
  /// (provenance `unverified`): still finalized, but not original.
  final bool verified;
}

/// A song's or album's career on the finalized weekly chart.
class ChartCareerFacts {
  const ChartCareerFacts({
    required this.entityId,
    required this.peakRank,
    required this.weeksCharted,
    required this.numberOneWeeks,
    required this.firstChartedWeekUtc,
    required this.lastChartedWeekUtc,
    this.currentRank,
  });

  final String entityId;
  final int peakRank;
  final int weeksCharted;
  final int numberOneWeeks;
  final DateTime firstChartedWeekUtc;
  final DateTime lastChartedWeekUtc;

  /// The position on the latest finalized week, null when it was not on it.
  final int? currentRank;
}

/// Works out each entity's chart career from finalized weeks (oldest or
/// newest first; order does not matter).
Map<String, ChartCareerFacts> chartCareersOf(List<FinalizedChartWeek> weeks) {
  if (weeks.isEmpty) return const {};
  final latest = weeks.reduce(
    (a, b) => a.weekStartUtc.isAfter(b.weekStartUtc) ? a : b,
  );
  final current = {for (final e in latest.entries) e.entityId: e.rank};
  final peak = <String, int>{};
  final count = <String, int>{};
  final ones = <String, int>{};
  final first = <String, DateTime>{};
  final last = <String, DateTime>{};
  for (final week in weeks) {
    for (final e in week.entries) {
      final id = e.entityId;
      peak[id] = peak.containsKey(id) && peak[id]! <= e.rank
          ? peak[id]!
          : e.rank;
      count[id] = (count[id] ?? 0) + 1;
      if (e.rank == 1) ones[id] = (ones[id] ?? 0) + 1;
      final start = week.weekStartUtc;
      if (first[id] == null || start.isBefore(first[id]!)) first[id] = start;
      if (last[id] == null || start.isAfter(last[id]!)) last[id] = start;
    }
  }
  return {
    for (final id in peak.keys)
      id: ChartCareerFacts(
        entityId: id,
        peakRank: peak[id]!,
        weeksCharted: count[id]!,
        numberOneWeeks: ones[id] ?? 0,
        firstChartedWeekUtc: first[id]!,
        lastChartedWeekUtc: last[id]!,
        currentRank: current[id],
      ),
  };
}
