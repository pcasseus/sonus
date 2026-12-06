import '../../../charts/application/services/all_time_chart_service.dart';
import '../../../charts/domain/entities/chart_entry.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/models/chart_view_size.dart';

/// The current Sonus chart standings the magazine cites (App Update 1.4
/// final release): the Hot 100 and Albums & EPs career standings, the view
/// the Charts page opens on and labels current. Never a finalized weekly
/// chart, and never stored: read again with every cover load, so a rank is
/// never shown stale. Read only; ranked exactly as the Charts page ranks.
class LiveChartStandings {
  LiveChartStandings({
    required List<ChartEntry> hot100,
    required List<ChartEntry> albums,
    required this.readAt,
  }) : _hot100 = {
         for (final entry in hot100)
           if (entry.isOfficiallyCharting) entry.entity.entityId: entry,
       },
       _albums = {
         for (final entry in albums)
           if (entry.isOfficiallyCharting) entry.entity.entityId: entry,
       },
       _hot100Order = [
         for (final entry in hot100)
           if (entry.isOfficiallyCharting) entry,
       ]..sort((a, b) => a.rank.compareTo(b.rank));

  static final LiveChartStandings none = LiveChartStandings(
    hot100: const [],
    albums: const [],
    readAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );

  final Map<String, ChartEntry> _hot100;
  final Map<String, ChartEntry> _albums;
  final List<ChartEntry> _hot100Order;

  /// When the standings were read.
  final DateTime readAt;

  /// The song's position on the Hot 100 now (#1-100), or null when it is
  /// not on it.
  int? hot100Rank(String songId) => _hot100[songId]?.rank;

  /// The release's position on Albums & EPs now (#1-100), or null.
  int? albumsRank(String releaseId) => _albums[releaseId]?.rank;

  /// The artist's highest-placed song on the Hot 100 now, by the song's
  /// credited artist; null when none of their songs is on it. Sonus has no
  /// artist chart: this is a song position, and is labelled as one.
  ChartEntry? bestHot100SongBy(String artistId) {
    for (final entry in _hot100Order) {
      if (entry.entity.artistId == artistId) return entry;
    }
    return null;
  }
}

/// Reads [LiveChartStandings].
abstract interface class LiveChartStandingsReader {
  Future<LiveChartStandings> read({required DateTime referenceLocal});
}

/// The standings from the existing career chart service, built with the
/// same inputs as the Charts page's (`ChartsScope`), top 100 of each.
class CareerChartStandingsReader implements LiveChartStandingsReader {
  const CareerChartStandingsReader(this._service);

  final AllTimeChartService _service;

  @override
  Future<LiveChartStandings> read({required DateTime referenceLocal}) async {
    final charts = await Future.wait([
      _service.load(
        chartType: ChartType.songs,
        referenceLocal: referenceLocal,
        viewSize: ChartViewSize.top100,
        includeStats: false,
      ),
      _service.load(
        chartType: ChartType.albums,
        referenceLocal: referenceLocal,
        viewSize: ChartViewSize.top100,
        includeStats: false,
      ),
    ]);
    return LiveChartStandings(
      hot100: charts[0].entries,
      albums: charts[1].entries,
      readAt: referenceLocal.toUtc(),
    );
  }
}
