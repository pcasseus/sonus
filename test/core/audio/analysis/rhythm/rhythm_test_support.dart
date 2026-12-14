import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/rhythm/onset_accumulator.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_analysis.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';

/// Onset features of [samples], fed in chunks of [chunk] frames as the
/// decoder would.
OnsetFeatures onsetsOf(
  Float32List samples, {
  int rate = 11025,
  int chunk = 4096,
  RhythmParameters parameters = const RhythmParameters(enabled: true),
}) {
  final accumulator = OnsetAccumulator(rate, parameters);
  for (var i = 0; i < samples.length; i += chunk) {
    accumulator.add(
      Float32List.sublistView(samples, i, math.min(i + chunk, samples.length)),
    );
  }
  accumulator.finish();
  return accumulator.snapshot();
}

RhythmAnalysis rhythmOf(
  Float32List samples, {
  int rate = 11025,
  RhythmParameters parameters = const RhythmParameters(enabled: true),
}) => computeRhythm(
  onsetsOf(samples, rate: rate, parameters: parameters),
  parameters,
);

Float32List scaled(Float32List samples, double db) {
  final g = math.pow(10, db / 20);
  return Float32List.fromList([for (final x in samples) x * g]);
}
