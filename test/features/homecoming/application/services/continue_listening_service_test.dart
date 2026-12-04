import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_service.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';

import '../../support/homecoming_fakes.dart';

final DateTime _now = DateTime(2026, 12, 20, 12);
const _s = Duration(seconds: 1);

class _Harness {
  _Harness(List<PlaybackSession> sessions, {List<LibraryTrack>? tracks}) {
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

  Future<ContinueListeningSnapshot> load({String? exclude}) =>
      service.load(referenceLocal: _now, excludeSongId: exclude);
}

/// A session [hoursAgo] before now, stopped at [position] of 200 s.
PlaybackSession _stopped(
  String id,
  String songId, {
  required int hoursAgo,
  Duration position = const Duration(seconds: 90),
  PlaybackSessionEndReason reason = PlaybackSessionEndReason.stopped,
  Duration trackDuration = const Duration(seconds: 200),
  bool open = false,
}) => session(
  id,
  songId,
  startedLocal: _now.subtract(Duration(hours: hoursAgo)),
  finalPosition: position,
  trackDuration: trackDuration,
  endReason: reason,
  open: open,
);

List<String> _ids(ContinueListeningSnapshot s) => [
  for (final i in s.items) i.track.songId,
];

void main() {
  test('rules match D10', () {
    expect(ContinueListeningRules.minimumPosition, _s * 15);
    expect(ContinueListeningRules.minimumRemaining, _s * 15);
    expect(ContinueListeningRules.windowDays, 14);
    expect(ContinueListeningRules.maximumItems, 6);
  });

  test('a stopped song resumes where it stopped', () async {
    final h = _Harness([_stopped('s1', 'a', hoursAgo: 2)]);
    final item = (await h.load()).items.single;

    expect(item.kind, ContinueListeningKind.resume);
    expect(item.resumePosition, _s * 90);
    expect(item.trackDuration, _s * 200);
    expect(item.sessionId, 's1');
    expect(item.endReason, PlaybackSessionEndReason.stopped);
    expect(h.writes.attempts, isEmpty);
  });

  test(
    'stopped, interrupted, replaced and open sessions are resumable',
    () async {
      final h = _Harness([
        _stopped('1', 'stopped', hoursAgo: 1),
        _stopped(
          '2',
          'interrupted',
          hoursAgo: 2,
          reason: PlaybackSessionEndReason.interrupted,
        ),
        _stopped(
          '3',
          'replaced',
          hoursAgo: 3,
          reason: PlaybackSessionEndReason.replaced,
        ),
        _stopped('4', 'open', hoursAgo: 4, open: true),
      ]);
      final s = await h.load();
      expect(_ids(s), ['stopped', 'interrupted', 'replaced', 'open']);
      expect(s.items.every((i) => i.isResumable), isTrue);
      expect(s.items.last.endReason, isNull);
    },
  );

  test('skipped and failed songs are left out entirely', () async {
    final h = _Harness([
      _stopped(
        '1',
        'skipped',
        hoursAgo: 1,
        reason: PlaybackSessionEndReason.skipped,
      ),
      _stopped(
        '2',
        'failed',
        hoursAgo: 2,
        reason: PlaybackSessionEndReason.failed,
      ),
    ]);
    expect((await h.load()).isEmpty, isTrue);
  });

  group('position margins', () {
    Future<ContinueListeningKind> kindAt(
      Duration position, {
      Duration length = const Duration(seconds: 200),
    }) async {
      final h = _Harness([
        _stopped(
          's',
          'a',
          hoursAgo: 1,
          position: position,
          trackDuration: length,
        ),
      ]);
      return (await h.load()).items.single.kind;
    }

    test('15 s in is enough; 14 s is not', () async {
      expect(await kindAt(_s * 15), ContinueListeningKind.resume);
      expect(await kindAt(_s * 14), ContinueListeningKind.fromStart);
    });

    test('15 s left is enough; 14 s is not', () async {
      expect(await kindAt(_s * 185), ContinueListeningKind.resume);
      expect(await kindAt(_s * 186), ContinueListeningKind.fromStart);
    });

    test('a track too short for both margins never resumes', () async {
      expect(
        await kindAt(_s * 15, length: _s * 29),
        ContinueListeningKind.fromStart,
      );
    });

    test('an unknown track length never resumes', () async {
      expect(
        await kindAt(_s * 60, length: Duration.zero),
        ContinueListeningKind.fromStart,
      );
    });
  });

  test(
    'a completed song is a from-start fallback, after every resumable one',
    () async {
      final h = _Harness([
        _stopped(
          '1',
          'done',
          hoursAgo: 1,
          position: _s * 200,
          reason: PlaybackSessionEndReason.completed,
        ),
        _stopped('2', 'paused', hoursAgo: 5),
      ]);
      final s = await h.load();
      expect(_ids(s), ['paused', 'done']);
      expect(s.items.last.kind, ContinueListeningKind.fromStart);
      expect(s.items.last.resumePosition, isNull);
      expect(
        _ids(
          ContinueListeningSnapshot(
            items: s.fromStart.toList(),
            windowStartUtc: s.windowStartUtc,
          ),
        ),
        ['done'],
      );
    },
  );

  test('the latest session of a song decides it', () async {
    final h = _Harness([
      // Finished an hour ago, after stopping mid-way yesterday.
      _stopped(
        'new',
        'a',
        hoursAgo: 1,
        position: _s * 200,
        reason: PlaybackSessionEndReason.completed,
      ),
      _stopped('old', 'a', hoursAgo: 24),
      // Skipped today: the earlier unfinished session does not count.
      _stopped(
        'skip',
        'b',
        hoursAgo: 2,
        reason: PlaybackSessionEndReason.skipped,
      ),
      _stopped('older', 'b', hoursAgo: 30),
    ]);
    final s = await h.load();
    expect(_ids(s), ['a']);
    expect(s.items.single.kind, ContinueListeningKind.fromStart);
    expect(s.items.single.sessionId, 'new');
  });

  test('only sessions from the last 14 days count', () async {
    final h = _Harness([
      _stopped('in', 'a', hoursAgo: 14 * 24 - 1),
      _stopped('out', 'b', hoursAgo: 14 * 24 + 1),
    ]);
    final s = await h.load();
    expect(_ids(s), ['a']);
    expect(s.windowStartUtc, DateTime(2026, 12, 6, 12).toUtc());
  });

  test('songs that cannot be played are left out', () async {
    final h = _Harness(
      [
        _stopped('1', 'blocked', hoursAgo: 1),
        _stopped('2', 'offline', hoursAgo: 2),
        _stopped('3', 'missing', hoursAgo: 3),
        _stopped('4', 'nofile', hoursAgo: 4),
        _stopped('5', 'ok', hoursAgo: 5),
      ],
      tracks: [
        track('blocked', blocked: true),
        track('offline', available: false),
        track('nofile', filePath: '  '),
        track('ok'),
      ],
    );
    expect(_ids(await h.load()), ['ok']);
  });

  test('the song already in the player is left out', () async {
    final h = _Harness([
      _stopped('1', 'current', hoursAgo: 1, open: true),
      _stopped('2', 'a', hoursAgo: 2),
    ]);
    expect(_ids(await h.load()), ['current', 'a']);
    expect(_ids(await h.load(exclude: 'current')), ['a']);
  });

  test('six items at most; resumable songs take priority', () async {
    final h = _Harness([
      for (var i = 0; i < 5; i++)
        _stopped(
          'done$i',
          'done$i',
          hoursAgo: i + 1,
          position: _s * 200,
          reason: PlaybackSessionEndReason.completed,
        ),
      for (var i = 0; i < 4; i++) _stopped('mid$i', 'mid$i', hoursAgo: 10 + i),
    ]);
    final s = await h.load();
    expect(s.items, hasLength(6));
    expect(_ids(s), ['mid0', 'mid1', 'mid2', 'mid3', 'done0', 'done1']);
  });

  test(
    'reads past the first history page, and stops once six resume',
    () async {
      final sessions = [
        // 150 completed plays of one song, newest first in history...
        for (var i = 0; i < 150; i++)
          _stopped(
            'c$i',
            'loop',
            hoursAgo: 1,
            position: _s * 200,
            reason: PlaybackSessionEndReason.completed,
          ),
        // ...then eight unfinished songs further back.
        for (var i = 0; i < 8; i++) _stopped('m$i', 'mid$i', hoursAgo: 5 + i),
      ];
      final h = _Harness(sessions);
      final s = await h.load();
      expect(_ids(s).take(6), ['mid0', 'mid1', 'mid2', 'mid3', 'mid4', 'mid5']);
      expect(h.sessions.pagesRead, 2);
    },
  );

  test('empty history gives an empty list', () async {
    final h = _Harness([]);
    final s = await h.load();
    expect(s.isEmpty, isTrue);
    expect(h.writes.attempts, isEmpty);
  });
}
