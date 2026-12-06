// Phase 1 cover values for the Homecoming presentation tests. Every name
// and number is the fixture's own.
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

final MagazineMonth december = MagazineMonth(2026, 12);
final MagazineMonth november = MagazineMonth(2026, 11);

MagazinePeriodStatus _status(MagazineMonth m) => m == december
    ? MagazinePeriodStatus.monthToDate
    : MagazinePeriodStatus.completedMonth;

MagazineCoverFact coverFact(
  MagazineFactKind kind,
  MagazineMonth month, {
  int? count,
  Duration? duration,
  MagazineCoverSubject? subject,
}) => MagazineCoverFact(
  kind: kind,
  source: switch (kind) {
    MagazineFactKind.periodListeningTime =>
      MagazineFactSource.listeningSegments,
    MagazineFactKind.hot100Peak || MagazineFactKind.hot100WeeksAtNumberOne =>
      MagazineFactSource.finalizedHot100,
    MagazineFactKind.albumsChartPeak ||
    MagazineFactKind.albumsChartWeeksAtNumberOne =>
      MagazineFactSource.finalizedAlbumsChart,
    _ => MagazineFactSource.qualifiedPlays,
  },
  month: month,
  status: _status(month),
  count: count,
  duration: duration,
  subject: subject,
);

RankedMagazineCover rankedCover(
  MagazineCoverTemplate template,
  MagazineCoverSubject subject, {
  required int streams,
  MagazineMonth? month,
  List<MagazineCoverFact> extra = const [],
  bool outright = true,
}) {
  final m = month ?? december;
  return RankedMagazineCover(
    template: template,
    featuredMonth: m,
    status: _status(m),
    eligibility: m == december
        ? MagazineCoverEligibility.currentMonth
        : MagazineCoverEligibility.previousMonthFallback,
    subject: subject,
    qualifiedStreams: streams,
    isOutrightLeader: outright,
    facts: [
      coverFact(MagazineFactKind.periodStreams, m, count: streams),
      ...extra,
    ],
  );
}

/// "The same as the peak": the fixtures' live position defaults to their
/// finalized peak, so covers keep the figures they always had (App Update
/// 1.4 final release: covers show the live position, not the peak).
const int samePeak = -1;

RankedMagazineCover artistCover({
  String id = 'artist-mira',
  String name = 'Mira Solenne',
  int streams = 1204,
  Duration? listening = const Duration(hours: 6, minutes: 12),
  MagazineMonth? month,
  bool historical = false,
  String? artworkPath,
  String? chartedSong,
  int? chartedRank,
}) {
  final m = month ?? december;
  return rankedCover(
    MagazineCoverTemplate.artist,
    MagazineCoverSubject(
      entityId: id,
      title: name,
      artistId: id,
      artistName: historical ? null : name,
      artworkPath: artworkPath,
      isHistorical: historical,
      isAvailable: !historical,
    ),
    streams: streams,
    month: m,
    extra: [
      if (listening != null)
        coverFact(MagazineFactKind.periodListeningTime, m, duration: listening),
      coverFact(
        MagazineFactKind.artistTopSong,
        m,
        count: 210,
        subject: const MagazineCoverSubject(
          entityId: 'song-glass',
          title: 'Glass Hour',
        ),
      ),
      if (chartedSong != null && chartedRank != null)
        coverFact(
          MagazineFactKind.artistHot100Standing,
          m,
          count: chartedRank,
          subject: MagazineCoverSubject(entityId: 'song-x', title: chartedSong),
        ),
    ],
  );
}

RankedMagazineCover songCover({
  String id = 'song-glass',
  String title = 'Glass Hour',
  String artistName = 'Mira Solenne',
  int streams = 312,
  int? peak = 1,
  int weeksAtOne = 2,
  int? now = samePeak,
  Duration? length = const Duration(minutes: 3, seconds: 12),
  MagazineMonth? month,
  String? artworkPath,
}) {
  final m = month ?? december;
  final live = now == samePeak ? peak : now;
  return rankedCover(
    MagazineCoverTemplate.song,
    MagazineCoverSubject(
      entityId: id,
      title: title,
      artistId: 'artist-mira',
      artistName: artistName,
      artworkPath: artworkPath,
      duration: length,
    ),
    streams: streams,
    month: m,
    extra: [
      if (peak != null) coverFact(MagazineFactKind.hot100Peak, m, count: peak),
      if (weeksAtOne > 0)
        coverFact(
          MagazineFactKind.hot100WeeksAtNumberOne,
          m,
          count: weeksAtOne,
        ),
      if (live != null)
        coverFact(MagazineFactKind.hot100Standing, m, count: live),
    ],
  );
}

MagazineCoverSubject releaseSubject({
  String id = 'album-nightglass',
  String title = 'Nightglass',
  String artistName = 'Mira Solenne',
  ReleaseFormat? format = ReleaseFormat.album,
  int? trackCount = 12,
  Duration? length = const Duration(minutes: 45, seconds: 22),
  String? genre = 'Electronic',
  String? artworkPath,
}) => MagazineCoverSubject(
  entityId: id,
  title: title,
  artistId: 'artist-mira',
  artistName: artistName,
  artworkPath: artworkPath,
  releaseFormat: format,
  trackCount: trackCount,
  duration: length,
  genre: genre,
);

RankedMagazineCover albumCover({
  String id = 'album-nightglass',
  String title = 'Nightglass',
  String artistName = 'Mira Solenne',
  ReleaseFormat? format = ReleaseFormat.album,
  int streams = 486,
  int? peak = 4,
  int weeksAtOne = 0,
  int? now = samePeak,
  int? trackCount = 12,
  Duration? length = const Duration(minutes: 45, seconds: 22),
  String? genre = 'Electronic',
  bool outright = true,
  MagazineMonth? month,
  String? artworkPath,
}) {
  final m = month ?? december;
  final live = now == samePeak ? peak : now;
  return rankedCover(
    MagazineCoverTemplate.album,
    releaseSubject(
      id: id,
      title: title,
      artistName: artistName,
      format: format,
      trackCount: trackCount,
      length: length,
      genre: genre,
      artworkPath: artworkPath,
    ),
    streams: streams,
    month: m,
    outright: outright,
    extra: [
      if (peak != null)
        coverFact(MagazineFactKind.albumsChartPeak, m, count: peak),
      if (weeksAtOne > 0)
        coverFact(
          MagazineFactKind.albumsChartWeeksAtNumberOne,
          m,
          count: weeksAtOne,
        ),
      if (live != null)
        coverFact(MagazineFactKind.albumsStanding, m, count: live),
    ],
  );
}

MagazineIssueSnapshot issueOf(List<MagazineCover> covers) =>
    MagazineIssueSnapshot(
      issue: MagazineIssue(month: december),
      covers: covers,
      outcomes: const [],
    );

MagazineIssueSnapshot threeCoverIssue() =>
    issueOf([artistCover(), songCover(), albumCover()]);
