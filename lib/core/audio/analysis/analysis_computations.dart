import 'dart:math' as math;
import 'dart:typed_data';

import '../decoding/audio_decode_models.dart';
import 'analysis_accumulators.dart';
import 'analysis_parameters.dart';
import 'audio_analysis_models.dart';
import 'harmony/harmony_analysis.dart';
import 'rhythm/tracked_rhythm.dart';
import 'rhythm/onset_accumulator.dart';
import 'rhythm/rhythm_analysis.dart';

// App Update 1.7 Audio Lab, F0-2: the analysis algorithms, as pure
// functions over finished accumulator data. Safe to run in any isolate.

const double _ln10 = math.ln10;

double _powerDb(double meanSquare) => meanSquare <= 0
    ? double.negativeInfinity
    : 10 * math.log(meanSquare) / _ln10;

double _amplitudeDb(double amplitude) =>
    amplitude <= 0 ? double.negativeInfinity : 20 * math.log(amplitude) / _ln10;

/// BS.1770 loudness of a K-weighted, channel-weighted mean square.
double lufsOf(double weightedMeanSquare) => weightedMeanSquare <= 0
    ? double.negativeInfinity
    : -0.691 + 10 * math.log(weightedMeanSquare) / _ln10;

// ---------------------------------------------------------------- loudness

/// The mean square of 100 ms segments [from] to [to] (exclusive), weighted
/// by their frames.
double _blockPower(LevelSegments levels, int from, int to) {
  var energy = 0.0;
  var frames = 0;
  for (var i = from; i < to; i++) {
    energy += levels.weightedMeanSquare[i] * levels.frames[i];
    frames += levels.frames[i];
  }
  return frames == 0 ? 0 : energy / frames;
}

/// The number of leading segments that are full length; a short final
/// segment is left out of every block, as BS.1770 blocks are 400 ms.
int _fullSegments(LevelSegments levels) {
  final n = levels.length;
  if (n == 0) return 0;
  return levels.frames[n - 1] == levels.fullFrames(n - 1) ? n : n - 1;
}

/// ITU-R BS.1770-4 integrated loudness with EBU Tech 3342 loudness range.
///
/// - Gating blocks are 400 ms with 75 % overlap: block j is segments j to
///   j + 3 (four 100 ms segments).
/// - Absolute gate: blocks at or below -70 LUFS are discarded.
/// - Relative gate: blocks at or below (loudness of the remaining blocks)
///   - 10 LU are discarded; the integrated loudness is the power mean of
///   what is left.
/// - Loudness range: 3 s short-term blocks every 100 ms, absolute gate
///   -70 LUFS, relative gate -20 LU, then the 95th minus the 10th
///   percentile (nearest rank).
LoudnessAnalysis computeLoudness(
  LevelSegments levels,
  LoudnessParameters parameters,
) {
  final full = _fullSegments(levels);
  final blockCount = math.max(0, full - 3);
  final blockPower = Float64List(blockCount);
  final momentary = Float32List(blockCount);
  for (var j = 0; j < blockCount; j++) {
    final power = _blockPower(levels, j, j + 4);
    blockPower[j] = power;
    final lufs = lufsOf(power);
    momentary[j] = lufs.isFinite
        ? math.max(lufs, LoudnessAnalysis.floorLufs)
        : LoudnessAnalysis.floorLufs;
  }

  final gated = _gate(
    blockPower,
    parameters.absoluteGateLufs,
    parameters.relativeGateLu,
  );

  final shortTermCount = math.max(0, full - 29);
  final shortTerm = Float64List(shortTermCount);
  for (var j = 0; j < shortTermCount; j++) {
    shortTerm[j] = _blockPower(levels, j, j + 30);
  }
  final range = _loudnessRange(shortTerm, parameters);

  return LoudnessAnalysis(
    integratedLufs: gated?.loudness,
    relativeGateLufs: gated?.relativeGate,
    loudnessRangeLu: range,
    totalBlocks: blockCount,
    gatedBlocks: gated?.count ?? 0,
    momentaryLufs: momentary,
    sampleRate: levels.sampleRate,
    channels: levels.channels,
    knownLayout: levels.knownLayout,
  );
}

class _Gated {
  const _Gated(this.loudness, this.relativeGate, this.count);

  final double loudness;
  final double relativeGate;
  final int count;
}

_Gated? _gate(Float64List powers, double absoluteLufs, double relativeLu) {
  var sum = 0.0;
  var count = 0;
  for (final p in powers) {
    if (lufsOf(p) > absoluteLufs) {
      sum += p;
      count++;
    }
  }
  if (count == 0) return null;
  final relativeGate = lufsOf(sum / count) + relativeLu;
  var gatedSum = 0.0;
  var gatedCount = 0;
  for (final p in powers) {
    final l = lufsOf(p);
    if (l > absoluteLufs && l > relativeGate) {
      gatedSum += p;
      gatedCount++;
    }
  }
  if (gatedCount == 0) return null;
  return _Gated(lufsOf(gatedSum / gatedCount), relativeGate, gatedCount);
}

double? _loudnessRange(Float64List shortTerm, LoudnessParameters parameters) {
  var sum = 0.0;
  var count = 0;
  for (final p in shortTerm) {
    if (lufsOf(p) > parameters.absoluteGateLufs) {
      sum += p;
      count++;
    }
  }
  if (count == 0) return null;
  final gate = lufsOf(sum / count) + parameters.rangeRelativeGateLu;
  final values = <double>[
    for (final p in shortTerm)
      if (lufsOf(p) > parameters.absoluteGateLufs && lufsOf(p) > gate)
        lufsOf(p),
  ]..sort();
  if (values.isEmpty) return null;
  double at(double p) => values[((values.length - 1) * p).round()];
  return at(parameters.rangeHighPercentile) - at(parameters.rangeLowPercentile);
}

// ---------------------------------------------------------------- silence

/// Finds leading and trailing silence in 10 ms windows (see
/// SilenceParameters for the rule). Detection only.
///
/// [endDecoded] is false when the end of the recording was not decoded:
/// trailing silence is then unknown (null), because missing audio is never
/// treated as silence.
SilenceAnalysis detectSilence(
  MonoWindows windows,
  SilenceParameters parameters, {
  required bool endDecoded,
}) {
  final n = windows.length;
  final rate = windows.sampleRate;
  const windowDuration = Duration(milliseconds: 10);

  // Reference: the RMS level of every window above the absolute floor.
  var energy = 0.0;
  var frames = 0;
  for (var k = 0; k < n; k++) {
    if (_powerDb(windows.meanSquare[k]) > parameters.absoluteFloorDbfs) {
      final f = windows.frames(k);
      energy += windows.meanSquare[k] * f;
      frames += f;
    }
  }
  final referenceDbfs = frames == 0 ? null : _powerDb(energy / frames);
  final threshold = parameters.thresholdFor(referenceDbfs);
  final digitalPeak = math.pow(10, parameters.digitalSilenceDbfs / 20);

  double peakOf(int k) =>
      math.max(windows.minimums[k].abs(), windows.maximums[k].abs());
  bool isSound(int k) =>
      _powerDb(windows.meanSquare[k]) >= threshold ||
      _amplitudeDb(peakOf(k)) >= threshold + parameters.peakMarginDb;
  bool isDigital(int k) => peakOf(k) <= digitalPeak;

  Duration at(int frame) => windows.timeOfFrame(frame);
  final total = at(windows.frameCount);

  var first = -1;
  var last = -1;
  for (var k = 0; k < n; k++) {
    if (isSound(k)) {
      if (first < 0) first = k;
      last = k;
    }
  }

  var leadingDigitalEnd = 0;
  while (leadingDigitalEnd < n &&
      (first < 0 || leadingDigitalEnd < first) &&
      isDigital(leadingDigitalEnd)) {
    leadingDigitalEnd++;
  }
  var trailingDigitalStart = n;
  while (trailingDigitalStart > 0 &&
      trailingDigitalStart - 1 > last &&
      isDigital(trailingDigitalStart - 1)) {
    trailingDigitalStart--;
  }

  if (first < 0) {
    final digitalEnd = at(
      leadingDigitalEnd >= n
          ? windows.frameCount
          : windows.startFrame(leadingDigitalEnd),
    );
    return SilenceAnalysis(
      thresholdDbfs: threshold,
      referenceDbfs: referenceDbfs,
      windowDuration: windowDuration,
      leading: total,
      leadingDigital: digitalEnd,
      trailing: endDecoded ? total : null,
      trailingDigital: endDecoded ? digitalEnd : null,
      gaps: const [],
      entirelySilent: true,
    );
  }

  final gaps = <SilentGap>[];
  final minimumFrames = parameters.minimumGap.inMicroseconds * rate ~/ 1000000;
  var k = first;
  while (k <= last) {
    if (isSound(k)) {
      k++;
      continue;
    }
    final start = k;
    var digital = true;
    while (k <= last && !isSound(k)) {
      if (!isDigital(k)) digital = false;
      k++;
    }
    final startFrame = windows.startFrame(start);
    final endFrame = windows.startFrame(k);
    if (endFrame - startFrame >= minimumFrames) {
      gaps.add(
        SilentGap(start: at(startFrame), end: at(endFrame), digital: digital),
      );
    }
  }

  final lastSoundEnd = at(windows.endFrame(last));
  final trailingDigital = trailingDigitalStart >= n
      ? Duration.zero
      : total - at(windows.startFrame(trailingDigitalStart));
  return SilenceAnalysis(
    thresholdDbfs: threshold,
    referenceDbfs: referenceDbfs,
    windowDuration: windowDuration,
    leading: at(windows.startFrame(first)),
    leadingDigital: at(windows.startFrame(leadingDigitalEnd)),
    trailing: endDecoded ? total - lastSoundEnd : null,
    trailingDigital: endDecoded ? trailingDigital : null,
    gaps: List.unmodifiable(gaps),
    entirelySilent: false,
  );
}

// ---------------------------------------------------- energy and waveform

/// RMS level per 100 ms (ten windows), weighted by frames.
EnergyCurve computeEnergyCurve(MonoWindows windows) {
  const group =
      MonoWindowAccumulator.windowsPerSecond ~/ EnergyCurve.pointsPerSecond;
  final count = (windows.length + group - 1) ~/ group;
  final levels = Float32List(count);
  for (var p = 0; p < count; p++) {
    var energy = 0.0;
    var frames = 0;
    final to = math.min((p + 1) * group, windows.length);
    for (var k = p * group; k < to; k++) {
      final f = windows.frames(k);
      energy += windows.meanSquare[k] * f;
      frames += f;
    }
    final db = frames == 0
        ? double.negativeInfinity
        : _powerDb(energy / frames);
    levels[p] = db.isFinite
        ? math.max(db, EnergyCurve.floorDbfs)
        : EnergyCurve.floorDbfs;
  }
  return EnergyCurve(
    sampleRate: windows.sampleRate,
    levelsDbfs: levels,
    frameCount: windows.frameCount,
  );
}

WaveformPeaks computeWaveform(MonoWindows windows) => WaveformPeaks(
  sampleRate: windows.sampleRate,
  windowsPerBucket: 1,
  minimums: Float32List.fromList(windows.minimums),
  maximums: Float32List.fromList(windows.maximums),
);

// ----------------------------------------------------------- completeness

const Set<String> _losslessMimes = {
  'audio/flac',
  'audio/x-flac',
  'audio/raw',
  'audio/wav',
  'audio/x-wav',
  'audio/vnd.wave',
};

bool isLosslessMime(String mime) => _losslessMimes.contains(mime.toLowerCase());

/// Compares what was decoded with what the file declares.
DecodeCompleteness assessCompleteness(
  AudioSourceInfo info,
  AudioDecodeStats stats,
  CompletenessParameters parameters,
) {
  final lossless = isLosslessMime(info.mime);
  final decoded = stats.decodedAudio;
  final declared = info.duration;
  final trace = stats.trace;
  final DurationCheck check;
  Duration tolerance = Duration.zero;
  if (declared == null || declared <= Duration.zero) {
    check = DurationCheck.noDeclaredDuration;
  } else {
    tolerance = parameters.toleranceFor(lossless: lossless, declared: declared);
    final difference = decoded - declared;
    check = difference < -tolerance
        ? DurationCheck.shorterThanDeclared
        : difference > tolerance
        ? DurationCheck.longerThanDeclared
        : DurationCheck.matches;
  }
  return DecodeCompleteness(
    check: check,
    lossless: lossless,
    declared: declared != null && declared > Duration.zero ? declared : null,
    decoded: decoded,
    tolerance: tolerance,
    sawEndOfStream: trace?.sawEndOfStream,
    timestampGaps: trace?.timestampGaps ?? 0,
    timestampGap: trace?.timestampGap ?? Duration.zero,
    trace: trace,
  );
}

// ----------------------------------------------------------------- result

/// Everything a finished decode left for the final computation. Plain data:
/// it is sent to a background isolate as is.
class AnalysisSnapshot {
  const AnalysisSnapshot({
    required this.parameters,
    required this.info,
    required this.stats,
    required this.windows,
    required this.levels,
    this.onsets,
    this.harmony,
    this.tracked,
  });

  final AnalysisParameters parameters;
  final AudioSourceInfo info;
  final AudioDecodeStats stats;
  final MonoWindows windows;
  final LevelSegments? levels;

  /// The F6 onset features; null when the rhythm analysis is off.
  final OnsetFeatures? onsets;

  /// The key-analysis features; null when the rhythm analysis is off.
  final HarmonyFeatures? harmony;

  /// The on-device beat tracker's beats, when it ran and succeeded; the
  /// rhythm then uses them instead of the F6 heuristic's.
  final TrackedBeats? tracked;

  AnalysisSnapshot withTracked(TrackedBeats? tracked) => AnalysisSnapshot(
    parameters: parameters,
    info: info,
    stats: stats,
    windows: windows,
    levels: levels,
    onsets: onsets,
    harmony: harmony,
    tracked: tracked,
  );
}

/// Computes the result of a completed decode.
AudioAnalysis finaliseAnalysis(AnalysisSnapshot snapshot) {
  final parameters = snapshot.parameters;
  final completeness = assessCompleteness(
    snapshot.info,
    snapshot.stats,
    parameters.completeness,
  );
  final limitations = <AnalysisLimitation>{};
  switch (completeness.check) {
    case DurationCheck.shorterThanDeclared:
      limitations.add(AnalysisLimitation.decodedShorterThanDeclared);
    case DurationCheck.longerThanDeclared:
      limitations.add(AnalysisLimitation.decodedLongerThanDeclared);
    case DurationCheck.noDeclaredDuration:
      limitations.add(AnalysisLimitation.durationUnverified);
    case DurationCheck.matches:
      break;
  }
  if (completeness.timestampGaps > 0) {
    limitations.add(AnalysisLimitation.timestampGaps);
  }
  if (completeness.sawEndOfStream == false) {
    limitations.add(AnalysisLimitation.noEndOfStream);
  }
  final endDecoded = completeness.reachedEnd;
  if (!endDecoded) limitations.add(AnalysisLimitation.trailingSilenceUnknown);

  final windows = snapshot.windows;
  final silence = detectSilence(
    windows,
    parameters.silence,
    endDecoded: endDecoded,
  );

  final levels = snapshot.levels;
  LoudnessAnalysis? loudness;
  if (levels == null || levels.length == 0) {
    limitations.add(AnalysisLimitation.levelsUnavailable);
  } else {
    loudness = computeLoudness(levels, parameters.loudness);
    if (loudness.totalBlocks == 0) {
      limitations.add(AnalysisLimitation.tooShortForLoudness);
    } else if (loudness.integratedLufs == null) {
      limitations.add(AnalysisLimitation.belowAbsoluteGate);
    }
    if (loudness.loudnessRangeLu == null) {
      limitations.add(AnalysisLimitation.tooShortForLoudnessRange);
    }
    if (!levels.knownLayout) {
      limitations.add(AnalysisLimitation.assumedChannelLayout);
    }
  }

  final hasLevels = levels != null && levels.length > 0;
  final incomplete =
      completeness.check == DurationCheck.shorterThanDeclared ||
      completeness.timestampGaps > 0 ||
      completeness.sawEndOfStream == false;

  return AudioAnalysis(
    status: incomplete
        ? AudioAnalysisStatus.incomplete
        : AudioAnalysisStatus.complete,
    source: AnalysedSource(
      mime: snapshot.info.mime,
      decoderName: snapshot.info.decoderName,
      sampleRate: snapshot.stats.inputSampleRate,
      channels: snapshot.info.channelCount,
    ),
    analysisSampleRate: windows.sampleRate,
    completeness: completeness,
    silence: silence,
    loudness: loudness,
    peaks: PeakAnalysis(
      samplePeak: hasLevels ? levels.samplePeak : null,
      truePeak: hasLevels ? levels.truePeak : null,
      oversampling: hasLevels ? levels.oversampling : null,
      overs: hasLevels ? levels.overs : null,
      analysisStreamPeak: windows.peak,
    ),
    energy: computeEnergyCurve(windows),
    waveform: computeWaveform(windows),
    rhythm: snapshot.onsets == null
        ? null
        : snapshot.tracked != null
        ? rhythmFromTrackedBeats(
            snapshot.tracked!,
            snapshot.onsets!,
            parameters.rhythm,
          )
        : computeRhythm(snapshot.onsets!, parameters.rhythm),
    harmony: snapshot.harmony == null
        ? null
        : computeHarmony(snapshot.harmony!),
    limitations: Set.unmodifiable(limitations),
  );
}
