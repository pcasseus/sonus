// ignore_for_file: prefer_initializing_formals

import '../../domain/entities/qualified_play.dart';
import '../../domain/repositories/qualified_play_corrections.dart';
import '../../domain/repositories/qualified_play_repository.dart';
import '../models/analytics_period.dart';
import '../models/analytics_summary.dart';
import '../models/analytics_time_window.dart';
import 'analytics_time_window_resolver.dart';
import 'listening_artist_attribution.dart';

class AnalyticsSummaryService {
  const AnalyticsSummaryService({
    required QualifiedPlayRepository qualifiedPlays,
    AnalyticsTimeWindowResolver timeWindowResolver =
        const AnalyticsTimeWindowResolver(),
    ListeningArtistAttribution? artistAttribution,
  }) : _qualifiedPlays = qualifiedPlays,
       _timeWindowResolver = timeWindowResolver,
       _artistAttribution = artistAttribution;

  final QualifiedPlayRepository _qualifiedPlays;
  final AnalyticsTimeWindowResolver _timeWindowResolver;
  final ListeningArtistAttribution? _artistAttribution;

  Future<AnalyticsSummary> load({
    required AnalyticsPeriod period,
    required DateTime referenceLocal,
  }) async {
    final window = _timeWindowResolver.resolve(
      period: period,
      referenceLocal: referenceLocal,
    );

    final plays = await _qualifiedPlays.getAll(
      qualifiedAtOrAfter: window.startUtc,
      qualifiedBefore: window.endUtc,
    );
    // CHART-ADMIN PHASE 3: a qualification correction removes streams,
    // never listening time. Minutes come from every qualified play.
    final source = _qualifiedPlays;
    final listened = source is AllQualifiedPlays
        ? await (source as AllQualifiedPlays).getAllQualified(
            qualifiedAtOrAfter: window.startUtc,
            qualifiedBefore: window.endUtc,
          )
        : plays;

    return _buildSummary(
      period: period,
      window: window,
      plays: plays,
      listened: listened,
      attributor: await ArtistAttributor.of(_artistAttribution),
    );
  }

  AnalyticsSummary _buildSummary({
    required AnalyticsPeriod period,
    required AnalyticsTimeWindow window,
    required List<QualifiedPlay> plays,
    required List<QualifiedPlay> listened,
    required ArtistAttributor attributor,
  }) {
    final songIds = <String>{};
    final artistIds = <String>{};
    final albumIds = <String>{};

    var totalListeningMilliseconds = 0;

    DateTime? firstQualifiedAt;
    DateTime? lastQualifiedAt;

    for (final play in plays) {
      songIds.add(play.songId);
      artistIds.add(
        attributor.artistFor(artistId: play.artistId, albumId: play.albumId),
      );
      albumIds.add(play.albumId);

      final qualifiedAt = play.qualifiedAt.toUtc();

      if (firstQualifiedAt == null || qualifiedAt.isBefore(firstQualifiedAt)) {
        firstQualifiedAt = qualifiedAt;
      }

      if (lastQualifiedAt == null || qualifiedAt.isAfter(lastQualifiedAt)) {
        lastQualifiedAt = qualifiedAt;
      }
    }

    for (final play in listened) {
      totalListeningMilliseconds += play.listenedDuration.inMilliseconds;
    }

    return AnalyticsSummary(
      period: period,
      window: window,
      qualifiedStreamCount: plays.length,
      qualifiedListeningDuration: Duration(
        milliseconds: totalListeningMilliseconds,
      ),
      distinctSongCount: songIds.length,
      distinctArtistCount: artistIds.length,
      distinctAlbumCount: albumIds.length,
      firstQualifiedAt: firstQualifiedAt,
      lastQualifiedAt: lastQualifiedAt,
    );
  }
}
