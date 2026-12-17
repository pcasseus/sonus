import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../../core/audio/analysis/harmony/key_estimation.dart';
import 'musical_facts.dart';

export '../../../../core/audio/analysis/harmony/key_estimation.dart'
    show KeyEstimate;

enum HarmonicVerdict {
  /// Too little evidence: plans are unchanged.
  unknown,

  /// Same key, relative key or a fifth apart, or similar pitch content.
  compatible,

  /// Both songs are clearly tonal, in distant keys, with dissimilar pitch
  /// content: a long blend is likely to sound out of tune.
  clash,
}

@immutable
class HarmonicAssessment {
  const HarmonicAssessment({
    required this.verdict,
    this.outgoingKey,
    this.incomingKey,
    this.wheelDistance,
    this.similarity,
    this.confidence = 0,
  });

  final HarmonicVerdict verdict;
  final KeyEstimate? outgoingKey;
  final KeyEstimate? incomingKey;

  /// Steps apart on the Camelot wheel (0..6), ignoring the A/B letter.
  final int? wheelDistance;

  /// Cosine similarity of the two chroma profiles.
  final double? similarity;
  final double confidence;
}

/// A conservative harmonic-compatibility estimate (Krumhansl–Kessler key
/// profiles on 12-bin chroma). Only a confident clash ever acts, and only
/// by shortening a blend: two independent cues must agree (distant keys on
/// the wheel and dissimilar pitch content), each key must be clearly
/// tonal, and the facts must be confident. Unverified on real music.
class HarmonicCompatibility {
  const HarmonicCompatibility({
    this.minimumKeyCorrelation = 0.6,
    this.clashWheelDistance = 2,
    this.clashMaximumSimilarity = 0.8,
  });

  /// Below this a profile is not clearly tonal: unknown.
  final double minimumKeyCorrelation;

  /// At least this many steps apart on the wheel …
  final int clashWheelDistance;

  /// … and at most this cosine similarity is a clash.
  final double clashMaximumSimilarity;

  /// Krumhansl–Kessler major and minor key profiles (C tonic).
  static const List<double> majorProfile = KeyEstimate.majorProfile;
  static const List<double> minorProfile = KeyEstimate.minorProfile;

  /// The best-correlating of the 24 keys, or null for an empty or flat
  /// profile.
  static KeyEstimate? estimateKey(List<double> chroma) =>
      KeyEstimate.of(chroma);

  /// Steps apart on the Camelot wheel (0..6).
  static int wheelDistance(KeyEstimate a, KeyEstimate b) {
    final d = (a.camelot - b.camelot).abs() % 12;
    return math.min(d, 12 - d);
  }

  /// How the outgoing song's closing harmony meets the incoming song's
  /// opening.
  HarmonicAssessment assess(
    TrackHarmonyFacts? outgoing,
    TrackHarmonyFacts? incoming,
  ) {
    final outChroma = outgoing?.outroChroma;
    final inChroma = incoming?.introChroma;
    if (outChroma == null || inChroma == null) {
      return const HarmonicAssessment(verdict: HarmonicVerdict.unknown);
    }
    final outKey = estimateKey(outChroma);
    final inKey = estimateKey(inChroma);
    if (outKey == null || inKey == null) {
      return const HarmonicAssessment(verdict: HarmonicVerdict.unknown);
    }
    final distance = wheelDistance(outKey, inKey);
    final similarity = _cosine(outChroma, inChroma);
    final confidence = math.min(
      outgoing!.outroConfidence,
      incoming!.introConfidence,
    );
    final tonal =
        outKey.correlation >= minimumKeyCorrelation &&
        inKey.correlation >= minimumKeyCorrelation;
    final HarmonicVerdict verdict;
    if (!tonal) {
      verdict = HarmonicVerdict.unknown;
    } else if (distance >= clashWheelDistance &&
        similarity <= clashMaximumSimilarity) {
      verdict = HarmonicVerdict.clash;
    } else {
      verdict = HarmonicVerdict.compatible;
    }
    return HarmonicAssessment(
      verdict: verdict,
      outgoingKey: outKey,
      incomingKey: inKey,
      wheelDistance: distance,
      similarity: similarity,
      confidence: confidence,
    );
  }
}

double _cosine(List<double> a, List<double> b) {
  var dot = 0.0;
  var na = 0.0;
  var nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  final den = math.sqrt(na * nb);
  return den <= 0 ? 0 : dot / den;
}
