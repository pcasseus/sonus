import 'package:flutter/foundation.dart';

/// A calendar week of the Sonus Cover Archive: Monday to Sunday, local
/// time (App Update 1.4). Its id is its Monday, `YYYY-MM-DD`, which never
/// changes with time zones or daylight saving.
@immutable
class CoverArchiveWeek implements Comparable<CoverArchiveWeek> {
  const CoverArchiveWeek._(this.monday);

  /// The week containing [local] (its date, in local time).
  factory CoverArchiveWeek.containing(DateTime local) {
    final date = DateTime(local.year, local.month, local.day);
    return CoverArchiveWeek._(
      DateTime(date.year, date.month, date.day - (date.weekday - 1)),
    );
  }

  /// The week whose id is [id] (`YYYY-MM-DD`, a Monday); null otherwise.
  static CoverArchiveWeek? tryParse(String? id) {
    if (id == null) return null;
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(id);
    if (match == null) return null;
    final date = DateTime(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
    if (date.weekday != DateTime.monday || _date(date) != id) return null;
    return CoverArchiveWeek._(date);
  }

  /// Local midnight starting the Monday.
  final DateTime monday;

  /// The Sunday (a date).
  DateTime get sunday => DateTime(monday.year, monday.month, monday.day + 6);

  /// Local midnight after the Sunday: where the week ends (exclusive).
  DateTime get endLocal => DateTime(monday.year, monday.month, monday.day + 7);

  DateTime get startUtc => monday.toUtc();
  DateTime get endUtc => endLocal.toUtc();

  String get id => _date(monday);
  String get sundayId => _date(sunday);

  CoverArchiveWeek get next => CoverArchiveWeek._(endLocal);

  /// Whether the week has ended at [nowLocal].
  bool hasEndedAt(DateTime nowLocal) => !nowLocal.isBefore(endLocal);

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  @override
  int compareTo(CoverArchiveWeek other) => monday.compareTo(other.monday);

  bool isAfter(CoverArchiveWeek other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is CoverArchiveWeek && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'CoverArchiveWeek($id)';
}

enum CoverArchiveStatus { published, unpublished }

/// Why a week has no cover.
enum CoverArchiveUnpublishedReason {
  /// No qualified streams that week.
  noListening,

  /// The top artist had fewer qualified streams than a cover needs.
  belowThreshold,

  /// The top artist has no reliable name.
  noReliableName;

  static CoverArchiveUnpublishedReason? fromName(Object? name) =>
      values.where((value) => value.name == name).firstOrNull;
}

/// The chart a finalized issue cites: the artist's highest-placed song on
/// the finalized Sonus Hot 100 week that ended during the issue's week.
@immutable
class CoverArchiveChartContext {
  const CoverArchiveChartContext({
    required this.weekStartUtc,
    required this.weekEndUtc,
    required this.songId,
    required this.songTitle,
    required this.rank,
  });

  final DateTime weekStartUtc;
  final DateTime weekEndUtc;
  final String? songId;
  final String songTitle;
  final int rank;

  @override
  bool operator ==(Object other) =>
      other is CoverArchiveChartContext &&
      other.weekStartUtc == weekStartUtc &&
      other.weekEndUtc == weekEndUtc &&
      other.songId == songId &&
      other.songTitle == songTitle &&
      other.rank == rank;

  @override
  int get hashCode =>
      Object.hash(weekStartUtc, weekEndUtc, songId, songTitle, rank);
}

/// One week of the archive, as decided once the week ended. Never changed
/// afterwards.
@immutable
class CoverArchiveIssue {
  const CoverArchiveIssue({
    required this.week,
    required this.status,
    required this.finalizedAtUtc,
    this.issueNumber,
    this.unpublishedReason,
    this.artistId,
    this.artistName,
    this.artworkPath,
    this.headlineId,
    this.headline,
    this.streams = 0,
    this.listeningTime = Duration.zero,
    this.isOutrightLeader = false,
    this.topSongId,
    this.topSongTitle,
    this.topSongStreams,
    this.chart,
  });

  /// A week without a cover.
  const CoverArchiveIssue.unpublished({
    required this.week,
    required CoverArchiveUnpublishedReason reason,
    required this.finalizedAtUtc,
  }) : status = CoverArchiveStatus.unpublished,
       unpublishedReason = reason,
       issueNumber = null,
       artistId = null,
       artistName = null,
       artworkPath = null,
       headlineId = null,
       headline = null,
       streams = 0,
       listeningTime = Duration.zero,
       isOutrightLeader = false,
       topSongId = null,
       topSongTitle = null,
       topSongStreams = null,
       chart = null;

  final CoverArchiveWeek week;
  final CoverArchiveStatus status;

  /// Published issues only: 1, 2, 3... in the order they were published.
  final int? issueNumber;
  final CoverArchiveUnpublishedReason? unpublishedReason;

  final String? artistId;

  /// The artist's name as it was at finalization.
  final String? artistName;

  /// The artist picture used at finalization (a reference; the cover shows
  /// the standard placeholder when it is gone).
  final String? artworkPath;
  final String? headlineId;

  /// The editorial line, sentence case (shown in capitals).
  final String? headline;

  /// Qualified streams that week.
  final int streams;

  /// Listening time that week.
  final Duration listeningTime;

  /// More streams than every other artist that week.
  final bool isOutrightLeader;
  final String? topSongId;
  final String? topSongTitle;
  final int? topSongStreams;
  final CoverArchiveChartContext? chart;
  final DateTime finalizedAtUtc;

  bool get isPublished => status == CoverArchiveStatus.published;

  /// The issue with its number (publishing assigns it).
  CoverArchiveIssue numbered(int number) => CoverArchiveIssue(
    week: week,
    status: status,
    finalizedAtUtc: finalizedAtUtc,
    issueNumber: number,
    artistId: artistId,
    artistName: artistName,
    artworkPath: artworkPath,
    headlineId: headlineId,
    headline: headline,
    streams: streams,
    listeningTime: listeningTime,
    isOutrightLeader: isOutrightLeader,
    topSongId: topSongId,
    topSongTitle: topSongTitle,
    topSongStreams: topSongStreams,
    chart: chart,
  );

  @override
  bool operator ==(Object other) =>
      other is CoverArchiveIssue &&
      other.week == week &&
      other.status == status &&
      other.issueNumber == issueNumber &&
      other.unpublishedReason == unpublishedReason &&
      other.artistId == artistId &&
      other.artistName == artistName &&
      other.artworkPath == artworkPath &&
      other.headlineId == headlineId &&
      other.headline == headline &&
      other.streams == streams &&
      other.listeningTime == listeningTime &&
      other.isOutrightLeader == isOutrightLeader &&
      other.topSongId == topSongId &&
      other.topSongTitle == topSongTitle &&
      other.topSongStreams == topSongStreams &&
      other.chart == chart &&
      other.finalizedAtUtc == finalizedAtUtc;

  @override
  int get hashCode => Object.hash(
    week,
    status,
    issueNumber,
    artistId,
    headlineId,
    streams,
    finalizedAtUtc,
  );
}

/// When the archive began, and the latest week it decided.
@immutable
class CoverArchiveState {
  const CoverArchiveState({
    required this.activatedAtUtc,
    required this.firstWeek,
    this.decidedThrough,
    this.lastIssueNumber = 0,
  });

  final DateTime activatedAtUtc;

  /// The week the archive began in: its first possible issue.
  final CoverArchiveWeek firstWeek;

  /// The latest week decided (published or not); null before the first.
  final CoverArchiveWeek? decidedThrough;

  /// The latest issue number given (never reused).
  final int lastIssueNumber;

  /// The next week to decide.
  CoverArchiveWeek get nextWeek => decidedThrough?.next ?? firstWeek;
}

/// What the archive page shows.
@immutable
class CoverArchiveSnapshot {
  const CoverArchiveSnapshot({
    required this.state,
    required this.issues,
    required this.currentWeek,
  });

  /// Null until the archive begins.
  final CoverArchiveState? state;

  /// Finalized weeks, newest first.
  final List<CoverArchiveIssue> issues;

  /// The week in progress.
  final CoverArchiveWeek currentWeek;

  List<CoverArchiveIssue> get published =>
      issues.where((issue) => issue.isPublished).toList(growable: false);
}
