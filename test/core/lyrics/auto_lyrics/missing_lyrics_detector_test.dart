// Sonus 1.7 AutoLyrics, AL1: missing-lyrics detection from a lyrics row.
// Invented text only.
import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'package:sonus_next/core/lyrics/auto_lyrics/missing_lyrics_detector.dart';
import 'package:sonus_next/features/player/domain/services/lrc_parser.dart';

const _edited = '2026-12-01T00:00:00.000Z';

Map<String, Object?> _row({
  String? plain,
  String? plainSource,
  String? plainEdited,
  String? synced,
  String? syncedSource,
  String? syncedEdited,
}) => {
  'song_id': 'song-1',
  'plain_text': plain,
  'plain_source': plainSource,
  'plain_user_edited_at': plainEdited,
  'synced_text': synced,
  'synced_source': syncedSource,
  'synced_user_edited_at': syncedEdited,
};

AutoLyricsNeed? _need(Map<String, Object?>? row) =>
    MissingLyricsDetector.needFor(row);

void main() {
  test('no lyrics row, or an empty one, needs transcription', () {
    expect(_need(null), AutoLyricsNeed.transcription);
    expect(_need(_row()), AutoLyricsNeed.transcription);
    expect(
      _need(_row(plain: '   ', synced: '\n')),
      AutoLyricsNeed.transcription,
    );
  });

  test('usable synchronised text from any trusted source needs nothing', () {
    for (final source in [null, 'embedded', 'sidecarLrc', 'sidecarTxt']) {
      expect(
        _need(_row(synced: '[00:12.30]Paper lantern', syncedSource: source)),
        isNull,
        reason: '$source',
      );
    }
  });

  test('trusted plain text alone needs only timing', () {
    for (final source in [null, 'embedded', 'sidecarLrc', 'sidecarTxt']) {
      expect(
        _need(_row(plain: 'Paper lantern', plainSource: source)),
        AutoLyricsNeed.timing,
        reason: '$source',
      );
    }
    expect(
      _need(
        _row(plain: 'My own words', plainSource: 'user', plainEdited: _edited),
      ),
      AutoLyricsNeed.timing,
    );
  });

  test('synchronised text without any timestamp is not usable', () {
    expect(
      _need(_row(plain: 'Words', synced: 'no times here')),
      AutoLyricsNeed.timing,
    );
  });

  test('generated text never counts as usable or trusted', () {
    expect(
      _need(_row(synced: '[00:01.00]Guess', syncedSource: 'generated')),
      AutoLyricsNeed.transcription,
    );
    expect(
      _need(
        _row(
          plain: 'Words',
          plainSource: 'embedded',
          synced: '[00:01.00]Words',
          syncedSource: 'generated',
        ),
      ),
      AutoLyricsNeed.timing,
    );
    expect(
      _need(_row(plain: 'Heard', plainSource: 'generated')),
      AutoLyricsNeed.transcription,
    );
    expect(
      MissingLyricsDetector.trustedPlainText(
        _row(plain: 'Heard', plainSource: 'generated'),
      ),
      isNull,
    );
  });

  test("the listener's own synchronised text, or their clearing of a text, "
      'is final', () {
    expect(
      _need(
        _row(
          synced: 'typed by hand',
          syncedSource: 'user',
          syncedEdited: _edited,
        ),
      ),
      isNull,
    );
    expect(
      _need(_row(plain: 'Words', syncedSource: 'user', syncedEdited: _edited)),
      isNull,
      reason: 'synchronised text cleared by the listener',
    );
    expect(
      _need(_row(plainSource: 'user', plainEdited: _edited)),
      isNull,
      reason: 'plain text cleared by the listener',
    );
  });

  test('provider text is never timed or transcribed over (awaits D5)', () {
    expect(_need(_row(plain: 'Licensed', plainSource: 'provider')), isNull);
    expect(_need(_row(synced: 'Licensed', syncedSource: 'provider')), isNull);
  });

  test('the timestamp rule agrees with LrcParser', () {
    for (final text in [
      '[00:01.00]A',
      '[01:02]B',
      '[1:02:345]C',
      '[ar:Someone]\n[00:05.10]D',
      'plain words',
      '[ar:Someone]',
      '[00:1.00]E',
    ]) {
      final row = _row(synced: text, syncedSource: 'embedded');
      expect(
        _need(row) == null,
        LrcParser.parse(text).isNotEmpty,
        reason: text,
      );
    }
  });

  test('quality tiers: production quality is not met; methods name theirs', () {
    expect(AutoLyricsQualityTier.productionQuality.isMet, isFalse);
    expect(AutoLyricsQualityTier.productionQuality.level, 3);
    expect(AutoLyricsQualityTier.fromLevel(3), isNull);
    expect(
      AutoLyricsMethod.alignment.tier,
      AutoLyricsQualityTier.functionalSynchronisation,
    );
    expect(
      AutoLyricsMethod.transcription.tier,
      AutoLyricsQualityTier.experimentalTranscription,
    );
  });
}
