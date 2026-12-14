import 'lyric_line.dart';

class TrackLyrics {
  const TrackLyrics({
    required this.songId,
    this.plainText,
    this.syncedLines = const <LyricLine>[],
    this.offset = Duration.zero,
  });

  final String songId;
  final String? plainText;

  /// In time order, each at the moment it is shown: [offset] is already
  /// applied.
  final List<LyricLine> syncedLines;

  /// The listener's timing correction for [syncedLines]; positive shows
  /// lines earlier, as an LRC `[offset:]` tag does.
  final Duration offset;

  bool get hasPlainLyrics => plainText?.trim().isNotEmpty ?? false;

  bool get hasSyncedLyrics => syncedLines.isNotEmpty;

  bool get hasLyrics => hasPlainLyrics || hasSyncedLyrics;

  LyricLine? activeLineAt(Duration position) {
    LyricLine? activeLine;

    for (final line in syncedLines) {
      if (line.timestamp > position) {
        break;
      }
      activeLine = line;
    }

    return activeLine;
  }
}
