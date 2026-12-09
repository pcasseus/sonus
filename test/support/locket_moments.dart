// Stage 2 test fixtures shared by the milestone persistence tests and the
// moment records staging harness: "Locket" by Ayo Nova (Standard 11,
// Deluxe 15) and the Single "Night Swim", Locket's plays, and the weekly
// artist-dominance and joint chart control stories (moved here unchanged
// from milestone_persistence_restore_test.dart).
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_history_evidence.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_artist_dominance.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_artist_joint_control.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/repositories/chart_moment_repository.dart';
import 'package:sonus_next/features/charts/domain/services/release_chart_eligibility.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_album_edition.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_release_edition.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/models/song_edition_membership.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

/// Tuesday 2026-10-27, mid-morning: Locket's stories were recorded then.
final locketToday = DateTime(2026, 10, 27, 10);

const locketStandard = [
  'Silver Thread',
  'Keep It Close',
  'Small Hours',
  'Photograph in Gold',
  'Paper Boats',
  'Glass House',
  'Low Light',
  'Harbour Lights',
  'Northbound',
  'Quiet Engine',
  'The Long Way Home',
];
const locketDeluxeOnly = [
  'Clasp (Acoustic)',
  'Open Locket',
  'Late Bloom',
  'Silver Thread (Live at the Harbour Hall)',
];

String locketSongId(String title) =>
    'song-${title.toLowerCase().replaceAll(RegExp('[^a-z]+'), '-')}';

/// A dominance story as the weekly finalization records it: Ayo Nova holds
/// the Top 3 of the week ending 2026-10-25.
List<ChartMomentEvent> locketDominance() {
  final weekStart = DateTime.utc(2026, 10, 18);
  ChartEntry entry(int rank) => ChartEntry(
    entity: ChartEntitySnapshot(
      entityId: rank <= 3
          ? locketSongId(locketStandard[rank - 1])
          : 'other-$rank',
      title: rank <= 3 ? locketStandard[rank - 1] : 'Other $rank',
      artistId: rank <= 3 ? 'ayo' : 'other-$rank',
      artistName: rank <= 3 ? 'Ayo Nova' : 'Other $rank',
      albumTitle: rank <= 3 ? 'Locket' : null,
    ),
    rank: rank,
    qualifiedStreamCount: 300 - rank,
    lastQualifiedAt: weekStart,
    peakRank: rank,
    peakAchievedAt: weekStart,
    weeksOnChart: 1,
    movement: ChartMovement.newEntry,
  );
  final week = ChartSnapshot(
    id: 'week-2026-10-18',
    chartType: ChartType.songs,
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    finalizedAt: weekStart.add(const Duration(days: 7)),
    provenance: ChartSnapshotProvenance.original,
    entries: [for (var rank = 1; rank <= 200; rank++) entry(rank)],
  );
  final events = const ChartMomentArtistDominanceDetector().detect(
    snapshot: week,
    history: const [],
    createdAt: DateTime.utc(2026, 10, 25, 1),
    evidence: ChartHistoryEvidence(
      currentWeekOriginal: true,
      historyOriginUtc: DateTime.utc(2026, 1, 1),
    ),
  );
  expect(events, isNotEmpty);
  expect(events.map((e) => e.scope).toSet(), {ChartMomentScope.finalized});
  return events;
}

class NoChartCorrections implements ChartCorrectionReader {
  @override
  Future<List<ChartCountCorrection>> countCorrections() async => const [];
}

class LocketSingles implements ReleaseChartEligibility {
  LocketSingles(this.ids);

  final Set<String> ids;

  @override
  Future<Set<String>> excludedAlbumIds() async => ids;
}

/// Locket's history at 25 streams: "Silver Thread" before the records
/// start, then the rest of the Standard, the Deluxe extras and the Single
/// "Night Swim" (the same plays as all_time_moment_service_milestone_records_test).
class LocketPlays implements QualifiedPlayRepository {
  LocketPlays();

  factory LocketPlays.locket() {
    final plays = LocketPlays();
    const minute = Duration(minutes: 1);
    DateTime play(String title, DateTime from, int count, Duration gap) {
      for (var i = 0; i < count; i++) {
        plays.add(locketSongId(title), from.add(gap * i));
      }
      return from.add(gap * count);
    }

    play('Silver Thread', DateTime(2026, 10, 20, 9), 25, minute);
    var at = DateTime(2026, 10, 25, 13);
    at = play('Keep It Close', at, 25, minute * 2);
    at = play('Open Locket', at, 25, const Duration(seconds: 30));
    for (final title in locketStandard.skip(2)) {
      at = play(title, at, 25, minute * 2);
    }
    for (final title in [
      'Late Bloom',
      'Clasp (Acoustic)',
      'Silver Thread (Live at the Harbour Hall)',
    ]) {
      at = play(title, at, 25, minute * 2);
    }
    play('Night Swim', at, 25, const Duration(seconds: 15));
    return plays;
  }

  final List<QualifiedPlay> all = [];

  void add(String songId, DateTime atLocal) {
    final id = 'play-${all.length + 1}';
    all.add(
      QualifiedPlay(
        id: id,
        playbackSessionId: 'session-$id',
        songId: songId,
        artistId: 'ayo',
        albumId: songId == 'song-night-swim'
            ? 'album-night-swim'
            : 'album-locket',
        albumEditionId: 'edition',
        qualifiedAt: atLocal.toUtc(),
        listenedDuration: const Duration(minutes: 2),
        trackDuration: const Duration(minutes: 3),
        createdAt: atLocal.toUtc(),
      ),
    );
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => List.of(all);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// "Locket" by Ayo Nova (Standard 11, Deluxe 15) and the Single "Night
/// Swim".
class LocketLibrary
    implements
        LibraryQueryRepository,
        ReleaseEditionQueryRepository,
        SongEditionMembershipQueryRepository {
  LocketLibrary.locket() {
    album('album-locket', 'Locket');
    edition('locket-standard', 'album-locket', 'Standard', [
      for (final title in locketStandard) locketSongId(title),
    ], AlbumEditionType.standard);
    edition('locket-deluxe', 'album-locket', 'Deluxe', [
      for (final title in [...locketStandard, ...locketDeluxeOnly])
        locketSongId(title),
    ], AlbumEditionType.deluxe);
    for (final title in [...locketStandard, ...locketDeluxeOnly]) {
      track(locketSongId(title), title, 'album-locket', 'Locket');
    }
    album('album-night-swim', 'Night Swim');
    edition('night-swim-single', 'album-night-swim', 'Night Swim', [
      'song-night-swim',
    ], AlbumEditionType.standard);
    track('song-night-swim', 'Night Swim', 'album-night-swim', 'Night Swim');
  }

  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];
  final List<LibraryReleaseEdition> editions = [];
  final List<SongEditionMembership> memberships = [];

  void album(String id, String title) => albums.add(
    LibraryAlbum(
      albumId: id,
      title: title,
      artistId: 'ayo',
      artistName: 'Ayo Nova',
      trackCount: 0,
      dateAdded: DateTime.utc(2026, 9, 1),
    ),
  );

  void edition(
    String id,
    String albumId,
    String title,
    List<String> songIds,
    AlbumEditionType type,
  ) {
    editions.add(
      LibraryReleaseEdition(
        edition: LibraryAlbumEdition(
          editionId: id,
          albumId: albumId,
          title: title,
          type: type,
          isPrimary: type == AlbumEditionType.standard,
          dateAdded: DateTime.utc(2026, 9, 1),
        ),
        trackCount: songIds.length,
      ),
    );
    memberships.addAll([
      for (final songId in songIds)
        SongEditionMembership(songId: songId, editionId: id),
    ]);
  }

  void track(String songId, String title, String albumId, String albumTitle) =>
      tracks.add(
        LibraryTrack(
          songId: songId,
          title: title,
          artistId: 'ayo',
          artistName: 'Ayo Nova',
          albumId: albumId,
          albumTitle: albumTitle,
          albumEditionId: 'edition-$songId',
          albumEditionTitle: albumTitle,
          albumEditionType: AlbumEditionType.standard,
          trackNumber: 1,
          durationSeconds: 180,
          isSingle: albumId == 'album-night-swim',
          featuredArtists: const [],
          dateAdded: DateTime.utc(2026, 9, 1),
          isAvailable: true,
        ),
      );

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks;

  @override
  Future<List<LibraryAlbum>> getAlbums() async => albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => [
    LibraryArtist(
      artistId: 'ayo',
      name: 'Ayo Nova',
      albumCount: 2,
      songCount: 16,
      dateAdded: DateTime.utc(2026, 9, 1),
    ),
  ];

  @override
  Future<List<LibraryReleaseEdition>> getReleaseEditions() async => editions;

  @override
  Future<List<SongEditionMembership>> getSongEditionMemberships() async =>
      memberships;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// The all-time Moments detector over Locket's plays and library, as the
/// app runs it, recording into [moments].
AllTimeMomentService locketDetector(
  ChartMomentRepository moments, {
  LocketPlays? plays,
}) => AllTimeMomentService(
  qualifiedPlays: plays ?? LocketPlays.locket(),
  library: LocketLibrary.locket(),
  moments: moments,
  activationUtc: DateTime.utc(2026, 1, 1),
  now: () => locketToday,
  releaseEligibility: LocketSingles({'album-night-swim'}),
  corrections: NoChartCorrections(),
);

/// A joint chart control story as the weekly finalization records it: Ayo
/// Nova and Lumen hold the Top 4 of the week ending 2026-10-18, two songs
/// each, no shared credit.
List<ChartMomentEvent> locketJointControl() {
  final weekStart = DateTime.utc(2026, 10, 11);
  const top = ['ayo', 'lumen', 'ayo', 'lumen'];
  ChartEntry entry(int rank) {
    final artist = rank <= 4 ? top[rank - 1] : 'other-$rank';
    final id = rank <= 4 ? 'joint-song-$rank' : 'other-$rank';
    return ChartEntry(
      entity: ChartEntitySnapshot(
        entityId: id,
        title: rank <= 4 ? 'Joint Song $rank' : 'Other $rank',
        artistId: artist,
        artistName: switch (artist) {
          'ayo' => 'Ayo Nova',
          'lumen' => 'Lumen',
          _ => 'Other $rank',
        },
      ),
      rank: rank,
      qualifiedStreamCount: 300 - rank,
      lastQualifiedAt: weekStart,
      peakRank: rank,
      peakAchievedAt: weekStart,
      weeksOnChart: 1,
      movement: ChartMovement.newEntry,
    );
  }

  final week = ChartSnapshot(
    id: 'week-2026-10-11',
    chartType: ChartType.songs,
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    finalizedAt: weekStart.add(const Duration(days: 7)),
    provenance: ChartSnapshotProvenance.original,
    entries: [for (var rank = 1; rank <= 200; rank++) entry(rank)],
  );
  final events = const ChartMomentArtistJointControlDetector().detect(
    snapshot: week,
    history: const [],
    createdAt: DateTime.utc(2026, 10, 18, 1),
    credits: {
      for (var rank = 1; rank <= 4; rank++)
        'joint-song-$rank': ChartSongCredits(
          artistIds: {top[rank - 1]},
          complete: true,
        ),
    },
    chartArtists: const {},
  );
  expect(events, isNotEmpty);
  expect(events.every((e) => ArtistJointControl.of(e) != null), isTrue);
  return events;
}
