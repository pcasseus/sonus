import '../../../../../core/audio/analysis/audio_analysis_models.dart';
import '../../../../../core/audio/analysis_cache/cached_audio_analysis.dart';
import '../../../domain/transitions/transition_facts.dart';

/// Reduces an F1-1 cached analysis to the facts transition planning reads.
abstract final class TransitionAnalysisMapper {
  /// The facts of [entry], or null when it holds no measurement (a failed
  /// analysis). [identityVerified] is true only for a cache hit under an
  /// identity whose file is unchanged since its scan.
  static TrackAnalysisFacts? factsOf(
    CachedAudioAnalysis entry, {
    required bool identityVerified,
  }) {
    if (entry.status == CachedAnalysisStatus.failed) return null;
    final energy = entry.energyCurve?.values;
    final leading = _ms(entry.leadingSilenceMs);
    final trailing = _ms(entry.trailingSilenceMs);
    final decoded = _ms(entry.decodedDurationMs);
    return TrackAnalysisFacts(
      complete: entry.status == CachedAnalysisStatus.complete,
      silenceTrusted: entry.silenceTrusted,
      currentVersion: entry.analysisVersion == AudioAnalysis.currentVersion,
      identityVerified: identityVerified,
      declaredDuration: _ms(entry.declaredDurationMs),
      decodedDuration: decoded,
      leadingSilence: leading,
      trailingSilence: trailing,
      leadingDigital: energy == null || leading == null
          ? null
          : digitalOver(energy, Duration.zero, leading),
      trailingDigital: energy == null || trailing == null || decoded == null
          ? null
          : digitalOver(energy, decoded - trailing, decoded),
      hasReliabilityFlags: entry.reliabilityFlags.isNotEmpty,
      integratedLufs: entry.integratedLufs,
      truePeakDbtp: entry.truePeakDbtp,
      energyDbfs: energy == null ? null : List.unmodifiable(energy),
    );
  }

  /// Whether every whole 100 ms energy point inside [from, to) holds no
  /// energy at all (F0-2's -120 dBFS floor): digital silence. Null when no
  /// whole point lies inside, so the edge ramp is kept.
  ///
  /// The cache keeps no per-edge digital flag (F0-2 measures one but F1-1
  /// does not store it), so this reads the energy curve instead.
  static bool? digitalOver(List<double> energy, Duration from, Duration to) {
    final first = (from.inMilliseconds + 99) ~/ 100;
    final last = to.inMilliseconds ~/ 100;
    if (last <= first) return null;
    for (var i = first; i < last && i < energy.length; i++) {
      if (energy[i] > EnergyCurve.floorDbfs) return false;
    }
    return true;
  }

  static Duration? _ms(int? value) =>
      value == null ? null : Duration(milliseconds: value);
}
