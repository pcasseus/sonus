// CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10): a count correction
// moves each release, edition and artist by exactly the streams the song
// contributed there, latest first, never more; deterministic and bounded.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/services/count_correction_attribution.dart';

QualifiedPlay _play(
  String id,
  String song,
  DateTime at, {
  String album = 'std',
  String edition = 'std-1',
  String artist = 'nova',
}) => QualifiedPlay(
  id: id,
  playbackSessionId: 'session-$id',
  songId: song,
  artistId: artist,
  albumId: album,
  albumEditionId: edition,
  qualifiedAt: at,
  listenedDuration: const Duration(minutes: 3),
  trackDuration: const Duration(minutes: 3),
  createdAt: at,
);

CountCorrectionFact _correction(
  String id,
  String song,
  DateTime at,
  int delta,
) => CountCorrectionFact(id: id, songId: song, atUtc: at, countDelta: delta);

DateTime _day(int d) => DateTime.utc(2026, 11, d, 12);

void main() {
  test('an adjustment takes the latest plays before it, across editions', () {
    final plays = [
      _play('1', 'a', _day(1)),
      _play('2', 'a', _day(2)),
      _play('3', 'a', _day(3), album: 'deluxe', edition: 'deluxe-1'),
      _play('4', 'a', _day(4), album: 'deluxe', edition: 'deluxe-1'),
      // After the correction: never taken.
      _play('5', 'a', _day(9), album: 'deluxe', edition: 'deluxe-1'),
    ];
    final [attributed] = CountCorrectionAttribution.attribute([
      _correction('c1', 'a', _day(5), -3),
    ], plays);
    expect([for (final p in attributed.taken) p.id], ['4', '3', '2']);
    expect(attributed.deltasBy((p) => p.albumId), {'deluxe': -2, 'std': -1});
    expect(attributed.deltasBy((p) => p.albumEditionId), {
      'deluxe-1': -2,
      'std-1': -1,
    });
    expect(attributed.deltasBy((p) => p.artistId), {'nova': -3});
  });

  test('a later correction never takes a play an earlier one took', () {
    final plays = [for (var i = 1; i <= 4; i++) _play('$i', 'a', _day(i))];
    final out = CountCorrectionAttribution.attribute([
      // Given out of order: worked out oldest first.
      _correction('c2', 'a', _day(8), -2),
      _correction('c1', 'a', _day(5), -1),
    ], plays);
    expect([for (final a in out) a.correction.id], ['c1', 'c2']);
    expect([for (final p in out[0].taken) p.id], ['4']);
    expect([for (final p in out[1].taken) p.id], ['3', '2']);
  });

  test('a play at the very instant of the correction counts as before it', () {
    final out = CountCorrectionAttribution.attribute(
      [_correction('c1', 'a', _day(3), -1)],
      [_play('1', 'a', _day(3)), _play('2', 'a', _day(4))],
    );
    expect([for (final p in out.single.taken) p.id], ['1']);
  });

  test('a song with fewer plays than the correction loses only those; other '
      'songs of the release are never touched', () {
    final out = CountCorrectionAttribution.attribute(
      [_correction('c1', 'a', _day(9), -5)],
      [_play('1', 'a', _day(1)), _play('2', 'b', _day(2))],
    );
    expect([for (final p in out.single.taken) p.id], ['1']);
    expect(out.single.deltasBy((p) => p.albumId), {'std': -1});
  });

  test('null entities are left out', () {
    final out = CountCorrectionAttribution.attribute(
      [_correction('c1', 'a', _day(9), -1)],
      [_play('1', 'a', _day(1))],
    );
    expect(out.single.deltasBy((_) => null), isEmpty);
  });

  test('randomized histories: per song, every entity loses exactly the '
      'plays taken; the total equals min(-delta, plays available); the '
      'outcome never depends on input order', () {
    final random = Random(20261210);
    for (var round = 0; round < 200; round++) {
      final songs = ['a', 'b', 'c'];
      final plays = [
        for (var i = 0; i < 40; i++)
          _play(
            'p$i',
            songs[random.nextInt(3)],
            _day(1 + random.nextInt(20)),
            album: random.nextBool() ? 'std' : 'deluxe',
          ),
      ];
      final corrections = [
        for (var i = 0; i < 5; i++)
          _correction(
            'c$i',
            songs[random.nextInt(3)],
            _day(1 + random.nextInt(25)),
            -random.nextInt(6),
          ),
      ];
      final first = CountCorrectionAttribution.attribute(corrections, plays);
      final shuffled = CountCorrectionAttribution.attribute(
        [...corrections]..shuffle(random),
        [...plays]..shuffle(random),
      );
      String outcome(List<AttributedCorrection> out) => [
        for (final a in out)
          '${a.correction.id}:${[for (final p in a.taken) p.id].join(',')}',
      ].join(';');
      expect(outcome(shuffled), outcome(first));

      final taken = <String>{};
      for (final a in first) {
        for (final p in a.taken) {
          expect(p.songId, a.correction.songId);
          expect(p.qualifiedAt.isAfter(a.correction.atUtc), isFalse);
          expect(taken.add(p.id), isTrue, reason: 'taken once');
        }
        final available = plays
            .where(
              (p) =>
                  p.songId == a.correction.songId &&
                  !p.qualifiedAt.isAfter(a.correction.atUtc),
            )
            .length;
        expect(a.taken.length, lessThanOrEqualTo(-a.correction.countDelta));
        expect(a.taken.length, lessThanOrEqualTo(available));
        final byAlbum = a.deltasBy((p) => p.albumId);
        expect(byAlbum.values.fold<int>(0, (s, v) => s + v), -a.taken.length);
      }
    }
  });
}
