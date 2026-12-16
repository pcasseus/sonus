// Sonus 1.7 F6-4 (DP9): phrase alignment of a blend's start over
// synthetic, labelled beat grids.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/phrase_alignment.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';

import 'musical_test_support.dart';

const _aligner = PhraseAligner(FusionIntelligence(phraseAlignment: true));

AlignmentResult _align(
  TrackRhythmFacts? out,
  TrackRhythmFacts? into, {
  double earliest = 188.9,
  double exit = 196.9,
  double entry = 0,
}) => _aligner.align(
  outgoing: out,
  incoming: into,
  earliestFadeStart: seconds(earliest),
  exit: seconds(exit),
  entry: seconds(entry),
);

void main() {
  final out120 = rhythmOf(bpm: 120, start: 0.6, end: 200);
  final in120 = rhythmOf(bpm: 120, end: 200);

  test('matching tempo: the incoming first downbeat lands on an outgoing '
      'phrase boundary, inside the v1 span', () {
    final result = _align(out120, in120);
    final a = result.alignment!;
    // Outgoing downbeats at 0.6 + 2k s; phrase every 8 bars (16 s):
    // 192.6 s is bar 96, a phrase start, and leaves ≥ 4 s before the exit.
    expect(a.fadeStart, seconds(192.6));
    expect(a.outgoingDownbeat, seconds(192.6));
    expect(a.onPhrase, isTrue);
    expect(a.medianOffset, lessThan(const Duration(milliseconds: 1)));
    expect(a.matchedBeats, greaterThanOrEqualTo(8));
  });

  test('without phrases the longest fitting overlap is chosen', () {
    final result = _align(
      rhythmOf(bpm: 120, start: 0.6, end: 200, withPhrases: false),
      in120,
    );
    expect(result.alignment!.fadeStart, seconds(190.6));
    expect(result.alignment!.onPhrase, isFalse);
  });

  test('the incoming downbeat offset is respected', () {
    // The incoming first downbeat comes 1.25 s after its entry at 0.4 s.
    final into = rhythmOf(bpm: 120, start: 1.65, end: 200);
    final a = _align(out120, into, entry: 0.4).alignment!;
    expect(a.fadeStart + (seconds(1.65) - seconds(0.4)), a.outgoingDownbeat);
    expect(a.fadeStart, greaterThanOrEqualTo(seconds(188.9)));
    expect(a.fadeStart, lessThanOrEqualTo(seconds(196.9 - 4)));
  });

  test('never earlier than the v1 start, never shorter than the minimum', () {
    for (var earliest = 180.0; earliest < 197; earliest += 0.37) {
      final result = _align(out120, in120, earliest: earliest);
      final a = result.alignment;
      if (a == null) {
        expect(result.refusal, AlignmentRefusal.noOutgoingDownbeat);
        continue;
      }
      expect(a.fadeStart, greaterThanOrEqualTo(seconds(earliest)));
      expect(
        seconds(196.9) - a.fadeStart,
        greaterThanOrEqualTo(const Duration(seconds: 4)),
      );
    }
  });

  group('refusals (v1 stays)', () {
    test('missing rhythm', () {
      expect(_align(null, in120).refusal, AlignmentRefusal.noRhythm);
      expect(_align(out120, null).refusal, AlignmentRefusal.noRhythm);
    });

    test('tempo confidence below the owner gate of 0.8', () {
      expect(
        _align(
          out120,
          rhythmOf(bpm: 120, end: 200, tempoConfidence: 0.79),
        ).refusal,
        AlignmentRefusal.lowConfidence,
      );
    });

    test('beat or downbeat confidence below the gate', () {
      expect(
        _align(
          rhythmOf(bpm: 120, start: 0.6, end: 200, beatConfidence: 0.5),
          in120,
        ).refusal,
        AlignmentRefusal.lowConfidence,
      );
      expect(
        _align(
          out120,
          rhythmOf(bpm: 120, end: 200, downbeatConfidence: 0.4),
        ).refusal,
        AlignmentRefusal.lowConfidence,
      );
    });

    test('tempos more than 2 % apart', () {
      expect(
        _align(out120, rhythmOf(bpm: 122.5, end: 200)).refusal,
        AlignmentRefusal.tempoMismatch,
      );
    });

    test('within 2 % but drifting past the §9 offset bar over the overlap', () {
      // 1.5 % apart: about 7.5 ms per beat, over 60 ms within 8 beats.
      expect(
        _align(out120, rhythmOf(bpm: 121.8, end: 200)).refusal,
        AlignmentRefusal.beatsDrift,
      );
    });

    test('a tiny tempo difference stays within the bar', () {
      final a = _align(out120, rhythmOf(bpm: 120.1, end: 200)).alignment!;
      expect(a.p95Offset, lessThanOrEqualTo(const Duration(milliseconds: 20)));
    });

    test('a free-time intro: no incoming downbeat near the entry', () {
      expect(
        _align(out120, rhythmOf(bpm: 120, start: 10, end: 200)).refusal,
        AlignmentRefusal.noIncomingDownbeat,
      );
    });

    test('no outgoing downbeat inside the span', () {
      expect(
        _align(out120, in120, earliest: 196, exit: 200).refusal,
        AlignmentRefusal.noOutgoingDownbeat,
      );
    });

    test('grids that do not agree (half a beat out of phase)', () {
      // Downbeats line up, but the incoming beats fall between the
      // outgoing ones: a 4/4 bar against shifted beats.
      final shifted = TrackRhythmFacts(
        tempoBpm: 120,
        tempoConfidence: 0.95,
        beats: [for (final b in in120.beats) b + seconds(0.25)],
        beatConfidence: 0.9,
        downbeats: in120.downbeats,
        downbeatConfidence: 0.8,
      );
      expect(_align(out120, shifted).refusal, AlignmentRefusal.beatsDrift);
    });
  });

  test('deterministic', () {
    final a = _align(out120, in120).alignment!;
    final b = _align(out120, in120).alignment!;
    expect(a.fadeStart, b.fadeStart);
    expect(a.medianOffset, b.medianOffset);
  });
}
