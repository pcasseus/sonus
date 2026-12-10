// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): what a correction would
// change, computed before it is confirmed, on a disposable copy of the
// listening database (never the database itself).

import '../../../domain/moments/chart_moment_event.dart';
import '../../../domain/moments/correction_moment_guard.dart';

/// A figure before and after the correction. Either side is null when the
/// entity has no such figure (not ranked, no streams).
class ImpactFigure<T extends Object> {
  const ImpactFigure(this.before, this.after);

  final T? before;
  final T? after;

  bool get changes => before != after;
}

/// One entity's place on a lifetime chart (Sonus 100 and Bubbling Under:
/// #1-200; Albums & EPs).
class ImpactChartPlace {
  const ImpactChartPlace({
    required this.rank,
    required this.peak,
    required this.streams,
  });

  final ImpactFigure<int> rank;
  final ImpactFigure<int> peak;
  final ImpactFigure<int> streams;

  /// On Bubbling Under (#101-200) before / after.
  bool get bubblingUnderBefore => (rank.before ?? 0) > 100;
  bool get bubblingUnderAfter => (rank.after ?? 0) > 100;

  bool get changes => rank.changes || peak.changes || streams.changes;
}

/// A completed chart week whose lifetime chart the correction changes.
class ImpactWeek {
  const ImpactWeek({
    required this.weekStartUtc,
    required this.rank,
    required this.lifetime,
    required this.recorded,
    required this.othersChanged,
  });

  final DateTime weekStartUtc;
  final ImpactFigure<int> rank;
  final ImpactFigure<int> lifetime;

  /// The week was recorded at its close: the record is kept as recorded
  /// and shown with a correction note.
  final bool recorded;

  /// Other entries of that week whose rank or total changes.
  final int othersChanged;
}

/// A Moment the correction affects, with the event as told (class 2) or
/// as the corrected history has it (class 3, a revised class 2).
class ImpactMoment {
  const ImpactMoment({
    required this.classified,
    this.told,
    this.corrected,
  });

  final ClassifiedMoment classified;
  final ChartMomentEvent? told;
  final ChartMomentEvent? corrected;

  CorrectionMomentClass get momentClass => classified.momentClass;
}

/// Everything the review shows. Figures are exact (the app's own
/// services, before and after, on the copy); [notReconstructed] names what
/// cannot be computed reliably.
class ChartCorrectionImpact {
  const ChartCorrectionImpact({
    required this.songId,
    required this.songTitle,
    required this.artistId,
    required this.artistName,
    required this.albumId,
    required this.albumTitle,
    required this.lifetimeStreams,
    required this.sonus100,
    required this.otherSongsMoved,
    required this.album,
    required this.otherAlbumsMoved,
    required this.artistLifetime,
    required this.artistLifetimeStreams,
    required this.artistMonth,
    required this.artistWeek,
    required this.otherArtistsMoved,
    required this.albumStreams,
    required this.journeyPeak,
    required this.journeyChartDays,
    required this.journeyNumberOneDays,
    required this.journeyDaysChanged,
    required this.weeks,
    required this.songWeeksChanged,
    required this.songMonthsChanged,
    required this.moments,
    required this.momentsKept,
    required this.weeklyMomentsKept,
    required this.computedAtUtc,
  });

  final String songId;
  final String songTitle;
  final String artistId;
  final String artistName;
  final String albumId;
  final String albumTitle;

  /// Song Stats and the ledger: the song's lifetime streams.
  final ImpactFigure<int> lifetimeStreams;

  /// Sonus 100 and Bubbling Under.
  final ImpactChartPlace sonus100;
  final int otherSongsMoved;

  /// Albums & EPs (null when the release does not chart there, such as a
  /// single).
  final ImpactChartPlace? album;
  final int otherAlbumsMoved;

  /// Artist rankings (Insights, Artist Profile): lifetime, this month and
  /// this week of the correction.
  final ImpactFigure<int> artistLifetime;
  final ImpactFigure<int> artistLifetimeStreams;
  final ImpactFigure<int> artistMonth;
  final ImpactFigure<int> artistWeek;
  final int otherArtistsMoved;

  /// Release Profile: the release's lifetime streams.
  final ImpactFigure<int> albumStreams;

  /// Chart Journey (daily standings).
  final ImpactFigure<int> journeyPeak;
  final ImpactFigure<int> journeyChartDays;
  final ImpactFigure<int> journeyNumberOneDays;
  final int journeyDaysChanged;

  /// Weekly history: completed weeks whose lifetime chart changes for the
  /// song.
  final List<ImpactWeek> weeks;

  /// Song Stats: chart weeks and months whose stream count changes.
  final int songWeeksChanged;
  final int songMonthsChanged;

  /// All-time Moments the correction affects: retracted or revised
  /// (class 2) and newly implied (class 3).
  final List<ImpactMoment> moments;

  /// Moments the corrected history keeps exactly (class 1).
  final int momentsKept;

  /// Weekly chart Moments of the song, its release or its artist in the
  /// changed weeks: published, so kept as published.
  final int weeklyMomentsKept;

  final DateTime computedAtUtc;

  Iterable<ImpactMoment> get retracted => moments.where(
    (m) => m.momentClass == CorrectionMomentClass.invalid && !m.classified.revised,
  );

  Iterable<ImpactMoment> get revised =>
      moments.where((m) => m.classified.revised);

  Iterable<ImpactMoment> get implied => moments.where(
    (m) => m.momentClass == CorrectionMomentClass.correctedHistory,
  );

  /// What the preview cannot compute reliably, named in the review.
  static const List<String> notReconstructed = [
    'homecomingCovers',
    'homecomingHeadlines',
  ];
}
