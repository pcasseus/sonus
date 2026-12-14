// App Update 1.7 Audio Lab, F1-2: PlaybackScope runs track analysis only
// when given a factory, follows the playing queue, and stops with the scope.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_service.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/presentation/scopes/playback_scope.dart';

class _Engine implements PlaybackEngine {
  final StreamController<PlaybackState> _states = StreamController.broadcast(
    sync: true,
  );
  PlaybackState state = const PlaybackState();

  @override
  PlaybackState get currentState => state;

  @override
  Stream<PlaybackState> get states => _states.stream;

  void emit(PlaybackState value) => _states.add(state = value);

  @override
  Future<void> dispose() => _states.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Service implements TrackAnalysisService {
  final List<String> analysed = [];
  bool disposed = false;

  @override
  Future<TrackAnalysisResult> analyse(
    TrackAnalysisRequest request, {
    bool retry = false,
  }) async {
    analysed.add(request.songId);
    return TrackAnalysisResult.cancelled(request);
  }

  @override
  Future<void> cancelAllExcept(Iterable<TrackAnalysisRequest> keep) async {}

  @override
  Future<int> removeOutdatedResults() async => 0;

  @override
  Future<void> dispose() async => disposed = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PlaybackTrack _track(String id) => PlaybackTrack(
  songId: id,
  title: id,
  artistId: 'artist',
  artistName: 'Artist',
  albumId: 'album',
  albumTitle: 'Album',
  filePath: '/music/$id.mp3',
  duration: const Duration(minutes: 3),
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase database;
  late _Engine engine;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    engine = _Engine();
  });

  tearDown(() => database.close());

  Widget scope({TrackAnalysisService? service, List<AppDatabase>? given}) =>
      Provider<AppDatabase>.value(
        value: database,
        child: PlaybackScope(
          engineFactory: () => engine,
          trackAnalysis: service == null
              ? null
              : (db) {
                  given?.add(db);
                  return service;
                },
          child: const SizedBox(),
        ),
      );

  testWidgets('analyses the playing queue on the scope database, and stops '
      'with the scope', (tester) async {
    final service = _Service();
    final given = <AppDatabase>[];
    await tester.pumpWidget(scope(service: service, given: given));
    expect(given, [database]);

    engine.emit(
      PlaybackState(
        queue: PlaybackQueue(
          tracks: [_track('a'), _track('b')],
          currentIndex: 0,
        ),
        status: PlaybackStatus.playing,
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 4)),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(service.analysed, ['a', 'b']);

    await tester.pumpWidget(const SizedBox());
    expect(service.disposed, isTrue);
  });

  testWidgets('without a factory nothing is analysed', (tester) async {
    await tester.pumpWidget(scope());
    engine.emit(
      PlaybackState(
        queue: PlaybackQueue(tracks: [_track('a')], currentIndex: 0),
        status: PlaybackStatus.playing,
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpWidget(const SizedBox());
  });
}
