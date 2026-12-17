import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// A key estimate from a chroma profile.
@immutable
class KeyEstimate {
  const KeyEstimate({
    required this.tonic,
    required this.minor,
    required this.correlation,
  });

  /// Pitch class of the tonic (0 = C).
  final int tonic;
  final bool minor;

  /// Pearson correlation with the key's profile (−1..1): how tonal and
  /// how clearly in this key the chroma is.
  final double correlation;

  /// Camelot wheel position 1..12 (minor `A`, major `B`): neighbours on
  /// the wheel are a fifth apart; the same number is the relative key.
  int get camelot {
    // C major = 8B, A minor = 8A; each fifth up is one step.
    final reference = minor ? 9 : 0;
    final fifths = (7 * (tonic - reference)) % 12;
    return (fifths + 7) % 12 + 1;
  }

  /// Krumhansl–Kessler major and minor key profiles (C tonic).
  static const List<double> majorProfile = [
    6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88, //
  ];
  static const List<double> minorProfile = [
    6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17, //
  ];

  /// The best-correlating of the 24 keys, or null for an empty or flat
  /// profile.
  static KeyEstimate? of(List<double> chroma) {
    if (chroma.length != 12 || _variance(chroma) <= 1e-9) return null;
    KeyEstimate? best;
    for (var tonic = 0; tonic < 12; tonic++) {
      for (final minor in [false, true]) {
        final profile = minor ? minorProfile : majorProfile;
        final rotated = [
          for (var i = 0; i < 12; i++) profile[(i - tonic) % 12],
        ];
        final r = _pearson(chroma, rotated);
        if (best == null || r > best.correlation) {
          best = KeyEstimate(tonic: tonic, minor: minor, correlation: r);
        }
      }
    }
    return best;
  }

  /// Whether [other] is the same key or its relative (same Camelot number):
  /// the two readings a profile most often confuses, and harmonically the
  /// same pitch set.
  bool sameKeySet(KeyEstimate other) => camelot == other.camelot;

  static const _names = [
    'C', 'C#', 'D', 'Eb', 'E', 'F', 'F#', 'G', 'Ab', 'A', 'Bb', 'B', //
  ];

  @override
  String toString() =>
      '${_names[tonic]} ${minor ? 'minor' : 'major'} '
      '($camelot${minor ? 'A' : 'B'}, r ${correlation.toStringAsFixed(2)})';
}

double _mean(List<double> x) => x.fold(0.0, (s, v) => s + v) / x.length;

double _variance(List<double> x) {
  final m = _mean(x);
  return x.fold(0.0, (s, v) => s + (v - m) * (v - m)) / x.length;
}

double _pearson(List<double> a, List<double> b) {
  final ma = _mean(a);
  final mb = _mean(b);
  var num = 0.0;
  var da = 0.0;
  var db = 0.0;
  for (var i = 0; i < a.length; i++) {
    num += (a[i] - ma) * (b[i] - mb);
    da += (a[i] - ma) * (a[i] - ma);
    db += (b[i] - mb) * (b[i] - mb);
  }
  final den = math.sqrt(da * db);
  return den <= 0 ? 0 : num / den;
}
