// Sonus 1.7 DP9: conservative harmonic compatibility on labelled chroma.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/harmonic_compatibility.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';

import 'musical_test_support.dart';

const _h = HarmonicCompatibility();

void main() {
  group('key estimation', () {
    test('every major and minor scale is recognised', () {
      for (var tonic = 0; tonic < 12; tonic++) {
        for (final minor in [false, true]) {
          final key = HarmonicCompatibility.estimateKey(
            scaleChroma(tonic, minor: minor),
          )!;
          expect(key.tonic, tonic, reason: '$tonic $minor → $key');
          expect(key.minor, minor, reason: '$tonic $minor → $key');
          expect(key.correlation, greaterThan(0.8));
        }
      }
    });

    test('a flat or empty profile has no key', () {
      expect(HarmonicCompatibility.estimateKey(List.filled(12, 1)), isNull);
      expect(HarmonicCompatibility.estimateKey(const []), isNull);
    });

    test('Camelot positions: C = 8B, A minor = 8A, G = 9B, F# = 2B', () {
      int camelot(int tonic, bool minor) =>
          KeyEstimate(tonic: tonic, minor: minor, correlation: 1).camelot;
      expect(camelot(0, false), 8);
      expect(camelot(9, true), 8);
      expect(camelot(7, false), 9);
      expect(camelot(6, false), 2);
      expect(camelot(4, true), 9); // E minor
    });
  });

  group('assessment', () {
    HarmonicVerdict verdict(TrackHarmonyFacts a, TrackHarmonyFacts b) =>
        _h.assess(a, b).verdict;

    test('same, relative and fifth-related keys are compatible', () {
      expect(verdict(harmonyOf(0), harmonyOf(0)), HarmonicVerdict.compatible);
      expect(
        verdict(harmonyOf(0), harmonyOf(9, minor: true)),
        HarmonicVerdict.compatible,
      );
      expect(verdict(harmonyOf(0), harmonyOf(7)), HarmonicVerdict.compatible);
      expect(verdict(harmonyOf(0), harmonyOf(5)), HarmonicVerdict.compatible);
    });

    test('a tritone apart is a clash, with its confidence', () {
      final a = _h.assess(harmonyOf(0), harmonyOf(6, confidence: 0.7));
      expect(a.verdict, HarmonicVerdict.clash);
      expect(a.wheelDistance, 6);
      expect(a.confidence, 0.7);
    });

    test('the confidence is the outgoing outro\'s and the incoming '
        'intro\'s, not the other ends\'', () {
      final base = harmonyOf(0);
      final outgoing = TrackHarmonyFacts(
        introChroma: base.introChroma,
        outroChroma: base.outroChroma,
        confidence: 0.2,
        introConfidence: 0.2,
        outroConfidence: 0.9,
      );
      final incoming = TrackHarmonyFacts(
        introChroma: harmonyOf(6).introChroma,
        outroChroma: harmonyOf(6).outroChroma,
        confidence: 0.3,
        introConfidence: 0.8,
        outroConfidence: 0.3,
      );
      expect(_h.assess(outgoing, incoming).confidence, 0.8);
    });

    test('a semitone apart is a clash', () {
      expect(verdict(harmonyOf(0), harmonyOf(1)), HarmonicVerdict.clash);
    });

    test('unknown when either side has no chroma, or is not tonal', () {
      expect(_h.assess(null, harmonyOf(0)).verdict, HarmonicVerdict.unknown);
      expect(
        _h.assess(const TrackHarmonyFacts(confidence: 1), harmonyOf(0)).verdict,
        HarmonicVerdict.unknown,
      );
      // Noise-like chroma: every class about equal.
      final random = math.Random(3);
      final noisy = TrackHarmonyFacts(
        introChroma: [
          for (var i = 0; i < 12; i++) 0.9 + random.nextDouble() * 0.1,
        ],
        outroChroma: [
          for (var i = 0; i < 12; i++) 0.9 + random.nextDouble() * 0.1,
        ],
        confidence: 1,
      );
      expect(verdict(noisy, harmonyOf(6)), HarmonicVerdict.unknown);
    });

    test('the outgoing outro meets the incoming intro', () {
      // The outgoing song modulates to G at its end; the incoming song
      // opens in D: compatible, though their other sections clash.
      final out = TrackHarmonyFacts(
        introChroma: scaleChroma(1),
        outroChroma: scaleChroma(7),
        confidence: 0.9,
      );
      final into = TrackHarmonyFacts(
        introChroma: scaleChroma(2),
        outroChroma: scaleChroma(8),
        confidence: 0.9,
      );
      expect(verdict(out, into), HarmonicVerdict.compatible);
    });

    test('no compatible pair is ever a clash (all 24 × 24 keys)', () {
      for (var a = 0; a < 24; a++) {
        for (var b = 0; b < 24; b++) {
          final ka = KeyEstimate(tonic: a % 12, minor: a >= 12, correlation: 1);
          final kb = KeyEstimate(tonic: b % 12, minor: b >= 12, correlation: 1);
          final v = verdict(
            harmonyOf(a % 12, minor: a >= 12),
            harmonyOf(b % 12, minor: b >= 12),
          );
          if (HarmonicCompatibility.wheelDistance(ka, kb) <= 1) {
            expect(v, HarmonicVerdict.compatible, reason: '$ka → $kb');
          }
        }
      }
    });
  });
}
