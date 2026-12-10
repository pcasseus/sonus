import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/repositories/chart_repository.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../services/hot100_bulletin_adapter.dart';
import '../services/magazine_cover_service.dart';
import 'current_chart_week.dart';

/// The finalized weekly charts Home reads (the shared read contract,
/// Phase 3): the Sonus Hot 100 and the Albums & EPs chart, newest week
/// first, exactly as stored.
@immutable
class FinalizedChartWeeks {
  const FinalizedChartWeeks({
    this.hot100 = const [],
    this.albums = const [],
    this.bulletinArtwork = const {},
    this.currentWeek,
  });

  static const FinalizedChartWeeks none = FinalizedChartWeeks();

  /// Finalized Sonus Hot 100 weeks, newest first.
  final List<ChartSnapshot> hot100;

  /// Finalized Albums & EPs weeks, newest first.
  final List<ChartSnapshot> albums;

  /// Library artwork of the songs This Week's Top 10 shows, by song id. A
  /// song without artwork, no longer in the library, or whose lookup failed
  /// is simply absent: its row shows the standard placeholder. Display
  /// only; never part of a chart.
  final Map<String, String> bulletinArtwork;

  /// EXPR-1.5-ACCEPTANCE item 8: the Songs chart week in progress, for
  /// This Week's Top 10; null without a current-week source. Covers never
  /// read it (they cite finalized weeks only, D1).
  final CurrentChartWeek? currentWeek;

  /// The chart history the cover rules read (D1: only finalized weeks).
  MagazineChartHistory get forCovers =>
      MagazineChartHistory(hot100: hot100, albums: albums);
}

/// Reads finalized chart weeks for Home. Read-only: it never finalizes,
/// reconciles or writes a chart (the week in progress, when read, is built
/// in memory by the existing provisional chart and never stored).
abstract interface class FinalizedChartWeeksReader {
  Future<FinalizedChartWeeks> read();
}

/// Reads finalized weeks straight from the chart store, so Home never
/// depends on the Hot 100 page's controller: its loading, its selected
/// chart type or the week it shows.
///
/// Weeks are finalized by the existing Charts pipeline only. A week still
/// being finalized simply appears on the next read.
///
/// With a [library], the Bulletin's song artwork is looked up as well:
/// read-only, failure-tolerant and bounded (see [bulletinArtworkTimeout]).
class RepositoryFinalizedChartWeeksReader implements FinalizedChartWeeksReader {
  const RepositoryFinalizedChartWeeksReader(
    this._charts, {
    this.weeks = defaultWeeks,
    this.library,
    this.currentWeek,
  });

  /// EXPR-1.5-ACCEPTANCE item 8: the Songs chart week in progress, for
  /// This Week's Top 10 (it replaced B7's lifetime Sonus 100 week close
  /// there). Read alongside the finalized weeks. Without it the section
  /// shows the latest finalized week. A failed read is the same as none.
  final Future<CurrentChartWeek> Function()? currentWeek;

  /// Enough weeks for last week's Top 10 and for cover chart facts, which
  /// come only from weeks ending in the current or the previous month (D1).
  static const int defaultWeeks = 12;

  /// The Top 10 never waits longer than this for its artwork; past it,
  /// the rows show the placeholder until the next read.
  static const Duration bulletinArtworkTimeout = Duration(seconds: 2);

  final ChartRepository _charts;

  /// Where the Top 10's song artwork is looked up; none without it.
  final LibraryQueryRepository? library;

  /// The newest finalized weeks read per chart.
  final int weeks;

  @override
  Future<FinalizedChartWeeks> read() async {
    // Both charts are read together (startup performance, App Update 1.4:
    // each week's entries are read one after another, so reading the
    // charts in turn doubled the wait on a busy database), and the week in
    // progress alongside them. The Top 10's artwork lookups start as soon
    // as its week is known, alongside the albums read.
    final current = _readCurrentWeek();
    final hot100Read = _charts.getHistory(ChartType.songs, limit: weeks);
    final albumsRead = _charts.getHistory(ChartType.albums, limit: weeks);
    // Handled here, so an albums error that comes while the Hot 100 is still
    // read (or after it failed) is never reported as uncaught; it is still
    // thrown below when the Hot 100 succeeded, as before.
    unawaited(albumsRead.then<void>((_) {}, onError: (Object _) {}));
    final hot100 = _finalized(await hot100Read, ChartType.songs);
    final currentWeek = await current;
    final artwork = _bulletinArtwork(
      Hot100BulletinAdapter.shownSongIds(hot100, current: currentWeek),
    );
    final albums = await albumsRead;
    return FinalizedChartWeeks(
      hot100: hot100,
      albums: _finalized(albums, ChartType.albums),
      bulletinArtwork: await artwork,
      currentWeek: currentWeek,
    );
  }

  /// The week in progress, or null without a source or when it failed.
  Future<CurrentChartWeek?> _readCurrentWeek() async {
    final read = currentWeek;
    if (read == null) return null;
    try {
      return await read();
    } catch (error, stackTrace) {
      _log(error, stackTrace);
      return null;
    }
  }

  /// The song's usual artwork for each of [songIds] (the songs the Top 10
  /// shows), exactly as the Sonus 100 page's song rows use it (`LibraryTrack.artworkPath`, never
  /// a Single's own cover). One primary-key lookup per shown song (at most
  /// 10, run together; the library offers no lookup by many ids). Never
  /// throws: a failed or slow lookup only leaves its songs out.
  Future<Map<String, String>> _bulletinArtwork(List<String> songIds) async {
    final library = this.library;
    if (library == null) return const {};
    if (songIds.isEmpty) return const {};

    Future<(String, String?)> lookUp(String songId) async {
      try {
        final path = (await library.getTrackById(songId))?.artworkPath?.trim();
        return (songId, path == null || path.isEmpty ? null : path);
      } catch (error, stackTrace) {
        _log(error, stackTrace);
        return (songId, null);
      }
    }

    try {
      final found = await Future.wait([
        for (final songId in songIds) lookUp(songId),
      ]).timeout(bulletinArtworkTimeout);
      return Map.unmodifiable({
        for (final (songId, path) in found) songId: ?path,
      });
    } catch (error, stackTrace) {
      _log(error, stackTrace);
      return const {};
    }
  }

  static void _log(Object error, StackTrace stackTrace) {
    developer.log(
      "This Week's Top 10 could not be read in full for Home "
      '(${error.runtimeType})',
      name: 'sonus.homecoming',
      level: 900,
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Only finalized weeks of [type], newest first (the store already
  /// returns them so; kept explicit so a live week can never be shown).
  static List<ChartSnapshot> _finalized(
    List<ChartSnapshot> snapshots,
    ChartType type,
  ) {
    final kept = [
      for (final snapshot in snapshots)
        if (snapshot.chartType == type && snapshot.isFinalized) snapshot,
    ]..sort((a, b) => b.weekStartUtc.compareTo(a.weekStartUtc));
    return List.unmodifiable(kept);
  }
}
