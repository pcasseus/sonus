// Phase 3 section values: Continue Listening, Heavy Rotation and a
// published-Moments reader. Every name and number is the fixture's own.
import 'package:flutter/foundation.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';

import 'homecoming_chart_fixtures.dart';

/// A library song with readable names.
LibraryTrack homeTrack(
  String songId,
  String title, {
  String artist = 'Mira Solenne',
  String album = 'Nightglass',
  String? artworkPath,
  int seconds = 212,
  bool available = true,
  bool blocked = false,
}) => LibraryTrack(
  songId: songId,
  title: title,
  artistId: 'artist-${artist.toLowerCase().replaceAll(' ', '-')}',
  artistName: artist,
  albumId: 'album-${album.toLowerCase().replaceAll(' ', '-')}',
  albumTitle: album,
  albumEditionId: 'edition-$songId',
  albumEditionTitle: album,
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 1,
  durationSeconds: seconds,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime.utc(2026, 9, 1),
  isAvailable: available,
  isSongBlocked: blocked,
  filePath: 'C:/Music/$songId.mp3',
  artworkPath: artworkPath,
);

final DateTime homeNow = DateTime(2026, 12, 4, 20, 30);

ContinueListeningItem resumeItem(
  LibraryTrack track, {
  Duration position = const Duration(minutes: 1, seconds: 42),
  Duration? length,
  Duration ago = const Duration(hours: 3),
  PlaybackSessionEndReason? endReason = PlaybackSessionEndReason.stopped,
}) => ContinueListeningItem(
  track: track,
  kind: ContinueListeningKind.resume,
  sessionId: 'session-${track.songId}',
  lastPlayedAt: homeNow.subtract(ago).toUtc(),
  trackDuration: length ?? Duration(seconds: track.durationSeconds),
  resumePosition: position,
  endReason: endReason,
);

ContinueListeningItem fromStartItem(
  LibraryTrack track, {
  Duration ago = const Duration(days: 1),
}) => ContinueListeningItem(
  track: track,
  kind: ContinueListeningKind.fromStart,
  sessionId: 'session-${track.songId}',
  lastPlayedAt: homeNow.subtract(ago).toUtc(),
  trackDuration: Duration(seconds: track.durationSeconds),
  endReason: PlaybackSessionEndReason.completed,
);

ContinueListeningSnapshot continueSnapshot([
  List<ContinueListeningItem>? items,
]) => ContinueListeningSnapshot(
  items:
      items ??
      [
        resumeItem(homeTrack('song-glass', 'Glass Hour')),
        resumeItem(
          homeTrack(
            'song-letters',
            'Low Tide Letters',
            artist: 'The Velvet Cartographers',
            album: 'Maps for Leaving',
          ),
          position: const Duration(minutes: 2, seconds: 5),
          ago: const Duration(hours: 20),
        ),
        fromStartItem(
          homeTrack(
            'song-satellites',
            'Paper Satellites',
            artist: 'Okoye',
            album: 'Signal Fires',
          ),
        ),
        fromStartItem(
          homeTrack(
            'song-overpass',
            'Overpass',
            artist: 'Lune Harbour',
            album: 'Overpass',
          ),
          ago: const Duration(days: 3),
        ),
      ],
  windowStartUtc: homeNow.subtract(const Duration(days: 14)).toUtc(),
);

final List<(String, String, String)> _rotation = [
  ('Glass Hour', 'Mira Solenne', 'Nightglass'),
  ('Saltwater Static', 'Ines Vale', 'Saltwater'),
  ('Low Tide Letters', 'The Velvet Cartographers', 'Maps for Leaving'),
  ('Night Bus Home', 'Mira Solenne', 'Nightglass'),
  ('Velvet Hours', 'Teo Marlowe', 'Velvet Hours'),
  ('Quiet Parade', 'Okoye', 'Signal Fires'),
  ('Northbound', 'Juniper Atlas', 'Northbound'),
  ('Lantern Season', 'Ines Vale', 'Saltwater'),
  ('Afterimage', 'Lune Harbour', 'Overpass'),
  ('Wild Geometry', 'Teo Marlowe', 'Velvet Hours'),
];

HeavyRotationSnapshot rotationSnapshot({
  int count = 10,
  HeavyRotationBasis basis = HeavyRotationBasis.currentMonth,
}) {
  final month = basis == HeavyRotationBasis.currentMonth
      ? MagazineMonth(2026, 12)
      : MagazineMonth(2026, 11);
  return HeavyRotationSnapshot(
    month: month,
    status: basis == HeavyRotationBasis.currentMonth
        ? MagazinePeriodStatus.monthToDate
        : MagazinePeriodStatus.completedMonth,
    basis: basis,
    entries: [
      for (var i = 0; i < count; i++)
        HeavyRotationEntry(
          track: homeTrack(
            'song-rot-$i',
            _rotation[i % _rotation.length].$1,
            artist: _rotation[i % _rotation.length].$2,
            album: _rotation[i % _rotation.length].$3,
          ),
          rank: i + 1,
          monthStreams: 31 - i * 3,
          recentStreams: basis == HeavyRotationBasis.currentMonth
              ? (9 - i).clamp(0, 9)
              : 0,
          lastQualifiedAt: homeNow.subtract(Duration(hours: i * 7)).toUtc(),
          isPlayable: true,
        ),
    ],
    recentWindowStartUtc: homeNow.subtract(const Duration(days: 7)).toUtc(),
    recentWindowEndUtc: homeNow.toUtc(),
  );
}

List<MomentStory> headlineStories() => [
  momentStory(
    'm-4',
    '"Glass Hour" by Mira Solenne holds at #1 on the Sonus Hot 100 for a '
        'second week.',
    at: DateTime.utc(2026, 12, 4, 9),
  ),
  momentStory(
    'm-3',
    'Okoye\'s "Paper Satellites" climbs 9 spots to #3.',
    publisher: MomentPublisher.pulsePop,
    kicker: 'BIGGEST CLIMB',
    at: DateTime.utc(2026, 12, 3, 18),
  ),
  momentStory(
    'm-2',
    'Ines Vale debuts "Saltwater Static" at #5.',
    kicker: 'HOT 100 DEBUT',
    at: DateTime.utc(2026, 12, 2, 11),
  ),
  momentStory(
    'm-1',
    'Lune Harbour returns to the Sonus Hot 100 with "Overpass".',
    publisher: MomentPublisher.pulsePop,
    kicker: 'RE-ENTRY',
    at: DateTime.utc(2026, 12, 1, 8),
  ),
  momentStory(
    'm-0',
    'Teo Marlowe\'s "Velvet Hours" spends a fifth week in the Top 10.',
    at: DateTime.utc(2026, 11, 30, 8),
  ),
];

/// A [PublishedMomentsReader] the test controls.
class FakeMomentsReader extends ChangeNotifier
    implements PublishedMomentsReader {
  FakeMomentsReader([PublishedMoments? initial])
    : _value = initial ?? PublishedMoments.ready(headlineStories());

  PublishedMoments _value;
  int reads = 0;

  set value(PublishedMoments next) {
    _value = next;
    notifyListeners();
  }

  @override
  PublishedMoments read() {
    reads++;
    return _value;
  }
}
