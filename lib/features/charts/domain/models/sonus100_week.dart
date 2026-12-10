import '../entities/chart_entry.dart';
import '../entities/chart_snapshot.dart';
import 'chart_entity_snapshot.dart';
import 'chart_movement.dart';
import 'chart_type.dart';

/// Where a Sonus 100 week's standings come from (App Update 1.5 Expression,
/// B7).
enum Sonus100WeekSource {
  /// Stored once when the week closed, never changed since.
  recorded,

  /// Replayed now from the timestamped listening record. Offered for weeks
  /// that closed before the history began (or were never recorded); never
  /// stored and never presented as recorded.
  reconstructed,
}

/// One song or release in a week's lifetime standings.
class Sonus100WeekEntry {
  const Sonus100WeekEntry({
    required this.rank,
    required this.entity,
    required this.lifetimeStreams,
    required this.previousRank,
    required this.movement,
    required this.peakRank,
    required this.weeksOnChart,
  });

  final int rank;
  final ChartEntitySnapshot entity;

  /// Lifetime qualified streams (with corrections) at the week's close.
  final int lifetimeStreams;

  /// Rank at the previous week's close; null for a new entry or re-entry.
  final int? previousRank;
  final ChartMovement movement;

  /// Best weekly-close rank to date, this week included.
  final int peakRank;

  /// Week closes inside the Top 100 to date, this week included.
  final int weeksOnChart;
}

/// The lifetime Sonus 100 as it stood at the close of one chart week.
class Sonus100Week {
  const Sonus100Week({
    required this.chartType,
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.source,
    required this.entries,
    this.recordedAtUtc,
    this.correctedSinceRecorded = false,
    this.revisedSinceRecorded = false,
  });

  final ChartType chartType;
  final DateTime weekStartUtc;

  /// The closing instant: Sunday 00:00 local time.
  final DateTime weekEndUtc;
  final Sonus100WeekSource source;
  final List<Sonus100WeekEntry> entries;

  /// When a recorded week was stored.
  final DateTime? recordedAtUtc;

  /// A recorded week whose listening a later correction changed (a session
  /// removal or its undo touching plays before the close). The record is
  /// kept as it was; the corrected standings are a separate, reconstructed
  /// view.
  final bool correctedSinceRecorded;

  /// A recorded week whose standings, rebuilt now from the listening
  /// record, differ from the record for another reason: listening heard
  /// before the close that reached this device afterwards (synced from
  /// another device, or after an offline spell), or a later merge. A
  /// historical-data revision: the record is kept as it was, and the
  /// current standings are the separate view (B7 release hardening).
  final bool revisedSinceRecorded;

  /// Either note applies: the record and today's view of that week differ.
  bool get changedSinceRecorded =>
      correctedSinceRecorded || revisedSinceRecorded;

  bool get isRecorded => source == Sonus100WeekSource.recorded;
}

/// A week in the Sonus 100 calendar.
class Sonus100CalendarWeek {
  const Sonus100CalendarWeek({
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.source,
  });

  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final Sonus100WeekSource source;
}

/// Every completed week the Sonus 100 can show, newest first.
class Sonus100Calendar {
  const Sonus100Calendar({
    required this.weeks,
    this.historyStartUtc,
    this.firstListeningWeekStartUtc,
  });

  static const empty = Sonus100Calendar(weeks: []);

  final List<Sonus100CalendarWeek> weeks;

  /// The first week recorded at its close (when the history began on this
  /// device); earlier weeks can only be reconstructed.
  final DateTime? historyStartUtc;

  /// The week of the first qualified stream; nothing before it exists.
  final DateTime? firstListeningWeekStartUtc;

  Sonus100CalendarWeek? weekStarting(DateTime weekStartUtc) {
    final target = weekStartUtc.toUtc();
    for (final week in weeks) {
      if (week.weekStartUtc.toUtc() == target) return week;
    }
    return null;
  }
}

/// A Sonus 100 week as a chart snapshot, for readers built on snapshots
/// (Home's Bulletin). Recorded weeks are [ChartSnapshotProvenance.original];
/// reconstructed ones [ChartSnapshotProvenance.unverified].
extension Sonus100WeekSnapshot on Sonus100Week {
  /// Marks a snapshot made here: its stream counts are lifetime totals at
  /// the week's close, not the week's own streams.
  static const String idPrefix = 'sonus100:';

  static bool isLifetime(ChartSnapshot snapshot) =>
      snapshot.id.startsWith(idPrefix);

  ChartSnapshot toChartSnapshot() => ChartSnapshot(
    id: '$idPrefix${chartType.name}:${weekStartUtc.toUtc().toIso8601String()}',
    chartType: chartType,
    weekStartUtc: weekStartUtc,
    weekEndUtc: weekEndUtc,
    finalizedAt: recordedAtUtc ?? weekEndUtc,
    revision: 1,
    provenance: isRecorded
        ? ChartSnapshotProvenance.original
        : ChartSnapshotProvenance.unverified,
    entries: List.unmodifiable([
      for (final entry in entries)
        ChartEntry(
          entity: entry.entity,
          rank: entry.rank,
          qualifiedStreamCount: entry.lifetimeStreams,
          lastQualifiedAt: weekEndUtc,
          peakRank: entry.peakRank,
          peakAchievedAt: weekEndUtc,
          weeksOnChart: entry.weeksOnChart,
          movement: entry.movement,
          previousFinalRank: entry.previousRank,
          previousExtendedRank: entry.previousRank,
        ),
    ]),
  );
}
