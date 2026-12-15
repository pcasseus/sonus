import 'dart:math' as math;
import 'dart:typed_data';

import '../auto_lyrics_status.dart';
import 'aligned_lyrics_text.dart';
import 'asr_word_timestamps.dart';
import 'lyrics_alignment_thresholds.dart';
import 'lyrics_text_lines.dart';

/// Why a line is not in the timed text.
enum AlignedLineWithholding {
  /// Too few of its words were anchored to recognised words.
  unmatched,

  /// Its text repeats in the song (a chorus), and the recognised words do
  /// not show which repetition is which: never guessed.
  ambiguousRepeat,

  /// The line says it repeats ("(x2)"): the text does not show every
  /// repetition.
  repeatMarker,

  /// Its anchors spread over a gap, or its start would go back in time.
  implausibleTiming,

  /// The whole song was withheld.
  songWithheld,
}

/// Why the whole song is withheld.
enum AlignmentSongWithholding {
  /// Too few words were recognised (likely no singing heard, or the engine
  /// produced nothing usable).
  tooFewRecognisedWords,

  /// Too little of the text was anchored.
  tooFewAnchoredWords,

  /// Too few lines could be timed.
  tooFewTimedLines,
}

/// One line of the text after alignment.
class AlignedLine {
  const AlignedLine({
    required this.text,
    required this.kind,
    required this.start,
    required this.confidence,
    required this.anchoredWords,
    required this.requiredWords,
    this.withheld,
    this.candidateStart,
  });

  final String text;
  final LyricsLineKind kind;

  /// Null when not timed.
  final Duration? start;

  /// 0 to 1: anchored share of the line's words times their mean engine
  /// probability. A gating score, not a validated accuracy measure.
  final double confidence;
  final int anchoredWords;
  final int requiredWords;

  /// Why the line is not timed (null when it is, and for labels).
  final AlignedLineWithholding? withheld;

  /// The start the line had before it was withheld (diagnostics and
  /// calibration only; never stored or shown).
  final Duration? candidateStart;

  bool get isTimed => start != null && withheld == null;
}

/// The aligner's result for one song.
class LyricsAlignmentResult {
  const LyricsAlignmentResult({
    required this.lines,
    required this.recognisedWords,
    required this.droppedLoopWords,
    required this.anchoredWordShare,
    required this.timedLineShare,
    required this.confidence,
    required this.songWithheld,
    this.sourceText,
  });

  /// One per line of [LyricsTextLines.lines] of the text, in order.
  final List<AlignedLine> lines;

  /// The plain text that was aligned; the timed text names its lines
  /// ([AlignedLyricsText.header]) when it is given.
  final String? sourceText;

  /// Recognised words after sound tags and loops were removed.
  final int recognisedWords;

  /// Recognised words dropped as an engine loop.
  final int droppedLoopWords;

  /// The share of the text's required sung words anchored to a recognised
  /// word.
  final double anchoredWordShare;

  /// The share of sung lines that are timed.
  final double timedLineShare;

  /// The per-song confidence, 0 to 1: [anchoredWordShare] times the mean
  /// engine probability of the anchored words. A gating score only: it is
  /// **not** validated to identify incorrect timing (O3 not approved).
  final double confidence;

  /// Every reason the song is withheld; empty when it is not.
  final List<AlignmentSongWithholding> songWithheld;

  bool get isAccepted => songWithheld.isEmpty;

  /// Alignment times trusted text: tier 2, technically functional
  /// synchronisation, when accepted. Never tier 3.
  AutoLyricsQualityTier? get qualityTier =>
      isAccepted ? AutoLyricsMethod.alignment.tier : null;

  /// Sung lines in the text (labels left out).
  int get linesTotal =>
      lines.where((l) => l.kind != LyricsLineKind.label).length;

  int get linesTimed => lines.where((l) => l.isTimed).length;

  /// The timed lines as LRC (`[mm:ss.cc]text`), only when accepted. A line
  /// that was withheld, a section label and a repeat-marker line are never
  /// given a time; they are not lost either (owner decision, 2026-12-14):
  /// the first line is an [AlignedLyricsText.header] naming which lines of
  /// [sourceText] are timed, so the player shows every line of the plain
  /// text in order and times only these.
  String? get lrc {
    if (!isAccepted) return null;
    final buffer = StringBuffer();
    final timed = <int>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.isTimed) continue;
      timed.add(i);
      buffer.writeln('${formatLrcTime(line.start!)}${line.text}');
    }
    final text = buffer.toString().trimRight();
    if (text.isEmpty) return null;
    final source = sourceText;
    return source == null
        ? text
        : '${AlignedLyricsText.header(source, timed)}\n$text';
  }

  /// `[mm:ss.cc]`, rounded down to the hundredth.
  static String formatLrcTime(Duration time) {
    final centis = time.inMilliseconds ~/ 10;
    final minutes = centis ~/ 6000;
    final seconds = (centis ~/ 100) % 60;
    final hundredths = centis % 100;
    String two(int v) => v.toString().padLeft(2, '0');
    return '[${two(minutes)}:${two(seconds)}.${two(hundredths)}]';
  }
}

/// Sonus 1.7 AutoLyrics, AL2: times trusted plain lyrics text (embedded
/// USLT, a `.txt` sidecar, the listener's plain text) with the word
/// timestamps of an on-device recogniser. Pure Dart: no audio, no I/O.
///
/// 1. Recognised words are normalised; sound tags ("[Music]") and engine
///    loops (a phrase repeated [LyricsAlignmentThresholds.minLoopRepeats]
///    times in a row that the text never repeats so often) are dropped.
/// 2. The text's words and the recognised words are aligned by edit
///    distance (backing-vocal words in parentheses are cheap to skip).
/// 3. Exact matches inside a run of at least
///    [LyricsAlignmentThresholds.minAnchorRun] consecutive matches anchor
///    their word to the recognised time; times must move forward.
/// 4. A line is timed from its anchors when enough of its words are
///    anchored. A line whose first word was not anchored starts the
///    song's typical word length before its first anchor.
/// 5. Repeated choruses: between lines whose text is unique and timed, a
///    repeated line is timed only when every repetition of it there was
///    matched and the recognised words show no more repetitions than the
///    text. Otherwise all of them are withheld: which repetition was heard
///    is never guessed.
/// 6. The song is withheld when too few words were recognised, too little
///    of the text was anchored, or too few lines could be timed.
///
/// Withheld lines are never given a guessed time: they stay in the timed
/// text's plain-text view as unsynchronised lines ([AlignedLyricsText]). The output is tier 2 (technically functional synchronisation) at
/// best; nothing here makes it accurate.
class LyricsAligner {
  const LyricsAligner({this.thresholds = LyricsAlignmentThresholds.v1});

  /// Stored with every result (`algorithm_version`).
  static const int algorithmVersion = 1;

  final LyricsAlignmentThresholds thresholds;

  LyricsAlignmentResult align({
    required String lyricsText,
    required List<AsrWord> recognised,
  }) {
    final text = LyricsTextLines.parse(lyricsText);
    final heard = _heardWords(recognised);
    final loopFree = _withoutLoops(heard, text);
    final hyp = loopFree.words;
    final refWords = [for (final t in text.tokens) t.word];

    final matches = _alignWords(text.tokens, [for (final h in hyp) h.word]);
    final anchors = _anchors(matches, hyp);

    final secondsPerWord = _secondsPerWord(text, anchors);
    final lines = <AlignedLine>[];
    var anchoredRequired = 0;
    var totalRequired = 0;
    final anchoredProbabilities = <double>[];
    for (var l = 0; l < text.lines.length; l++) {
      final line = text.lines[l];
      final required = [
        for (final i in line.tokens)
          if (!text.tokens[i].optional) i,
      ];
      final counted = required.isEmpty ? line.tokens : required;
      final anchored = [
        for (final i in counted)
          if (anchors.containsKey(i)) i,
      ];
      if (line.kind == LyricsLineKind.sung) {
        totalRequired += required.length;
        anchoredRequired += required.where(anchors.containsKey).length;
      }
      for (final i in line.tokens) {
        if (anchors[i]?.probability case final p?) anchoredProbabilities.add(p);
      }
      lines.add(_timeLine(line, counted, anchored, anchors, secondsPerWord));
    }

    _withholdAmbiguousRepeats(text, lines, refWords, hyp, anchors);
    _withholdBackwardStarts(lines);

    final sung = [
      for (var l = 0; l < lines.length; l++)
        if (text.lines[l].kind == LyricsLineKind.sung) lines[l],
    ];
    final anchoredShare = totalRequired == 0
        ? 0.0
        : anchoredRequired / totalRequired;
    final timedShare = sung.isEmpty
        ? 0.0
        : sung.where((l) => l.isTimed).length / sung.length;
    final meanP = anchoredProbabilities.isEmpty
        ? (anchoredRequired > 0 ? 1.0 : 0.0)
        : anchoredProbabilities.reduce((a, b) => a + b) /
              anchoredProbabilities.length;

    final reasons = [
      if (hyp.length < thresholds.minRecognisedWords)
        AlignmentSongWithholding.tooFewRecognisedWords,
      if (anchoredShare < thresholds.minAnchoredWordShare)
        AlignmentSongWithholding.tooFewAnchoredWords,
      if (timedShare < thresholds.minTimedLineShare)
        AlignmentSongWithholding.tooFewTimedLines,
    ];
    return LyricsAlignmentResult(
      lines: reasons.isEmpty
          ? lines
          : [
              for (final line in lines)
                line.isTimed
                    ? _withhold(line, AlignedLineWithholding.songWithheld)
                    : line,
            ],
      recognisedWords: hyp.length,
      droppedLoopWords: loopFree.dropped,
      anchoredWordShare: anchoredShare,
      timedLineShare: timedShare,
      confidence: (anchoredShare * meanP).clamp(0.0, 1.0),
      songWithheld: reasons,
      sourceText: lyricsText,
    );
  }

  // ---------------------------------------------------------------------
  // 1. Recognised words.

  static const _soundWords = [
    'music',
    'applause',
    'instrumental',
    'singing',
    'sing',
    'laugh',
    'vocaliz',
    'humming',
    'inaudible',
    'blank',
    'silence',
    'beep',
    'whistl',
    'guitar',
    'piano',
    'drum',
    'upbeat',
    'soft',
    'dramatic',
    'cheer',
    'no speech',
    'sound',
    'noise',
    'bell',
    'clap',
    'breath',
    'sigh',
    'crowd',
    'outro',
    'intro',
    'chorus',
  ];

  /// For each recognised word, whether it belongs to a sound tag:
  /// square-bracketed tags always (`[MUSIC]`, `[BLANK_AUDIO]`), and
  /// parenthesised or starred groups that describe sound ("(upbeat music)",
  /// "*laughs*"). Parenthesised words that are not about sound (backing
  /// vocals) are kept. Shared with AL3 transcription.
  static List<bool> soundTagMask(List<AsrWord> words) {
    final mask = List.filled(words.length, false);
    var i = 0;
    while (i < words.length) {
      final raw = words[i].text.trim();
      final opener = raw.isEmpty ? '' : raw[0];
      if (opener == '[' || opener == '(' || opener == '*') {
        final closer = switch (opener) {
          '[' => ']',
          '(' => ')',
          _ => '*',
        };
        var j = i;
        while (j < words.length) {
          final w = words[j].text.trim();
          final closes = j == i
              ? w.length > 1 && w.endsWith(closer)
              : w.contains(closer);
          if (closes) break;
          j++;
        }
        if (j < words.length) {
          final group = [
            for (var k = i; k <= j; k++) words[k].text,
          ].join(' ').toLowerCase();
          if (opener == '[' || _soundWords.any(group.contains)) {
            for (var k = i; k <= j; k++) {
              mask[k] = true;
            }
            i = j + 1;
            continue;
          }
        }
      }
      i++;
    }
    return mask;
  }

  /// Normalised recognised words, without sound tags ([soundTagMask]).
  static List<_Heard> _heardWords(List<AsrWord> words) {
    final mask = soundTagMask(words);
    final out = <_Heard>[];
    for (var i = 0; i < words.length; i++) {
      if (mask[i]) continue;
      for (final piece in normaliseWords(words[i].text.trim())) {
        out.add(
          _Heard(piece, words[i].start, _probability(words[i].probability)),
        );
      }
    }
    return out;
  }

  static double? _probability(double? p) =>
      p == null || p.isNaN ? null : p.clamp(0.0, 1.0);

  /// Drops engine loops: a phrase of 1 to [maxLoopPhraseWords] words
  /// repeated at least [minLoopRepeats] times in a row, unless the text
  /// itself repeats that phrase at least as often in a row.
  ({List<_Heard> words, int dropped}) _withoutLoops(
    List<_Heard> heard,
    LyricsTextLines text,
  ) {
    final words = [for (final h in heard) h.word];
    final refWords = [for (final t in text.tokens) t.word];
    final drop = List.filled(heard.length, false);
    var i = 0;
    while (i < words.length) {
      var best = (length: 0, repeats: 0);
      for (
        var len = 1;
        len <= thresholds.maxLoopPhraseWords && i + len <= words.length;
        len++
      ) {
        final repeats = _repeatsAt(words, i, len);
        if (repeats >= thresholds.minLoopRepeats &&
            repeats * len > best.repeats * best.length) {
          best = (length: len, repeats: repeats);
        }
      }
      if (best.repeats > 0) {
        final phrase = words.sublist(i, i + best.length);
        if (_maxRepeatsIn(refWords, phrase) < thresholds.minLoopRepeats) {
          for (var k = i; k < i + best.length * best.repeats; k++) {
            drop[k] = true;
          }
        }
        i += best.length * best.repeats;
      } else {
        i++;
      }
    }
    return (
      words: [
        for (var k = 0; k < heard.length; k++)
          if (!drop[k]) heard[k],
      ],
      dropped: drop.where((d) => d).length,
    );
  }

  static int _repeatsAt(List<String> words, int start, int len) {
    var repeats = 1;
    var next = start + len;
    while (next + len <= words.length) {
      for (var k = 0; k < len; k++) {
        if (words[next + k] != words[start + k]) return repeats;
      }
      repeats++;
      next += len;
    }
    return repeats;
  }

  static int _maxRepeatsIn(List<String> words, List<String> phrase) {
    var best = 0;
    for (var i = 0; i + phrase.length <= words.length; i++) {
      var matches = true;
      for (var k = 0; k < phrase.length; k++) {
        if (words[i + k] != phrase[k]) {
          matches = false;
          break;
        }
      }
      if (matches) best = math.max(best, _repeatsAt(words, i, phrase.length));
    }
    return best;
  }

  // ---------------------------------------------------------------------
  // 2. Edit-distance alignment.

  static const _cost = 2; // substitution, insertion, required deletion
  static const _optionalCost = 1; // skipping a backing-vocal word

  /// Pairs (text token, recognised word) aligned as exact matches, in
  /// order.
  static List<(int, int)> _alignWords(List<LyricsToken> ref, List<String> hyp) {
    final n = ref.length;
    final m = hyp.length;
    if (n == 0 || m == 0) return const [];
    final width = m + 1;
    final cost = Int32List((n + 1) * width);
    // 0 diagonal, 1 skip a text word, 2 skip a recognised word.
    final step = Uint8List((n + 1) * width);
    for (var j = 1; j <= m; j++) {
      cost[j] = j * _cost;
      step[j] = 2;
    }
    for (var i = 1; i <= n; i++) {
      final skipRef = ref[i - 1].optional ? _optionalCost : _cost;
      cost[i * width] = cost[(i - 1) * width] + skipRef;
      step[i * width] = 1;
      final word = ref[i - 1].word;
      for (var j = 1; j <= m; j++) {
        final diagonal =
            cost[(i - 1) * width + j - 1] + (word == hyp[j - 1] ? 0 : _cost);
        final up = cost[(i - 1) * width + j] + skipRef;
        final left = cost[i * width + j - 1] + _cost;
        var best = diagonal;
        var move = 0;
        if (up < best) {
          best = up;
          move = 1;
        }
        if (left < best) {
          best = left;
          move = 2;
        }
        cost[i * width + j] = best;
        step[i * width + j] = move;
      }
    }
    final pairs = <(int, int)>[];
    var i = n;
    var j = m;
    while (i > 0 && j > 0) {
      switch (step[i * width + j]) {
        case 0:
          if (ref[i - 1].word == hyp[j - 1]) pairs.add((i - 1, j - 1));
          i--;
          j--;
        case 1:
          i--;
        default:
          j--;
      }
    }
    return pairs.reversed.toList();
  }

  // ---------------------------------------------------------------------
  // 3. Anchors.

  /// Text token index → the recognised word it is anchored to: matches in
  /// runs of at least [LyricsAlignmentThresholds.minAnchorRun], with times
  /// that never go back.
  Map<int, _Heard> _anchors(List<(int, int)> matches, List<_Heard> hyp) {
    final anchors = <int, _Heard>{};
    var runStart = 0;
    for (var k = 1; k <= matches.length; k++) {
      final continues =
          k < matches.length &&
          matches[k].$1 == matches[k - 1].$1 + 1 &&
          matches[k].$2 == matches[k - 1].$2 + 1;
      if (continues) continue;
      if (k - runStart >= thresholds.minAnchorRun) {
        for (var r = runStart; r < k; r++) {
          anchors[matches[r].$1] = hyp[matches[r].$2];
        }
      }
      runStart = k;
    }
    // Times must not go back: keep the longest run of anchors, in text
    // order, whose times never decrease, so one stray time costs only
    // itself.
    final order = anchors.keys.toList()..sort();
    final keep = _longestNonDecreasing([
      for (final index in order) anchors[index]!.start.inMicroseconds,
    ]);
    for (var k = 0; k < order.length; k++) {
      if (!keep.contains(k)) anchors.remove(order[k]);
    }
    return anchors;
  }

  /// Positions of a longest non-decreasing subsequence of [values].
  static Set<int> _longestNonDecreasing(List<int> values) {
    final tails = <int>[]; // position ending the best run of each length
    final previous = List<int>.filled(values.length, -1);
    for (var i = 0; i < values.length; i++) {
      var lo = 0;
      var hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (values[tails[mid]] <= values[i]) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo > 0) previous[i] = tails[lo - 1];
      if (lo == tails.length) {
        tails.add(i);
      } else {
        tails[lo] = i;
      }
    }
    final keep = <int>{};
    var k = tails.isEmpty ? -1 : tails.last;
    while (k >= 0) {
      keep.add(k);
      k = previous[k];
    }
    return keep;
  }

  /// The song's median seconds per word between anchors on the same line,
  /// clamped.
  double _secondsPerWord(LyricsTextLines text, Map<int, _Heard> anchors) {
    final gaps = <double>[];
    for (final line in text.lines) {
      final anchored = [
        for (final i in line.tokens)
          if (anchors.containsKey(i)) i,
      ];
      for (var k = 1; k < anchored.length; k++) {
        final words = anchored[k] - anchored[k - 1];
        final seconds =
            (anchors[anchored[k]]!.start - anchors[anchored[k - 1]]!.start)
                .inMilliseconds /
            1000;
        if (words > 0 && seconds > 0) gaps.add(seconds / words);
      }
    }
    final median = gaps.isEmpty ? 0.3 : (gaps..sort())[gaps.length ~/ 2];
    return median
        .clamp(thresholds.minSecondsPerWord, thresholds.maxSecondsPerWord)
        .toDouble();
  }

  // ---------------------------------------------------------------------
  // 4. Lines.

  AlignedLine _timeLine(
    LyricsTextLine line,
    List<int> counted,
    List<int> anchored,
    Map<int, _Heard> anchors,
    double secondsPerWord,
  ) {
    final allAnchored = [
      for (final i in line.tokens)
        if (anchors.containsKey(i)) i,
    ];
    final ps = [for (final i in allAnchored) anchors[i]!.probability ?? 1.0];
    final coverage = counted.isEmpty ? 0.0 : anchored.length / counted.length;
    final meanP = ps.isEmpty ? 0.0 : ps.reduce((a, b) => a + b) / ps.length;
    final confidence = (coverage * meanP).clamp(0.0, 1.0);
    AlignedLine result(Duration? start, AlignedLineWithholding? why) =>
        AlignedLine(
          text: line.text,
          kind: line.kind,
          start: start,
          confidence: why == null ? confidence : 0,
          anchoredWords: anchored.length,
          requiredWords: counted.length,
          withheld: why,
        );

    if (line.kind == LyricsLineKind.label) return result(null, null);
    if (allAnchored.isEmpty) {
      return result(
        null,
        line.repeatMarker
            ? AlignedLineWithholding.repeatMarker
            : AlignedLineWithholding.unmatched,
      );
    }
    final first = anchors[allAnchored.first]!.start;
    final last = anchors[allAnchored.last]!.start;
    final before = line.tokens.indexOf(allAnchored.first);
    final lead = Duration(
      milliseconds: (before * secondsPerWord * 1000).round(),
    );
    final start = first - lead;
    final timed = result(start.isNegative ? Duration.zero : start, null);
    if (line.repeatMarker) {
      return _withhold(timed, AlignedLineWithholding.repeatMarker);
    }
    if (anchored.isEmpty || coverage < thresholds.minLineCoverage) {
      return _withhold(timed, AlignedLineWithholding.unmatched);
    }
    if (last - first > thresholds.maxLineSpan) {
      return _withhold(timed, AlignedLineWithholding.implausibleTiming);
    }
    return timed;
  }

  // ---------------------------------------------------------------------
  // 5. Repeated choruses.

  void _withholdAmbiguousRepeats(
    LyricsTextLines text,
    List<AlignedLine> lines,
    List<String> refWords,
    List<_Heard> hyp,
    Map<int, _Heard> anchors,
  ) {
    String key(LyricsTextLine line) => [
      for (final i in line.tokens)
        if (!text.tokens[i].optional) text.tokens[i].word,
    ].join(' ');
    final counts = <String, int>{};
    for (final line in text.lines) {
      if (line.kind == LyricsLineKind.label) continue;
      final k = key(line);
      if (k.isEmpty) continue;
      counts[k] = (counts[k] ?? 0) + 1;
    }
    bool repeated(int l) =>
        text.lines[l].kind != LyricsLineKind.label &&
        (counts[key(text.lines[l])] ?? 0) > 1;

    // Regions between timed lines whose text is unique.
    final fences = [
      -1,
      for (var l = 0; l < lines.length; l++)
        if (!repeated(l) &&
            lines[l].isTimed &&
            text.lines[l].kind == LyricsLineKind.sung)
          l,
      lines.length,
    ];
    final heardWords = [for (final h in hyp) h.word];
    for (var f = 1; f < fences.length; f++) {
      final from = fences[f - 1];
      final to = fences[f];
      final groups = <String, List<int>>{};
      for (var l = from + 1; l < to; l++) {
        if (!repeated(l)) continue;
        groups.putIfAbsent(key(text.lines[l]), () => []).add(l);
      }
      if (groups.isEmpty) continue;
      final window = _heardWindow(from, to, text, lines, hyp, anchors);
      for (final MapEntry(key: phrase, value: members) in groups.entries) {
        final allTimed = members.every((l) => lines[l].isTimed);
        final heardTimes = _occurrences(
          heardWords,
          phrase.split(' '),
          window.$1,
          window.$2,
        );
        if (allTimed && heardTimes <= members.length) continue;
        for (final l in members) {
          if (lines[l].withheld == null) {
            lines[l] = _withhold(
              lines[l],
              AlignedLineWithholding.ambiguousRepeat,
            );
          }
        }
      }
    }
  }

  /// The recognised words between two fence lines' anchors.
  static (int, int) _heardWindow(
    int from,
    int to,
    LyricsTextLines text,
    List<AlignedLine> lines,
    List<_Heard> hyp,
    Map<int, _Heard> anchors,
  ) {
    int? indexOf(_Heard? h) {
      if (h == null) return null;
      final i = hyp.indexOf(h);
      return i < 0 ? null : i;
    }

    var start = 0;
    if (from >= 0) {
      final tokens = text.lines[from].tokens.where(anchors.containsKey);
      if (tokens.isNotEmpty) start = (indexOf(anchors[tokens.last]) ?? -1) + 1;
    }
    var end = hyp.length;
    if (to < lines.length) {
      final tokens = text.lines[to].tokens.where(anchors.containsKey);
      if (tokens.isNotEmpty) end = indexOf(anchors[tokens.first]) ?? end;
    }
    return (start, math.max(start, end));
  }

  static int _occurrences(
    List<String> words,
    List<String> phrase,
    int start,
    int end,
  ) {
    if (phrase.isEmpty) return 0;
    var count = 0;
    var i = start;
    while (i + phrase.length <= end) {
      var matches = true;
      for (var k = 0; k < phrase.length; k++) {
        if (words[i + k] != phrase[k]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        count++;
        i += phrase.length;
      } else {
        i++;
      }
    }
    return count;
  }

  /// A timed line may never start before the timed line above it.
  static void _withholdBackwardStarts(List<AlignedLine> lines) {
    Duration? previous;
    for (var l = 0; l < lines.length; l++) {
      final line = lines[l];
      if (!line.isTimed) continue;
      if (previous != null && line.start! <= previous) {
        lines[l] = _withhold(line, AlignedLineWithholding.implausibleTiming);
        continue;
      }
      previous = line.start;
    }
  }

  static AlignedLine _withhold(AlignedLine line, AlignedLineWithholding why) =>
      AlignedLine(
        text: line.text,
        kind: line.kind,
        start: null,
        confidence: 0,
        anchoredWords: line.anchoredWords,
        requiredWords: line.requiredWords,
        withheld: why,
        candidateStart: line.start ?? line.candidateStart,
      );
}

/// One normalised recognised word.
class _Heard {
  const _Heard(this.word, this.start, this.probability);

  final String word;
  final Duration start;
  final double? probability;
}
