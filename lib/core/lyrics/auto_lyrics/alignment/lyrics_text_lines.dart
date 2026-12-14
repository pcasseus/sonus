/// Sonus 1.7 AutoLyrics, AL2: trusted plain lyrics text split into the
/// lines and words the aligner times.
library;

/// Lower-cased word tokens without punctuation, the same normalisation for
/// the lyrics text and for recognised words. Apostrophes inside a word are
/// kept ("don't"); hyphens split words.
List<String> normaliseWords(String text) {
  final cleaned = text
      .replaceAll('’', "'")
      .replaceAll('‘', "'")
      .toLowerCase()
      .replaceAll('♪', ' ')
      .replaceAll('-', ' ')
      .replaceAll(RegExp(r"[^\p{L}\p{N}' ]+", unicode: true), ' ');
  return [
    for (final raw in cleaned.split(' '))
      if (_stripApostrophes(raw) case final w when w.isNotEmpty) w,
  ];
}

String _stripApostrophes(String word) {
  var start = 0;
  var end = word.length;
  while (start < end && word[start] == "'") {
    start++;
  }
  while (end > start && word[end - 1] == "'") {
    end--;
  }
  return word.substring(start, end);
}

/// Why a text line is not timed at all.
enum LyricsLineKind {
  /// Sung words: timed when they can be.
  sung,

  /// Entirely in parentheses, as backing vocals are usually written: timed
  /// when heard, never required.
  backing,

  /// A section label such as "[Chorus]" or "Verse 2:": not sung, never in
  /// the timed text.
  label,
}

/// One word of a line.
class LyricsToken {
  const LyricsToken({
    required this.word,
    required this.line,
    required this.optional,
  });

  /// Normalised.
  final String word;

  /// The index of its line in [LyricsTextLines.lines].
  final int line;

  /// Inside parentheses (backing vocals): may be missing from what was
  /// heard without counting against the line.
  final bool optional;
}

/// One non-empty line of the text.
class LyricsTextLine {
  const LyricsTextLine({
    required this.text,
    required this.kind,
    required this.tokens,
    required this.repeatMarker,
  });

  /// As written, trimmed.
  final String text;
  final LyricsLineKind kind;

  /// Indexes into [LyricsTextLines.tokens].
  final List<int> tokens;

  /// The line says it repeats ("(x2)", "[repeat]"): the text does not show
  /// every sung repetition, so it can never be timed with confidence.
  final bool repeatMarker;
}

/// The text's lines and their words, in order.
class LyricsTextLines {
  LyricsTextLines._(this.lines, this.tokens);

  factory LyricsTextLines.parse(String text) {
    final lines = <LyricsTextLine>[];
    final tokens = <LyricsToken>[];
    for (final raw in text.split(RegExp(r'\r\n|\r|\n'))) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final repeat = _repeatMarker.hasMatch(trimmed);
      final body = trimmed.replaceAll(_repeatMarker, '').trim();
      final kind = _isLabel(body)
          ? LyricsLineKind.label
          : _isBacking(body)
          ? LyricsLineKind.backing
          : LyricsLineKind.sung;
      final indexes = <int>[];
      if (kind != LyricsLineKind.label) {
        var depth = 0;
        for (final part in _parts(body)) {
          if (part == '(') {
            depth++;
            continue;
          }
          if (part == ')') {
            if (depth > 0) depth--;
            continue;
          }
          for (final word in normaliseWords(part)) {
            indexes.add(tokens.length);
            tokens.add(
              LyricsToken(
                word: word,
                line: lines.length,
                optional: kind == LyricsLineKind.backing || depth > 0,
              ),
            );
          }
        }
      }
      lines.add(
        LyricsTextLine(
          text: trimmed,
          kind: indexes.isEmpty ? LyricsLineKind.label : kind,
          tokens: indexes,
          repeatMarker: repeat,
        ),
      );
    }
    return LyricsTextLines._(lines, tokens);
  }

  final List<LyricsTextLine> lines;
  final List<LyricsToken> tokens;

  /// "(x2)", "x3", "[x2]", "(repeat)", "(repeat x2)" at the end of a line.
  static final RegExp _repeatMarker = RegExp(
    r'(?:^|\s)(?:[\(\[]\s*(?:repeat\b[^\)\]]*|x\s*\d+|\d+\s*x)\s*[\)\]]'
    r'|x\d+|\d+x)\s*$',
    caseSensitive: false,
  );

  static final RegExp _sectionWord = RegExp(
    r'^(?:intro|verse|pre[- ]?chorus|chorus|post[- ]?chorus|bridge|outro|'
    r'hook|refrain|interlude|instrumental|break|solo|coda)\b',
    caseSensitive: false,
  );

  static bool _isLabel(String line) {
    if (line.isEmpty) return true;
    if (RegExp(r'^[\[\{].*[\]\}]$').hasMatch(line)) return true;
    final bare = line.replaceAll(RegExp(r'[:\.\s]+$'), '');
    return _sectionWord.hasMatch(bare) &&
        bare.split(RegExp(r'\s+')).length <= 4 &&
        (line.endsWith(':') || RegExp(r'^\S+(?:\s+\d+)?$').hasMatch(bare));
  }

  /// The whole line is one parenthesised group.
  static bool _isBacking(String line) {
    if (!line.startsWith('(') || !line.endsWith(')')) return false;
    var depth = 0;
    for (var i = 0; i < line.length; i++) {
      if (line[i] == '(') {
        depth++;
      } else if (line[i] == ')') {
        depth--;
        if (depth == 0 && i != line.length - 1) return false;
      }
    }
    return true;
  }

  /// The line split around parentheses, keeping them as separate parts.
  static Iterable<String> _parts(String line) sync* {
    final buffer = StringBuffer();
    for (final rune in line.runes) {
      final char = String.fromCharCode(rune);
      if (char == '(' || char == ')') {
        if (buffer.isNotEmpty) yield buffer.toString();
        buffer.clear();
        yield char;
      } else {
        buffer.write(char);
      }
    }
    if (buffer.isNotEmpty) yield buffer.toString();
  }
}
