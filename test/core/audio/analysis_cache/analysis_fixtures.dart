// F1-1: synthetic F0-2 results for the analysis cache tests.
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/harmony/harmony_analysis.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';

const _source = AnalysedSource(
  mime: 'audio/mpeg',
  decoderName: 'c2.sec.mp3.decoder.mpeg',
  sampleRate: 44100,
  channels: 2,
);

DecodeCompleteness completeness({
  DurationCheck check = DurationCheck.matches,
  Duration declared = const Duration(seconds: 180),
  Duration decoded = const Duration(seconds: 180),
}) => DecodeCompleteness(
  check: check,
  lossless: false,
  declared: declared,
  decoded: decoded,
  tolerance: const Duration(milliseconds: 180),
  sawEndOfStream: true,
  timestampGaps: 0,
  timestampGap: Duration.zero,
);

SilenceAnalysis silence({
  Duration leading = const Duration(microseconds: 400999),
  Duration? trailing = const Duration(microseconds: 2539999),
  bool entirelySilent = false,
}) => SilenceAnalysis(
  thresholdDbfs: -60,
  referenceDbfs: -10,
  windowDuration: const Duration(milliseconds: 10),
  leading: leading,
  leadingDigital: Duration.zero,
  trailing: trailing,
  trailingDigital: trailing == null ? null : Duration.zero,
  gaps: const [],
  entirelySilent: entirelySilent,
);

LoudnessAnalysis loudness({double? integrated = -8.25}) => LoudnessAnalysis(
  integratedLufs: integrated,
  relativeGateLufs: integrated == null ? null : integrated - 10,
  loudnessRangeLu: integrated == null ? null : 5.12,
  totalBlocks: 30,
  gatedBlocks: 28,
  momentaryLufs: Float32List.fromList([-120, -20.5, -8.125, -7.75]),
  sampleRate: 44100,
  channels: 2,
  knownLayout: true,
);

PeakAnalysis peaks({double samplePeak = 0.98, double monoPeak = 0.9}) =>
    PeakAnalysis(
      samplePeak: samplePeak,
      truePeak: samplePeak * 1.05,
      oversampling: 4,
      overs: 0,
      analysisStreamPeak: monoPeak,
    );

EnergyCurve energy() => EnergyCurve(
  sampleRate: 11025,
  levelsDbfs: Float32List.fromList([-120, -35.5, -12.25, -10]),
  frameCount: 4410,
);

WaveformPeaks waveform() => WaveformPeaks(
  sampleRate: 11025,
  windowsPerBucket: 1,
  minimums: Float32List.fromList([-0.5, -1.0625, 0]),
  maximums: Float32List.fromList([0.5, 1.09375, 0]),
);

AudioAnalysis completeAnalysis({
  AudioAnalysisStatus status = AudioAnalysisStatus.complete,
  int version = AudioAnalysis.currentVersion,
  SilenceAnalysis? silenceValue,
  DecodeCompleteness? completenessValue,
  PeakAnalysis? peaksValue,
  LoudnessAnalysis? loudnessValue,
  RhythmAnalysis? rhythmValue,
  HarmonyAnalysis? harmonyValue,
  Set<AnalysisLimitation> limitations = const {},
}) => AudioAnalysis(
  status: status,
  version: version,
  source: _source,
  analysisSampleRate: 11025,
  completeness: completenessValue ?? completeness(),
  silence: silenceValue ?? silence(),
  loudness: loudnessValue ?? loudness(),
  peaks: peaksValue ?? peaks(),
  energy: energy(),
  waveform: waveform(),
  rhythm: rhythmValue,
  harmony: harmonyValue,
  limitations: limitations,
);

/// A Samsung-FLAC-style result: the end was not decoded.
AudioAnalysis incompleteAnalysis() => completeAnalysis(
  status: AudioAnalysisStatus.incomplete,
  silenceValue: silence(trailing: null),
  completenessValue: completeness(
    check: DurationCheck.shorterThanDeclared,
    declared: const Duration(seconds: 240),
    decoded: const Duration(microseconds: 239815691),
  ),
  limitations: const {
    AnalysisLimitation.decodedShorterThanDeclared,
    AnalysisLimitation.trailingSilenceUnknown,
  },
);

AudioAnalysis failedAnalysis(String code) => AudioAnalysis(
  status: AudioAnalysisStatus.failed,
  failure: AudioAnalysisFailure(code, 'The source could not be analysed.'),
);

/// An F6 rhythm result: 120 BPM, 8 beats, 2 downbeats, 1 phrase boundary.
RhythmAnalysis rhythm({double tempoConfidence = 0.93}) => RhythmAnalysis(
  tempo: TempoEstimate(
    bpm: 120.04,
    confidence: tempoConfidence,
    periodicity: 0.8,
    stability: 1,
    octaveContrast: 1.2,
    competitorRatio: 0.3,
    levelMargin: 0.5,
    beatAlignment: 9,
  ),
  beats: BeatGrid(
    times: Float64List.fromList([
      -0.0004, 0.5, 1.0004, 1.5, 2.0, 2.5, 3.0, 3.4996, //
    ]),
    strengths: Float32List.fromList([1, 1, 0.5, 1, 1, 0.25, 1, 1]),
    confidence: 0.81,
  ),
  downbeats: DownbeatGrid(
    beatsPerBar: 4,
    beatIndices: Int32List.fromList([0, 4]),
    times: Float64List.fromList([-0.0004, 2.0]),
    strengths: Float32List.fromList([0.9, 0.7]),
    confidence: 0.77,
  ),
  phrases: const [
    PhraseBoundary(time: 2.0, bar: 1, barsSincePrevious: 0, confidence: 0.6),
  ],
);
