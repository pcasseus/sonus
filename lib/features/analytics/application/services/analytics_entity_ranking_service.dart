// ignore_for_file: prefer_initializing_formals

import '../../domain/entities/qualified_play.dart';
import '../../domain/repositories/qualified_play_repository.dart';
import '../models/analytics_entity_rankings.dart';
import '../models/analytics_period.dart';
import '../models/analytics_ranked_entity.dart';
import 'analytics_time_window_resolver.dart';
import 'listening_artist_attribution.dart';

/// Each song's lifetime stream adjustment from Chart Administration
/// (adjustments and resets in force; negative), by song id.
typedef LifetimeStreamAdjustments = Future<Map<String, int>> Function();

class AnalyticsEntityRankingService {
  const AnalyticsEntityRankingService({
    required QualifiedPlayRepository qualifiedPlays,
    AnalyticsTimeWindowResolver timeWindowResolver =
        const AnalyticsTimeWindowResolver(),
    ListeningArtistAttribution? artistAttribution,
    LifetimeStreamAdjustments? lifetimeAdjustments,
  }) : _qualifiedPlays = qualifiedPlays,
       _timeWindowResolver = timeWindowResolver,
       _artistAttribution = artistAttribution,
       _lifetimeAdjustments = lifetimeAdjustments;

  final QualifiedPlayRepository _qualifiedPlays;
  final AnalyticsTimeWindowResolver _timeWindowResolver;
  final ListeningArtistAttribution? _artistAttribution;

  /// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): lifetime rankings
  /// use the corrected totals, as the Sonus 100 does. Session removals are
  /// already left out of the plays; adjustments and resets are applied
  /// here, to the lifetime period only (a correction is not a listen in
  /// any day, week, month or year).
  final LifetimeStreamAdjustments? _lifetimeAdjustments;

  Future<AnalyticsEntityRankings> load({
    required AnalyticsPeriod period,
    required DateTime referenceLocal,
    int? limit,
  }) async {
    if (limit != null && limit <= 0) {
      throw ArgumentError.value(
        limit,
        'limit',
        'Must be greater than zero when provided.',
      );
    }

    final window = _timeWindowResolver.resolve(
      period: period,
      referenceLocal: referenceLocal,
    );

    final plays = await _qualifiedPlays.getAll(
      qualifiedAtOrAfter: window.startUtc,
      qualifiedBefore: window.endUtc,
    );

    final attributor = await ArtistAttributor.of(_artistAttribution);
    String artistOf(QualifiedPlay play) =>
        attributor.artistFor(artistId: play.artistId, albumId: play.albumId);

    final adjustments = period == AnalyticsPeriod.lifetime
        ? await _lifetimeAdjustments?.call() ?? const <String, int>{}
        : const <String, int>{};
    // Each adjusted song's release and artist, from its own plays.
    final adjustedPlays = <String, QualifiedPlay>{
      for (final play in plays)
        if (adjustments.containsKey(play.songId)) play.songId: play,
    };
    Map<String, int> adjustmentsBy(String Function(QualifiedPlay) entityOf) {
      final out = <String, int>{};
      for (final MapEntry(key: song, value: delta) in adjustments.entries) {
        final play = adjustedPlays[song];
        if (play == null) continue;
        final entity = entityOf(play);
        out[entity] = (out[entity] ?? 0) + delta;
      }
      return out;
    }

    return AnalyticsEntityRankings(
      period: period,
      window: window,
      songs: _rank(
        plays,
        (play) => play.songId,
        limit: limit,
        adjustments: adjustmentsBy((play) => play.songId),
      ),
      artists: _rank(
        plays,
        artistOf,
        limit: limit,
        adjustments: adjustmentsBy(artistOf),
      ),
      albums: _rank(
        plays,
        (play) => play.albumId,
        limit: limit,
        adjustments: adjustmentsBy((play) => play.albumId),
      ),
      albumEditions: _rank(
        plays,
        (play) => play.albumEditionId,
        limit: limit,
        adjustments: adjustmentsBy((play) => play.albumEditionId),
      ),
    );
  }

  List<AnalyticsRankedEntity> _rank(
    List<QualifiedPlay> plays,
    String Function(QualifiedPlay play) entityIdFor, {
    required int? limit,
    Map<String, int> adjustments = const {},
  }) {
    final aggregates = <String, _MutableRanking>{};

    for (final play in plays) {
      final entityId = entityIdFor(play);
      final qualifiedAt = play.qualifiedAt.toUtc();

      final existing = aggregates[entityId];

      if (existing == null) {
        aggregates[entityId] = _MutableRanking(
          entityId: entityId,
          qualifiedStreamCount: 1,
          firstQualifiedAt: qualifiedAt,
          lastQualifiedAt: qualifiedAt,
        );

        continue;
      }

      existing.qualifiedStreamCount++;

      if (qualifiedAt.isBefore(existing.firstQualifiedAt)) {
        existing.firstQualifiedAt = qualifiedAt;
      }

      if (qualifiedAt.isAfter(existing.lastQualifiedAt)) {
        existing.lastQualifiedAt = qualifiedAt;
      }
    }

    for (final MapEntry(key: entity, value: delta) in adjustments.entries) {
      final ranking = aggregates[entity];
      if (ranking == null) continue;
      ranking.qualifiedStreamCount += delta;
      // A total corrected to nothing leaves the ranking.
      if (ranking.qualifiedStreamCount <= 0) aggregates.remove(entity);
    }

    final rankings = aggregates.values
        .map(
          (entry) => AnalyticsRankedEntity(
            entityId: entry.entityId,
            qualifiedStreamCount: entry.qualifiedStreamCount,
            firstQualifiedAt: entry.firstQualifiedAt,
            lastQualifiedAt: entry.lastQualifiedAt,
          ),
        )
        .toList();

    rankings.sort((a, b) {
      final streamComparison = b.qualifiedStreamCount.compareTo(
        a.qualifiedStreamCount,
      );

      if (streamComparison != 0) {
        return streamComparison;
      }

      final recentComparison = b.lastQualifiedAt.compareTo(a.lastQualifiedAt);

      if (recentComparison != 0) {
        return recentComparison;
      }

      return a.entityId.compareTo(b.entityId);
    });

    if (limit == null || rankings.length <= limit) {
      return List<AnalyticsRankedEntity>.unmodifiable(rankings);
    }

    return List<AnalyticsRankedEntity>.unmodifiable(rankings.take(limit));
  }
}

class _MutableRanking {
  _MutableRanking({
    required this.entityId,
    required this.qualifiedStreamCount,
    required this.firstQualifiedAt,
    required this.lastQualifiedAt,
  });

  final String entityId;

  int qualifiedStreamCount;
  DateTime firstQualifiedAt;
  DateTime lastQualifiedAt;
}
