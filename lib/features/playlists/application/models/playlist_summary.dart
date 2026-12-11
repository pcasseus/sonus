import '../../domain/entities/playlist.dart';

class PlaylistSummary {
  const PlaylistSummary({
    required this.playlist,
    required this.trackCount,
    this.artworkPaths = const [],
  });

  final Playlist playlist;
  final int trackCount;

  /// App Update 1.6: up to [artworkLimit] distinct album covers of the
  /// playlist's available songs, in playlist order, for its sleeve.
  final List<String> artworkPaths;

  static const int artworkLimit = 4;
}
