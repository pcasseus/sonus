import 'chart_moment_event.dart';
import 'chart_moment_event_type.dart';
import 'edition_milestone_detector.dart';

/// Which App Update 1.5 milestone record a stored Moment tells.
enum MilestoneRecordKind {
  /// An edition's 1st, 2nd, … track to reach a stream milestone.
  editionTrack,

  /// An edition's final track reaching it: every track has.
  editionComplete,

  /// A non-Standard edition's exclusive tracks: their 1st, 2nd, … track.
  exclusiveTrack,

  /// The final exclusive track reaching it.
  exclusiveComplete,

  /// A song setting or breaking its artist's fastest-to-threshold record.
  fastest,
}

/// The facts of a stored App Update 1.5 milestone record (owner approval
/// 2026-12-09), read from its [ChartMomentEvent] without any column of its
/// own: the local schema is unchanged.
///
/// How the existing columns carry them:
///
/// | Fact | Where |
/// |---|---|
/// | the stream milestone N (no maximum) | `milestone_value` |
/// | edition or exclusive set, ordinal | the deduplication key ([EditionMilestone.deduplicationKey], [EditionMilestone.completionKey]) |
/// | the set's track count (edition events) | `qualified_stream_count` |
/// | the time from the song's first play, in seconds (speed records) | `qualified_stream_count` |
/// | the song | the entity |
/// | the edition: id, name ("Locket (Standard)"), release title | the related entity: id, title, album title |
/// | the exclusive set: edition id, label ("Deluxe"), release title | the related entity: id, title, album title |
/// | the record broken (speed records) | the related entity, the earlier song; none for a benchmark |
///
/// `threshold` stays null: its CHECK (1 to 200) is for chart zones, and an
/// open-ended N can pass 200. These events never carry a stream count, so
/// nothing reads `qualified_stream_count` as streams for them.
class MilestoneRecordFact {
  const MilestoneRecordFact({
    required this.kind,
    required this.threshold,
    this.ordinal,
    this.trackCount,
    this.elapsed,
  });

  /// The types these records are stored with.
  static const Set<ChartMomentEventType> types = {
    ChartMomentEventType.editionTrackMilestone,
    ChartMomentEventType.editionComplete,
    ChartMomentEventType.artistFastestToStreams,
  };

  /// Types that never leave the device (cloud archive): a Sonus 1.0 build
  /// sharing the account would fail to load Moments on a type it does not
  /// know, and App Update 1.5 adds no cloud migration.
  static const Set<ChartMomentEventType> localOnlyTypes = types;

  final MilestoneRecordKind kind;

  /// The stream milestone N: 25, 50, 100, 150, … without a maximum.
  final int threshold;

  /// For edition and exclusive tracks: the set's ordinal (1 for its first
  /// track); for a completion, its final track's, equal to [trackCount].
  final int? ordinal;

  /// For edition events: the tracks in the edition or exclusive set when
  /// the milestone was recorded.
  final int? trackCount;

  /// For speed records: the time from the song's first qualified play to
  /// the play that reached [threshold].
  final Duration? elapsed;

  bool get isExclusive =>
      kind == MilestoneRecordKind.exclusiveTrack ||
      kind == MilestoneRecordKind.exclusiveComplete;

  bool get isCompletion =>
      kind == MilestoneRecordKind.editionComplete ||
      kind == MilestoneRecordKind.exclusiveComplete;

  static bool isRecord(ChartMomentEvent event) =>
      types.contains(event.eventType);

  /// The record [event] tells; null for any other Moment, or a record
  /// whose stored fields are incomplete.
  static MilestoneRecordFact? of(ChartMomentEvent event) {
    final threshold = event.milestoneValue;
    if (!isRecord(event) || threshold == null || threshold <= 0) return null;
    final parts = event.deduplicationKey.split('|');
    final count = event.qualifiedStreamCount;
    switch (event.eventType) {
      case ChartMomentEventType.editionTrackMilestone:
        final ordinal = int.tryParse(parts.last);
        final exclusive = _kindSegment(parts) == exclusiveTrackSegment;
        if (ordinal == null || ordinal < 1 || count == null) return null;
        return MilestoneRecordFact(
          kind: exclusive
              ? MilestoneRecordKind.exclusiveTrack
              : MilestoneRecordKind.editionTrack,
          threshold: threshold,
          ordinal: ordinal,
          trackCount: count,
        );
      case ChartMomentEventType.editionComplete:
        if (count == null || count < EditionMilestoneDetector.minimumTracks) {
          return null;
        }
        return MilestoneRecordFact(
          kind: _kindSegment(parts) == exclusiveCompleteSegment
              ? MilestoneRecordKind.exclusiveComplete
              : MilestoneRecordKind.editionComplete,
          threshold: threshold,
          ordinal: count,
          trackCount: count,
        );
      case ChartMomentEventType.artistFastestToStreams:
        if (count == null || count < 0) return null;
        return MilestoneRecordFact(
          kind: MilestoneRecordKind.fastest,
          threshold: threshold,
          elapsed: Duration(seconds: count),
        );
      default:
        return null;
    }
  }

  /// The key's kind segment: `alltime|editions|<kind>|…`.
  static String? _kindSegment(List<String> parts) =>
      parts.length > 2 ? parts[2] : null;

  /// Key segments of the exclusive sets ([EditionMilestone]).
  static const String exclusiveTrackSegment = 'exclusiveTrackMilestone';
  static const String exclusiveCompleteSegment = 'exclusiveComplete';
}
