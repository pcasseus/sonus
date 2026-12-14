import '../../../../core/lyrics/auto_lyrics/alignment/aligned_lyrics_text.dart';
import 'lyric_line.dart';

class TrackLyrics {
  const TrackLyrics({
    required this.songId,
    this.plainText,
    this.syncedLines = const <LyricLine>[],
    this.offset = Duration.zero,
    this.alignedText,
  });

  final String songId;
  final String? plainText;

  /// In time order, each at the moment it is shown: [offset] is already
  /// applied.
  final List<LyricLine> syncedLines;

  /// The listener's timing correction for [syncedLines]; positive shows
  /// lines earlier, as an LRC `[offset:]` tag does.
  final Duration offset;

  /// Generated timing shown with its plain text (Sonus 1.7 AutoLyrics):
  /// every line of [plainText] in order, the timed ones pointing into
  /// [syncedLines]. Null for every other lyrics, which show as before.
  final List<AlignedTextLine>? alignedText;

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
