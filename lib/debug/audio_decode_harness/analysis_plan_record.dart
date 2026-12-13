import '../../core/audio/analysis/analysis_parameters.dart';
import '../../core/audio/analysis/audio_analysis_service.dart';

/// F0-2: runs one analysis for a measurement plan and returns its record:
/// the result summary, the decode's own measurements and the time the
/// final computation took. Debug harness only.
Future<Map<String, Object?>> analysePlanSource(
  AudioAnalysisService service,
  String source, {
  required int targetSampleRate,
  String? decoderName,
}) async {
  final wall = Stopwatch()..start();
  final job = service.analyse(
    source,
    parameters: AnalysisParameters(targetSampleRate: targetSampleRate),
    decoderName: decoderName,
  );
  final analysis = await job.result;
  wall.stop();
  final stats = job.decodeStats;
  return {
    'source': source,
    'decoderNameRequested': decoderName,
    'wallTimeMs': wall.elapsedMicroseconds / 1000,
    'computeTimeMs': (job.computeTime?.inMicroseconds ?? 0) / 1000,
    'nativeElapsedMs': (stats?.elapsed.inMicroseconds ?? 0) / 1000,
    'realtimeFactor': stats?.realtimeFactor,
    'inputFrames': stats?.inputFrames,
    'startMemoryBytes': stats?.startMemoryBytes,
    'peakMemoryBytes': stats?.peakMemoryBytes,
    'analysis': analysis.toJson(),
  };
}
