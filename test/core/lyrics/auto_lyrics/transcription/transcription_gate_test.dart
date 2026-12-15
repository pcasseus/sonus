// Sonus 1.7 AutoLyrics, AL3: the transcription gate (experimental draft
// lyrics). Invented words only.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/transcribed_lyrics_text.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/transcription/transcription_gate.dart';
import 'package:sonus_next/features/player/domain/services/lrc_parser.dart';

const _phrases = [
  'Copper kettles humming in the kitchen',
  'Paper boats are sailing down the gutter',
  'Every lantern on the wall is burning',
  'I will walk the long way home tonight',
];

AsrSegment _segment(int index, String text, {double p = 0.92, int? atMs}) {
  final start = atMs ?? 10000 + index * 4000;
  final words = text.split(' ');
  return AsrSegment(
    start: Duration(milliseconds: start),
    end: Duration(milliseconds: start + 3500),
    text: text,
    words: [
      for (final (i, w) in words.indexed)
        AsrWord(
          text: w,
          start: Duration(milliseconds: start + i * 300),
          probability: p,
        ),
    ],
  );
}

AsrTranscript _transcript(List<AsrSegment> segments) => AsrTranscript(
  words: [for (final s in segments) ...s.words],
  segments: segments,
  engine: 'fake',
);

void main() {
  const gate = TranscriptionGate();

  test('a confident transcription becomes draft lines at their first '
      "word's time", () {
    final result = gate.evaluate(
      _transcript([for (final (i, t) in _phrases.indexed) _segment(i, t)]),
    );
    expect(result.decision, TranscriptionDecision.generated);
    expect(result.lines.map((l) => l.text), _phrases);
    expect(result.lines.first.start, const Duration(seconds: 10));
    expect(result.linesTotal, 4);
    expect(result.confidence, closeTo(0.92, 1e-9));
  });

  test('only sound tags is instrumental: nothing is kept', () {
    final result = gate.evaluate(
      _transcript([
        _segment(0, '[MUSIC]'),
        _segment(1, '(upbeat music)'),
        _segment(2, '*instrumental*'),
      ]),
    );
    expect(result.decision, TranscriptionDecision.instrumental);
    expect(result.lines, isEmpty);
    expect(result.words, 0);
  });

  test('no words at all is instrumental', () {
    expect(
      gate.evaluate(_transcript(const [])).decision,
      TranscriptionDecision.instrumental,
    );
  });

  test('sound tags are removed from a line; backing vocals are kept', () {
    final result = gate.evaluate(
      _transcript([
        _segment(0, '(upbeat music) ${_phrases[0]}'),
        _segment(1, '${_phrases[1]} (oh oh)'),
        _segment(2, _phrases[2]),
        _segment(3, '[BLANK_AUDIO]'),
      ]),
    );
    expect(result.decision, TranscriptionDecision.generated);
    expect(result.lines.map((l) => l.text), [
      _phrases[0],
      '${_phrases[1]} (oh oh)',
      _phrases[2],
    ]);
    expect(result.linesTotal, 3);
  });

  test('an engine loop withholds the whole song', () {
    final result = gate.evaluate(
      _transcript([
        _segment(0, _phrases[0]),
        for (var i = 1; i <= 6; i++) _segment(i, 'Thank you for watching'),
      ]),
    );
    expect(result.decision, TranscriptionDecision.withheld);
    expect(result.withheld, contains(TranscriptionWithholding.engineLoop));
    expect(result.lines, isEmpty);
  });

  test('five repeats in a row is not a loop (a sung refrain)', () {
    final result = gate.evaluate(
      _transcript([
        _segment(0, _phrases[0]),
        for (var i = 1; i <= 5; i++) _segment(i, 'Hold on hold on to me'),
      ]),
    );
    expect(result.decision, TranscriptionDecision.generated);
    expect(result.lines, hasLength(6));
  });

  test('a low song mean probability withholds the song', () {
    final result = gate.evaluate(
      _transcript([
        for (final (i, t) in _phrases.indexed) _segment(i, t, p: 0.84),
      ]),
    );
    expect(result.decision, TranscriptionDecision.withheld);
    expect(result.withheld, [TranscriptionWithholding.lowConfidence]);
    expect(result.confidence, closeTo(0.84, 1e-9));
  });

  test('a lone phrase is too little to trust', () {
    final result = gate.evaluate(
      _transcript([_segment(0, 'Thank you so much')]),
    );
    expect(result.decision, TranscriptionDecision.withheld);
    expect(result.withheld, [TranscriptionWithholding.tooFewWords]);
  });

  test('an uncertain line is left out, not shown', () {
    final result = gate.evaluate(
      _transcript([
        _segment(0, _phrases[0], p: 0.99),
        _segment(1, _phrases[1], p: 0.49),
        _segment(2, _phrases[2], p: 0.99),
        _segment(3, _phrases[3], p: 0.99),
        _segment(4, _phrases[0], p: 0.99),
      ]),
    );
    expect(result.decision, TranscriptionDecision.generated);
    expect(result.lines.map((l) => l.text), isNot(contains(_phrases[1])));
    expect(result.lines, hasLength(4));
    expect(result.linesTotal, 5);
  });

  test('a line that would not start after the previous one is left out', () {
    final result = gate.evaluate(
      _transcript([
        _segment(0, _phrases[0], atMs: 10000),
        _segment(1, _phrases[1], atMs: 20000),
        _segment(2, _phrases[2], atMs: 15000),
        _segment(3, _phrases[3], atMs: 30000),
      ]),
    );
    expect(result.lines.map((l) => l.start.inSeconds), [10, 20, 30]);
  });

  test('every line withheld withholds the song', () {
    const strict = TranscriptionGate(
      thresholds: TranscriptionThresholds(
        minSongMeanProbability: 0.5,
        minLineMeanProbability: 1.1,
        loopSegmentRepeats: 6,
        minWords: 1,
      ),
    );
    final none = strict.evaluate(
      _transcript([for (final (i, t) in _phrases.indexed) _segment(i, t)]),
    );
    expect(none.decision, TranscriptionDecision.withheld);
    expect(none.withheld, [TranscriptionWithholding.noReliableLines]);
  });

  test('an engine with no segments is read as one line', () {
    final words = [
      for (final s in [_segment(0, _phrases[0]), _segment(1, _phrases[1])])
        ...s.words,
    ];
    final result = gate.evaluate(AsrTranscript(words: words, engine: 'x'));
    expect(result.decision, TranscriptionDecision.generated);
    expect(result.lines, hasLength(1));
  });

  group('stored form', () {
    final lines = [
      TranscribedLine(
        start: const Duration(minutes: 1, seconds: 2, milliseconds: 345),
        text: 'Copper kettles',
        meanProbability: 0.9,
      ),
      const TranscribedLine(
        start: Duration(seconds: 70),
        text: 'Paper boats',
        meanProbability: 0.9,
      ),
    ];

    test('the synced text is marked as transcription and LRC readers skip '
        'the mark', () {
      final synced = TranscribedLyricsText.synced(lines);
      expect(
        synced,
        '[sonus-transcribed:v1]\n[01:02.34]Copper kettles\n[01:10.00]Paper boats',
      );
      expect(TranscribedLyricsText.isTranscribed(synced), isTrue);
      final parsed = LrcParser.parse(synced);
      expect(parsed.map((l) => l.text), ['Copper kettles', 'Paper boats']);
      expect(parsed.first.timestamp, const Duration(milliseconds: 62340));
    });

    test('the plain text is the same lines', () {
      expect(TranscribedLyricsText.plain(lines), 'Copper kettles\nPaper boats');
    });

    test('other lyrics are not transcription', () {
      expect(TranscribedLyricsText.isTranscribed(null), isFalse);
      expect(TranscribedLyricsText.isTranscribed('[00:01.00]Hi'), isFalse);
      expect(
        TranscribedLyricsText.isTranscribed(
          '[sonus-aligned:v1/0123456789abcdef/0]\n[00:01.00]Hi',
        ),
        isFalse,
      );
    });
  });
}
