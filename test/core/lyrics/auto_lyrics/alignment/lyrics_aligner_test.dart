// Sonus 1.7 AutoLyrics, AL2: aligning trusted plain text to recognised
// word timestamps. Every lyric and timestamp here is invented for the test
// (no third-party lyrics or audio).
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/aligned_lyrics_text.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/asr_word_timestamps.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/lyrics_aligner.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/lyrics_text_lines.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/features/player/domain/services/lrc_parser.dart';

/// Invented verses, each line unique.
const _verseA = [
  'Copper kettles humming in the quiet kitchen light',
  'Paper boats are sailing down the gutter after rain',
  'Every lantern on the harbour wall is burning bright',
  'I will walk the long way home and never feel the same',
];
const _verseB = [
  'Seven sparrows gather on the wire above the lane',
  'Morning trains are rattling through the valley floor',
  'Somebody is whistling an old forgotten tune again',
  'And the tide keeps knocking softly at the open door',
];
const _bridge = [
  'Maybe there is nothing left to carry anymore',
  'Lay the heavy suitcase down beside the station clock',
];
const _chorus = [
  'Hold on hold on to the silver line',
  'We are dancing under borrowed skies tonight',
];

/// A sung line: its text and when it starts, in seconds.
typedef _Sung = (String text, double at);

/// Recognised words for [sung] lines: one word every 0.35 s from each
/// line's start, with probability [p]. [drop] removes words by their
/// position in each line; [replace] swaps a word.
List<AsrWord> _heard(
  List<_Sung> sung, {
  double p = 0.9,
  Set<int> Function(int line)? drop,
  Map<int, Map<int, String>> replace = const {},
}) => [
  for (var l = 0; l < sung.length; l++)
    for (final (w, word) in sung[l].$1.split(' ').indexed)
      if (!(drop?.call(l).contains(w) ?? false))
        AsrWord(
          text: replace[l]?[w] ?? word,
          start: _at(sung[l].$2 + w * 0.35),
          probability: p,
        ),
];

Duration _at(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

/// Lines laid out from [start], [gap] seconds apart.
List<_Sung> _sing(List<String> lines, double start, {double gap = 4}) => [
  for (final (i, text) in lines.indexed) (text, start + i * gap),
];

Duration? _startOf(LyricsAlignmentResult r, String text, {int occurrence = 0}) {
  final matches = r.lines.where((l) => l.text == text).toList();
  return matches[occurrence].start;
}

const _aligner = LyricsAligner();

void main() {
  group('clean alignment', () {
    final sung = [..._sing(_verseA, 10), ..._sing(_verseB, 30)];
    final result = _aligner.align(
      lyricsText: [..._verseA, '', ..._verseB].join('\n'),
      recognised: _heard(sung),
    );

    test('every line is timed at its first word', () {
      expect(result.isAccepted, isTrue);
      expect(result.linesTotal, 8);
      expect(result.linesTimed, 8);
      for (final (text, at) in sung) {
        expect(
          _startOf(result, text)!.inMilliseconds,
          closeTo(at * 1000, 1),
          reason: text,
        );
      }
    });

    test('the confidence is the anchored share times the engine '
        'probability, and the tier is 2, never 3', () {
      expect(result.anchoredWordShare, 1);
      expect(result.confidence, closeTo(0.9, 1e-9));
      expect(
        result.qualityTier,
        AutoLyricsQualityTier.functionalSynchronisation,
      );
      expect(result.qualityTier!.isMet, isTrue);
      expect(AutoLyricsQualityTier.productionQuality.isMet, isFalse);
    });

    test('the LRC reads back with LrcParser at the same times', () {
      final lrc = result.lrc!;
      // The header names the timed lines of the plain text (owner decision
      // 2026-12-14); LrcParser ignores it.
      expect(lrc.split('\n').first, startsWith('[sonus-aligned:v1/'));
      expect(lrc.split('\n')[1], '[00:10.00]${_verseA.first}');
      final parsed = LrcParser.parse(lrc);
      expect(parsed, hasLength(8));
      for (final (i, line) in parsed.indexed) {
        expect(line.text, sung[i].$1);
        expect(line.timestamp.inMilliseconds, closeTo(sung[i].$2 * 1000, 10));
      }
    });
  });

  test('LRC times are minutes, seconds and hundredths, rounded down', () {
    expect(
      LyricsAlignmentResult.formatLrcTime(
        const Duration(minutes: 61, seconds: 5, milliseconds: 129),
      ),
      '[61:05.12]',
    );
    expect(LyricsAlignmentResult.formatLrcTime(Duration.zero), '[00:00.00]');
  });

  group('missing words', () {
    final sung = [..._sing(_verseA, 10), ..._sing(_verseB, 30)];
    // Line 1 loses its first two words; line 5 loses most of its words;
    // line 6 has two words misheard.
    final result = _aligner.align(
      lyricsText: [..._verseA, ..._verseB].join('\n'),
      recognised: _heard(
        sung,
        drop: (l) => switch (l) {
          1 => {0, 1},
          5 => {0, 1, 2, 3, 4, 5},
          _ => const {},
        },
        replace: {
          6: {2: 'whistle', 5: 'forgot'},
        },
      ),
    );

    test('a line still largely heard is timed; its unheard first words are '
        "placed at the song's word rate", () {
      expect(result.isAccepted, isTrue);
      // Sung at 14 s; its third word, the first heard, at 14.7 s.
      final start = _startOf(result, _verseA[1])!;
      expect(start.inMilliseconds, closeTo(14000, 50));
    });

    test('a line mostly unheard is withheld, never guessed', () {
      final line = result.lines.firstWhere((l) => l.text == _verseB[1]);
      expect(line.isTimed, isFalse);
      expect(line.withheld, AlignedLineWithholding.unmatched);
      expect(result.lrc, isNot(contains(_verseB[1])));
    });

    test('the withheld line stays in the shown text, with no time', () {
      final lrc = result.lrc!;
      final merged = AlignedLyricsText.merge(
        plainText: result.sourceText,
        syncedText: lrc,
        syncedLineCount: LrcParser.parse(lrc).length,
      )!;
      final shown = merged.firstWhere((l) => l.text == _verseB[1]);
      expect(shown.syncedIndex, isNull);
      expect(merged.map((l) => l.text), [for (final l in result.lines) l.text]);
    });

    test('misheard words do not stop a line from being timed', () {
      expect(_startOf(result, _verseB[2])!.inMilliseconds, closeTo(38000, 1));
    });
  });

  group('repeated choruses', () {
    test('each heard repetition between unique lines is timed at its own '
        'place', () {
      final sung = [
        ..._sing(_verseA, 10),
        ..._sing(_chorus, 26),
        ..._sing(_verseB, 40),
        ..._sing(_chorus, 56),
        ..._sing(_bridge, 70),
        ..._sing(_chorus, 80),
      ];
      final result = _aligner.align(
        lyricsText: sung.map((s) => s.$1).join('\n'),
        recognised: _heard(sung),
      );
      expect(result.isAccepted, isTrue);
      for (final (occurrence, at) in [(0, 26.0), (1, 56.0), (2, 80.0)]) {
        expect(
          _startOf(
            result,
            _chorus.first,
            occurrence: occurrence,
          )!.inMilliseconds,
          closeTo(at * 1000, 1),
        );
      }
    });

    test('a chorus sung twice in a row but heard once is withheld: which '
        'repetition was heard is never guessed', () {
      final text = [..._verseA, ..._chorus, ..._chorus, ..._verseB];
      final sung = [
        ..._sing(_verseA, 10),
        ..._sing(_chorus, 26),
        // The second chorus (34 s) was not recognised at all.
        ..._sing(_verseB, 42),
      ];
      final result = _aligner.align(
        lyricsText: text.join('\n'),
        recognised: _heard(sung),
      );
      final chorusLines = result.lines.where((l) => _chorus.contains(l.text));
      expect(chorusLines, hasLength(4));
      for (final line in chorusLines) {
        expect(line.isTimed, isFalse, reason: line.text);
      }
      expect(
        chorusLines.where(
          (l) => l.withheld == AlignedLineWithholding.ambiguousRepeat,
        ),
        isNotEmpty,
      );
      expect(result.lrc, isNot(contains(_chorus.first)));
      expect(_startOf(result, _verseB.first)!.inMilliseconds, 42000);
    });

    test('a chorus written once but heard three times is withheld', () {
      final text = [..._verseA, ..._chorus, ..._verseB, ..._chorus];
      final sung = [
        ..._sing(_verseA, 10),
        ..._sing(_chorus, 26),
        ..._sing(_chorus, 34),
        ..._sing(_chorus, 42),
        ..._sing(_verseB, 50),
        ..._sing(_chorus, 66),
      ];
      final result = _aligner.align(
        lyricsText: text.join('\n'),
        recognised: _heard(sung),
      );
      final first = result.lines.where((l) => l.text == _chorus.first).first;
      expect(first.isTimed, isFalse);
      expect(first.withheld, AlignedLineWithholding.ambiguousRepeat);
      // After the last unique line, the one repetition is unambiguous.
      expect(
        _startOf(result, _chorus.first, occurrence: 1)!.inMilliseconds,
        66000,
      );
    });

    test('a line marked as repeating ("(x2)") is never timed', () {
      final result = _aligner.align(
        lyricsText: [..._verseA, '${_chorus.first} (x2)'].join('\n'),
        recognised: _heard([
          ..._sing(_verseA, 10),
          (_chorus.first, 26),
          (_chorus.first, 30),
        ]),
      );
      final marked = result.lines.last;
      expect(marked.text, '${_chorus.first} (x2)');
      expect(marked.isTimed, isFalse);
      expect(marked.withheld, AlignedLineWithholding.repeatMarker);
    });
  });

  group('an instrumental with phantom words', () {
    // The text is for a song with singing; the recording heard is an
    // instrumental, where the engine made up a looping line and tags.
    final phantom = [
      const AsrWord(text: '[Music]', start: Duration(seconds: 1)),
      const AsrWord(text: '(upbeat', start: Duration(seconds: 2)),
      const AsrWord(text: 'music)', start: Duration(seconds: 2)),
      for (var i = 0; i < 12; i++)
        for (final (w, word) in 'the lantern of the world'.split(' ').indexed)
          AsrWord(
            text: word,
            start: _at(20 + i * 3 + w * 0.3),
            probability: 0.98,
          ),
      const AsrWord(text: 'oh', start: Duration(seconds: 70), probability: 0.6),
    ];
    final result = _aligner.align(
      lyricsText: [..._verseA, ..._verseB].join('\n'),
      recognised: phantom,
    );

    test('is withheld entirely: no line is timed, no text is stored', () {
      expect(result.isAccepted, isFalse);
      expect(result.lrc, isNull);
      expect(result.qualityTier, isNull);
      expect(result.linesTimed, 0);
      expect(
        result.songWithheld,
        contains(AlignmentSongWithholding.tooFewRecognisedWords),
      );
      expect(
        result.songWithheld,
        contains(AlignmentSongWithholding.tooFewAnchoredWords),
      );
    });

    test('the loop is dropped and sound tags are ignored', () {
      expect(result.droppedLoopWords, 60);
      expect(result.recognisedWords, 1);
    });
  });

  test('a phrase the text itself repeats is not treated as a loop', () {
    const hook = 'na na hey';
    final text = [..._verseA, for (var i = 0; i < 6; i++) hook, ..._verseB];
    final sung = [
      ..._sing(_verseA, 10),
      for (var i = 0; i < 6; i++) (hook, 26.0 + i * 1.2),
      ..._sing(_verseB, 40),
    ];
    final result = _aligner.align(
      lyricsText: text.join('\n'),
      recognised: _heard(sung),
    );
    expect(result.droppedLoopWords, 0);
    expect(result.isAccepted, isTrue);
  });

  group('layered and duplicated lines', () {
    test('backing vocals in parentheses may go unheard without costing the '
        'line or the song', () {
      final text = [
        '${_verseA[0]} (oh yeah)',
        '(Ooh ooh ahh)',
        ..._verseA.skip(1),
        ..._verseB,
      ];
      final sung = [..._sing(_verseA, 10), ..._sing(_verseB, 30)];
      final result = _aligner.align(
        lyricsText: text.join('\n'),
        recognised: _heard(sung),
      );
      expect(result.isAccepted, isTrue);
      expect(result.anchoredWordShare, 1);
      final first = result.lines.first;
      expect(first.isTimed, isTrue);
      expect(first.start!.inMilliseconds, 10000);
      final backing = result.lines[1];
      expect(backing.kind, LyricsLineKind.backing);
      expect(backing.isTimed, isFalse);
      expect(result.timedLineShare, 1, reason: 'backing lines are optional');
    });

    test('a doubled line heard once is withheld; the lines around it are '
        'timed', () {
      const doubled = 'Light it up light it up again';
      final text = [..._verseA, doubled, doubled, ..._verseB];
      final sung = [
        ..._sing(_verseA, 10),
        (doubled, 26.0),
        ..._sing(_verseB, 34),
      ];
      final result = _aligner.align(
        lyricsText: text.join('\n'),
        recognised: _heard(sung),
      );
      final copies = result.lines.where((l) => l.text == doubled).toList();
      expect(copies, hasLength(2));
      expect(copies.any((l) => l.isTimed), isFalse);
      expect(_startOf(result, _verseB.first)!.inMilliseconds, 34000);
      expect(_startOf(result, _verseA.last)!.inMilliseconds, 22000);
    });

    test('section labels are never timed or written into the LRC', () {
      final text = ['[Verse 1]', ..._verseA, 'Chorus:', ..._verseB];
      final sung = [..._sing(_verseA, 10), ..._sing(_verseB, 30)];
      final result = _aligner.align(
        lyricsText: text.join('\n'),
        recognised: _heard(sung),
      );
      expect(result.lines.first.kind, LyricsLineKind.label);
      expect(result.lines[5].kind, LyricsLineKind.label);
      expect(result.linesTotal, 8);
      expect(result.lrc, isNot(contains('[Verse 1]')));
      expect(result.lrc, isNot(contains('Chorus:')));
      // Kept as untimed lines of the shown text (owner decision 2026-12-14).
      final lrc = result.lrc!;
      final merged = AlignedLyricsText.merge(
        plainText: text.join('\n'),
        syncedText: lrc,
        syncedLineCount: LrcParser.parse(lrc).length,
      )!;
      expect(merged.map((l) => l.text), text);
      expect(merged.first.syncedIndex, isNull);
      expect(merged[5].syncedIndex, isNull);
      expect([for (final l in merged) l.syncedIndex].whereType<int>(), [
        0,
        1,
        2,
        3,
        4,
        5,
        6,
        7,
      ]);
    });
  });

  group('gating', () {
    test('too few recognised words withholds the song', () {
      final result = _aligner.align(
        lyricsText: _verseA.take(2).join('\n'),
        recognised: _heard(_sing(_verseA.take(2).toList(), 10)),
      );
      expect(result.recognisedWords, lessThan(20));
      expect(result.isAccepted, isFalse);
      expect(result.lrc, isNull);
    });

    test('too little of the text anchored withholds the song', () {
      final result = _aligner.align(
        lyricsText: [..._verseA, ..._verseB, ..._bridge].join('\n'),
        recognised: _heard(_sing(_verseA, 10)),
      );
      expect(
        result.songWithheld,
        contains(AlignmentSongWithholding.tooFewAnchoredWords),
      );
      expect(result.linesTimed, 0);
    });

    test('a line whose words spread over a long gap is withheld', () {
      // The first line's last two words are heard 15 s after the rest.
      final first = _verseA.first.split(' ');
      final words = [
        for (final (w, word) in first.indexed)
          AsrWord(
            text: word,
            start: _at(w < 6 ? 10 + w * 0.35 : 25 + w * 0.35),
            probability: 0.9,
          ),
        ..._heard([
          ..._sing(_verseA.skip(1).toList(), 30),
          ..._sing(_verseB, 50),
        ]),
      ];
      final result = _aligner.align(
        lyricsText: [..._verseA, ..._verseB].join('\n'),
        recognised: words,
      );
      expect(result.isAccepted, isTrue);
      expect(result.lines.first.isTimed, isFalse);
      expect(
        result.lines.first.withheld,
        AlignedLineWithholding.implausibleTiming,
      );
    });

    test('one stray time costs only its own word', () {
      final words = _heard([..._sing(_verseA, 10), ..._sing(_verseB, 30)]);
      // One word of the first line is heard 40 s late.
      final stray = [
        for (final (i, w) in words.indexed)
          i == 3
              ? AsrWord(
                  text: w.text,
                  start: w.start + const Duration(seconds: 40),
                  probability: w.probability,
                )
              : w,
      ];
      final result = _aligner.align(
        lyricsText: [..._verseA, ..._verseB].join('\n'),
        recognised: stray,
      );
      expect(result.isAccepted, isTrue);
      expect(result.linesTimed, 8);
      expect(result.lines.first.start!.inMilliseconds, 10000);
    });
  });

  group('text', () {
    test('words are normalised the same way on both sides', () {
      expect(normaliseWords("Don’t STOP — it's a well-worn road!"), [
        "don't",
        'stop',
        "it's",
        'a',
        'well',
        'worn',
        'road',
      ]);
    });

    test('labels, backing lines and repeat markers are recognised', () {
      final text = LyricsTextLines.parse(
        '[Chorus]\nVerse 2:\nBridge over the river\n(ooh ooh)\n'
        'Sing it loud (x2)\nRelax 2\nOn repeat',
      );
      expect(
        [for (final l in text.lines) l.kind],
        [
          LyricsLineKind.label,
          LyricsLineKind.label,
          LyricsLineKind.sung,
          LyricsLineKind.backing,
          LyricsLineKind.sung,
          LyricsLineKind.sung,
          LyricsLineKind.sung,
        ],
      );
      expect(
        [for (final l in text.lines) l.repeatMarker],
        [false, false, false, false, true, false, false],
      );
    });
  });

  test('the production engine binding is unavailable and recognises '
      'nothing', () async {
    const provider = UnavailableAsrWordTimestampProvider();
    expect(provider.isAvailable, isFalse);
    await expectLater(
      provider.transcribe(
        const AsrRequest(songId: 'song-1', audioPath: '/music/a.mp3'),
      ),
      throwsA(isA<AsrEngineUnavailable>()),
    );
  });
}
