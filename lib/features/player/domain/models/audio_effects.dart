import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// App Update 1.7 Audio Lab, F4-4: loudness normalisation.
///
/// Off by default. Track mode levels every song to [LoudnessNormalisation
/// .targetLufs]; album mode gives every song of an album the same gain, so
/// the album's own dynamics (a quiet intro, a loud finale) are kept. Only
/// the native engine applies it; it never changes the files.
enum LoudnessMode { off, track, album }

/// F4-5: EQ presets on the mixer's three bands (low shelf 200 Hz, mid
/// peak 1 kHz, high shelf 4 kHz). Gains in dB. Cuts are preferred to
/// boosts, so presets stay below the limiter as far as possible.
enum EqPreset {
  flat(0, 0, 0),
  bassBoost(4, 0, -1),
  bassReduce(-4, 0, 0),
  vocal(-2, 2.5, 1),
  treble(-1, 0, 3.5),
  warm(2, -0.5, -2.5),
  loudness(3.5, -1, 2.5);

  const EqPreset(this.lowDb, this.midDb, this.highDb);

  final double lowDb;
  final double midDb;
  final double highDb;

  bool get isFlat => lowDb == 0 && midDb == 0 && highDb == 0;
}

/// Persisted names; must never change once released.
abstract final class AudioEffectKeys {
  static const Map<LoudnessMode, String> loudness = {
    LoudnessMode.off: 'off',
    LoudnessMode.track: 'track',
    LoudnessMode.album: 'album',
  };

  static const Map<EqPreset, String> eq = {
    EqPreset.flat: 'flat',
    EqPreset.bassBoost: 'bassBoost',
    EqPreset.bassReduce: 'bassReduce',
    EqPreset.vocal: 'vocal',
    EqPreset.treble: 'treble',
    EqPreset.warm: 'warm',
    EqPreset.loudness: 'loudness',
  };
}

/// One song's measured loudness, from the analysis cache.
@immutable
class MeasuredLoudness {
  const MeasuredLoudness({required this.integratedLufs, this.truePeakDbtp});

  final double integratedLufs;
  final double? truePeakDbtp;
}

/// The gain rules (ReplayGain 2.0 / EBU R 128 style).
abstract final class LoudnessNormalisation {
  /// The streaming-service reference level.
  static const double targetLufs = -14;

  /// Boosts stop where the song's true peak would reach this (the mixer's
  /// limiter sits at −1 dBTP; this leaves it a little room).
  static const double peakCeilingDbtp = -1;

  static const double maxBoostDb = 6;
  static const double maxCutDb = -15;

  /// Measurements quieter than this are silence or a failed analysis.
  static const double floorLufs = -70;

  /// The gain for a song (track mode), or null when it is not measured.
  static double? trackGainDb(MeasuredLoudness? loudness) {
    if (loudness == null) return null;
    return _gainFor(loudness.integratedLufs, loudness.truePeakDbtp);
  }

  /// The one gain for every song of an album, from the songs that are
  /// measured: their loudness is combined by energy (as a gated album
  /// measurement would be), and the loudest true peak limits boosts.
  /// Null when no song is measured.
  static double? albumGainDb(Iterable<MeasuredLoudness> songs) {
    var energy = 0.0;
    var count = 0;
    double? peak;
    for (final song in songs) {
      final lufs = song.integratedLufs;
      if (!lufs.isFinite || lufs < floorLufs) continue;
      energy += math.pow(10, lufs / 10);
      count++;
      final p = song.truePeakDbtp;
      if (p != null && p.isFinite) peak = peak == null ? p : math.max(peak, p);
    }
    if (count == 0) return null;
    final albumLufs = 10 * math.log(energy / count) / math.ln10;
    return _gainFor(albumLufs, peak);
  }

  static double? _gainFor(double lufs, double? truePeakDbtp) {
    if (!lufs.isFinite || lufs < floorLufs) return null;
    var gain = targetLufs - lufs;
    if (gain > 0 && truePeakDbtp != null && truePeakDbtp.isFinite) {
      gain = math.min(gain, math.max(0, peakCeilingDbtp - truePeakDbtp));
    }
    return gain.clamp(maxCutDb, maxBoostDb).toDouble();
  }
}
