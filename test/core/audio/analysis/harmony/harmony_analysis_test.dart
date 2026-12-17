import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/harmony/harmony_analysis.dart';
import 'package:sonus_next/features/player/domain/transitions/harmonic_compatibility.dart';

const _rate = 11025;

/// A chord progression of harmonic tones (5 partials, 1/n amplitude), each
/// chord [chordSeconds] long, transposed by [cents].
Float32List _progression(
  List<List<int>> chords, {
  double chordSeconds = 2,
  int repeats = 8,
  double cents = 0,
  double amplitude = 0.1,
}) {
  final perChord = (chordSeconds * _rate).round();
  final out = Float32List(perChord * chords.length * repeats);
  var offset = 0;
  for (var r = 0; r < repeats; r++) {
    for (final chord in chords) {
      for (final midi in chord) {
        final hz = 440 * math.pow(2, (midi - 69 + cents / 100) / 12);
        for (var n = 1; n <= 5; n++) {
          final f = hz * n;
          if (f >= _rate / 2) break;
          for (var i = 0; i < perChord; i++) {
            out[offset + i] +=
                amplitude / n * math.sin(2 * math.pi * f * i / _rate);
          }
        }
      }
      offset += perChord;
    }
  }
  return out;
}

// I–IV–V–I in C major and i–iv–V–i in A minor, with a bass note.
const _cMajor = [
  [48, 60, 64, 67],
  [41, 60, 65, 69],
  [43, 59, 62, 67],
  [48, 60, 64, 67],
];
const _aMinor = [
  [45, 57, 60, 64],
  [50, 57, 62, 65],
  [52, 56, 59, 64],
  [45, 57, 60, 64],
];
// The same I–IV–V–I in F# major (6 semitones away: a distant key).
final _fSharpMajor = [
  for (final chord in _cMajor) [for (final n in chord) n + 6],
];

HarmonyAnalysis _analyse(Float32List pcm) {
  final accumulator = HarmonyAccumulator(_rate);
  for (var i = 0; i < pcm.length; i += 4096) {
    accumulator.add(
      Float32List.sublistView(pcm, i, math.min(pcm.length, i + 4096)),
    );
  }
  accumulator.finish();
  return computeHarmony(accumulator.snapshot());
}

String _key(List<double>? chroma) {
  final k = HarmonicCompatibility.estimateKey(chroma!)!;
  return '${k.tonic}${k.minor ? 'm' : ''}';
}

void main() {
  test('a C major progression reads as C major, confidently', () {
    final h = _analyse(_progression(_cMajor));
    expect(_key(h.whole), '0');
    expect(_key(h.intro), '0');
    expect(_key(h.outro), '0');
    expect(h.introConfidence, greaterThan(0.6));
    expect(h.outroConfidence, greaterThan(0.6));
  });

  test('an A minor progression reads as A minor', () {
    expect(_key(_analyse(_progression(_aMinor)).whole), '9m');
  });

  test('a recording 30 cents sharp still reads as C major', () {
    final h = _analyse(_progression(_cMajor, cents: 30));
    expect(_key(h.whole), '0');
    expect(h.tuningCents, closeTo(30, 10));
  });

  test('a quarter-tone-detuned recording is reported with lower '
      'confidence', () {
    final inTune = _analyse(_progression(_cMajor));
    final quarter = _analyse(_progression(_cMajor, cents: 49));
    expect(quarter.introConfidence, lessThan(inTune.introConfidence * 0.6));
  });

  test('a song that modulates reports its opening and closing keys '
      'separately', () {
    final pcm = Float32List.fromList([
      ..._progression(_cMajor, repeats: 6),
      ..._progression(_fSharpMajor, repeats: 6),
    ]);
    final h = _analyse(pcm);
    expect(_key(h.intro), '0');
    expect(_key(h.outro), '6');
  });

  test('silence is unknown, never a key', () {
    final h = _analyse(Float32List(_rate * 60));
    expect(h.isKnown, isFalse);
    expect(h.introConfidence, 0);
    expect(h.outroConfidence, 0);
  });

  test('too little audible audio is unknown', () {
    final pcm = Float32List(_rate * 60)
      ..setAll(0, _progression(_cMajor, repeats: 1));
    final h = _analyse(pcm);
    expect(h.intro, isNull);
    expect(h.outro, isNull);
  });

  test('white noise has no steady pitch profile: low confidence', () {
    final random = math.Random(7);
    final pcm = Float32List.fromList([
      for (var i = 0; i < _rate * 60; i++) (random.nextDouble() - 0.5) * 0.2,
    ]);
    final h = _analyse(pcm);
    expect(h.introConfidence, lessThan(0.3));
    expect(h.outroConfidence, lessThan(0.3));
  });
}
