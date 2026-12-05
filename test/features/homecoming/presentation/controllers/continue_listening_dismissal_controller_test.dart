// Continue Listening removal and clearing through the real controller and
// services over read-only fakes: songs leave the section at once, stay out
// across restarts, come back only after a genuinely newer play, storage
// stays bounded and corrupt content is ignored, and no listening data,
// chart, resume position or other preference is ever written.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening_dismissals.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_dismissal_store.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_service.dart';
import 'package:sonus_next/features/homecoming/application/services/heavy_rotation_service.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/player/data/services/playback_session_store.dart';

import '../../support/homecoming_chart_fixtures.dart';
import '../../support/homecoming_fakes.dart';

final DateTime _start = DateTime(2026, 12, 20, 12);

/// The player's saved queue and position (device preferences), exactly as
/// stored; Continue Listening must never touch it.
const String _savedPlayer =
    '{"version":1,"queue":["song-0","song-1"],"index":0,"positionMs":91000}';
const String _savedLayout =
    '{"version":1,"order":["continue_listening","hot100_bulletin",'
    '"heavy_rotation","headlines"],"hidden":[]}';

class _CountingChartStore extends ReadOnlyChartStore {
  _CountingChartStore() : super(const []);

  int writes = 0;

  @override
  Future<void> replaceSnapshot(ChartSnapshot snapshot) async {
    writes++;
    return super.replaceSnapshot(snapshot);
  }
}

/// One device: listening history, library, preferences and a clock.
class _Device {
  _Device(List<PlaybackSession> history, {List<LibraryTrack>? tracks}) {
    sessions = FakeSessions(writes, history);
    library = FakeLibrary(
      tracks:
          tracks ??
          [
            for (final id in {for (final s in history) s.songId}) track(id),
          ],
    );
    plays = FakeQualifiedPlays(writes);
    segments = FakeSegments(writes);
  }

  final WriteLog writes = WriteLog();
  late final FakeSessions sessions;
  late final FakeLibrary library;
  late final FakeQualifiedPlays plays;
  late final FakeSegments segments;
  final charts = _CountingChartStore();
  final Map<String, String> prefs = {
    PlaybackSessionStore.sessionKey: _savedPlayer,
    HomeLayoutPreferencesStore.key: _savedLayout,
  };
  final List<String> dismissalWrites = [];
  final List<String> otherWrites = [];
  DateTime now = _start;
  String? playing;
  Object? readError;
  Object? saveError;

  ContinueListeningDismissalStore get store =>
      ContinueListeningDismissalStore.forTesting(
        getString: (key) async {
          if (readError case final error?) throw error;
          return prefs[key];
        },
        setString: (key, value) async {
          if (key != ContinueListeningDismissalStore.key) {
            otherWrites.add(key);
            throw StateError('wrote $key');
          }
          if (saveError case final error?) throw error;
          dismissalWrites.add(value);
          prefs[key] = value;
        },
      );

  /// A fresh controller over the real services (an app start).
  HomecomingController start() {
    final controller = HomecomingController.fromServices(
      covers: MagazineCoverService(
        library: library,
        qualifiedPlays: plays,
        playbackSessions: sessions,
        listeningSegments: segments,
        releaseEligibility: FakeReleaseEligibility(),
      ),
      continueListening: ContinueListeningService(
        playbackSessions: sessions,
        library: library,
      ),
      heavyRotation: HeavyRotationService(
        library: library,
        qualifiedPlays: plays,
      ),
      chartWeeks: RepositoryFinalizedChartWeeksReader(charts),
      layoutStore: HomeLayoutPreferencesStore.forTesting(
        getString: (key) async => prefs[key],
        setString: (key, _) async {
          otherWrites.add(key);
          throw StateError('wrote $key');
        },
      ),
      dismissalStore: store,
      now: () => now,
      currentSongId: () => playing,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  /// Plays [songId] again: a new session, stopped part-way.
  void playAgain(String songId, {required DateTime at}) =>
      sessions.sessions.add(
        session(
          'again-$songId-${sessions.sessions.length}',
          songId,
          startedLocal: at,
          finalPosition: const Duration(seconds: 80),
          endReason: PlaybackSessionEndReason.stopped,
        ),
      );
}

/// [count] songs, song-0 newest, each stopped 90 s in, an hour apart.
List<PlaybackSession> _history(int count, {int firstHoursAgo = 1}) => [
  for (var i = 0; i < count; i++)
    session(
      'session-$i',
      'song-$i',
      startedLocal: _start.subtract(Duration(hours: firstHoursAgo + i)),
      finalPosition: const Duration(seconds: 90),
      endReason: PlaybackSessionEndReason.stopped,
    ),
];

List<String> _shown(HomecomingController c) => [
  for (final item in c.continueListening.value?.items ?? const [])
    item.track.songId,
];

ContinueListeningItem _item(HomecomingController c, String songId) => c
    .continueListening
    .value!
    .items
    .firstWhere((item) => item.track.songId == songId);

void main() {
  late List<PlaybackSession> original;

  void expectNothingElseWritten(_Device device) {
    expect(device.writes.attempts, isEmpty, reason: 'listening data');
    expect(device.charts.writes, 0, reason: 'charts');
    expect(device.otherWrites, isEmpty, reason: 'other preferences');
    expect(device.prefs[PlaybackSessionStore.sessionKey], _savedPlayer);
    expect(device.prefs[HomeLayoutPreferencesStore.key], _savedLayout);
  }

  test('Remove: the song leaves at once, is remembered on this device, and '
      'stays out after a restart', () async {
    original = _history(3);
    final device = _Device(List.of(original));
    final controller = device.start();
    await controller.load();
    expect(_shown(controller), ['song-0', 'song-1', 'song-2']);

    final removal = controller.removeFromContinueListening(
      _item(controller, 'song-1'),
    );
    // Synchronously gone, before anything is saved.
    expect(_shown(controller), ['song-0', 'song-2']);
    await removal;
    expect(_shown(controller), ['song-0', 'song-2']);
    expect(device.dismissalWrites, hasLength(1));
    expect(
      device.prefs[ContinueListeningDismissalStore.key],
      '{"version":1,"songs":{"song-1":'
      '"${original[1].startedAt.toUtc().toIso8601String()}"}}',
    );

    // A restart: a new controller and store over the same preferences.
    final restarted = device.start();
    await restarted.load();
    expect(_shown(restarted), ['song-0', 'song-2']);

    // The listening data is exactly as it was.
    expect(device.sessions.sessions, original);
    expectNothingElseWritten(device);
  });

  test('removing the same song again changes and writes nothing', () async {
    final device = _Device(_history(3));
    final controller = device.start();
    await controller.load();
    final item = _item(controller, 'song-1');
    await controller.removeFromContinueListening(item);
    await controller.removeFromContinueListening(item);
    await controller.removeFromContinueListening(item);
    expect(_shown(controller), ['song-0', 'song-2']);
    expect(device.dismissalWrites, hasLength(1));
    expect(controller.continueListeningDismissals.songs.keys, ['song-1']);
  });

  test('an older song fills the room a removal leaves', () async {
    final device = _Device(_history(8));
    final controller = device.start();
    await controller.load();
    expect(_shown(controller), [for (var i = 0; i < 6; i++) 'song-$i']);
    await controller.removeFromContinueListening(_item(controller, 'song-2'));
    expect(_shown(controller), [
      'song-0',
      'song-1',
      'song-3',
      'song-4',
      'song-5',
      'song-6',
    ]);
  });

  test('a removed song comes back only after a genuinely newer play, and '
      'its removal is then forgotten', () async {
    final device = _Device(_history(3, firstHoursAgo: 3));
    final controller = device.start();
    await controller.load();
    await controller.removeFromContinueListening(_item(controller, 'song-1'));

    // Nothing new: reloads keep it out.
    device.now = _start.add(const Duration(hours: 1));
    await controller.refresh();
    await controller.refreshContinueListening();
    expect(_shown(controller), ['song-0', 'song-2']);

    // Played again (after the removal): back by the usual rules, first.
    device.playAgain('song-1', at: _start.add(const Duration(minutes: 30)));
    await controller.refreshContinueListening();
    expect(_shown(controller), ['song-1', 'song-0', 'song-2']);
    // The removal is used up, and the stored list says so.
    expect(controller.continueListeningDismissals.isEmpty, isTrue);
    await pumpEventQueue();
    expect(
      device.prefs[ContinueListeningDismissalStore.key],
      '{"version":1,"songs":{}}',
    );
    expectNothingElseWritten(device);
  });

  test('Clear: the section empties at once, stays empty across a restart, '
      'and older songs never refill it', () async {
    original = _history(9);
    final device = _Device(List.of(original));
    final controller = device.start();
    await controller.load();
    expect(_shown(controller), hasLength(6));

    final clearing = controller.clearContinueListening();
    expect(controller.continueListening.isEmpty, isTrue);
    expect(_shown(controller), isEmpty);
    await clearing;

    await controller.refresh();
    expect(controller.continueListening.isEmpty, isTrue);

    final restarted = device.start();
    await restarted.load();
    expect(restarted.continueListening.isEmpty, isTrue);

    // Played after the clear: only that song returns.
    device.now = _start.add(const Duration(hours: 2));
    device.playAgain('song-7', at: _start.add(const Duration(hours: 1)));
    await restarted.refreshContinueListening();
    expect(_shown(restarted), ['song-7']);

    expect(device.sessions.sessions.take(9), original);
    expectNothingElseWritten(device);
  });

  test('Clear spares the song in the player: it was not on show', () async {
    final device = _Device([
      ..._history(3, firstHoursAgo: 2),
      session(
        'playing-session',
        'playing',
        startedLocal: _start.subtract(const Duration(minutes: 20)),
        open: true,
        finalPosition: const Duration(seconds: 60),
      ),
    ])..playing = 'playing';
    final controller = device.start();
    await controller.load();
    expect(_shown(controller), ['song-0', 'song-1', 'song-2']);

    await controller.clearContinueListening();
    expect(controller.continueListeningDismissals.clearedExcept, 'playing');

    // The player moves on: the song it held may now be offered.
    device.playing = null;
    await controller.refreshContinueListening();
    expect(_shown(controller), ['playing']);
  });

  test('a later session adds to the stored removals; it never replaces '
      'them', () async {
    final device = _Device(_history(4));
    final first = device.start();
    await first.load();
    await first.removeFromContinueListening(_item(first, 'song-3'));

    final second = device.start();
    await second.load();
    await second.removeFromContinueListening(_item(second, 'song-0'));
    expect(second.continueListeningDismissals.songs.keys.toSet(), {
      'song-0',
      'song-3',
    });
    final third = device.start();
    await third.load();
    expect(_shown(third), ['song-1', 'song-2']);
  });

  group('robustness', () {
    test('corrupt stored content hides nothing, is not rewritten by a '
        'load, and a new removal replaces it', () async {
      final device = _Device(_history(2));
      device.prefs[ContinueListeningDismissalStore.key] = '{"version":1,"son';
      final controller = device.start();
      await controller.load();
      expect(_shown(controller), ['song-0', 'song-1']);
      await pumpEventQueue();
      expect(device.dismissalWrites, isEmpty);

      await controller.removeFromContinueListening(_item(controller, 'song-0'));
      expect(_shown(controller), ['song-1']);
      expect(
        ContinueListeningDismissalStore.decode(
          device.prefs[ContinueListeningDismissalStore.key],
        ).issues,
        isEmpty,
      );
    });

    test('an unsupported stored version hides nothing and is left alone by '
        'loads', () async {
      final device = _Device(_history(2));
      const future = '{"version":9,"songs":{"song-0":"2026-12-20T10:00:00Z"}}';
      device.prefs[ContinueListeningDismissalStore.key] = future;
      final controller = device.start();
      await controller.load();
      await controller.refresh();
      expect(_shown(controller), ['song-0', 'song-1']);
      expect(device.prefs[ContinueListeningDismissalStore.key], future);
    });

    test('a storage read failure: Continue Listening still loads; a removal '
        'holds for the session and nothing is written', () async {
      final device = _Device(_history(3))..readError = StateError('disk');
      final controller = device.start();
      await controller.load();
      expect(_shown(controller), ['song-0', 'song-1', 'song-2']);

      await controller.removeFromContinueListening(_item(controller, 'song-1'));
      expect(_shown(controller), ['song-0', 'song-2']);
      expect(device.dismissalWrites, isEmpty);

      // Storage recovers: the session's removal is merged and saved.
      device.readError = null;
      await controller.refreshContinueListening();
      expect(_shown(controller), ['song-0', 'song-2']);
      await controller.removeFromContinueListening(_item(controller, 'song-2'));
      expect(device.dismissalWrites, isNotEmpty);
      expect(
        ContinueListeningDismissalStore.decode(
          device.prefs[ContinueListeningDismissalStore.key],
        ).dismissals.songs.keys.toSet(),
        {'song-1', 'song-2'},
      );
    });

    test('a failed save keeps the removal for the session, without a '
        'crash', () async {
      final device = _Device(_history(3))..saveError = StateError('full');
      final controller = device.start();
      await controller.load();
      await controller.removeFromContinueListening(_item(controller, 'song-0'));
      await controller.clearContinueListening();
      expect(controller.continueListening.isEmpty, isTrue);
      expect(device.prefs[ContinueListeningDismissalStore.key], isNull);
    });

    test('a removed song deleted from the library: nothing breaks, and its '
        'removal ages out', () async {
      final device = _Device(_history(3));
      final controller = device.start();
      await controller.load();
      await controller.removeFromContinueListening(_item(controller, 'song-1'));
      device.library.tracks.removeWhere((t) => t.songId == 'song-1');
      await controller.refresh();
      expect(_shown(controller), ['song-0', 'song-2']);

      // Sixteen days on, the removal is past the window and dropped.
      device.now = _start.add(const Duration(days: 16));
      await controller.refreshContinueListening();
      await pumpEventQueue();
      expect(controller.continueListeningDismissals.isEmpty, isTrue);
      expect(
        device.prefs[ContinueListeningDismissalStore.key],
        '{"version":1,"songs":{}}',
      );
    });

    test('stored removals stay bounded however many accumulate', () async {
      final device = _Device(_history(1));
      await device.store.save(
        ContinueListeningDismissals(
          songs: {
            for (var i = 0; i < 400; i++)
              'old-$i': _start.toUtc().subtract(Duration(minutes: 5 + i)),
            for (var i = 0; i < 50; i++)
              'ancient-$i': _start.toUtc().subtract(const Duration(days: 40)),
          },
        ),
      );
      final controller = device.start();
      await controller.load();
      await pumpEventQueue();
      final stored = ContinueListeningDismissalStore.decode(
        device.prefs[ContinueListeningDismissalStore.key],
      ).dismissals;
      expect(stored.songs, hasLength(ContinueListeningDismissals.maximumSongs));
      expect(stored.songs.keys.any((id) => id.startsWith('ancient')), isFalse);
    });

    test('an empty section: Clear and Remove are harmless', () async {
      final device = _Device(const []);
      final controller = device.start();
      await controller.load();
      expect(controller.continueListening.isEmpty, isTrue);
      await controller.clearContinueListening();
      expect(controller.continueListening.isEmpty, isTrue);
      expectNothingElseWritten(device);
    });

    test('after dispose, Remove and Clear do nothing', () async {
      final device = _Device(_history(2));
      final controller = HomecomingController.fromServices(
        covers: MagazineCoverService(
          library: device.library,
          qualifiedPlays: device.plays,
          playbackSessions: device.sessions,
          listeningSegments: device.segments,
          releaseEligibility: FakeReleaseEligibility(),
        ),
        continueListening: ContinueListeningService(
          playbackSessions: device.sessions,
          library: device.library,
        ),
        heavyRotation: HeavyRotationService(
          library: device.library,
          qualifiedPlays: device.plays,
        ),
        chartWeeks: RepositoryFinalizedChartWeeksReader(device.charts),
        dismissalStore: device.store,
        now: () => device.now,
      );
      await controller.load();
      final item = _item(controller, 'song-0');
      controller.dispose();
      await controller.removeFromContinueListening(item);
      await controller.clearContinueListening();
      expect(device.dismissalWrites, isEmpty);
    });
  });

  test(
    'without a store (tests, previews) removals hold in memory only',
    () async {
      final device = _Device(_history(2));
      final controller = HomecomingController.fromServices(
        covers: MagazineCoverService(
          library: device.library,
          qualifiedPlays: device.plays,
          playbackSessions: device.sessions,
          listeningSegments: device.segments,
          releaseEligibility: FakeReleaseEligibility(),
        ),
        continueListening: ContinueListeningService(
          playbackSessions: device.sessions,
          library: device.library,
        ),
        heavyRotation: HeavyRotationService(
          library: device.library,
          qualifiedPlays: device.plays,
        ),
        chartWeeks: RepositoryFinalizedChartWeeksReader(device.charts),
        now: () => device.now,
      );
      addTearDown(controller.dispose);
      await controller.load();
      await controller.removeFromContinueListening(_item(controller, 'song-0'));
      expect(_shown(controller), ['song-1']);
      expect(
        device.prefs.containsKey(ContinueListeningDismissalStore.key),
        isFalse,
      );
      expectNothingElseWritten(device);
    },
  );
}
