import 'dart:async';

import '../../core/audio/analysis/analysis_parameters.dart';
import '../../core/audio/analysis/audio_analysis_models.dart';
import '../../core/audio/analysis/audio_analysis_service.dart';

/// F0-2: runs one analysis for a measurement plan and returns its record:
/// the result summary, the decode's own measurements and the time the
/// final computation took. Debug harness only.
///
/// With [cancelAtFraction] the analysis is cancelled once that fraction of
/// the declared duration has been analysed; the record then carries the
/// native cancel latency and the Dart round trip. With [detail] it also
/// carries the curves (energy, 100 ms waveform, momentary loudness) so they
/// can be compared with reference values off the device.
Future<Map<String, Object?>> analysePlanSource(
  AudioAnalysisService service,
  String source, {
  required int targetSampleRate,
  String? decoderName,
  double? cancelAtFraction,
  bool measureLevels = true,
  bool detail = false,
}) async {
  final wall = Stopwatch()..start();
  final job = service.analyse(
    source,
    parameters: AnalysisParameters(
      targetSampleRate: targetSampleRate,
      measureLevels: measureLevels,
    ),
    decoderName: decoderName,
  );
  Stopwatch? cancelWatch;
  Timer? poll;
  if (cancelAtFraction != null) {
    poll = Timer.periodic(const Duration(milliseconds: 2), (timer) {
      final duration = job.sourceInfo?.duration;
      if (job.isDone) {
        timer.cancel();
        return;
      }
      if (duration == null) return;
      if (job.analysed.inMicroseconds >=
          duration.inMicroseconds * cancelAtFraction) {
        timer.cancel();
        cancelWatch = Stopwatch()..start();
        unawaited(job.cancel());
      }
    });
  }
  final analysis = await job.result;
  cancelWatch?.stop();
  poll?.cancel();
  wall.stop();
  final stats = job.decodeStats;
  return {
    'source': source,
    'decoderNameRequested': decoderName,
    'measureLevels': measureLevels,
    'cancelRequested': cancelAtFraction != null,
    'wallTimeMs': wall.elapsedMicroseconds / 1000,
    'computeTimeMs': (job.computeTime?.inMicroseconds ?? 0) / 1000,
    'nativeElapsedMs': (stats?.elapsed.inMicroseconds ?? 0) / 1000,
    'realtimeFactor': stats?.realtimeFactor,
    'inputFrames': stats?.inputFrames,
    'startMemoryBytes': stats?.startMemoryBytes,
    'peakMemoryBytes': stats?.peakMemoryBytes,
    'nativeCancelLatencyMs': stats?.cancelLatency == null
        ? null
        : stats!.cancelLatency!.inMicroseconds / 1000,
    'cancelRoundTripMs': cancelWatch == null
        ? null
        : cancelWatch!.elapsedMicroseconds / 1000,
    'analysis': analysis.toJson(),
    if (detail) 'detail': _detail(analysis),
  };
}

Map<String, Object?> _detail(AudioAnalysis analysis) {
  final waveform = analysis.waveform?.reduce(10);
  return {
    'energyDbfs': analysis.energy?.levelsDbfs.toList(),
    'waveform100msMin': waveform?.minimums.toList(),
    'waveform100msMax': waveform?.maximums.toList(),
    'momentaryLufs': analysis.loudness?.momentaryLufs.toList(),
  };
}
