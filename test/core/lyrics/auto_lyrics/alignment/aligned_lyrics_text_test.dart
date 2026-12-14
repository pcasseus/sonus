// Sonus 1.7 AutoLyrics (owner decision 2026-12-14): generated timing is
// shown with the plain text it was aligned to, so uncertain lines, section
// labels and repeat markers stay visible without an invented time.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/alignment/aligned_lyrics_text.dart';
import 'package:sonus_next/features/player/domain/services/lrc_parser.dart';

const _plain =
    '[Verse 1]\n'
    'Paper lanterns on the river\n'
    'Carry every name we gave\n'
    '\n'
    'Chorus:\n'
    'Hold the light (hold the light)\n'
    'Hold the light (x2)\n'
    'Somewhere past the harbour wall';

// Lines (blank ones skipped): 0 label, 1 sung, 2 sung, 3 label, 4 sung,
// 5 repeat marker, 6 sung. The aligner timed 1, 2, 4 and 6.
String _synced() =>
    '${AlignedLyricsText.header(_plain, const [1, 2, 4, 6])}\n'
    '[00:10.00]Paper lanterns on the river\n'
    '[00:14.00]Carry every name we gave\n'
    '[00:30.00]Hold the light (hold the light)\n'
    '[00:41.00]Somewhere past the harbour wall';

List<AlignedTextLine>? _merge({String? plain = _plain, String? synced}) {
  final text = synced ?? _synced();
  return AlignedLyricsText.merge(
    plainText: plain,
    syncedText: text,
    syncedLineCount: LrcParser.parse(text).length,
  );
}

void main() {
  test('every line of the plain text is shown in order; only the timed '
      'lines carry a time', () {
    expect(_merge(), const [
      AlignedTextLine(text: '[Verse 1]'),
      AlignedTextLine(text: 'Paper lanterns on the river', syncedIndex: 0),
      AlignedTextLine(text: 'Carry every name we gave', syncedIndex: 1),
      AlignedTextLine(text: 'Chorus:'),
      AlignedTextLine(text: 'Hold the light (hold the light)', syncedIndex: 2),
      AlignedTextLine(text: 'Hold the light (x2)'),
      AlignedTextLine(text: 'Somewhere past the harbour wall', syncedIndex: 3),
    ]);
  });

  test('the header is ignored by the LRC parser', () {
    final parsed = LrcParser.parse(_synced());
    expect(parsed, hasLength(4));
    expect(parsed.first.text, 'Paper lanterns on the river');
    expect(parsed.first.timestamp, const Duration(seconds: 10));
  });

  test('line endings and surrounding space do not change the fingerprint', () {
    expect(
      AlignedLyricsText.fingerprint('  a\r\nb\n'),
      AlignedLyricsText.fingerprint('a\nb'),
    );
    expect(
      AlignedLyricsText.fingerprint('a\nb'),
      isNot(AlignedLyricsText.fingerprint('a\nc')),
    );
  });

  group('falls back to the synced lines alone', () {
    test('when the plain text was edited after alignment', () {
      expect(_merge(plain: '$_plain\nOne more line'), isNull);
    });

    test('when there is no plain text', () {
      expect(_merge(plain: null), isNull);
    });

    test('when the synced text has no header', () {
      expect(_merge(synced: '[00:10.00]Paper lanterns on the river'), isNull);
    });

    test('when the header does not match the synced lines', () {
      final short = _synced().split('\n').take(3).join('\n');
      expect(_merge(synced: short), isNull);
    });

    test('when an index is out of range or out of order', () {
      String body(List<int> indexes) =>
          '${AlignedLyricsText.header(_plain, indexes)}\n'
          '[00:10.00]a\n[00:14.00]b';
      expect(_merge(synced: body(const [1, 40])), isNull);
      expect(_merge(synced: body(const [2, 1])), isNull);
      expect(_merge(synced: body(const [1, 1])), isNull);
    });

    test('when the header is malformed', () {
      expect(
        _merge(synced: '[sonus-aligned:v1/zz/1,2]\n[00:10.00]a\n[00:14.00]b'),
        isNull,
      );
    });
  });
}
