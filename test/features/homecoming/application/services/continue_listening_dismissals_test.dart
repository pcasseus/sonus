// Continue Listening removals: the rules of what stays hidden, their
// device-local storage (versioned JSON, corrupt content ignored, bounded),
// and the service leaving hidden songs out without ever writing.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening_dismissals.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_dismissal_store.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_service.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';

import '../../support/homecoming_fakes.dart';

final DateTime _now = DateTime(2026, 12, 20, 12);
final DateTime _nowUtc = _now.toUtc();

DateTime _ago({int days = 0, int hours = 0}) =>
    _nowUtc.subtract(Duration(days: days, hours: hours));

/// A session [hoursAgo] before now, stopped 90 s into 200 s.
PlaybackSession _stopped(
  String id,
  String songId, {
  required int hoursAgo,
  PlaybackSessionEndReason reason = PlaybackSessionEndReason.stopped,
  Duration position = const Duration(seconds: 90),
}) => session(
  id,
  songId,
  startedLocal: _now.subtract(Duration(hours: hoursAgo)),
  finalPosition: position,
  endReason: reason,
);

DateTime _startOf(PlaybackSession s) => s.startedAt.toUtc();

class _Service {
  _Service(List<PlaybackSession> sessions, {List<LibraryTrack>? tracks}) {
    final ids = {for (final s in sessions) s.songId};
    this.sessions = FakeSessions(writes, sessions);
    service = ContinueListeningService(
      playbackSessions: this.sessions,
      library: FakeLibrary(tracks: tracks ?? [for (final id in ids) track(id)]),
    );
  }

  final WriteLog writes = WriteLog();
  late final FakeSessions sessions;
  late final ContinueListeningService service;

  Future<List<String>> ids([
    ContinueListeningDismissals? dismissals,
    String? exclude,
  ]) async {
    final snapshot = await service.load(
      referenceLocal: _now,
      excludeSongId: exclude,
      dismissals: dismissals,
    );
    return [for (final item in snapshot.items) item.track.songId];
  }
}

void main() {
  group('what stays hidden', () {
    test('a removed song is hidden up to the playback it showed, and back '
        'once played again', () {
      final shown = _ago(hours: 3);
      final d = ContinueListeningDismissals.none.removing('a', shown);
      expect(d.hides('a', shown), isTrue);
      expect(d.hides('a', _ago(hours: 30)), isTrue);
      expect(d.hides('a', shown.add(const Duration(seconds: 1))), isFalse);
      expect(d.hides('b', shown), isFalse);
    });

    test('removing again is idempotent; the later playback is kept', () {
      final first = ContinueListeningDismissals.none.removing(
        'a',
        _ago(hours: 3),
      );
      expect(first.removing('a', _ago(hours: 3)), same(first));
      expect(first.removing('a', _ago(hours: 9)), same(first));
      final later = first.removing('a', _ago(hours: 1));
      expect(later.songs, {'a': _ago(hours: 1)});
    });

    test('a clear hides everything played up to it, except the song that '
        'was in the player', () {
      final d = ContinueListeningDismissals.none.clearing(
        _nowUtc,
        except: 'playing',
      );
      expect(d.hides('a', _ago(days: 13)), isTrue);
      expect(d.hides('a', _nowUtc), isTrue);
      expect(d.hides('a', _nowUtc.add(const Duration(minutes: 1))), isFalse);
      expect(d.hides('playing', _ago(hours: 1)), isFalse);
    });

    test('merge keeps the later instant of each song and the later clear', () {
      final mine = ContinueListeningDismissals(
        songs: {'a': _ago(hours: 5), 'b': _ago(hours: 1)},
        clearedAt: _ago(days: 2),
        clearedExcept: 'x',
      );
      final theirs = ContinueListeningDismissals(
        songs: {'a': _ago(hours: 2), 'c': _ago(hours: 4)},
        clearedAt: _ago(days: 1),
        clearedExcept: 'y',
      );
      final merged = mine.merge(theirs);
      expect(merged.songs, {
        'a': _ago(hours: 2),
        'b': _ago(hours: 1),
        'c': _ago(hours: 4),
      });
      expect(merged.clearedAt, _ago(days: 1));
      expect(merged.clearedExcept, 'y');
      expect(theirs.merge(mine), merged);
    });

    test('a removal is used up once its song is on show again', () {
      final d = ContinueListeningDismissals(
        songs: {'a': _ago(hours: 5), 'b': _ago(hours: 5)},
      );
      final item = ContinueListeningItem(
        track: track('a'),
        kind: ContinueListeningKind.resume,
        sessionId: 's',
        lastPlayedAt: _ago(hours: 1),
        trackDuration: const Duration(seconds: 200),
        resumePosition: const Duration(seconds: 90),
      );
      expect(d.supersededBy([item]).songs.keys, ['b']);
      expect(d.supersededBy(const []), same(d));
    });
  });

  group('bounds', () {
    test('removals and clears older than the window are dropped', () {
      final d = ContinueListeningDismissals(
        songs: {
          'fresh': _ago(days: 14),
          'edge': _ago(days: 15),
          'stale': _ago(days: 15, hours: 1),
        },
        clearedAt: _ago(days: 16),
        clearedExcept: 'x',
      ).pruned(now: _now);
      expect(d.songs.keys.toSet(), {'fresh', 'edge'});
      expect(d.clearedAt, isNull);
      expect(d.clearedExcept, isNull);
    });

    test('instants after now (a wrong clock) are dropped, so they can '
        'never hide new plays', () {
      final d = ContinueListeningDismissals(
        songs: {'future': _nowUtc.add(const Duration(days: 30))},
        clearedAt: _nowUtc.add(const Duration(hours: 1)),
      ).pruned(now: _now);
      expect(d.isEmpty, isTrue);
    });

    test('removals a clear already covers are dropped, except the spared '
        'song and later ones', () {
      final d = ContinueListeningDismissals(
        songs: {
          'covered': _ago(hours: 5),
          'spared': _ago(hours: 5),
          'later': _ago(hours: 1),
        },
        clearedAt: _ago(hours: 2),
        clearedExcept: 'spared',
      ).pruned(now: _now);
      expect(d.songs.keys.toSet(), {'spared', 'later'});
      expect(d.clearedAt, _ago(hours: 2));
    });

    test('at most ${ContinueListeningDismissals.maximumSongs} removals, '
        'the newest', () {
      final d = ContinueListeningDismissals(
        songs: {
          for (var i = 0; i < 250; i++)
            'song-$i': _ago(hours: 1).subtract(Duration(minutes: i)),
        },
      ).pruned(now: _now);
      expect(d.songs, hasLength(ContinueListeningDismissals.maximumSongs));
      expect(d.songs.containsKey('song-0'), isTrue);
      expect(d.songs.containsKey('song-99'), isTrue);
      expect(d.songs.containsKey('song-100'), isFalse);
    });

    test('pruning what needs none returns the same value', () {
      final d = ContinueListeningDismissals(songs: {'a': _ago(hours: 1)});
      expect(d.pruned(now: _now), same(d));
      expect(
        ContinueListeningDismissals.none.pruned(now: _now),
        same(ContinueListeningDismissals.none),
      );
    });
  });

  group('storage', () {
    late Map<String, String> storage;
    late ContinueListeningDismissalStore store;

    setUp(() {
      storage = {'home.layout': '{"version":1}', 'playback.session': '{}'};
      store = ContinueListeningDismissalStore.forTesting(
        getString: (key) async => storage[key],
        setString: (key, value) async => storage[key] = value,
      );
    });

    test('one versioned document under its own key', () async {
      expect(
        ContinueListeningDismissalStore.key,
        'home.continue_listening.dismissed',
      );
      await store.save(
        ContinueListeningDismissals(
          songs: {'b': DateTime.utc(2026, 12, 19, 8), 'a': _ago(hours: 1)},
          clearedAt: DateTime.utc(2026, 12, 18, 9, 30),
          clearedExcept: 'x',
        ),
      );
      expect(jsonDecode(storage[ContinueListeningDismissalStore.key]!), {
        'version': 1,
        'songs': {
          'a': _ago(hours: 1).toIso8601String(),
          'b': '2026-12-19T08:00:00.000Z',
        },
        'clearedAt': '2026-12-18T09:30:00.000Z',
        'clearedExcept': 'x',
      });
      // Nothing else is touched.
      expect(storage['home.layout'], '{"version":1}');
      expect(storage['playback.session'], '{}');
    });

    test('round trip across a new store instance (an app restart)', () async {
      final value = ContinueListeningDismissals(
        songs: {'a': _ago(hours: 1), 'b': _ago(days: 3)},
        clearedAt: _ago(days: 2),
        clearedExcept: 'c',
      );
      await store.save(value);
      final restarted = ContinueListeningDismissalStore.forTesting(
        getString: (key) async => storage[key],
        setString: (key, value) async => storage[key] = value,
      );
      final read = await restarted.load();
      expect(read.dismissals, value);
      expect(read.issues, isEmpty);
    });

    test('absent: nothing hidden, no issue', () async {
      final read = await store.load();
      expect(read.dismissals.isEmpty, isTrue);
      expect(read.issues, isEmpty);
    });

    for (final (name, stored) in [
      ('not JSON', '{"version":1,'),
      ('not an object', '[1,2,3]'),
      ('a bare string', '"home"'),
      ('empty', ''),
    ]) {
      test('corrupt ($name): nothing hidden, reported, no crash', () {
        final read = ContinueListeningDismissalStore.decode(stored);
        expect(read.dismissals.isEmpty, isTrue);
        expect(read.issues, ['dismissals: unreadable']);
      });
    }

    test('an unsupported version hides nothing and is reported', () {
      final read = ContinueListeningDismissalStore.decode(
        '{"version":2,"songs":{"a":"2026-12-19T08:00:00.000Z"}}',
      );
      expect(read.dismissals.isEmpty, isTrue);
      expect(read.issues, ['dismissals: unsupported version 2']);
    });

    test('unreadable entries are skipped; the rest is kept', () {
      final read = ContinueListeningDismissalStore.decode(
        jsonEncode({
          'version': 1,
          'songs': {
            'good': '2026-12-19T08:00:00.000Z',
            'number': 12,
            'words': 'yesterday',
            '': '2026-12-19T08:00:00.000Z',
            'nothing': null,
          },
          'clearedAt': 'soon',
          'clearedExcept': 7,
        }),
      );
      expect(read.dismissals.songs, {'good': DateTime.utc(2026, 12, 19, 8)});
      expect(read.dismissals.clearedAt, isNull);
      expect(read.dismissals.clearedExcept, isNull);
      expect(read.issues, hasLength(6));
    });

    test('songs that are not a map are reported; a clear alone is kept', () {
      final read = ContinueListeningDismissalStore.decode(
        '{"version":1,"songs":["a"],"clearedAt":"2026-12-19T08:00:00Z"}',
      );
      expect(read.dismissals.songs, isEmpty);
      expect(read.dismissals.clearedAt, DateTime.utc(2026, 12, 19, 8));
      expect(read.issues, ['songs: not a map']);
    });

    test('a time without a zone is read as local and kept in UTC', () {
      final read = ContinueListeningDismissalStore.decode(
        '{"version":1,"songs":{"a":"2026-12-19T08:00:00"}}',
      );
      final at = read.dismissals.songs['a']!;
      expect(at.isUtc, isTrue);
      expect(at, DateTime(2026, 12, 19, 8).toUtc());
    });

    test('storage failures reach the caller', () async {
      final failing = ContinueListeningDismissalStore.forTesting(
        getString: (_) async => throw StateError('disk'),
        setString: (_, _) async => throw StateError('disk'),
      );
      await expectLater(failing.load(), throwsStateError);
      await expectLater(
        failing.save(ContinueListeningDismissals.none),
        throwsStateError,
      );
    });
  });

  group('the service leaves hidden songs out', () {
    test('a removed song is left out; an older session never stands in for '
        'it', () async {
      final latest = _stopped('s2', 'a', hoursAgo: 2);
      final h = _Service([
        _stopped('s1', 'a', hoursAgo: 30),
        latest,
        _stopped('s3', 'b', hoursAgo: 5),
      ]);
      final hidden = ContinueListeningDismissals.none.removing(
        'a',
        _startOf(latest),
      );
      expect(await h.ids(hidden), ['b']);
      expect(await h.ids(), ['a', 'b']);
      expect(h.writes.attempts, isEmpty);
    });

    test(
      'it returns after a genuinely newer play, by the usual rules',
      () async {
        final shown = _stopped('s1', 'a', hoursAgo: 10);
        final hidden = ContinueListeningDismissals.none.removing(
          'a',
          _startOf(shown),
        );
        final h = _Service([shown, _stopped('s9', 'b', hoursAgo: 12)]);
        expect(await h.ids(hidden), ['b']);

        // A newer play that was skipped still keeps it out (D10).
        h.sessions.sessions.add(
          _stopped(
            's2',
            'a',
            hoursAgo: 4,
            reason: PlaybackSessionEndReason.skipped,
          ),
        );
        expect(await h.ids(hidden), ['b']);

        // A newer play stopped part-way: back, resumable.
        h.sessions.sessions.add(_stopped('s3', 'a', hoursAgo: 1));
        expect(await h.ids(hidden), ['a', 'b']);
        expect(h.writes.attempts, isEmpty);
      },
    );

    test('older songs fill the room a removal leaves', () async {
      final sessions = [
        for (var i = 0; i < 8; i++) _stopped('s$i', 'song-$i', hoursAgo: i + 1),
      ];
      final h = _Service(sessions);
      expect(await h.ids(), [for (var i = 0; i < 6; i++) 'song-$i']);
      final hidden = ContinueListeningDismissals.none.removing(
        'song-1',
        _startOf(sessions[1]),
      );
      expect(await h.ids(hidden), [
        'song-0',
        'song-2',
        'song-3',
        'song-4',
        'song-5',
        'song-6',
      ]);
    });

    test('after a clear nothing older comes back; newer plays and the '
        'spared song do', () async {
      final h = _Service([
        for (var i = 0; i < 8; i++) _stopped('s$i', 'song-$i', hoursAgo: i + 3),
        _stopped('p', 'playing', hoursAgo: 2),
      ]);
      final cleared = ContinueListeningDismissals.none.clearing(
        _ago(hours: 1),
        except: 'playing',
      );
      expect(await h.ids(cleared), ['playing']);
      expect(await h.ids(cleared, 'playing'), isEmpty);

      // A play that started after the clear.
      h.sessions.sessions.add(
        session(
          'n2',
          'song-5',
          startedLocal: _now.subtract(const Duration(minutes: 30)),
          finalPosition: const Duration(seconds: 90),
          endReason: PlaybackSessionEndReason.stopped,
        ),
      );
      expect(await h.ids(cleared, 'playing'), ['song-5']);
    });

    test('a removed song that left the library: no crash, nothing shown '
        'for it', () async {
      final gone = _stopped('s1', 'gone', hoursAgo: 2);
      final h = _Service(
        [gone, _stopped('s2', 'b', hoursAgo: 3)],
        tracks: [track('b')],
      );
      final hidden = ContinueListeningDismissals.none.removing(
        'gone',
        _startOf(gone),
      );
      expect(await h.ids(hidden), ['b']);
      expect(await h.ids(), ['b']);
    });

    test('nothing to show: an empty list, with or without removals', () async {
      final h = _Service(const []);
      expect(await h.ids(), isEmpty);
      expect(
        await h.ids(ContinueListeningDismissals.none.clearing(_nowUtc)),
        isEmpty,
      );
    });
  });
}
