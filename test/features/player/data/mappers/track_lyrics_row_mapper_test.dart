// App Update 1.7 L1: the listener's stored timing correction (`offset_ms`)
// is applied when lyrics are read for display.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/player/data/mappers/track_lyrics_row_mapper.dart';

Map<String, Object?> _row({String? synced, String? plain, Object? offsetMs}) =>
    {
      'song_id': 'song-1',
      'plain_text': plain,
      'synced_text': synced,
      'offset_ms': offsetMs,
    };

void main() {
  test('a positive stored offset shows every line earlier', () {
    final lyrics = TrackLyricsRowMapper.fromRow(
      _row(synced: '[00:10.00]One\n[00:20.00]Two', offsetMs: 500),
    );

    expect(lyrics.offset, const Duration(milliseconds: 500));
    expect(lyrics.syncedLines.map((l) => l.timestamp), [
      const Duration(milliseconds: 9500),
      const Duration(milliseconds: 19500),
    ]);
  });

  test('a negative stored offset shows every line later', () {
    final lyrics = TrackLyricsRowMapper.fromRow(
      _row(synced: '[00:10.00]One', offsetMs: -250),
    );

    expect(
      lyrics.syncedLines.single.timestamp,
      const Duration(milliseconds: 10250),
    );
  });

  test('the stored offset adds to the text\'s own offset tag', () {
    final lyrics = TrackLyricsRowMapper.fromRow(
      _row(synced: '[offset:+1000]\n[00:10.00]One', offsetMs: -300),
    );

    expect(
      lyrics.syncedLines.single.timestamp,
      const Duration(milliseconds: 9300),
    );
  });

  test('no offset, a missing column or an invalid value changes nothing', () {
    for (final value in [null, 0, 600001, '500', 1.5]) {
      final lyrics = TrackLyricsRowMapper.fromRow(
        _row(synced: '[00:10.00]One', offsetMs: value),
      );

      expect(lyrics.offset, Duration.zero, reason: '$value');
      expect(
        lyrics.syncedLines.single.timestamp,
        const Duration(seconds: 10),
        reason: '$value',
      );
    }

    final legacy = TrackLyricsRowMapper.fromRow({
      'song_id': 'song-1',
      'synced_text': '[00:10.00]One',
    });
    expect(legacy.syncedLines.single.timestamp, const Duration(seconds: 10));
  });

  test('plain lyrics are unchanged by an offset', () {
    final lyrics = TrackLyricsRowMapper.fromRow(
      _row(plain: 'Words', offsetMs: 400),
    );

    expect(lyrics.plainText, 'Words');
    expect(lyrics.syncedLines, isEmpty);
  });
}
