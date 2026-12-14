/// A song's stored lyrics texts as the listener may edit them (App Update
/// 1.7, L3). Display-only provider text is withheld (null): an edit would
/// otherwise turn licensed text into the listener's own, which may be
/// backed up.
class EditableLyrics {
  const EditableLyrics({this.plain, this.synced});

  final String? plain;

  /// Raw LRC text, timing tags included.
  final String? synced;
}

abstract final class LyricsLimits {
  /// The most a lyrics file or edited text may hold (512 KiB): far more
  /// than any song's lyrics.
  static const maxLength = 512 * 1024;
}
