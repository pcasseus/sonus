import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../../domain/models/playback_repeat_mode.dart';
import '../../../domain/models/playback_state.dart';
import '../../../domain/services/shuffle_order_playback.dart';
import 'track_analysis_result.dart';
import 'track_analysis_service.dart';

/// App Update 1.7 Audio Lab, F1-2: keeps the current and next recordings
/// of the playing queue analysed (decision D6: those two only; never the
/// library).
///
/// - Starts work only while playback is playing (or loading to play), and
///   only after the queue has been still for [settleDelay], so a new song
///   starts without competition and quick skipping analyses nothing.
/// - When the current or next recording changes, work for any other
///   recording is cancelled at once.
/// - Pausing lets a running analysis finish but starts nothing new.
/// - A busy decoder is tried again once after [busyRetryDelay] if the
///   recording is still wanted; other unavailable results wait for the
///   queue to change.
///
/// It runs wherever playback's state runs: with audio_service the Flutter
/// engine and this scheduler stay alive while Sonus plays in the
/// background or with the screen locked. It only reads playback state; it
/// never commands playback, records a listen or writes the library.
class PlaybackAnalysisScheduler {
  PlaybackAnalysisScheduler({
    required Stream<PlaybackState> states,
    required PlaybackState initialState,
    required this._service,
    this._shuffleOrder,
    this.settleDelay = const Duration(seconds: 3),
    this.busyRetryDelay = const Duration(seconds: 30),
    this.settledMemory = 64,
  }) {
    _subscription = states.listen(_onState);
    _onState(initialState);
  }

  final TrackAnalysisService _service;
  final List<int>? Function()? _shuffleOrder;

  final Duration settleDelay;
  final Duration busyRetryDelay;

  /// How many recently settled recordings are remembered, so going back
  /// and forth in a queue asks the cache nothing again.
  final int settledMemory;

  late final StreamSubscription<PlaybackState> _subscription;
  List<TrackAnalysisRequest> _wanted = const [];
  final LinkedHashSet<TrackAnalysisRequest> _settled = LinkedHashSet();
  Timer? _settle;
  Timer? _retry;
  bool _working = false;
  bool _workAgain = false;
  bool _outdatedRemoved = false;
  bool _disposed = false;

  /// Results as they arrive (diagnostics and tests).
  Stream<TrackAnalysisResult> get results => _results.stream;
  final StreamController<TrackAnalysisResult> _results =
      StreamController.broadcast(sync: true);

  /// The recordings wanted for [state]: the current one, then the one that
  /// plays next ([shuffleOrder] is the engine's play order while shuffle is
  /// on). Tracks without a file or blocked are left out.
  static List<TrackAnalysisRequest> wantedFor(
    PlaybackState state, {
    List<int>? shuffleOrder,
  }) {
    final queue = state.queue;
    if (!queue.hasCurrentTrack) return const [];
    final indices = [queue.currentIndex];
    final next = nextIndex(state, shuffleOrder: shuffleOrder);
    if (next != null && next != queue.currentIndex) indices.add(next);

    final wanted = <TrackAnalysisRequest>[];
    for (final index in indices) {
      final track = queue.tracks[index];
      if (!track.hasPlayablePath || track.isBlocked) continue;
      final request = TrackAnalysisRequest(
        songId: track.songId,
        filePath: track.filePath,
      );
      if (!wanted.contains(request)) wanted.add(request);
    }
    return List.unmodifiable(wanted);
  }

  /// The queue index that plays after the current one, following the
  /// shuffle order while shuffle is on and wrapping under Repeat All.
  static int? nextIndex(PlaybackState state, {List<int>? shuffleOrder}) {
    final queue = state.queue;
    if (!queue.hasCurrentTrack) return null;
    final length = queue.length;
    final order =
        state.shuffleEnabled &&
            shuffleOrder != null &&
            isShuffleOrderFor(shuffleOrder, length)
        ? shuffleOrder
        : null;
    final position = order?.indexOf(queue.currentIndex) ?? queue.currentIndex;
    var target = position + 1;
    if (target >= length) {
      if (state.repeatMode != PlaybackRepeatMode.all) return null;
      target = 0;
    }
    return order == null ? target : order[target];
  }

  void _onState(PlaybackState state) {
    if (_disposed) return;
    final active =
        state.status == PlaybackStatus.playing ||
        state.status == PlaybackStatus.loading;
    if (!active) return;

    final wanted = wantedFor(state, shuffleOrder: _shuffleOrder?.call());
    if (listEquals(wanted, _wanted)) return;
    _wanted = wanted;
    _retry?.cancel();
    unawaited(_service.cancelAllExcept(wanted));
    _settle?.cancel();
    _settle = Timer(settleDelay, _work);
  }

  void _work() {
    if (_disposed) return;
    if (_working) {
      _workAgain = true;
      return;
    }
    unawaited(_workThrough());
  }

  Future<void> _workThrough() async {
    _working = true;
    try {
      if (!_outdatedRemoved) {
        _outdatedRemoved = true;
        await _service.removeOutdatedResults();
      }
      do {
        _workAgain = false;
        final wanted = _wanted;
        for (final request in wanted) {
          if (_disposed || !identical(wanted, _wanted)) break;
          if (_settled.contains(request)) continue;
          final result = await _service.analyse(request);
          if (_disposed) return;
          _results.add(result);
          _note(result);
        }
      } while (_workAgain && !_disposed);
    } finally {
      _working = false;
    }
  }

  void _note(TrackAnalysisResult result) {
    if (result.settled) {
      _settled
        ..remove(result.request)
        ..add(result.request);
      while (_settled.length > settledMemory) {
        _settled.remove(_settled.first);
      }
      return;
    }
    if (result.unavailableReason ==
            TrackAnalysisUnavailableReason.decoderBusy &&
        _wanted.contains(result.request)) {
      _retry?.cancel();
      final wanted = _wanted;
      _retry = Timer(busyRetryDelay, () {
        if (identical(wanted, _wanted)) _work();
      });
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _settle?.cancel();
    _retry?.cancel();
    // Both start at once: the service stops its decode without waiting
    // for the subscription to end.
    await Future.wait([_subscription.cancel(), _service.dispose()]);
    await _results.close();
  }
}
