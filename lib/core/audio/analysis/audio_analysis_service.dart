import 'dart:async';
import 'dart:isolate';

import '../decoding/audio_decode_models.dart';
import '../decoding/audio_decoder.dart';
import 'analysis_accumulators.dart';
import 'analysis_computations.dart';
import 'analysis_parameters.dart';
import 'audio_analysis_models.dart';
import 'harmony/harmony_analysis.dart';
import 'rhythm/beat_tracker_client.dart';
import 'rhythm/onset_accumulator.dart';

/// Runs the final computation of an analysis. The default runs it in a
/// background isolate; tests may run it inline.
typedef AnalysisRunner =
    Future<AudioAnalysis> Function(AudioAnalysis Function() compute);

/// Runs [compute] in a short-lived background isolate.
Future<AudioAnalysis> runAnalysisInIsolate(AudioAnalysis Function() compute) =>
    Isolate.run(compute, debugName: 'SonusAudioAnalysis');

/// Runs [compute] on the calling isolate.
Future<AudioAnalysis> runAnalysisInline(
  AudioAnalysis Function() compute,
) async => compute();

/// App Update 1.7 Audio Lab, F0-2: analyses one local recording at a time
/// per call. Read-only and independent of playback: it decodes through
/// [AudioDecoder], never writes to the source, the library or listening
/// history, and stores nothing (the F1 cache will).
///
/// Threading: decode events arrive on the root isolate (Flutter delivers
/// platform channel events there). Each chunk is folded into small window
/// statistics at once, so the PCM is never kept; that costs well under a
/// millisecond per second of audio. The F6 onset envelope adds one
/// 512-point FFT per 20 ms of audio (measured on the host in the F6
/// report; a phone figure is a device QA item). The final computation
/// (silence, gating, loudness range, curves, tempo, beats, downbeats and
/// phrases) runs in a background isolate.
///
/// Concurrency: the native decoder runs at most two decodes; further calls
/// fail with `busy` until one ends. Queueing belongs to the caller (F1-2).
class AudioAnalysisService {
  AudioAnalysisService(
    this._decoder, {
    AnalysisRunner? runner,
    this._beatTracker,
  }) : _runner = runner ?? runAnalysisInIsolate;

  final AudioDecoder _decoder;
  final AnalysisRunner _runner;

  /// Sonus 1.7 Fusion: the on-device beat tracker, used only when the
  /// rhythm analysis runs. Null: the F6 heuristic's beats are kept.
  final BeatTracker? _beatTracker;

  /// Starts analysing [source] (a local path or content:// URI).
  /// [decoderName] is for diagnostics only (see AudioDecoder.decode).
  AudioAnalysisJob analyse(
    String source, {
    AnalysisParameters parameters = const AnalysisParameters(),
    String? decoderName,
  }) {
    final decode = _decoder.decode(
      source,
      targetSampleRate: parameters.targetSampleRate,
      measureLevels: parameters.measureLevels,
      decoderName: decoderName,
    );
    return AudioAnalysisJob._(
      decode,
      parameters,
      _runner,
      parameters.rhythm.enabled ? _beatTracker : null,
      source,
    ).._start();
  }
}

/// One running analysis.
class AudioAnalysisJob {
  AudioAnalysisJob._(
    this._decode,
    this._parameters,
    this._runner,
    this._beatTracker,
    this._source,
  );

  final AudioDecodeJob _decode;
  final AnalysisParameters _parameters;
  final AnalysisRunner _runner;
  final BeatTracker? _beatTracker;
  final String _source;
  BeatTrackingJob? _tracking;
  final Completer<AudioAnalysis> _result = Completer<AudioAnalysis>();

  StreamSubscription<AudioDecodeEvent>? _subscription;
  AudioSourceInfo? _info;
  MonoWindowAccumulator? _windows;
  LevelAccumulator? _levels;
  OnsetAccumulator? _onsets;
  HarmonyAccumulator? _harmony;
  bool _cancelRequested = false;

  /// Set by the decode's terminal event. The decode stream closes right
  /// after it, while the final computation may still be running.
  bool _terminalSeen = false;

  String get id => _decode.id;

  /// The decoder's own measurements, once the decode ended (for the debug
  /// harness; not part of the result).
  AudioDecodeStats? get decodeStats => _decodeStats;
  AudioDecodeStats? _decodeStats;

  /// How long the final computation took, once it ran.
  Duration? get computeTime => _computeTime;
  Duration? _computeTime;

  /// Completes once with the analysis, whatever happens. Never throws.
  Future<AudioAnalysis> get result => _result.future;

  bool get isDone => _result.isCompleted;

  /// What the decoder reported about the source, once it has.
  AudioSourceInfo? get sourceInfo => _info;

  /// Audio decoded so far, at the analysis rate.
  Duration get analysed {
    final windows = _windows;
    if (windows == null) return Duration.zero;
    return Duration(
      microseconds: windows.frameCount * 1000000 ~/ windows.sampleRate,
    );
  }

  /// Stops the analysis. The result completes as cancelled, unless it had
  /// already finished.
  Future<void> cancel() async {
    if (_result.isCompleted || _cancelRequested) return;
    _cancelRequested = true;
    await _tracking?.cancel();
    await _decode.cancel();
  }

  void _start() {
    _subscription = _decode.events.listen(
      _onEvent,
      onError: (Object error, StackTrace stack) => _finish(
        AudioAnalysis(
          status: AudioAnalysisStatus.failed,
          failure: AudioAnalysisFailure(
            AudioAnalysisFailure.analysisError,
            'The decode reported an error: $error',
          ),
        ),
      ),
      onDone: () {
        if (!_terminalSeen && !_result.isCompleted) {
          _finish(
            const AudioAnalysis(
              status: AudioAnalysisStatus.failed,
              failure: AudioAnalysisFailure(
                AudioAnalysisFailure.analysisError,
                'The decode ended without a result.',
              ),
            ),
          );
        }
      },
    );
  }

  void _onEvent(AudioDecodeEvent event) {
    if (_result.isCompleted || _terminalSeen) return;
    if (event.isTerminal) _terminalSeen = true;
    switch (event) {
      case AudioDecodeInfo(:final info):
        _info = info;
        _windows = MonoWindowAccumulator(info.targetSampleRate);
        _levels = LevelAccumulator();
        _onsets = _parameters.rhythm.enabled
            ? OnsetAccumulator(info.targetSampleRate, _parameters.rhythm)
            : null;
        _harmony = _parameters.rhythm.enabled
            ? HarmonyAccumulator(info.targetSampleRate)
            : null;
      case AudioDecodeChunk(:final samples):
        _windows?.add(samples);
        _onsets?.add(samples);
        _harmony?.add(samples);
      case AudioDecodeLevels():
        _levels?.add(event);
      case AudioDecodeCompleted(:final stats):
        _complete(stats);
      case AudioDecodeCancelled(:final stats):
        _decodeStats = stats;
        _finish(const AudioAnalysis(status: AudioAnalysisStatus.cancelled));
      case AudioDecodeFailed(:final code, :final message):
        _finish(
          AudioAnalysis(
            status: AudioAnalysisStatus.failed,
            failure: AudioAnalysisFailure(code.wireName, message),
          ),
        );
    }
  }

  void _complete(AudioDecodeStats stats) {
    _decodeStats = stats;
    final info = _info;
    final windows = _windows;
    if (info == null || windows == null) {
      _finish(
        const AudioAnalysis(
          status: AudioAnalysisStatus.failed,
          failure: AudioAnalysisFailure(
            AudioAnalysisFailure.analysisError,
            'The decode completed without source information.',
          ),
        ),
      );
      return;
    }
    windows.finish();
    final onsets = _onsets?..finish();
    final harmony = _harmony?..finish();
    final snapshot = AnalysisSnapshot(
      parameters: _parameters,
      info: info,
      stats: stats,
      windows: windows.snapshot(),
      levels: _levels?.snapshot(),
      onsets: onsets?.snapshot(),
      harmony: harmony?.snapshot(),
    );
    _release();
    unawaited(_track(snapshot));
  }

  /// Adds the beat tracker's beats (when it runs) and starts the final
  /// computation. The tracker decodes the file again at its own rate; a
  /// failure keeps the F6 heuristic's beats, a cancel ends the analysis.
  Future<void> _track(AnalysisSnapshot snapshot) async {
    var complete = snapshot;
    final tracker = _beatTracker;
    if (tracker != null && !_cancelRequested) {
      final tracking = _tracking = tracker.track(_source);
      final tracked = await tracking.result;
      _tracking = null;
      if (_cancelRequested) {
        _finish(const AudioAnalysis(status: AudioAnalysisStatus.cancelled));
        return;
      }
      complete = snapshot.withTracked(tracked);
    }
    _compute(complete);
  }

  void _compute(AnalysisSnapshot snapshot) {
    final watch = Stopwatch()..start();
    _runner(_computation(snapshot)).then(
      (analysis) {
        _computeTime = watch.elapsed;
        _finish(analysis);
      },
      onError: (Object error, StackTrace stack) => _finish(
        AudioAnalysis(
          status: AudioAnalysisStatus.failed,
          failure: AudioAnalysisFailure(
            AudioAnalysisFailure.analysisError,
            'The analysis could not be computed: $error',
          ),
        ),
      ),
    );
  }

  void _finish(AudioAnalysis analysis) {
    _release();
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    if (!_result.isCompleted) _result.complete(analysis);
  }

  /// Drops the accumulators so their memory is freed at once.
  void _release() {
    _windows = null;
    _levels = null;
    _onsets = null;
    _harmony = null;
  }
}

/// Built outside the job so the closure sent to the background isolate
/// captures only the snapshot.
AudioAnalysis Function() _computation(AnalysisSnapshot snapshot) =>
    () => finaliseAnalysis(snapshot);
