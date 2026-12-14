import 'dart:typed_data';

import '../../../../../core/lyrics/lyrics_provenance.dart';
import '../../../../import/data/services/lyrics_text_decoder.dart';
import '../../../domain/models/editable_lyrics.dart';
import '../../../domain/services/lrc_parser.dart';

/// A file the listener picked, read only on request.
abstract interface class PickedLyricsFile {
  String get name;
  Future<int> length();
  Future<Uint8List> readAsBytes();
}

/// Asks the listener for one lyrics file; null when they cancel.
abstract interface class LyricsFilePicker {
  Future<PickedLyricsFile?> pick();
}

/// Why a picked file was not used.
enum LyricsFileProblem {
  unsupportedType,
  tooLarge,
  notText,
  empty,
  noTimedLines,
}

sealed class LyricsFileResult {
  const LyricsFileResult();
}

/// Text to save as the listener's [kind] of lyrics.
final class LyricsFileText extends LyricsFileResult {
  const LyricsFileText({
    required this.kind,
    required this.text,
    required this.timedLines,
  });

  final LyricsTextKind kind;
  final String text;

  /// Lines with a time (0 for plain text).
  final int timedLines;
}

final class LyricsFileRejected extends LyricsFileResult {
  const LyricsFileRejected(this.problem);

  final LyricsFileProblem problem;
}

/// Reads a `.lrc` or `.txt` file the listener chose for one song (App
/// Update 1.7, L3). Only the picked copy is read; the file is never
/// written.
///
/// As for library import, content decides the kind: text with timed lines
/// is synchronised (kept as raw LRC), other text is plain. A `.lrc` file
/// without a single timed line is refused rather than saved as plain text:
/// it is usually only tags, and the listener chose it to get timing.
abstract final class LyricsFileImporter {
  static const extensions = ['.lrc', '.txt'];

  static Future<LyricsFileResult> read(PickedLyricsFile file) async {
    final name = file.name.toLowerCase();
    if (!extensions.any(name.endsWith)) {
      return const LyricsFileRejected(LyricsFileProblem.unsupportedType);
    }
    if (await file.length() > LyricsLimits.maxLength) {
      return const LyricsFileRejected(LyricsFileProblem.tooLarge);
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > LyricsLimits.maxLength) {
      return const LyricsFileRejected(LyricsFileProblem.tooLarge);
    }
    final decoded = LyricsTextDecoder.decode(bytes);
    // A NUL never appears in text; it marks a binary file named as text.
    if (decoded.contains('\u0000')) {
      return const LyricsFileRejected(LyricsFileProblem.notText);
    }
    final text = decoded.trim();
    if (text.isEmpty) return const LyricsFileRejected(LyricsFileProblem.empty);

    final timedLines = LrcParser.parse(text).length;
    if (timedLines > 0) {
      return LyricsFileText(
        kind: LyricsTextKind.synced,
        text: text,
        timedLines: timedLines,
      );
    }
    if (name.endsWith('.lrc')) {
      return const LyricsFileRejected(LyricsFileProblem.noTimedLines);
    }
    return LyricsFileText(
      kind: LyricsTextKind.plain,
      text: text,
      timedLines: 0,
    );
  }
}
