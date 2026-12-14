/// Sonus 1.7 AutoLyrics: generated line timing shown together with the
/// plain text it was aligned to.
///
/// Owner decision (2026-12-14): uncertain lines stay as unsynchronised text
/// instead of being dropped, and section labels and repeat markers ("(x2)")
/// are kept without invented timestamps. The generated synced text holds
/// only the lines the aligner timed; its first line is a header tag that
/// names which lines of the plain text they are, and a fingerprint of that
/// plain text. The player then shows every line of the plain text in order,
/// timing only the lines the aligner timed.
///
/// The header is an LRC tag (`[sonus-aligned:…]`), which LRC readers,
/// including Sonus's own parser, ignore. Nothing else is stored.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'lyrics_text_lines.dart';

/// One line of the plain text, shown in order. [syncedIndex] is the index
/// of its line in the parsed synced lines when the aligner timed it; null
/// for an uncertain line, a section label or a repeat marker line.
class AlignedTextLine {
  const AlignedTextLine({required this.text, this.syncedIndex});

  final String text;
  final int? syncedIndex;

  @override
  bool operator ==(Object other) =>
      other is AlignedTextLine &&
      other.text == text &&
      other.syncedIndex == syncedIndex;

  @override
  int get hashCode => Object.hash(text, syncedIndex);

  @override
  String toString() => 'AlignedTextLine($syncedIndex, $text)';
}

abstract final class AlignedLyricsText {
  static const String _tag = 'sonus-aligned';
  static const String _version = 'v1';

  static final RegExp _headerPattern = RegExp(
    r'^\s*\[sonus-aligned:v1/([0-9a-f]{16})/([0-9,]*)\]\s*$',
  );

  /// A fingerprint of the plain text the lines index: line endings and
  /// surrounding blank space do not change it; any other edit does.
  static String fingerprint(String plainText) {
    final normalised = plainText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    return sha256.convert(utf8.encode(normalised)).toString().substring(0, 16);
  }

  /// The header tag for the timed lines [timedLines] (indexes into
  /// [LyricsTextLines.lines] of [plainText], ascending).
  static String header(String plainText, List<int> timedLines) =>
      '[$_tag:$_version/${fingerprint(plainText)}/${timedLines.join(',')}]';

  /// Every line of [plainText] in order, each timed line pointing at its
  /// line in [syncedLineCount] parsed synced lines.
  ///
  /// Null, so that the player shows the synced lines alone as before, when
  /// [syncedText] has no valid header, [plainText] is not the text it was
  /// aligned to, or the indexes do not match the synced lines.
  static List<AlignedTextLine>? merge({
    required String? plainText,
    required String? syncedText,
    required int syncedLineCount,
  }) {
    if (plainText == null || syncedText == null) return null;
    final firstLine = syncedText
        .split(RegExp(r'\r\n|\r|\n'))
        .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    final match = _headerPattern.firstMatch(firstLine);
    if (match == null) return null;
    if (match.group(1) != fingerprint(plainText)) return null;
    final indexes = <int>[];
    final listed = match.group(2)!;
    if (listed.isNotEmpty) {
      for (final part in listed.split(',')) {
        final value = int.tryParse(part);
        if (value == null) return null;
        if (indexes.isNotEmpty && value <= indexes.last) return null;
        indexes.add(value);
      }
    }
    if (indexes.length != syncedLineCount || indexes.isEmpty) return null;
    final lines = LyricsTextLines.parse(plainText).lines;
    if (indexes.last >= lines.length) return null;
    final synced = {for (var k = 0; k < indexes.length; k++) indexes[k]: k};
    return List<AlignedTextLine>.unmodifiable([
      for (var i = 0; i < lines.length; i++)
        AlignedTextLine(text: lines[i].text, syncedIndex: synced[i]),
    ]);
  }
}
