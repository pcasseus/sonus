// Sonus 1.7 D3: the listening-accounting test matrix (decision document
// §1.7, T4 revised by §7.1), over the real stack: a disposable database,
// the repositories, tracker and analytics controller, the playback engine
// and the native mix player on a simulated deck that models overlapping
// transitions. Fictional songs only.
//
// Every case asserts what the decision lists: the sessions written, their
// end_reason and ending kind, credited time, whether a stream qualified,
// the skip count and the listening total.

import 'dart:io';
import 'dart:math';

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
import 'package:sonus_next/features/analytics/data/mappers/playback_session_row_mapper.dart';
import 'package:sonus_next/features/analytics/data/repositories/listening_session_mutation_transaction_runner.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_listening_segment_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_ending_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_playback_session_repository.dart';
import 'package:sonus_next/features/analytics/data/repositories/sqlite_qualified_play_repository.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/player/application/controllers/playback_coordinator.dart';
import 'package:sonus_next/features/player/application/controllers/playback_restoration_controller.dart';
import 'package:sonus_next/features/player/data/engines/just_audio_playback_engine.dart';
import 'package:sonus_next/features/player/data/engines/native_mix/native_mix_audio_player.dart';
import 'package:sonus_next/features/player/data/services/playback_session_store.dart';
import 'package:sonus_next/features/player/domain/models/playback_repeat_mode.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/playback_transition_settings.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import '../player/data/engines/native_mix/simulated_mix_deck_platform.dart';
import '../player/data/engines/simulated_just_audio_player.dart';

LibraryTrack _song(String id, {int seconds = 180}) => LibraryTrack(
  songId: id,
  title: 'Song $id',
  artistId: 'artist',
  artistName: 'Artist',
  albumId: 'album',
  albumTitle: 'Album',
  albumEditionId: 'edition',
  albumEditionTitle: 'Album',
  albumEditionType: AlbumEditionType.standard,
  trackNumber: 1,
  durationSeconds: seconds,
  isSingle: false,
  featuredArtists: const [],
  dateAdded: DateTime.utc(2026, 9, 11),
  isAvailable: true,
  filePath: '/music/$id.mp3',
);

Duration _s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

/// "Blend 8 s": an 8 s overlap at the end of a 3-minute song, C at 4 s.
TransitionPlan _blend({
  TransitionOrigin origin = TransitionOrigin.fusion,
  num fadeStart = 172,
  num overlap = 8,
  num c = 4,
  num entry = 0,
  Duration dropped = Duration.zero,
}) => TransitionPlan(
  kind: TransitionKind.blend,
  origin: origin,
  outgoingFadeStart: _s(fadeStart),
  outgoingExit: _s(fadeStart + overlap),
  incomingEntry: _s(entry),
  crossoverOffset: _s(c),
  droppedContent: dropped,
);

const _fusion = PlaybackTransitionSettings(fusionEnabled: true);

/// A planner standing in for the real ones (built separately): it answers
/// from tables the test fills in, and records what it was asked.
class _Planner implements PlaybackTransitionPlanner {
  final plans = <String, TransitionPlan>{};
  final windows = <String, PlaybackWindow>{};
  final asked = <String>[];

  void plan(String from, String to, TransitionPlan plan) =>
      plans['$from>$to'] = plan;

  @override
  Future<PlaybackWindow> windowFor(
    TransitionSong song,
    PlaybackTransitionSettings settings,
  ) async => windows[song.songId] ?? const PlaybackWindow.full();

  @override
  Future<TransitionPlan?> planFor({
    required TransitionSong outgoing,
    required PlaybackWindow outgoingWindow,
    required TransitionSong incoming,
    required PlaybackWindow incomingWindow,
    required PlaybackTransitionSettings settings,
  }) async {
    asked.add('${outgoing.songId}>${incoming.songId}');
    return plans['${outgoing.songId}>${incoming.songId}'];
  }
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late AppDatabase database;
  late Database db;
  late SimulatedMixDeckPlatform deck;
  late NativeMixAudioPlayer player;
  late JustAudioPlaybackEngine engine;
  late PlaybackCoordinator coordinator;
  late PlaybackAnalyticsController controller;
  late _Planner planner;
  late DateTime now;
  late Duration playingWall;
  var controllerDisposed = false;
  final errors = <Object>[];
  // Ids stay unique across stacks built on one database (T15).
  var sessionsMade = 0;
  var playsMade = 0;
  var segmentsMade = 0;

  Future<void> buildStack({bool nativeMix = true}) async {
    planner = _Planner();
    if (nativeMix) {
      deck = SimulatedMixDeckPlatform();
      player = NativeMixAudioPlayer(platform: deck);
      player.attachTransitionPlanner(planner);
      engine = JustAudioPlaybackEngine(
        audioPlayer: player,
        configureAudioSession: () async {},
      );
    } else {
      engine = JustAudioPlaybackEngine(
        audioPlayer: SimulatedJustAudioPlayer(),
        configureAudioSession: () async {},
      );
    }
    coordinator = PlaybackCoordinator(engine: engine);

    final tracker = ListeningSessionTracker(
      playbackSessions: SqlitePlaybackSessionRepository(PlaybackSessionDao(db)),
      listeningSegments: SqlitePlaybackListeningSegmentRepository(
        PlaybackListeningSegmentDao(db),
      ),
      qualifiedPlays: SqliteQualifiedPlayRepository(QualifiedPlayDao(db)),
      mutationRunner: ListeningSessionMutationTransactionRunner(
        appDatabase: database,
      ),
      now: () => now,
      playbackSessionIdGenerator: () => 'session_${++sessionsMade}',
      listeningSegmentIdGenerator: () => 'segment_${++segmentsMade}',
      qualifiedPlayIdGenerator: () => 'play_${++playsMade}',
    );
    controller = PlaybackAnalyticsController(
      playbackCoordinator: coordinator,
      tracker: tracker,
      now: () => now,
      onError: (error, _) => errors.add(error),
      endings: SqlitePlaybackSessionEndingRepository(db),
    );
    controllerDisposed = false;
  }

  setUp(() async {
    errors.clear();
    sessionsMade = 0;
    playsMade = 0;
    segmentsMade = 0;
    dir = await Directory.systemTemp.createTemp('sonus_d3_');
    database = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: p.join(dir.path, 'd3.db'),
    );
    db = await database.database;
    now = DateTime.utc(2026, 12, 15, 12);
    playingWall = Duration.zero;
    await buildStack();
  });

  tearDown(() async {
    if (!controllerDisposed) await controller.dispose();
    await engine.dispose();
    await database.close();
    await dir.delete(recursive: true);
  });

  Future<void> settle() async {
    await pumpEventQueue();
    await controller.settled;
    await pumpEventQueue();
    await controller.settled;
  }

  bool playing() => engine.currentState.isPlaying;

  /// [seconds] of playback go by in steps of [step] seconds: the clock and
  /// the current item's position move together (only while playing).
  Future<void> listen(num seconds, {num step = 1}) async {
    var done = 0.0;
    while (done < seconds - 1e-9) {
      final d = min(step.toDouble(), seconds - done);
      final position = engine.currentState.position;
      now = now.add(_s(d));
      if (playing()) {
        playingWall += _s(d);
        deck.advanceTo(position + _s(d));
      }
      done += d;
      await settle();
    }
  }

  /// Wall-clock time passes with nothing playing.
  Future<void> wait(num seconds) async {
    now = now.add(_s(seconds));
    await settle();
  }

  Future<void> start(List<LibraryTrack> songs, {bool fusion = true}) async {
    if (fusion) await player.setTransitionSettings(_fusion);
    await coordinator.playTracks(songs);
    await settle();
  }

  /// A plays from 0 to the plan's fade start, the overlap starts, and
  /// [intoOverlap] seconds of it play.
  Future<void> playIntoOverlap(num fadeStart, {num intoOverlap = 0}) async {
    await listen(fadeStart, step: 4);
    deck.startOverlap();
    await settle();
    if (intoOverlap > 0) await listen(intoOverlap);
  }

  Future<List<Map<String, Object?>>> sessions([String? songId]) => db.query(
    DatabaseTables.playbackSessions,
    where: songId == null ? null : 'song_id = ?',
    whereArgs: songId == null ? null : [songId],
    orderBy: 'started_at, id',
  );

  Future<Map<String, Object?>?> ending(String sessionId) async {
    final rows = await db.query(
      DatabaseTables.playbackSessionEndings,
      where: 'playback_session_id = ?',
      whereArgs: [sessionId],
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<int> endingCount() async =>
      (await db.query(DatabaseTables.playbackSessionEndings)).length;

  Future<bool> qualified(String sessionId) async => (await db.query(
    DatabaseTables.qualifiedPlays,
    where: 'playback_session_id = ?',
    whereArgs: [sessionId],
  )).isNotEmpty;

  Future<int> skipCount() async => (await db.query(
    DatabaseTables.playbackSessions,
    where: "end_reason = 'skipped'",
  )).length;

  Future<Duration> listeningTotal() async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(listened_duration_ms), 0) AS total '
      'FROM ${DatabaseTables.playbackSessions}',
    );
    return Duration(milliseconds: rows.single['total']! as int);
  }

  Duration credited(Map<String, Object?> session) =>
      Duration(milliseconds: session['listened_duration_ms']! as int);

  Future<void> finish() async {
    await coordinator.pause();
    await settle();
  }

  group('T1 / R-12: Fusion and crossfade off', () {
    Future<Map<String, List<Map<String, Object?>>>> rows() async => {
      for (final table in [
        DatabaseTables.playbackSessions,
        DatabaseTables.playbackListeningSegments,
        DatabaseTables.qualifiedPlays,
      ])
        table: await db.query(table, orderBy: 'id'),
    };

    test('equivalence: identical rows to the default engine, no endings, '
        'no plans', () async {
      Future<Map<String, List<Map<String, Object?>>>> run(
        Future<void> Function(Duration to) advance,
        Future<void> Function() finishCurrent,
      ) async {
        await coordinator.playTracks([_song('a'), _song('b'), _song('c')]);
        await settle();
        for (var s = 5; s <= 180; s += 5) {
          now = now.add(_s(5));
          await advance(_s(s));
          await settle();
        }
        await finishCurrent(); // A ends; B follows gaplessly
        await settle();
        for (var s = 5; s <= 40; s += 5) {
          now = now.add(_s(5));
          await advance(_s(s));
          await settle();
        }
        await coordinator.skipNext();
        await settle();
        for (var s = 1; s <= 10; s++) {
          now = now.add(_s(1));
          await advance(_s(s));
          await settle();
        }
        await finish();
        return rows();
      }

      final native = await run(
        (to) async => deck.advanceTo(to),
        () async => deck.finishCurrent(),
      );
      expect(await endingCount(), 0, reason: 'nothing new is recorded');
      expect(deck.calls.where((c) => c.contains('plan')), isEmpty);
      expect(planner.asked, isEmpty, reason: 'no planner is consulted');

      await controller.dispose();
      controllerDisposed = true;
      await engine.dispose();
      await database.close();
      await File(p.join(dir.path, 'd3.db')).delete();
      database = AppDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: p.join(dir.path, 'd3.db'),
      );
      db = await database.database;
      now = DateTime.utc(2026, 12, 15, 12);
      final classicPlayer = SimulatedJustAudioPlayer();
      planner = _Planner();
      engine = JustAudioPlaybackEngine(
        audioPlayer: classicPlayer,
        configureAudioSession: () async {},
      );
      coordinator = PlaybackCoordinator(engine: engine);
      sessionsMade = 0;
      playsMade = 0;
      segmentsMade = 0;
      controller = PlaybackAnalyticsController(
        playbackCoordinator: coordinator,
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
          playbackSessionIdGenerator: () => 'session_${++sessionsMade}',
          listeningSegmentIdGenerator: () => 'segment_${++segmentsMade}',
          qualifiedPlayIdGenerator: () => 'play_${++playsMade}',
        ),
        now: () => now,
        onError: (error, _) => errors.add(error),
      );
      controllerDisposed = false;

      final classic = await run(
        (to) async => classicPlayer.advanceTo(to),
        () async => classicPlayer.seek(
          Duration.zero,
          index: engine.currentState.queue.currentIndex + 1,
        ),
      );
      expect(native, classic);
      expect(errors, isEmpty);
    });
  });

  group('T2-T3: an automatic handoff', () {
    test('T2: A played 3:00 then handed off: completed/fusionHandoff, '
        'credited to C, qualified; B from C', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b'), _song('c')]);
      expect(deck.plan, _blend(), reason: 'the plan travels with next');
      await playIntoOverlap(172, intoOverlap: 4);
      final c = now;
      deck.crossover();
      await settle();
      await listen(20);
      await coordinator.stop();
      await settle();

      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'completed');
      expect(credited(a), _s(176));
      expect(await qualified(a['id']! as String), isTrue);
      final aEnding = (await ending(a['id']! as String))!;
      expect(aEnding['ending_kind'], 'fusionHandoff');
      expect(aEnding['transition_kind'], 'blend');
      expect(aEnding['credited_ms'], 176000);
      expect(aEnding['outgoing_audible_after_credit_ms'], 4000);
      expect(aEnding['audible_ms'], 180000);
      expect(aEnding['crossover_at'], c.toIso8601String());
      expect(aEnding['dropped_content_ms'], 0);

      final b = (await sessions('b')).single;
      expect(DateTime.parse(b['started_at']! as String), c);
      expect(credited(b), _s(20));
      expect((await ending(b['id']! as String))!['ending_kind'], 'stopped');
      expect(await skipCount(), 0, reason: 'a handoff is never a skip');
      expect(await listeningTotal(), _s(196));
      expect(errors, isEmpty);
    });

    test('T3: B skipped 10 s after C: skipped, 10 s, not qualified, one '
        'skip; A unchanged', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b'), _song('c')]);
      await playIntoOverlap(172, intoOverlap: 4);
      deck.crossover();
      await settle();
      final aBefore = (await sessions('a')).single;
      await listen(10);
      await coordinator.skipNext();
      await settle();
      await listen(5);
      await finish();

      final b = (await sessions('b')).single;
      expect(b['end_reason'], 'skipped');
      expect(credited(b), _s(10));
      expect(await qualified(b['id']! as String), isFalse);
      expect((await ending(b['id']! as String))!['ending_kind'], 'userSkip');
      expect(await skipCount(), 1);
      expect((await sessions('a')).single, aBefore);
      // C starts once it is heard to progress (BUG-11): 4 of the 5 s.
      expect(await listeningTotal(), _s(176 + 10 + 4));
    });
  });

  group('T4-T9: commands during a transition', () {
    test('T4 (revised §7.1): Next before C skips A; B is primary at once; '
        'one skip; A qualified on its credited time', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b'), _song('c')]);
      await playIntoOverlap(172, intoOverlap: 2);
      final next = now;
      await coordinator.skipNext();
      await settle();
      expect(deck.calls, contains('promote'));
      expect(engine.currentState.queue.currentTrack?.songId, 'b');
      expect(
        engine.currentState.position,
        _s(2),
        reason: 'B continues at its current position',
      );
      await listen(10);
      await finish();

      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'skipped');
      expect(credited(a), _s(174));
      expect(await qualified(a['id']! as String), isTrue);
      expect((await ending(a['id']! as String))!['ending_kind'], 'userSkip');
      final b = (await sessions('b')).single;
      expect(DateTime.parse(b['started_at']! as String), next);
      expect(credited(b), _s(10));
      expect(await skipCount(), 1);
      expect(await listeningTotal(), _s(184));
    });

    test('regression: Next before C with credited time under the threshold '
        'is an unqualified skip', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await coordinator.seek(_s(160)); // seeking adds nothing
      await settle();
      await listen(12);
      deck.startOverlap();
      await settle();
      await listen(2);
      await coordinator.skipNext();
      await settle();
      await listen(3);
      await finish();

      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'skipped');
      expect(credited(a), _s(14));
      expect(await qualified(a['id']! as String), isFalse);
      expect((await ending(a['id']! as String))!['ending_kind'], 'userSkip');
      expect(await skipCount(), 1);
    });

    test('T5: Next after C skips B; A unchanged', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b'), _song('c')]);
      await playIntoOverlap(172, intoOverlap: 4);
      deck.crossover();
      await settle();
      final aBefore = (await sessions('a')).single;
      await listen(1);
      await coordinator.skipNext();
      await settle();
      await finish();

      expect((await sessions('a')).single, aBefore);
      final b = (await sessions('b')).single;
      expect(b['end_reason'], 'skipped');
      expect(credited(b), _s(1));
      expect(await skipCount(), 1);
    });

    test('T6: Previous before C cancels the transition; no B rows; A '
        'restarts in its session', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 2);
      await coordinator.skipPrevious(); // past 3 s: restart A
      await settle();
      expect(deck.overlapping, isFalse, reason: 'the transition is cancelled');
      expect(engine.currentState.queue.currentTrack?.songId, 'a');
      await listen(5);
      await finish();

      expect(await sessions('b'), isEmpty);
      final a = (await sessions('a')).single;
      expect(credited(a), _s(179));
      expect(await skipCount(), 0);
    });

    test('T7: Previous after C back to A: B skipped; A gets a new '
        'session', () async {
      planner.plan('a', 'b', _blend(fadeStart: 176, overlap: 4, c: 2));
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(176, intoOverlap: 2);
      deck.crossover(); // B at 0:02
      await settle();
      await coordinator.skipPrevious(); // within 3 s: back to A
      await settle();
      await listen(10);
      await finish();

      final a = await sessions('a');
      expect(a, hasLength(2));
      expect(a.first['end_reason'], 'completed');
      expect(
        (await ending(a.first['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
      // A's new session starts once it is heard to progress (BUG-11).
      expect(credited(a.last), _s(9));
      final b = (await sessions('b')).single;
      expect(b['end_reason'], 'skipped');
      expect(await skipCount(), 1);
    });

    test('T8: seek on A before C: no B rows; A continues; the seek adds no '
        'credit', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 2);
      await coordinator.seek(_s(100));
      await settle();
      expect(deck.overlapping, isFalse);
      // The deck dropped the plan with the seek; a plan from the new
      // position is sent again (the next transition still happens).
      expect(deck.plan, _blend());
      expect(deck.next, isNotNull);
      await listen(10);
      await finish();

      expect(await sessions('b'), isEmpty);
      final a = (await sessions('a')).single;
      expect(credited(a), _s(184));
      expect(a['final_position_ms'], 110000);
      expect(await listeningTotal(), playingWall);
    });

    test('T9: seek on B after C: A already ended at C; B continues', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 4);
      deck.crossover();
      await settle();
      final aBefore = (await sessions('a')).single;
      await listen(3);
      await coordinator.seek(_s(90));
      await settle();
      await listen(5);
      await finish();

      expect((await sessions('a')).single, aBefore);
      final b = (await sessions('b')).single;
      expect(credited(b), _s(8));
      expect(b['final_position_ms'], 95000);
    });
  });

  group('T10-T14: interrupted transitions', () {
    test('T10: pause 60 s during the overlap: no credit while paused; the '
        'transition resumes; sums equal playing time', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 2);
      await coordinator.pause();
      await settle();
      expect(deck.playing, isFalse, reason: 'both decks are frozen');
      await wait(60);
      await coordinator.play();
      await settle();
      expect(deck.overlapping, isTrue, reason: 'it continues where it froze');
      await listen(2);
      deck.crossover();
      await settle();
      await listen(5);
      await finish();

      final a = (await sessions('a')).single;
      expect(credited(a), _s(176));
      expect(a['end_reason'], 'completed');
      expect(
        (await ending(a['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
      expect(await listeningTotal(), playingWall);
    });

    test('T11: transient focus loss during the overlap: as T10', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 2);
      deck.interrupt('focusLossTransient');
      await settle();
      expect(playing(), isFalse);
      await wait(60);
      deck.resumable();
      await settle();
      expect(playing(), isTrue);
      await listen(2);
      deck.crossover();
      await settle();
      await listen(5);
      await finish();

      final a = (await sessions('a')).single;
      expect(credited(a), _s(176));
      expect(
        (await ending(a['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
      expect(credited((await sessions('b')).single), _s(5));
      expect(await listeningTotal(), playingWall);
    });

    test('T12: ducking during the overlap is still playing and credited '
        '(the engine ducks natively; Dart sees no pause)', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 4);
      expect(playing(), isTrue);
      deck.crossover();
      await settle();
      await finish();
      expect(credited((await sessions('a')).single), _s(176));
    });

    test(
      'T13 (regression): incoming decode failure: no B rows from the '
      'failed deck; A plays to its end, completed; B follows gaplessly',
      () async {
        planner.plan('a', 'b', _blend());
        await start([_song('a'), _song('b')]);
        await playIntoOverlap(172, intoOverlap: 2);
        deck.failIncoming();
        await settle();
        expect(await sessions('b'), isEmpty);
        await listen(6);
        deck.finishCurrent(); // gapless fallback
        await settle();
        await listen(10);
        await finish();

        final a = (await sessions('a')).single;
        expect(a['end_reason'], 'completed');
        expect(credited(a), _s(180));
        expect(
          (await ending(a['id']! as String))!['ending_kind'],
          'naturalCompletion',
        );
        final b = (await sessions('b')).single;
        // B starts once it is heard to progress (BUG-11), as today.
        expect(credited(b), _s(9));
        expect(await skipCount(), 0);
        expect(
          planner.asked.where((pair) => pair == 'a>b'),
          hasLength(1),
          reason: 'a failed transition is not planned again',
        );
      },
    );

    test('regression: an overlap the engine could not start in time (or '
        'refused) plays gaplessly with today\'s rows and is not planned '
        'again', () async {
      for (final reason in ['notReady', 'late', 'rejected']) {
        planner.asked.clear();
        planner.plan('a', 'b', _blend());
        await start([_song('a'), _song('b')]);
        await listen(170, step: 5);
        deck.failIncoming(reason: reason);
        await settle();
        expect(deck.plan, isNull, reason: reason);
        // Anything that would plan again (here a settings change) leaves
        // that pair gapless: the engine already let it follow.
        await player.setTransitionSettings(_fusion.copyWith(skipSilence: true));
        await settle();
        expect(deck.plan, isNull, reason: reason);
        await player.setTransitionSettings(_fusion);
        await settle();
        await listen(10);
        deck.finishCurrent();
        await settle();
        await listen(10);
        await coordinator.stop();
        await settle();
        expect(
          planner.asked.where((pair) => pair == 'a>b'),
          hasLength(1),
          reason: reason,
        );
        final a = (await sessions('a')).last;
        expect(a['end_reason'], 'completed', reason: reason);
        expect(
          (await ending(a['id']! as String))!['ending_kind'],
          'naturalCompletion',
          reason: reason,
        );
      }
      expect(await skipCount(), 0);
    });

    test('T14 (regression): app killed during the overlap: A interrupted; '
        'no incoming rows; only the primary is restorable', () async {
      final saved = <String, String>{};
      final store = PlaybackSessionStore.forTesting(
        getString: (key) async => saved[key],
        setString: (key, value) async => saved[key] = value,
        remove: (key) async => saved.remove(key),
      );
      final restoration = PlaybackRestorationController(
        store: store,
        coordinator: coordinator,
      );
      await restoration.restore(() async => const <LibraryTrack>[]);
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await playIntoOverlap(172, intoOverlap: 3);
      await restoration.saveNow();
      await controller.dispose(); // the process goes away mid-overlap
      controllerDisposed = true;

      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'interrupted');
      expect(credited(a), _s(175));
      expect((await ending(a['id']! as String))!['ending_kind'], 'interrupted');
      expect(await sessions('b'), isEmpty);
      final snapshot = (await store.load())!;
      expect(snapshot.songIds[snapshot.currentIndex], 'a');
      expect(snapshot.position, _s(175));
      restoration.dispose();
    });
  });

  group('T15: the credited-time invariant', () {
    test('over random plans and commands, the credited sum never exceeds '
        'wall-clock playing time', () async {
      for (var seed = 1; seed <= 12; seed++) {
        final random = Random(seed);
        // A fresh stack per scenario, on the same database.
        if (seed > 1) {
          await controller.dispose();
          await engine.dispose();
          await buildStack();
        }
        final before = await listeningTotal();
        playingWall = Duration.zero;
        final songs = [for (var i = 0; i < 5; i++) _song('s$seed-$i')];
        for (var i = 0; i < 4; i++) {
          final overlap = 2 + random.nextInt(10);
          planner.plan(
            'hostile',
            'x',
            _blend(),
          ); // never asked: proves only adjacent pairs are planned
          planner.plan(
            songs[i].songId,
            songs[i + 1].songId,
            _blend(
              fadeStart: 180 - overlap,
              overlap: overlap,
              c: random.nextInt(overlap + 1),
              entry: random.nextInt(5),
            ),
          );
        }
        await start(songs);
        for (var step = 0; step < 40; step++) {
          final roll = random.nextInt(10);
          if (roll < 4) {
            await listen(1 + random.nextInt(30), step: 3);
          } else if (roll == 4 && deck.plan != null && !deck.overlapping) {
            deck.startOverlap();
            await settle();
          } else if (roll == 5 && deck.overlapping) {
            deck.crossover();
            await settle();
          } else if (roll == 6) {
            await coordinator.pause();
            await settle();
            await wait(random.nextInt(20));
            await coordinator.play();
            await settle();
          } else if (roll == 7) {
            await coordinator.skipNext();
            await settle();
          } else if (roll == 8) {
            await coordinator.seek(_s(random.nextInt(170)));
            await settle();
          } else if (roll == 9 && deck.plan != null) {
            deck.failIncoming();
            await settle();
          }
        }
        await finish();
        final total = await listeningTotal() - before;
        expect(
          total <= playingWall,
          isTrue,
          reason: 'seed $seed: credited $total > playing $playingWall',
        );
        expect(planner.asked, isNot(contains('hostile>x')));
      }
      expect(errors, isEmpty);
    });
  });

  group('T16-T18: what the engine refuses to play', () {
    test('T16: an overlap into a song shorter than 30 s is refused (R-13); '
        'gapless; today\'s rows', () {
      expect(
        TransitionPlanGuard.rejection(
          _blend(overlap: 6, c: 3, fadeStart: 174),
          settings: _fusion,
          outgoingDuration: _s(180),
          incomingDuration: _s(20),
        ),
        'short song overlapped',
      );
    });

    test('T16 integration: a short next song plays gaplessly with today\'s '
        'rows (naturalCompletion)', () async {
      // The planner keeps its contract and plans nothing into it.
      await start([_song('a'), _song('short', seconds: 20)]);
      expect(deck.plan, isNull);
      await listen(180, step: 5);
      deck.finishCurrent();
      await settle();
      await listen(20, step: 5);
      deck.finishCurrent();
      await settle();

      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'completed');
      expect(
        (await ending(a['id']! as String))!['ending_kind'],
        'naturalCompletion',
      );
      final short = (await sessions('short')).single;
      expect(short['end_reason'], 'completed');
      expect(await qualified(short['id']! as String), isTrue);
    });

    test('T17: an overlap above a third of a song is refused', () async {
      expect(
        TransitionPlanGuard.rejection(
          _blend(fadeStart: 60, overlap: 31, c: 10),
          settings: _fusion,
          outgoingDuration: _s(90),
        ),
        'overlap above a third',
      );
      // In the engine: the current song's duration is known (3:00).
      planner.plan('a', 'b', _blend(fadeStart: 110, overlap: 70, c: 30));
      await start([_song('a'), _song('b')]);
      expect(deck.plan, isNull, reason: 'refused; gapless instead');
    });

    test('T18: dropped content above the ceiling is refused; within it, it '
        'is played and recorded', () async {
      // Balanced, 3:00: ceiling min(5 s, 2 %) = 3.6 s.
      planner.plan('a', 'b', _blend(dropped: _s(4)));
      await start([_song('a'), _song('b'), _song('c')]);
      expect(deck.plan, isNull, reason: '4 s > 3.6 s');

      planner.plan('b', 'c', _blend(dropped: _s(3)));
      await listen(180, step: 5);
      deck.finishCurrent();
      await settle();
      expect(deck.plan, _blend(dropped: _s(3)));
      await playIntoOverlap(172, intoOverlap: 4);
      deck.crossover();
      await settle();
      await finish();
      final b = (await sessions('b')).single;
      expect((await ending(b['id']! as String))!['dropped_content_ms'], 3000);
    });
  });

  group('T19-T22: repeat, shuffle, continuity', () {
    test('T19: Repeat One: no self-transition; each pass completed', () async {
      planner.plan('a', 'a', _blend());
      await start([_song('a'), _song('b')]);
      await coordinator.setRepeatMode(PlaybackRepeatMode.one);
      await settle();
      expect(deck.plan, isNull);
      for (var pass = 0; pass < 2; pass++) {
        await listen(180, step: 5);
        deck.finishCurrent(); // the deck repeats the item
        await settle();
      }
      await listen(10);
      await finish();
      final a = await sessions('a');
      expect(a, hasLength(3));
      for (final pass in a.take(2)) {
        expect(pass['end_reason'], 'completed');
        expect(
          (await ending(pass['id']! as String))!['ending_kind'],
          'naturalCompletion',
        );
      }
      expect(planner.asked, isNot(contains('a>a')));
    });

    test(
      'T20: Repeat All wraps last -> first with an ordinary transition',
      () async {
        planner.plan('b', 'a', _blend());
        await start([_song('a'), _song('b')]);
        await coordinator.setRepeatMode(PlaybackRepeatMode.all);
        await coordinator.skipNext();
        await settle();
        expect(deck.plan, _blend());
        await playIntoOverlap(172, intoOverlap: 4);
        deck.crossover();
        await settle();
        await listen(5);
        await finish();
        final b = (await sessions('b')).single;
        expect(
          (await ending(b['id']! as String))!['ending_kind'],
          'fusionHandoff',
        );
        expect(await sessions('a'), hasLength(2));
      },
    );

    test(
      'T21: shuffle plans the next entry in the actual play order',
      () async {
        await start([
          for (final id in ['a', 'b', 'c', 'd', 'e']) _song(id),
        ]);
        await coordinator.setShuffleEnabled(true);
        await settle();
        final current = engine.currentState.queue.currentTrack!.songId;
        final nextIndex = player.adjacentIndex(1)!;
        final next = engine.currentState.queue.trackAt(nextIndex)!.songId;
        expect(planner.asked.last, '$current>$next');
      },
    );

    test('T22: a continuous album in order plays gaplessly; no overlap '
        'fields; today\'s rows', () async {
      // The planner protects the pair: no plan.
      await start([_song('a'), _song('b')]);
      expect(deck.plan, isNull);
      await listen(180, step: 5);
      deck.finishCurrent();
      await settle();
      await listen(30, step: 5);
      await finish();
      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'completed');
      final aEnding = (await ending(a['id']! as String))!;
      expect(aEnding['ending_kind'], 'naturalCompletion');
      expect(aEnding['transition_kind'], isNull);
      expect(aEnding['crossover_at'], isNull);
      expect(aEnding['outgoing_audible_after_credit_ms'], isNull);
      expect(credited(a), _s(180));
    });
  });

  group('T23-T25: non-counting playback writes nothing (R-9)', () {
    test('T25: the next song preloaded on the second deck writes nothing '
        'until C, even if the deck reports its position', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await listen(100, step: 5);
      deck.positionOf(deck.next!.token, _s(12));
      await settle();
      deck.startOverlap();
      await settle();
      await listen(3);
      deck.positionOf(deck.next!.token, _s(3));
      await settle();
      expect(await sessions('b'), isEmpty);
      expect(engine.currentState.queue.currentTrack?.songId, 'a');
    });
  });

  group('T26-T27: Audio Edits and trimmed silence', () {
    test('T27: trimmed trailing silence, then the natural end: '
        'naturalCompletion at the effective end', () async {
      planner.windows['a'] = PlaybackWindow(
        start: _s(1),
        end: _s(170),
        fadeOut: const Duration(milliseconds: 20),
        reason: PlaybackWindowReason.trimmed,
      );
      await player.setTransitionSettings(
        const PlaybackTransitionSettings(skipSilence: true),
      );
      await coordinator.playTracks([_song('a'), _song('b')]);
      await settle();
      expect(
        deck.current!.window,
        planner.windows['a'],
        reason: 'the deck plays the window',
      );
      expect(engine.currentState.window, planner.windows['a']);
      await listen(169, step: 1);
      deck.finishCurrent(); // the deck stops at the effective end
      await settle();
      await listen(5);
      await finish();
      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'completed');
      final aEnding = (await ending(a['id']! as String))!;
      expect(aEnding['ending_kind'], 'naturalCompletion');
      expect(aEnding['effective_end_ms'], 170000);
      expect(aEnding['trimmed_leading_ms'], 1000);
      expect(aEnding['trimmed_trailing_ms'], 10000);
      expect(
        a['track_duration_ms'],
        180000,
        reason: 'the threshold uses the original recording',
      );
    });
  });

  group('T28-T31', () {
    test('T28: a setting changed mid-overlap leaves the plan frozen; the new '
        'setting applies from the next transition', () async {
      planner.plan('a', 'b', _blend());
      planner.plan('b', 'c', _blend());
      await start([_song('a'), _song('b'), _song('c')]);
      await playIntoOverlap(172, intoOverlap: 1);
      final callsBefore = deck.calls.length;
      await player.setTransitionSettings(
        const PlaybackTransitionSettings(skipSilence: true),
      );
      await settle();
      expect(deck.overlapping, isTrue);
      expect(
        deck.calls.skip(callsBefore).where((c) => c.startsWith('next')),
        isEmpty,
        reason: 'nothing is sent to a started overlap',
      );
      await listen(3);
      deck.crossover();
      await settle();
      expect(deck.plan, isNull, reason: 'Fusion is off from now on');
      await finish();
      final a = (await sessions('a')).single;
      expect(
        (await ending(a['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
    });

    test('T29: a duplicate merge during play: the session follows the '
        'merge; the handoff keeps it', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await listen(20, step: 5);
      // The merge repoints the open session (MergeHistoryRemap), before
      // it qualifies.
      await db.update(
        DatabaseTables.playbackSessions,
        {'song_id': 'a-kept'},
        where: 'song_id = ?',
        whereArgs: ['a'],
      );
      await listen(152, step: 4);
      deck.startOverlap();
      await settle();
      await listen(4);
      deck.crossover();
      await settle();
      await finish();
      final kept = (await sessions('a-kept')).single;
      expect(kept['end_reason'], 'completed');
      final plays = await db.query(
        DatabaseTables.qualifiedPlays,
        where: 'playback_session_id = ?',
        whereArgs: [kept['id']],
      );
      expect(plays.single['song_id'], 'a-kept');
      expect(
        (await ending(kept['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
    });

    test('T30: the same song queued twice: two sessions; handoff rules '
        'apply', () async {
      planner.plan('a', 'a', _blend());
      await start([_song('a'), _song('a')]);
      await playIntoOverlap(172, intoOverlap: 4);
      deck.crossover();
      await settle();
      await listen(40, step: 5);
      await finish();
      final a = await sessions('a');
      expect(a, hasLength(2));
      expect(a.first['end_reason'], 'completed');
      expect(
        (await ending(a.first['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
      expect(credited(a.last), _s(40));
      expect(await qualified(a.last['id']! as String), isTrue);
    });

    test('T31: background or screen off changes nothing: accounting has no '
        'app-lifecycle input', () async {
      final source = await File(
        'lib/features/analytics/application/controllers/'
        'playback_analytics_controller.dart',
      ).readAsString();
      expect(source, isNot(contains('AppLifecycleState')));
      expect(source, isNot(contains('package:flutter/')));
    });
  });

  group('T32-T33: compatibility and history', () {
    test(
      'T32: a handoff session is an ordinary row an old client reads',
      () async {
        planner.plan('a', 'b', _blend());
        await start([_song('a'), _song('b')]);
        await playIntoOverlap(172, intoOverlap: 4);
        deck.crossover();
        await settle();
        await finish();
        const legacy = {
          'completed',
          'skipped',
          'stopped',
          'replaced',
          'interrupted',
          'failed',
        };
        for (final row in await sessions()) {
          if (row['end_reason'] != null) {
            expect(legacy, contains(row['end_reason']));
          }
          expect(() => PlaybackSessionRowMapper.fromRow(row), returnsNormally);
        }
        final columns = await db.rawQuery(
          'PRAGMA table_info(${DatabaseTables.playbackSessions})',
        );
        expect(columns.map((c) => c['name']), [
          'id',
          'user_id',
          'song_id',
          'artist_id',
          'album_id',
          'album_edition_id',
          'song_title',
          'artist_name',
          'album_title',
          'album_edition_title',
          'started_at',
          'ended_at',
          'listened_duration_ms',
          'track_duration_ms',
          'final_position_ms',
          'end_reason',
          'source_context',
          'created_at',
          'updated_at',
        ], reason: 'playback_sessions (and so the cloud payload) is unchanged');
      },
    );

    test(
      'T33: rows written before stay byte-identical after Fusion use',
      () async {
        await db.insert(DatabaseTables.playbackSessions, {
          'id': 'old',
          'song_id': 'a',
          'artist_id': 'artist',
          'album_id': 'album',
          'album_edition_id': 'edition',
          'song_title': 'Song a',
          'artist_name': 'Artist',
          'album_title': 'Album',
          'album_edition_title': 'Album',
          'started_at': '2026-01-01T00:00:00.000Z',
          'ended_at': '2026-01-01T00:03:00.000Z',
          'listened_duration_ms': 180000,
          'track_duration_ms': 180000,
          'final_position_ms': 180000,
          'end_reason': 'completed',
          'created_at': '2026-01-01T00:00:00.000Z',
          'updated_at': '2026-01-01T00:03:00.000Z',
        });
        final before = await db.query(
          DatabaseTables.playbackSessions,
          where: "id = 'old'",
        );
        planner.plan('a', 'b', _blend());
        await start([_song('a'), _song('b')]);
        await playIntoOverlap(172, intoOverlap: 4);
        deck.crossover();
        await settle();
        await finish();
        expect(
          await db.query(DatabaseTables.playbackSessions, where: "id = 'old'"),
          before,
        );
        expect(await ending('old'), isNull, reason: 'history is not annotated');
      },
    );
  });

  group('regression: qualification at an automatic handoff', () {
    test('credited time below the threshold: the handoff does not qualify '
        'A', () async {
      planner.plan('a', 'b', _blend());
      await start([_song('a'), _song('b')]);
      await coordinator.seek(_s(150));
      await settle();
      await listen(22);
      deck.startOverlap();
      await settle();
      await listen(4);
      deck.crossover();
      await settle();
      await finish();
      final a = (await sessions('a')).single;
      expect(a['end_reason'], 'completed');
      expect(credited(a), _s(26));
      expect(await qualified(a['id']! as String), isFalse);
      expect(
        (await ending(a['id']! as String))!['ending_kind'],
        'fusionHandoff',
      );
      expect(await skipCount(), 0);
    });

    test(
      'credited time above the threshold qualifies A on credited time',
      () async {
        planner.plan('a', 'b', _blend());
        await start([_song('a'), _song('b')]);
        await coordinator.seek(_s(145));
        await settle();
        await listen(27);
        deck.startOverlap();
        await settle();
        await listen(4);
        deck.crossover();
        await settle();
        await finish();
        final a = (await sessions('a')).single;
        expect(credited(a), _s(31));
        expect(await qualified(a['id']! as String), isTrue);
      },
    );
  });
}
