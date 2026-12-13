import 'dart:async';

import 'package:just_audio/just_audio.dart';

import 'decode_measurement_plan.dart';

/// Plays a file with its own plain ExoPlayer (through just_audio) while the
/// harness decodes, and records how the player behaved.
///
/// It is the harness's own player inside the separate QA install. It is not
/// Sonus's playback engine: no queue, no media session, no listening history.
///
/// just_audio extrapolates `position` while playing, so short output
/// underruns are not visible here; they are read from the system audio dump
/// during device QA. This probe sees pauses, buffering, errors and drift.
class JustAudioPlaybackProbe implements PlaybackProbe {
  JustAudioPlaybackProbe({AudioPlayer? player})
    : _player = player ?? AudioPlayer(handleInterruptions: false);

  static const Duration _sampleEvery = Duration(milliseconds: 50);

  final AudioPlayer _player;
  final Stopwatch _wall = Stopwatch();
  Timer? _sampler;
  StreamSubscription<PlayerState>? _states;
  _Window? _window;

  @override
  Future<void> start(String source, {required double volume}) async {
    if (source.startsWith('content://')) {
      await _player.setAudioSource(AudioSource.uri(Uri.parse(source)));
    } else {
      await _player.setFilePath(source);
    }
    await _player.setLoopMode(LoopMode.one);
    await _player.setVolume(volume);
    _states = _player.playerStateStream.listen((state) {
      _window?.states.add(
        '${state.playing ? 'playing' : 'not-playing'}/${state.processingState.name}',
      );
    });
    unawaited(_player.play());
    // Let the output settle before the first measurement.
    final settled = DateTime.now().add(const Duration(seconds: 5));
    while (!(_player.playing &&
            _player.processingState == ProcessingState.ready) &&
        DateTime.now().isBefore(settled)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    _wall.start();
  }

  @override
  void beginWindow() {
    final window = _Window(_wall.elapsed, _player.position);
    _window = window;
    _sampler?.cancel();
    _sampler = Timer.periodic(_sampleEvery, (_) => window.sample(_player));
  }

  @override
  Map<String, Object?> endWindow() {
    _sampler?.cancel();
    _sampler = null;
    final window = _window;
    _window = null;
    if (window == null) return const {};
    window.sample(_player);
    return window.toJson(_wall.elapsed, _player.position);
  }

  @override
  Future<void> stop() async {
    _sampler?.cancel();
    await _states?.cancel();
    await _player.stop();
    await _player.dispose();
  }
}

class _Window {
  _Window(this.wallStart, this.positionStart);

  final Duration wallStart;
  final Duration positionStart;
  final List<String> states = [];
  int samples = 0;
  int notPlayingSamples = 0;
  int notReadySamples = 0;

  void sample(AudioPlayer player) {
    samples++;
    if (!player.playing) notPlayingSamples++;
    if (player.processingState != ProcessingState.ready) notReadySamples++;
  }

  Map<String, Object?> toJson(Duration wallEnd, Duration positionEnd) {
    final wall = wallEnd - wallStart;
    // Looping wraps the position; only a forward advance can be compared.
    final advance = positionEnd - positionStart;
    return {
      'samples': samples,
      'notPlayingSamples': notPlayingSamples,
      'notReadySamples': notReadySamples,
      'stateChanges': states,
      'wallMs': wall.inMilliseconds,
      'positionAdvanceMs': advance.isNegative ? null : advance.inMilliseconds,
      'driftMs': advance.isNegative
          ? null
          : (wall - advance).inMilliseconds.abs(),
    };
  }
}
