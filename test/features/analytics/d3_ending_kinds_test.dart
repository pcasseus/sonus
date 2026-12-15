// Sonus 1.7 D3: ending kinds, Audio Edits (R-8, T26) and the effective
// end (R-7, T27's 2 s rule), driven by playback states directly so each
// rule is isolated from any engine. Fictional songs only.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/analytics/application/controllers/playback_analytics_controller.dart';
import 'package:sonus_next/features/analytics/application/services/listening_session_tracker.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_listening_segment_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/playback_session_dao.dart';
import 'package:sonus_next/features/analytics/data/daos/qualified_play_dao.dart';
import 'package:sonus_next/features/analytics/data/repositories/listening_session_mutation_transaction_runner.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_ending_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/domain/models/playback_queue.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/models/playback_state.dart';
import 'package:sonus_next/features/player/domain/models/playback_track.dart';
import 'package:sonus_next/features/player/domain/models/playback_transition_cause.dart';
import 'package:sonus_next/features/player/domain/services/playback_engine.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

PlaybackTrack _track(String id) => PlaybackTrack(
  songId: id,
  title: 'Song $id',
  artistId: 'artist',
  artistName: 'Artist',
  albumId: 'album',
  albumTitle: 'Album',
  albumEditionId: 'edition',
  albumEditionTitle: 'Album',
  duration: const Duration(minutes: 3),
  filePath: '/music/$id.mp3',
);

class _StateEngine implements PlaybackEngine {
  final _states = StreamController<PlaybackState>.broadcast(sync: true);
  PlaybackState _state = const PlaybackState();

  void emit(PlaybackState state) {
    _state = state;
    _states.add(state);
  }

  @override
  PlaybackState get currentState => _state;
  @override
  Stream<PlaybackState> get states => _states.stream;
  @override
  Future<void> loadQueue(
    List<PlaybackTrack> tracks, {
    int startIndex = 0,
    bool autoPlay = false,
  }) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration position) async {}
  @override
  Future<void> skipNext() async {}
  @override
  Future<void> skipPrevious() async {}
  @override
  Future<void> skipToIndex(int index) async {}
  @override
  Future<void> insertTrack(PlaybackTrack track, {required int index}) async {}
  @override
  Future<void> appendTrack(PlaybackTrack track) async {}
  @override
  Future<void> removeTrackAt(int index) async {}
  @override
  Future<void> moveTrack({
    required int oldIndex,
    required int newIndex,
  }) async {}
  @override
  Future<void> setShuffleEnabled(bool enabled) async {}
  @override
  Future<void> setRepeatMode(PlaybackRepeatMode mode) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async => _states.close();
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late AppDatabase database;
  late Database db;
  late _StateEngine engine;
  late PlaybackAnalyticsController controller;
  late DateTime now;

  final queue = PlaybackQueue(
    tracks: [_track('a'), _track('b')],
    currentIndex: 0,
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sonus_d3_kinds_');
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: p.join(dir.path, 'kinds.db'),
    );
    db = await database.database;
    now = DateTime.utc(2026, 12, 15, 12);
    engine = _StateEngine();
    var sessions = 0;
    controller = PlaybackAnalyticsController(
      playbackCoordinator: PlaybackCoordinator(engine: engine),
      tracker: ListeningSessionTracker(
        playbackSessions: SqlitePlaybackSessionRepository(
          PlaybackSessionDao(db),
        ),
        listeningSegments: SqlitePlaybackListeningSegmentRepository(
          PlaybackListeningSegmentDao(db),
        ),
        qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
        mutationRunner: ListeningSessionMutationTransactionRunner(
          appDatabase: database,
        ),
        now: () => now,
        playbackSessionIdGenerator: () => 'session_${++sessions}',
      ),
      now: () => now,
      endings: SqlitePlaybackSessionEndingRepository(db),
    );
  });

  tearDown(() async {
    await controller.dispose();
    await engine.dispose();
    await database.close();
    await dir.delete(recursive: true);
  });

  Future<void> emit(PlaybackState state) async {
    engine.emit(state);
    await controller.settled;
  }

  PlaybackState at(
    int seconds, {
    int index = 0,
    PlaybackStatus status = PlaybackStatus.playing,
    PlaybackWindow? window,
    String? edit,
    bool accounting = true,
    PlaybackTransitionCause? cause,
  }) => PlaybackState(
    queue: queue.moveTo(index),
    status: status,
    position: Duration(seconds: seconds),
    duration: const Duration(minutes: 3),
    transitionCause: cause,
    window: window,
    audioEditId: edit,
    transitionAccounting: accounting,
  );

  Future<List<Map<String, Object?>>> sessions() =>
      db.query(DatabaseTables.playbackSessions, orderBy: 'started_at, id');

  Future<String?> kindOf(String sessionId) async {
    final rows = await db.query(
      DatabaseTables.playbackSessionEndings,
      where: 'playback_session_id = ?',
      whereArgs: [sessionId],
    );
    return rows.isEmpty ? null : rows.single['ending_kind'] as String?;
  }

  Future<int> plays() async =>
      (await db.query(DatabaseTables.qualifiedPlays)).length;

  test(
    'T26: an Audio Edit of 20 s of a 3-minute song reaches its end: '
    'completed, editEnd, not qualified (threshold of the original)',
    () async {
      final edit = PlaybackWindow(
        start: const Duration(seconds: 60),
        end: const Duration(seconds: 80),
      );
      await emit(at(60, window: edit, edit: 'edit_1'));
      for (var s = 61; s <= 80; s++) {
        now = now.add(const Duration(seconds: 1));
        await emit(at(s, window: edit, edit: 'edit_1'));
      }
      await emit(
        at(80, window: edit, edit: 'edit_1', status: PlaybackStatus.completed),
      );

      final session = (await sessions()).single;
      expect(session['end_reason'], 'completed');
      expect(session['listened_duration_ms'], 20000);
      expect(session['track_duration_ms'], 180000);
      expect(await plays(), 0, reason: '20 s < 30 s of a 3-minute recording');
      expect(await kindOf('session_1'), 'editEnd');
      final row = (await db.query(
        DatabaseTables.playbackSessionEndings,
      )).single;
      expect(row['audio_edit_id'], 'edit_1');
    },
  );

  test('T27: the 2 s near-end rule uses the effective end', () async {
    final window = PlaybackWindow(
      start: Duration.zero,
      end: const Duration(seconds: 170),
      reason: PlaybackWindowReason.trimmed,
    );
    await emit(at(160, window: window));
    now = now.add(const Duration(seconds: 9));
    await emit(at(169, window: window));
    // The entry changes with no cause: 1 s before the effective end.
    await emit(at(0, index: 1));
    final first = (await sessions()).first;
    expect(first['end_reason'], 'completed');
    expect(await kindOf(first['id']! as String), 'naturalCompletion');
  });

  test('R-12: without a window the same change is a skip, as today; with '
      'accounting off nothing is recorded', () async {
    await emit(at(160, accounting: false));
    now = now.add(const Duration(seconds: 9));
    await emit(at(169, accounting: false));
    await emit(at(0, index: 1, accounting: false));
    final first = (await sessions()).first;
    expect(first['end_reason'], 'skipped');
    expect(await db.query(DatabaseTables.playbackSessionEndings), isEmpty);
  });

  test('each legacy end reason has its ending kind', () async {
    await emit(at(10));
    now = now.add(const Duration(seconds: 5));
    await emit(at(15, status: PlaybackStatus.failed));
    expect(await kindOf('session_1'), 'failed');

    await emit(at(0, index: 1, cause: PlaybackTransitionCause.skipToIndex));
    await emit(at(1, index: 1));
    now = now.add(const Duration(seconds: 5));
    await emit(at(6, index: 1, status: PlaybackStatus.idle));
    expect(await kindOf('session_2'), 'stopped');

    await emit(at(0, index: 1, cause: PlaybackTransitionCause.skipToIndex));
    await emit(at(1, index: 1));
    now = now.add(const Duration(seconds: 5));
    await emit(at(0, index: 0, cause: PlaybackTransitionCause.skipPrevious));
    expect(await kindOf('session_3'), 'userSkip');

    await emit(at(1));
    now = now.add(const Duration(seconds: 5));
    await emit(at(0, index: 1, cause: PlaybackTransitionCause.automatic));
    expect(
      await kindOf('session_4'),
      'naturalCompletion',
      reason: 'an automatic advance without a handoff is a completion',
    );
  });

  group('T23-T24 (R-9): non-counting playback writes nothing', () {
    Iterable<File> dartFiles(String root) => Directory(root)
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));

    test('T23: Audio Lab and analysis never reach the coordinator or '
        'listening accounting (previews and comparisons are not plays)', () {
      for (final file in [
        ...dartFiles('lib/features/audio_lab'),
        ...dartFiles('lib/core/audio'),
        ...dartFiles('lib/features/player/application/services/track_analysis'),
      ]) {
        // Imports only: comments may name the coordinator to say why it
        // is not used.
        final imports = file.readAsLinesSync().where(
          (line) => line.trimLeft().startsWith('import '),
        );
        for (final line in imports) {
          for (final word in [
            'playback_coordinator',
            'features/analytics/',
            '/analytics/',
          ]) {
            expect(line, isNot(contains(word)), reason: '${file.path}: $line');
          }
        }
      }
    });

    test('T24: only the analytics scope builds listening accounting, so '
        'nothing else (previews, scans, analysis, tests of a song) can '
        'write a session, a play or an ending record', () {
      const allowed = {
        'analytics_scope.dart',
        'playback_analytics_controller.dart',
        'listening_session_tracker.dart',
        'sqlite_playback_session_ending_repository.dart',
      };
      for (final file in dartFiles('lib')) {
        final name = file.uri.pathSegments.last;
        if (allowed.contains(name)) continue;
        final source = file.readAsStringSync();
        for (final word in [
          'PlaybackAnalyticsController(',
          'ListeningSessionTracker(',
          'SqlitePlaybackSessionEndingRepository(',
        ]) {
          expect(source, isNot(contains(word)), reason: '${file.path}: $word');
        }
      }
    });
  });
}
