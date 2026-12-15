import '../alignment/asr_word_timestamps.dart';
import '../alignment/lyrics_aligner.dart';
import '../alignment/lyrics_text_lines.dart';

/// The numbers of the AL3 transcription gate. **Provisional:** proposed by
/// the AL0 host study (thresholds report section 2.2, 20 songs, Windows
/// host) and not validated on the owner's library or the phone (O3 is not
/// approved). They suppress unreliable output; they do not show that what
/// passes is correct.
class TranscriptionThresholds {
  const TranscriptionThresholds({
    required this.minSongMeanProbability,
    required this.minLineMeanProbability,
    required this.loopSegmentRepeats,
    required this.minWords,
  });

  /// AL0 proposal: kept 16 of 20 songs, and still let one song with 67 %
  /// word error through (confidently wrong).
  static const v1 = TranscriptionThresholds(
    minSongMeanProbability: 0.85,
    minLineMeanProbability: 0.5,
    loopSegmentRepeats: 6,
    minWords: 10,
  );

  /// The song's mean word probability below which nothing is stored.
  final double minSongMeanProbability;

  /// A line whose mean word probability is lower is left out.
  final double minLineMeanProbability;

  /// This many identical segments in a row is an engine loop (AL0 saw 34
  /// and 44): the whole song is withheld.
  final int loopSegmentRepeats;

  /// Fewer recognised words than this (but some) is too little to trust:
  /// withheld. An engineering safeguard against a lone invented phrase over
  /// an instrumental; not measured by AL0.
  final int minWords;
}

/// What the gate decided for the song.
enum TranscriptionDecision {
  /// Draft text and timing may be stored (tier 1, experimental).
  generated,

  /// Unreliable: nothing is stored but the status.
  withheld,

  /// No sung words were recognised at all: nothing is stored.
  instrumental,
}

/// Why a song was withheld.
enum TranscriptionWithholding {
  engineLoop,
  tooFewWords,
  lowConfidence,
  noReliableLines,
}

/// One kept line: draft text and the time its first word starts.
class TranscribedLine {
  const TranscribedLine({
    required this.start,
    required this.text,
    required this.meanProbability,
  });

  final Duration start;
  final String text;
  final double meanProbability;
}

class TranscriptionResult {
  const TranscriptionResult({
    required this.decision,
    required this.lines,
    required this.linesTotal,
    required this.words,
    required this.confidence,
    this.withheld = const [],
  });

  final TranscriptionDecision decision;

  /// The kept lines, in time order; empty unless [decision] is generated.
  final List<TranscribedLine> lines;

  /// Lines with at least one recognised word, before any was left out.
  final int linesTotal;

  /// Recognised words, without sound tags.
  final int words;

  /// The song's mean word probability, 0 to 1. Stored for display and later
  /// calibration; **not** a validated accuracy measure (O3).
  final double confidence;

  final List<TranscriptionWithholding> withheld;
}

/// Sonus 1.7 AutoLyrics, AL3: decides what of a transcription may be kept,
/// as experimental draft lyrics (tier 1).
///
/// Owner decision O4: draft-quality development only; unreliable output is
/// suppressed, and passing this gate never means the text is correct. In
/// order:
/// 1. Sound tags ("[MUSIC]", "(upbeat music)") are removed
///    ([LyricsAligner.soundTagMask]).
/// 2. No recognised word at all: [TranscriptionDecision.instrumental].
/// 3. An engine loop ([TranscriptionThresholds.loopSegmentRepeats] identical
///    segments in a row), too few words, or a low song mean probability:
///    withheld.
/// 4. Each segment is a line. A line with a low mean probability, or one
///    that would not start after the previous kept line, is left out:
///    uncertain generated text is not shown. No kept line: withheld.
class TranscriptionGate {
  const TranscriptionGate({this.thresholds = TranscriptionThresholds.v1});

  /// Stored as the status `algorithm_version`. Raise it when the rules or
  /// [TranscriptionThresholds.v1] change.
  static const int algorithmVersion = 1;

  final TranscriptionThresholds thresholds;

  TranscriptionResult evaluate(AsrTranscript transcript) {
    final segments = transcript.segments.isNotEmpty
        ? transcript.segments
        : [
            if (transcript.words.isNotEmpty)
              AsrSegment(
                start: transcript.words.first.start,
                end: transcript.words.last.start,
                text: transcript.words.map((w) => w.text).join(' '),
                words: transcript.words,
              ),
          ];

    final lines = <({List<AsrWord> words, String key})>[];
    for (final segment in segments) {
      final mask = LyricsAligner.soundTagMask(segment.words);
      final words = [
        for (var i = 0; i < segment.words.length; i++)
          if (!mask[i] && normaliseWords(segment.words[i].text).isNotEmpty)
            segment.words[i],
      ];
      lines.add((
        words: words,
        key: [for (final w in words) ...normaliseWords(w.text)].join(' '),
      ));
    }

    final sung = [for (final l in lines) ...l.words];
    final linesTotal = lines.where((l) => l.words.isNotEmpty).length;
    final confidence = _mean(sung);
    TranscriptionResult withheld(List<TranscriptionWithholding> why) =>
        TranscriptionResult(
          decision: TranscriptionDecision.withheld,
          lines: const [],
          linesTotal: linesTotal,
          words: sung.length,
          confidence: confidence,
          withheld: why,
        );

    if (sung.isEmpty) {
      return const TranscriptionResult(
        decision: TranscriptionDecision.instrumental,
        lines: [],
        linesTotal: 0,
        words: 0,
        confidence: 0,
      );
    }
    final why = [
      if (_longestRun(lines.map((l) => l.key)) >= thresholds.loopSegmentRepeats)
        TranscriptionWithholding.engineLoop,
      if (sung.length < thresholds.minWords)
        TranscriptionWithholding.tooFewWords,
      if (confidence < thresholds.minSongMeanProbability)
        TranscriptionWithholding.lowConfidence,
    ];
    if (why.isNotEmpty) return withheld(why);

    final kept = <TranscribedLine>[];
    for (final line in lines) {
      if (line.words.isEmpty) continue;
      final p = _mean(line.words);
      if (p < thresholds.minLineMeanProbability) continue;
      final start = line.words.first.start;
      if (kept.isNotEmpty && start <= kept.last.start) continue;
      kept.add(
        TranscribedLine(
          start: start,
          text: line.words.map((w) => w.text.trim()).join(' '),
          meanProbability: p,
        ),
      );
    }
    if (kept.isEmpty) {
      return withheld([TranscriptionWithholding.noReliableLines]);
    }
    return TranscriptionResult(
      decision: TranscriptionDecision.generated,
      lines: kept,
      linesTotal: linesTotal,
      words: sung.length,
      confidence: confidence,
    );
  }

  static double _mean(List<AsrWord> words) {
    if (words.isEmpty) return 0;
    var sum = 0.0;
    for (final w in words) {
      final p = w.probability;
      sum += p == null || p.isNaN ? 0 : p.clamp(0.0, 1.0);
    }
    return sum / words.length;
  }

  static int _longestRun(Iterable<String> keys) {
    var best = 0;
    var run = 0;
    String? previous;
    for (final key in keys) {
      if (key.isEmpty) {
        run = 0;
        previous = null;
        continue;
      }
      run = key == previous ? run + 1 : 1;
      previous = key;
      if (run > best) best = run;
    }
    return best;
  }
}
