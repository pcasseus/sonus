// ignore_for_file: prefer_initializing_formals

import '../../../analytics/domain/entities/qualified_play.dart';
import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../models/heavy_rotation.dart';
import '../models/magazine_month.dart';

/// The thresholds of decision D5, in one place.
abstract final class HeavyRotationRules {
  /// A song needs at least this many qualified streams in the month.
  static const int minimumMonthStreams = 2;

  /// Fewer eligible current-month songs than this is "insufficient": the
  /// previous month's favourites are shown instead, when there are any.
  static const int minimumCurrentEntries = 3;

  /// Most songs listed.
  static const int maximumEntries = 10;

  /// Length of the recent-listening window, in calendar days.
  static const int recentDays = 7;
}

/// Heavy Rotation (decision D5, as modified by the user): the current
/// calendar month's song favourites. Read only.
///
/// - Pool: songs with at least 2 qualified streams in the month. Blocked
///   songs and songs no longer in the library are skipped (the original
///   Home rule); unavailable songs stay, marked not playable.
/// - Order: month streams (primary); then streams in the 7 calendar days
///   before loading (the recent signal, used only to break ties); then the
///   latest qualified play in the month; then song id.
/// - Recent streams are never added to month streams.
/// - With fewer than 3 eligible songs this month, the previous month's
///   favourites (same pool rule, ordered by month streams, latest play,
///   id) are shown, labelled with that month. With none last month either,
///   whatever this month has is shown; with nothing at all, the list is
///   empty.
class HeavyRotationService {
  const HeavyRotationService({
    required LibraryQueryRepository library,
    required QualifiedPlayRepository qualifiedPlays,
  }) : _library = library,
       _qualifiedPlays = qualifiedPlays;

  final LibraryQueryRepository _library;
  final QualifiedPlayRepository _qualifiedPlays;

  Future<HeavyRotationSnapshot> load({required DateTime referenceLocal}) async {
    final current = MagazineMonth.containing(referenceLocal);
    final previous = current.previous;

    // Calendar days, so a DST change cannot shorten or stretch the window.
    final recentStartLocal = DateTime(
      referenceLocal.year,
      referenceLocal.month,
      referenceLocal.day - HeavyRotationRules.recentDays,
      referenceLocal.hour,
      referenceLocal.minute,
      referenceLocal.second,
      referenceLocal.millisecond,
      referenceLocal.microsecond,
    );
    final recentStartUtc = recentStartLocal.toUtc();
    final recentEndUtc = referenceLocal.toUtc();

    final currentWindow = current.window;
    final currentPlays = await _qualifiedPlays.getAll(
      qualifiedAtOrAfter: currentWindow.startUtc,
      qualifiedBefore: currentWindow.endUtc,
    );
    final recentPlays = await _qualifiedPlays.getAll(
      qualifiedAtOrAfter: recentStartUtc,
      qualifiedBefore: recentEndUtc,
    );
    final recentBySong = <String, int>{};
    for (final play in recentPlays) {
      recentBySong[play.songId] = (recentBySong[play.songId] ?? 0) + 1;
    }

    final currentEntries = await _rank(currentPlays, recent: recentBySong);

    HeavyRotationSnapshot snapshot(
      MagazineMonth month,
      HeavyRotationBasis basis,
      List<HeavyRotationEntry> entries,
    ) => HeavyRotationSnapshot(
      month: month,
      status: month == current
          ? MagazinePeriodStatus.monthToDate
          : MagazinePeriodStatus.completedMonth,
      basis: basis,
      entries: List.unmodifiable(entries),
      recentWindowStartUtc: recentStartUtc,
      recentWindowEndUtc: recentEndUtc,
    );

    if (currentEntries.length >= HeavyRotationRules.minimumCurrentEntries) {
      return snapshot(current, HeavyRotationBasis.currentMonth, currentEntries);
    }

    final previousWindow = previous.window;
    final previousEntries = await _rank(
      await _qualifiedPlays.getAll(
        qualifiedAtOrAfter: previousWindow.startUtc,
        qualifiedBefore: previousWindow.endUtc,
      ),
      recent: const {},
    );
    if (previousEntries.isNotEmpty) {
      return snapshot(
        previous,
        HeavyRotationBasis.previousMonthFallback,
        previousEntries,
      );
    }

    return snapshot(current, HeavyRotationBasis.currentMonth, currentEntries);
  }

  Future<List<HeavyRotationEntry>> _rank(
    List<QualifiedPlay> plays, {
    required Map<String, int> recent,
  }) async {
    final tallies = <String, _Tally>{};
    for (final play in plays) {
      final tally = tallies.putIfAbsent(play.songId, () => _Tally());
      tally.streams++;
      final at = play.qualifiedAt.toUtc();
      final last = tally.lastQualifiedAt;
      if (last == null || at.isAfter(last)) tally.lastQualifiedAt = at;
    }

    final pool =
        tallies.entries
            .where(
              (e) => e.value.streams >= HeavyRotationRules.minimumMonthStreams,
            )
            .toList()
          ..sort((a, b) {
            final byMonth = b.value.streams.compareTo(a.value.streams);
            if (byMonth != 0) return byMonth;
            final byRecent = (recent[b.key] ?? 0).compareTo(recent[a.key] ?? 0);
            if (byRecent != 0) return byRecent;
            final byLatest = b.value.lastQualifiedAt!.compareTo(
              a.value.lastQualifiedAt!,
            );
            if (byLatest != 0) return byLatest;
            return a.key.compareTo(b.key);
          });

    final entries = <HeavyRotationEntry>[];
    for (final MapEntry(key: songId, value: tally) in pool) {
      if (entries.length >= HeavyRotationRules.maximumEntries) break;
      final track = await _library.getTrackById(songId);
      if (track == null || track.isBlocked) continue;
      entries.add(
        HeavyRotationEntry(
          track: track,
          rank: entries.length + 1,
          monthStreams: tally.streams,
          recentStreams: recent[songId] ?? 0,
          lastQualifiedAt: tally.lastQualifiedAt!,
          isPlayable: PlaybackCoordinator.isPlayable(track),
        ),
      );
    }
    return entries;
  }
}

class _Tally {
  int streams = 0;
  DateTime? lastQualifiedAt;
}
