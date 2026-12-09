// A realistic Sonus Pulse month for the Insights artwork rails (EXPR-1.5
// acceptance items 15-17): twelve tracks by six artists on six releases
// (one of them in two editions under one album id), played on most days of
// November 2026, with October as an eligible comparison so rank movement
// shows. Fictional names only; artwork is the generated baseline set.
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period.dart';
import 'package:sonus_next/features/analytics/application/models/pulse/pulse_period_data.dart';
import 'package:sonus_next/features/analytics/application/services/pulse/pulse_entity_directory.dart';
import 'package:sonus_next/features/analytics/application/services/pulse/pulse_insights_service.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

/// "Now" for the fixture: the last afternoon of November 2026.
final DateTime railsNow = DateTime(2026, 11, 30, 18);

/// The first recorded session.
final DateTime railsFirstHistory = DateTime(2026, 9, 1, 9);

class RailsTrack {
  const RailsTrack(this.id, this.title, this.artist, this.release, this.weight);

  final String id;
  final String title;
  final String artist;
  final String release;

  /// How often it plays in November (October uses [octoberWeight]).
  final int weight;

  int get octoberWeight => 13 - weight;
}

const List<RailsTrack> railsTracks = [
  RailsTrack('t1', 'Glass Horizon', 'a1', 'r1', 12),
  RailsTrack('t2', 'Low Tide Letters', 'a2', 'r2', 11),
  RailsTrack('t3', 'Overpass at Dawn', 'a3', 'r3', 10),
  RailsTrack('t4', 'Paper Satellites', 'a1', 'r1', 9),
  RailsTrack('t5', 'Velvet Static', 'a4', 'r4', 8),
  RailsTrack('t6', 'Harbour Lights', 'a2', 'r2', 7),
  RailsTrack('t7', 'Northbound', 'a5', 'r5', 6),
  RailsTrack('t8', 'Small Hours', 'a1', 'r6', 5),
  RailsTrack('t9', 'Copper Moon', 'a6', 'r3', 4),
  RailsTrack('t10', 'Signal Fire', 'a3', 'r3', 3),
  RailsTrack('t11', 'Afterglow Avenue', 'a4', 'r4', 2),
  RailsTrack('t12', 'Quiet Machines', 'a5', 'r5', 1),
];

const Map<String, String> railsArtists = {
  'a1': 'Ada Lune',
  'a2': 'Mira Solenne',
  'a3': 'Juno Park',
  'a4': 'The Velvet Hours',
  'a5': 'Kai Reverie',
  'a6': 'Nova Ashby',
};

/// (title, artist, format label or null).
const Map<String, (String, String, String?)> railsReleases = {
  'r1': ('Glass Horizon', 'a1', 'Album'),
  'r2': ('Low Tide Letters (Deluxe)', 'a2', 'Album'),
  'r3': ('Overpass', 'a3', 'EP'),
  'r4': ('Velvet Static', 'a4', 'Album'),
  'r5': ('Northbound', 'a5', 'EP'),
  'r6': ('Small Hours', 'a1', null),
};

/// A day of [period] on which [track] plays, and how much.
PulseMetrics? _dayMetrics(RailsTrack track, int index, DateTime day, int w) {
  if ((day.day * 7 + index * 3) % 11 >= 4 + w ~/ 2) return null;
  final streams = 1 + (day.day + index + w) % (1 + w ~/ 3);
  return PulseMetrics(
    listened: Duration(seconds: streams * (170 + index * 23) + day.day * 7),
    streams: streams,
    allPlays: streams + (day.day % 4 == 0 ? 1 : 0),
  );
}

PulseMetrics _add(PulseMetrics a, PulseMetrics b) => PulseMetrics(
  listened: a.listened + b.listened,
  streams: a.streams + b.streams,
  allPlays: a.allPlays + b.allPlays,
);

/// The Pulse data of [period]: November and October hold listening, every
/// other period is empty.
PulsePeriodData railsPeriodData(PulsePeriod period) {
  final listening =
      period == PulsePeriod.month(2026, 11) ||
      period == PulsePeriod.month(2026, 10) ||
      period == PulsePeriod.year(2026);
  final today = DateTime(railsNow.year, railsNow.month, railsNow.day);
  final first = DateTime(
    railsFirstHistory.year,
    railsFirstHistory.month,
    railsFirstHistory.day,
  );
  final entity = {
    for (final kind in PulseEntityKind.values) kind: <String, PulseMetrics>{},
  };
  final entityDays = {
    for (final kind in PulseEntityKind.values)
      kind: <String, Map<DateTime, PulseMetrics>>{},
  };
  final last = {
    for (final kind in PulseEntityKind.values) kind: <String, DateTime>{},
  };
  final days = <PulseDay>[];
  var totals = PulseMetrics.zero;
  for (final day in period.days) {
    final state = day.isAfter(today)
        ? PulseDayState.future
        : day.isBefore(first)
        ? PulseDayState.beforeHistory
        : PulseDayState.recorded;
    var dayTotal = PulseMetrics.zero;
    final inListening =
        listening &&
        state == PulseDayState.recorded &&
        (day.month == 11 || day.month == 10);
    if (inListening) {
      for (var i = 0; i < railsTracks.length; i++) {
        final t = railsTracks[i];
        final m = _dayMetrics(
          t,
          i,
          day,
          day.month == 11 ? t.weight : t.octoberWeight,
        );
        if (m == null) continue;
        dayTotal = _add(dayTotal, m);
        for (final (kind, id) in [
          (PulseEntityKind.track, t.id),
          (PulseEntityKind.artist, t.artist),
          (PulseEntityKind.release, t.release),
        ]) {
          entity[kind]![id] = _add(entity[kind]![id] ?? PulseMetrics.zero, m);
          final byDay = entityDays[kind]!.putIfAbsent(id, () => {});
          byDay[day] = _add(byDay[day] ?? PulseMetrics.zero, m);
          last[kind]![id] = DateTime(day.year, day.month, day.day, 20).toUtc();
        }
      }
    }
    totals = _add(totals, dayTotal);
    days.add(PulseDay(localDate: day, state: state, metrics: dayTotal));
  }

  PulseComparison comparison(PulsePeriod p) {
    final eligible = !p.startLocal.isBefore(first);
    if (!eligible) {
      return PulseComparison(
        period: p,
        availability: PulseComparisonAvailability.notEnoughHistory,
        totals: null,
      );
    }
    final other = p == period ? null : _comparisonDays(p);
    return PulseComparison(
      period: p,
      availability: PulseComparisonAvailability.available,
      totals: other?.$1 ?? PulseMetrics.zero,
      days: other?.$2 ?? [for (final _ in p.days) PulseMetrics.zero],
      overview: PulseOverview.zero,
    );
  }

  final heard = entity[PulseEntityKind.track]!.keys.toSet();
  return PulsePeriodData(
    period: period,
    firstHistoryAt: railsFirstHistory.toUtc(),
    totals: totals,
    days: days,
    hours: [
      for (var h = 0; h < 24; h++)
        PulseHour(hour: h, listened: Duration.zero, streams: 0),
    ],
    previous: comparison(period.previous),
    samePeriodLastYear: comparison(period.samePeriodLastYear),
    behavior: null,
    entityTotals: entity,
    entityLastActivity: last,
    entityDays: entityDays,
    releasesOffRankings: const {},
    trackArtists: {
      for (final t in railsTracks)
        if (heard.contains(t.id)) t.id: t.artist,
    },
    trackReleases: {
      for (final t in railsTracks)
        if (heard.contains(t.id)) t.id: t.release,
    },
  );
}

/// [p]'s totals and per-day metrics, for a comparison ghost.
(PulseMetrics, List<PulseMetrics>)? _comparisonDays(PulsePeriod p) {
  if (p != PulsePeriod.month(2026, 10)) return null;
  final data = railsPeriodData(p);
  return (data.totals, [for (final d in data.days) d.metrics]);
}

class RailsPulseLoader implements PulsePeriodLoader, PulseLifetimeLoader {
  @override
  Future<DateTime?> firstHistoryAt() async => railsFirstHistory.toUtc();

  @override
  Future<PulsePeriodData> load(PulsePeriod period) async =>
      railsPeriodData(period);

  @override
  Future<int> lifetimeStreams(PulseEntityKind kind, String id) async => 412;
}

LibraryTrack _libraryTrack(RailsTrack t) => LibraryTrack(
  songId: t.id,
  title: t.title,
  artistId: t.artist,
  artistName: railsArtists[t.artist]!,
  albumId: t.release,
  albumTitle: railsReleases[t.release]!.$1,
  albumEditionId: '${t.release}-standard',
  albumEditionTitle: 'Standard',
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 1,
  durationSeconds: 200,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime(2026),
  isAvailable: true,
  filePath: '/music/${t.id}.mp3',
);

/// Names and artwork. [cover] and [portrait] give an artwork path for a
/// slot (null: the placeholder shows). [titles] and [subtitles] replace an
/// item's title or its artist / release line by id (long-title checks).
class RailsDirectory implements PulseDirectoryLoader {
  RailsDirectory({
    required this.cover,
    required this.portrait,
    this.titles = const {},
    this.subtitles = const {},
  });

  final String? Function(int index) cover;
  final String? Function(int index) portrait;
  final Map<String, String> titles;
  final Map<String, String> subtitles;

  PulseEntityDirectory build() {
    final releaseIndex = railsReleases.keys.toList();
    final artistIndex = railsArtists.keys.toList();
    return PulseEntityDirectory({
      for (final t in railsTracks)
        (PulseEntityKind.track, t.id): PulseEntityInfo(
          kind: PulseEntityKind.track,
          id: t.id,
          title: titles[t.id] ?? t.title,
          subtitle: subtitles[t.id] ?? railsArtists[t.artist]!,
          artworkPath: cover(releaseIndex.indexOf(t.release)),
          status: PulseEntityStatus.current,
          track: _libraryTrack(t),
          artistId: t.artist,
          albumId: t.release,
        ),
      for (final MapEntry(key: id, value: name) in railsArtists.entries)
        (PulseEntityKind.artist, id): PulseEntityInfo(
          kind: PulseEntityKind.artist,
          id: id,
          title: titles[id] ?? name,
          subtitle: '24 songs · 3 releases',
          artworkPath: portrait(artistIndex.indexOf(id)),
          status: PulseEntityStatus.current,
          artistId: id,
        ),
      for (final MapEntry(key: id, value: r) in railsReleases.entries)
        (PulseEntityKind.release, id): PulseEntityInfo(
          kind: PulseEntityKind.release,
          id: id,
          title: titles[id] ?? r.$1,
          subtitle: subtitles[id] ?? [railsArtists[r.$2]!, ?r.$3].join(' · '),
          artworkPath: cover(releaseIndex.indexOf(id)),
          status: PulseEntityStatus.current,
          artistId: r.$2,
          albumId: id,
        ),
    });
  }

  @override
  Future<PulseEntityDirectory> load(PulsePeriodData data) async => build();
}
