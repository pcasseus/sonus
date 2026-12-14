/// Sonus 1.7 AutoLyrics, AL2: the thresholds the aligner uses.
///
/// Documented with their calibration and measured behaviour in
/// `docs/sonus-1.7/SONUS_1_7_AUTOLYRICS_THRESHOLDS.md`. They are a
/// starting point measured on Windows host data (AL0, 20 songs), **not**
/// validated to identify incorrect lyrics or timing reliably (owner
/// decision O3 is not approved). Recalibrate before relying on them.
class LyricsAlignmentThresholds {
  const LyricsAlignmentThresholds({
    this.minRecognisedWords = 20,
    this.minAnchoredWordShare = 0.5,
    this.minTimedLineShare = 0.5,
    this.minAnchorRun = 2,
    this.minLineCoverage = 0.5,
    this.maxLineSpan = const Duration(seconds: 12),
    this.minLoopRepeats = 6,
    this.maxLoopPhraseWords = 8,
    this.minSecondsPerWord = 0.15,
    this.maxSecondsPerWord = 0.6,
  });

  /// The values documented for algorithm version 1.
  static const LyricsAlignmentThresholds v1 = LyricsAlignmentThresholds();

  /// Song gate (AL0 O3 proposal): fewer recognised words than this (after
  /// loops and sound tags are removed) withholds the song.
  final int minRecognisedWords;

  /// Song gate (AL0 O3 proposal: 50 %): the share of the text's sung words
  /// that must be anchored to a recognised word.
  final double minAnchoredWordShare;

  /// Song gate (introduced in AL2): the share of sung lines that must be
  /// timed; otherwise the result would be mostly gaps.
  final double minTimedLineShare;

  /// Anchors (introduced in AL2): a matched word anchors timing only inside
  /// a run of at least this many consecutive matched words. Lone matches of
  /// common words ("I", "the") are not trusted.
  final int minAnchorRun;

  /// Lines (introduced in AL2): the share of a line's sung words that must
  /// be anchored for the line to be timed; otherwise it is withheld.
  final double minLineCoverage;

  /// Lines (introduced in AL2): a line whose anchors spread wider than this
  /// was matched across a gap and is withheld.
  final Duration maxLineSpan;

  /// Loops (AL0 O3 proposal: 6): a recognised phrase repeated this many
  /// times in a row, where the text never repeats it so often, is an
  /// engine loop and is dropped.
  final int minLoopRepeats;

  /// Loops: the longest phrase, in words, checked for repetition.
  final int maxLoopPhraseWords;

  /// Line starts: the clamp on the song's measured seconds per word, used
  /// to place a line whose first word was not anchored.
  final double minSecondsPerWord;
  final double maxSecondsPerWord;
}
