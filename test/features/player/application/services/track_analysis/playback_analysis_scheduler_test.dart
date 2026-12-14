// App Update 1.7 Audio Lab, F1-2: which recordings playback analyses, and
// when. A fake service records requests; nothing is decoded.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/playback_analysis_scheduler.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_service.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';

PlaybackTrack _track(String id, {String? path, bool blocked = false}) =>
    PlaybackTrack(
      songId: id,
      title: id,
      artistId: 'artist',
      artistName: 'Artist',
      albumId: 'album',
      albumTitle: 'Album',
      filePath: path ?? '/music/$id.mp3',
      duration: const Duration(minutes: 3),
      isSongBlocked: blocked,
    );

final _tracks = [
  for (final id in ['a', 'b', 'c', 'd']) _track(id),
];

PlaybackState _state({
  int index = 0,
  List<PlaybackTrack>? tracks,
  PlaybackStatus status = PlaybackStatus.playing,
  PlaybackRepeatMode repeat = PlaybackRepeatMode.off,
  bool shuffle = false,
}) => PlaybackState(
  queue: PlaybackQueue(tracks: tracks ?? _tracks, currentIndex: index),
  status: status,
  repeatMode: repeat,
  shuffleEnabled: shuffle,
);

List<String> _ids(List<TrackAnalysisRequest> requests) => [
  for (final request in requests) request.songId,
];

class _FakeService implements TrackAnalysisService {
  final List<String> analysed = [];
  final List<List<String>> kept = [];
  TrackAnalysisResult Function(TrackAnalysisRequest request)? answer;
  int outdatedRemovals = 0;
  bool disposed = false;

  @override
  Future<TrackAnalysisResult> analyse(
    TrackAnalysisRequest request, {
    bool retry = false,
  }) async {
    analysed.add(request.songId);
    return answer?.call(request) ??
        const TrackAnalysisResult.unavailable(
          TrackAnalysisRequest(songId: '', filePath: ''),
          TrackAnalysisUnavailableReason.noFile,
        );
  }

  @override
  Future<void> cancelAllExcept(Iterable<TrackAnalysisRequest> keep) async {
    kept.add(_ids(keep.toList()));
  }

  @override
  Future<int> removeOutdatedResults() async => ++outdatedRemovals;

  @override
  Future<void> dispose() async => disposed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _completeEntry = CachedAudioAnalysis(
  signature: 'v1:1:a',
  fullHash: null,
  analysisVersion: 1,
  status: CachedAnalysisStatus.complete,
  analysedAt: DateTime.utc(2026, 12, 14),
);

TrackAnalysisResult _cancelled(TrackAnalysisRequest r) =>
    TrackAnalysisResult.cancelled(r);

void main() {
  group('wantedFor', () {
    test('the current recording, then the next in queue order', () {
      expect(_ids(PlaybackAnalysisScheduler.wantedFor(_state(index: 1))), [
        'b',
        'c',
      ]);
    });

    test('the next in shuffle order while shuffle is on', () {
      final wanted = PlaybackAnalysisScheduler.wantedFor(
        _state(index: 1, shuffle: true),
        shuffleOrder: [2, 1, 3, 0],
      );
      expect(_ids(wanted), ['b', 'd']);
    });

    test('an invalid shuffle order falls back to the queue order', () {
      final wanted = PlaybackAnalysisScheduler.wantedFor(
        _state(index: 1, shuffle: true),
        shuffleOrder: [0, 0, 1],
      );
      expect(_ids(wanted), ['b', 'c']);
    });

    test('the end of the queue has no next, unless Repeat All wraps', () {
      expect(_ids(PlaybackAnalysisScheduler.wantedFor(_state(index: 3))), [
        'd',
      ]);
      expect(
        _ids(
          PlaybackAnalysisScheduler.wantedFor(
            _state(index: 3, repeat: PlaybackRepeatMode.all),
          ),
        ),
        ['d', 'a'],
      );
    });

    test('tracks without a file or blocked are left out; one request per '
        'recording', () {
      final tracks = [
        _track('a'),
        _track('a'),
        _track('x', path: ''),
        _track('y', blocked: true),
      ];
      expect(
        _ids(PlaybackAnalysisScheduler.wantedFor(_state(tracks: tracks))),
        ['a'],
      );
      expect(
        PlaybackAnalysisScheduler.wantedFor(_state(tracks: tracks, index: 1)),
        hasLength(1),
      );
      expect(
        PlaybackAnalysisScheduler.wantedFor(_state(tracks: tracks, index: 2)),
        isEmpty,
      );
    });

    test('nothing without a current track', () {
      expect(
        PlaybackAnalysisScheduler.wantedFor(const PlaybackState()),
        isEmpty,
      );
    });
  });

  group('scheduling', () {
    late StreamController<PlaybackState> states;
    late _FakeService service;
    late PlaybackAnalysisScheduler scheduler;
    const settle = Duration(milliseconds: 20);

    PlaybackAnalysisScheduler start(
      PlaybackState initial, {
      Duration busyRetry = const Duration(seconds: 30),
    }) => scheduler = PlaybackAnalysisScheduler(
      states: states.stream,
      initialState: initial,
      service: service,
      settleDelay: settle,
      busyRetryDelay: busyRetry,
    );

    Future<void> wait([Duration extra = Duration.zero]) =>
        Future<void>.delayed(settle * 3 + extra);

    setUp(() {
      states = StreamController.broadcast(sync: true);
      service = _FakeService();
    });

    tearDown(() async {
      await scheduler.dispose();
      await states.close();
    });

    test('while playing, analyses the current then the next recording, '
        'after the queue settles', () async {
      start(_state());
      expect(service.analysed, isEmpty, reason: 'not before it settles');
      await wait();
      expect(service.analysed, ['a', 'b']);
      expect(service.outdatedRemovals, 1);
    });

    test('a paused or stopped queue starts nothing', () async {
      start(_state(status: PlaybackStatus.paused));
      states.add(_state(status: PlaybackStatus.ready, index: 2));
      await wait();
      expect(service.analysed, isEmpty);
      expect(service.kept, isEmpty);
    });

    test('quick skips analyse only where playback settles', () async {
      start(_state());
      states
        ..add(_state(index: 1))
        ..add(_state(index: 2));
      await wait();
      expect(service.analysed, ['c', 'd']);
    });

    test(
      'a new current or next recording cancels work for any other',
      () async {
        start(_state());
        await wait();
        states.add(_state(index: 2));
        expect(service.kept.last, ['c', 'd']);
      },
    );

    test('position updates change nothing', () async {
      start(_state());
      await wait();
      final before = service.kept.length;
      states.add(_state().copyWith(position: const Duration(seconds: 12)));
      await wait();
      expect(service.kept, hasLength(before));
      expect(service.analysed, ['a', 'b']);
    });

    test('settled recordings are not asked about again', () async {
      service.answer = (r) => TrackAnalysisResult.measured(
        r,
        _completeEntry,
        source: TrackAnalysisSource.cache,
      );
      start(_state());
      await wait();
      states.add(_state(index: 1));
      await wait();
      states.add(_state());
      await wait();
      expect(service.analysed, ['a', 'b', 'c']);
    });

    test('cancelled work is asked for again when wanted again', () async {
      service.answer = _cancelled;
      start(_state());
      await wait();
      states.add(_state(index: 2));
      await wait();
      states.add(_state());
      await wait();
      expect(service.analysed, ['a', 'b', 'c', 'd', 'a', 'b']);
    });

    test('a busy decoder is tried again once while still wanted', () async {
      service.answer = (r) => TrackAnalysisResult.unavailable(
        r,
        TrackAnalysisUnavailableReason.decoderBusy,
      );
      start(_state(index: 3), busyRetry: const Duration(milliseconds: 30));
      await wait(const Duration(milliseconds: 60));
      expect(service.analysed.length, greaterThanOrEqualTo(2));
      expect(service.analysed.toSet(), {'d'});
    });

    test('dispose stops listening and disposes the service', () async {
      start(_state());
      await scheduler.dispose();
      states.add(_state(index: 2));
      await wait();
      expect(service.analysed, isEmpty);
      expect(service.disposed, isTrue);
    });
  });
}
