import '../../../library/application/models/library_track.dart';
import '../../application/library_intelligence_service.dart';

/// The shelves of Personal Music Discovery (App Update 1.6). Everything
/// comes from the user's own library and counted listening, on device.
enum DiscoveryShelf {
  forgottenTracks('Forgotten tracks', 'Songs you played often, then stopped.'),
  renewedActivity(
    'Back in rotation',
    'Songs you have just returned to after time away.',
  ),
  recentlyDiscovered(
    'Recently discovered',
    'Songs you started playing in the last two weeks.',
  ),
  deepCuts('Deep cuts', 'Lesser-played songs by the artists you play most.'),
  neglectedAlbums(
    'Neglected albums',
    'Albums you have only scratched the surface of.',
  ),
  underexploredReleases(
    'Unexplored releases',
    'Releases by artists you play that you have never started.',
  );

  const DiscoveryShelf(this.title, this.description);

  final String title;
  final String description;

  bool get isAlbums => this == neglectedAlbums || this == underexploredReleases;
}

/// A song or album on a shelf, with why it is there.
class DiscoveryItem {
  const DiscoveryItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.reason,
    required this.tracks,
    this.artworkPath,
  });

  /// The song's or album's id.
  final String id;
  final String title;
  final String subtitle;
  final String reason;
  final String? artworkPath;

  /// The songs to play: the song itself, or the album's available songs
  /// in album order (unplayed first for a neglected album).
  final List<LibraryTrack> tracks;
}

/// Works out each shelf from a listening snapshot. Deterministic: the same
/// snapshot always gives the same shelves in the same order.
abstract final class LibraryDiscovery {
  static const int shelfSize = 20;

  // Thresholds, documented for the user in the shelf descriptions.
  static const int forgottenMinStreams = 10;
  static const int forgottenAwayDays = 90;
  static const int recentDays = 14;
  static const int recentMinStreams = 3;
  static const int renewedMinGapDays = 30;
  static const int deepCutArtistRank = 15;
  static const int deepCutMaxStreams = 3;
  static const int albumMinTracks = 4;
  static const int albumArtistMinStreams = 20;

  static Map<DiscoveryShelf, List<DiscoveryItem>> build(
    LibraryIntelligenceSnapshot s,
  ) {
    final now = s.generatedAtUtc;
    final playable = [
      for (final t in s.tracks)
        if (t.hasAvailableFile && !t.isBlocked) t,
    ];
    return {
      DiscoveryShelf.forgottenTracks: _forgotten(s, playable, now),
      DiscoveryShelf.renewedActivity: _renewed(s, playable),
      DiscoveryShelf.recentlyDiscovered: _recent(s, playable, now),
      DiscoveryShelf.deepCuts: _deepCuts(s, playable),
      ..._albums(s, playable),
    };
  }

  static DiscoveryItem _song(LibraryTrack t, String reason) => DiscoveryItem(
    id: t.songId,
    title: t.displayTitle,
    subtitle: t.creditLine,
    reason: reason,
    artworkPath: t.artworkPath,
    tracks: [t],
  );

  static int _daysBetween(DateTime a, DateTime b) =>
      b.toUtc().difference(a.toUtc()).inDays;

  static String _ago(int days) {
    if (days < 60) return '$days days ago';
    final months = (days / 30.4).floor();
    if (months < 24) return '$months months ago';
    return '${(days / 365.25).floor()} years ago';
  }

  static String _plays(int n) => n == 1 ? '1 play' : '$n plays';

  static int _byId(LibraryTrack a, LibraryTrack b) =>
      a.songId.compareTo(b.songId);

  static List<DiscoveryItem> _forgotten(
    LibraryIntelligenceSnapshot s,
    List<LibraryTrack> tracks,
    DateTime now,
  ) {
    final picks = <(LibraryTrack, int, int)>[];
    for (final t in tracks) {
      final f = s.factsFor(t.songId);
      final last = f.lastQualifiedAt;
      if (last == null || f.lifetimeStreams < forgottenMinStreams) continue;
      final away = _daysBetween(last, now);
      if (away < forgottenAwayDays) continue;
      picks.add((t, f.lifetimeStreams, away));
    }
    picks.sort((a, b) {
      final byStreams = b.$2.compareTo(a.$2);
      return byStreams != 0 ? byStreams : _byId(a.$1, b.$1);
    });
    return [
      for (final (t, streams, away) in picks.take(shelfSize))
        _song(t, '${_plays(streams)} · last played ${_ago(away)}'),
    ];
  }

  static List<DiscoveryItem> _renewed(
    LibraryIntelligenceSnapshot s,
    List<LibraryTrack> tracks,
  ) {
    final picks = <(LibraryTrack, int, int)>[];
    for (final t in tracks) {
      final f = s.factsFor(t.songId);
      final gap = f.comebackGapDays;
      if (gap == null || gap < renewedMinGapDays) continue;
      picks.add((t, gap, f.streamsInLast(30)));
    }
    picks.sort((a, b) {
      final byRecent = b.$3.compareTo(a.$3);
      if (byRecent != 0) return byRecent;
      final byGap = b.$2.compareTo(a.$2);
      return byGap != 0 ? byGap : _byId(a.$1, b.$1);
    });
    return [
      for (final (t, gap, recent) in picks.take(shelfSize))
        _song(
          t,
          'Back after $gap days away · ${_plays(recent)} in the last 30 days',
        ),
    ];
  }

  static List<DiscoveryItem> _recent(
    LibraryIntelligenceSnapshot s,
    List<LibraryTrack> tracks,
    DateTime now,
  ) {
    final picks = <(LibraryTrack, int, int)>[];
    for (final t in tracks) {
      final f = s.factsFor(t.songId);
      final first = f.firstQualifiedAt;
      if (first == null) continue;
      final since = _daysBetween(first, now);
      if (since > recentDays || f.lifetimeStreams < recentMinStreams) continue;
      picks.add((t, since, f.lifetimeStreams));
    }
    picks.sort((a, b) {
      final byStreams = b.$3.compareTo(a.$3);
      return byStreams != 0 ? byStreams : _byId(a.$1, b.$1);
    });
    return [
      for (final (t, since, streams) in picks.take(shelfSize))
        _song(
          t,
          'First played ${since == 0
              ? 'today'
              : since == 1
              ? 'yesterday'
              : '$since days ago'} '
          '· ${_plays(streams)} since',
        ),
    ];
  }

  static List<DiscoveryItem> _deepCuts(
    LibraryIntelligenceSnapshot s,
    List<LibraryTrack> tracks,
  ) {
    final picks = <(LibraryTrack, int, int)>[];
    for (final t in tracks) {
      final artist = s.artistOf(t);
      final rank = s.artistLifetimeRank[artist];
      if (rank == null || rank > deepCutArtistRank) continue;
      if (s.songCareers.containsKey(t.songId)) continue;
      final streams = s.factsFor(t.songId).lifetimeStreams;
      if (streams > deepCutMaxStreams) continue;
      picks.add((t, rank, streams));
    }
    picks.sort((a, b) {
      final byRank = a.$2.compareTo(b.$2);
      if (byRank != 0) return byRank;
      final byStreams = a.$3.compareTo(b.$3);
      return byStreams != 0 ? byStreams : _byId(a.$1, b.$1);
    });
    // At most three per artist, so one artist does not fill the shelf.
    final perArtist = <String, int>{};
    final items = <DiscoveryItem>[];
    for (final (t, rank, streams) in picks) {
      final artist = s.artistOf(t);
      final n = perArtist[artist] = (perArtist[artist] ?? 0) + 1;
      if (n > 3) continue;
      items.add(
        _song(
          t,
          '${streams == 0 ? 'Never played' : _plays(streams)} · by your '
          'No. $rank artist · never charted',
        ),
      );
      if (items.length == shelfSize) break;
    }
    return items;
  }

  static Map<DiscoveryShelf, List<DiscoveryItem>> _albums(
    LibraryIntelligenceSnapshot s,
    List<LibraryTrack> tracks,
  ) {
    final byAlbum = <String, List<LibraryTrack>>{};
    for (final t in tracks) {
      (byAlbum[t.albumId] ??= []).add(t);
    }
    final neglected = <(DiscoveryItem, double, int)>[];
    final unexplored = <(DiscoveryItem, int)>[];
    for (final MapEntry(key: albumId, value: songs) in byAlbum.entries) {
      if (songs.length < albumMinTracks) continue;
      songs.sort((a, b) {
        final byDisc = a.discNumber.compareTo(b.discNumber);
        if (byDisc != 0) return byDisc;
        final byTrack = a.trackNumber.compareTo(b.trackNumber);
        return byTrack != 0 ? byTrack : _byId(a, b);
      });
      final first = songs.first;
      final artist = s.artistOf(first);
      final artistStreams = s.artistLifetimeStreams[artist] ?? 0;
      if (artistStreams < albumArtistMinStreams) continue;
      final played = [
        for (final t in songs)
          if (s.factsFor(t.songId).lifetimeStreams > 0) t,
      ];
      final unplayed = [
        for (final t in songs)
          if (s.factsFor(t.songId).lifetimeStreams == 0) t,
      ];
      final artistName = first.artistName;
      if (played.isEmpty) {
        unexplored.add((
          DiscoveryItem(
            id: albumId,
            title: first.albumTitle,
            subtitle: artistName,
            reason:
                '${songs.length} songs, none played yet · you have played '
                '$artistName ${_plays(artistStreams)}',
            artworkPath: first.artworkPath,
            tracks: songs,
          ),
          artistStreams,
        ));
        continue;
      }
      final share = played.length / songs.length;
      if (share > 0.34) continue;
      neglected.add((
        DiscoveryItem(
          id: albumId,
          title: first.albumTitle,
          subtitle: artistName,
          reason:
              'You have played ${played.length} of its ${songs.length} '
              'songs · ${unplayed.length} still to hear',
          artworkPath: first.artworkPath,
          tracks: [...unplayed, ...played],
        ),
        share,
        artistStreams,
      ));
    }
    neglected.sort((a, b) {
      final byStreams = b.$3.compareTo(a.$3);
      if (byStreams != 0) return byStreams;
      final byShare = a.$2.compareTo(b.$2);
      return byShare != 0 ? byShare : a.$1.id.compareTo(b.$1.id);
    });
    unexplored.sort((a, b) {
      final byStreams = b.$2.compareTo(a.$2);
      return byStreams != 0 ? byStreams : a.$1.id.compareTo(b.$1.id);
    });
    return {
      DiscoveryShelf.neglectedAlbums: [
        for (final n in neglected.take(shelfSize)) n.$1,
      ],
      DiscoveryShelf.underexploredReleases: [
        for (final u in unexplored.take(shelfSize)) u.$1,
      ],
    };
  }
}
