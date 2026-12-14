// App Update 1.7 Fusion F6-1..F6-3: every tunable of the rhythm analysis.
// Changing a default changes results: bump AudioAnalysis.currentVersion
// with it. The values and how they were chosen are recorded in
// docs/sonus-1.7/SONUS_1_7_F6_ANALYSIS.md.

/// Whether this build runs the rhythm analysis while music plays.
///
/// Off by default (owner decision, 2026-12-14): it stays off in normal
/// playback until its real-world cost on the main thread has been validated
/// on the phone. The controlled activation path is a build flag,
/// `--dart-define=SONUS_RHYTHM_ANALYSIS=true`, for QA builds. While it is
/// off, the analysis and its cache behave exactly as before F6
/// ([AudioAnalysis.currentVersion] stays 1, so nothing is re-analysed).
const bool rhythmAnalysisActivated = bool.fromEnvironment(
  'SONUS_RHYTHM_ANALYSIS',
);

/// Onset envelope, tempo, beat, downbeat and phrase settings.
class RhythmParameters {
  const RhythmParameters({
    this.enabled = rhythmAnalysisActivated,
    this.framesPerSecond = 50,
    this.windowSeconds = 0.04,
    this.floorDb = -100,
    this.fluxRangeDb = 55,
    this.loudReleaseDbPerSecond = 1,
    this.minBpm = 30,
    this.maxBpm = 300,
    this.minTactusBpm = 50,
    this.maxTactusBpm = 215,
    this.octaveContrast = 2.0,
    this.tightness = 100,
    this.activeRelativeDb = 40,
    this.activeFloorDb = -80,
    this.minSilenceGapSeconds = 1.0,
    this.minActiveSeconds = 8,
    this.onsetLatencySeconds = 0,
    this.downbeatMinConfidence = 0.6,
    this.phraseMinConfidence = 0.5,
  });

  /// Off: no onset envelope is computed (and no rhythm reported).
  final bool enabled;

  /// Onset frames per second (hop 20 ms at 50).
  final int framesPerSecond;

  /// FFT window: the smallest power of two at least this long.
  final double windowSeconds;

  /// Band levels below this (dB relative to a full-scale sine) are clamped.
  final double floorDb;

  /// Flux only counts band levels within this range below the recording's
  /// running loud level, so dither, noise floors and soft sounds far below
  /// the music add little flux, at any playback level.
  final double fluxRangeDb;

  /// How fast the running loud level falls after a loud passage.
  final double loudReleaseDbPerSecond;

  /// The tempo search range (quarter, half or double levels included).
  final double minBpm;
  final double maxBpm;

  /// The range a reported beat (tactus) tempo may take.
  final double minTactusBpm;
  final double maxTactusBpm;

  /// A metrical level is the beat only when its alternate beats differ in
  /// onset strength by less than this ratio; otherwise the slower level is
  /// taken (see estimateTempo).
  final double octaveContrast;

  /// Dynamic-programming transition penalty (Ellis 2007, librosa default).
  final double tightness;

  /// A frame is active when its level is within this of the recording's
  /// loud level and above [activeFloorDb].
  final double activeRelativeDb;
  final double activeFloorDb;

  /// Inactive runs at least this long split the beat tracking: no beat is
  /// placed in them, and tracking restarts after them.
  final double minSilenceGapSeconds;

  /// Less active audio than this gives no tempo.
  final double minActiveSeconds;

  /// How much later than the true onset the flux peak is reported, measured
  /// on synthetic clicks and drums (F6 report); beat times subtract it.
  final double onsetLatencySeconds;

  /// Downbeats are reported only at or above this confidence.
  final double downbeatMinConfidence;

  /// Phrase boundaries are reported only at or above this confidence.
  final double phraseMinConfidence;

  /// The FFT size for [sampleRate].
  int fftSizeFor(int sampleRate) {
    var size = 64;
    while (size < windowSeconds * sampleRate) {
      size <<= 1;
    }
    return size;
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'framesPerSecond': framesPerSecond,
    'windowSeconds': windowSeconds,
    'floorDb': floorDb,
    'fluxRangeDb': fluxRangeDb,
    'loudReleaseDbPerSecond': loudReleaseDbPerSecond,
    'minBpm': minBpm,
    'maxBpm': maxBpm,
    'minTactusBpm': minTactusBpm,
    'maxTactusBpm': maxTactusBpm,
    'octaveContrast': octaveContrast,
    'tightness': tightness,
    'activeRelativeDb': activeRelativeDb,
    'activeFloorDb': activeFloorDb,
    'minSilenceGapSeconds': minSilenceGapSeconds,
    'minActiveSeconds': minActiveSeconds,
    'onsetLatencySeconds': onsetLatencySeconds,
    'downbeatMinConfidence': downbeatMinConfidence,
    'phraseMinConfidence': phraseMinConfidence,
  };
}
