// Regression tests for the App Update 1.4 Home data performance fixes
// (Agent A). Each pins a measured saving and that the result is unchanged.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/application/services/listening_artist_attribution.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/services/continue_listening_service.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';

import '../support/homecoming_chart_fixtures.dart';
import '../support/homecoming_cover_fixtures.dart';
import '../support/homecoming_fakes.dart';
import '../support/homecoming_section_fixtures.dart';

/// Counts track reads by id.
class _CountingLibrary extends FakeLibrary {
  _CountingLibrary({super.tracks, super.albums, super.artists});

  final Map<String, int> trackReads = {};

  int get totalTrackReads => trackReads.values.fold(0, (a, b) => a + b);

  @override
  Future<LibraryTrack?> getTrackById(String songId) {
    trackReads[songId] = (trackReads[songId] ?? 0) + 1;
    return super.getTrackById(songId);
  }
}

class _CountingAttribution extends FakeAttribution {
  _CountingAttribution(super.ownerOf);

  int loads = 0;

  @override
  Future<ArtistAttributor> load() {
    loads++;
    return super.load();
  }
}

void main() {
  group('Continue Listening reads only tracks it could show', () {
    final now = DateTime(2026, 12, 20, 12);

    PlaybackSession completed(String id, String song, int hoursAgo) => session(
      id,
      song,
      startedLocal: now.subtract(Duration(hours: hoursAgo)),
      finalPosition: const Duration(seconds: 200),
      endReason: PlaybackSessionEndReason.completed,
    );

    PlaybackSession stopped(String id, String song, int hoursAgo) => session(
      id,
      song,
      startedLocal: now.subtract(Duration(hours: hoursAgo)),
      finalPosition: const Duration(seconds: 90),
      endReason: PlaybackSessionEndReason.stopped,
    );

    test('past six from-start songs, a finished song is not looked up, '
        'and the list is unchanged', () async {
      final sessions = [
        for (var i = 0; i < 20; i++) completed('c$i', 'done$i', 1 + i),
        // Resumable songs further back still win their places...
        stopped('r1', 'resume1', 30),
        // ...but one that cannot be played is still left out.
        stopped('r2', 'gone', 31),
        stopped('r3', 'resume3', 32),
      ];
      final library = _CountingLibrary(
        tracks: [
          for (final s in sessions)
            if (s.songId != 'gone') track(s.songId),
          track('gone', available: false),
        ],
      );
      final service = ContinueListeningService(
        playbackSessions: FakeSessions(WriteLog(), sessions),
        library: library,
      );

      final snapshot = await service.load(referenceLocal: now);

      expect(
        [for (final i in snapshot.items) i.track.songId],
        ['resume1', 'resume3', 'done0', 'done1', 'done2', 'done3'],
      );
      expect(snapshot.items.take(2).every((i) => i.isResumable), isTrue);
      expect(
        snapshot.items.skip(2).map((i) => i.kind),
        everyElement(ContinueListeningKind.fromStart),
      );
      // Six from-start songs and the three resumable candidates; never
      // done6..done19.
      expect(library.trackReads.keys, {
        for (var i = 0; i < 6; i++) 'done$i',
        'resume1',
        'gone',
        'resume3',
      });
      expect(library.totalTrackReads, 9);
    });

    test(
      'an unplayable finished song still leaves room for the next one',
      () async {
        final sessions = [
          for (var i = 0; i < 8; i++) completed('c$i', 'done$i', 1 + i),
        ];
        final library = _CountingLibrary(
          tracks: [
            for (final s in sessions)
              track(s.songId, available: s.songId != 'done2'),
          ],
        );
        final service = ContinueListeningService(
          playbackSessions: FakeSessions(WriteLog(), sessions),
          library: library,
        );

        final snapshot = await service.load(referenceLocal: now);

        expect(
          [for (final i in snapshot.items) i.track.songId],
          ['done0', 'done1', 'done3', 'done4', 'done5', 'done6'],
        );
        expect(library.totalTrackReads, 7);
      },
    );
  });

  group('A cover load reads shared inputs once', () {
    final now = DateTime(2026, 12, 10, 12);

    test('attribution once and each song once, with the same issue', () async {
      final playsList = [
        // The same songs lead both months, so each is a candidate twice.
        ...plays('a', 6, DateTime(2026, 12, 2, 10)),
        ...plays('b', 4, DateTime(2026, 12, 3, 10)),
        ...plays('c', 3, DateTime(2026, 12, 4, 10)),
        ...plays('a', 5, DateTime(2026, 11, 2, 10)),
        ...plays('b', 4, DateTime(2026, 11, 3, 10)),
        ...plays('c', 3, DateTime(2026, 11, 4, 10)),
      ];
      final library = _CountingLibrary(
        tracks: [
          for (final id in ['a', 'b', 'c']) track(id),
        ],
        albums: [
          for (final id in ['a', 'b', 'c']) album('album-$id'),
        ],
        artists: [
          for (final id in ['a', 'b', 'c']) artist('artist-$id'),
        ],
      );
      final attribution = _CountingAttribution(const {});
      final service = MagazineCoverService(
        library: library,
        qualifiedPlays: FakeQualifiedPlays(WriteLog(), playsList),
        playbackSessions: FakeSessions(WriteLog()),
        listeningSegments: FakeSegments(WriteLog()),
        releaseEligibility: FakeReleaseEligibility(),
        artistAttribution: attribution,
      );

      final issue = await service.load(referenceLocal: now);

      expect(attribution.loads, 1);
      expect(library.trackReads.values, everyElement(1));
      final song = issue.outcomes
          .firstWhere((o) => o.template == MagazineCoverTemplate.song)
          .cover!;
      expect(song.subject.entityId, 'a');
      expect(song.qualifiedStreams, 6);
      final artistCover = issue.outcomes
          .firstWhere((o) => o.template == MagazineCoverTemplate.artist)
          .cover!;
      expect(artistCover.subject.entityId, 'artist-a');
      expect(
        artistCover.facts
            .firstWhere((f) => f.kind == MagazineFactKind.artistTopSong)
            .subject!
            .entityId,
        'a',
      );

      // A second load reads them afresh.
      await service.load(referenceLocal: now);
      expect(attribution.loads, 2);
      expect(library.trackReads.values, everyElement(2));
    });
  });

  group('Refresh requests made during a load share one reload', () {
    test('four requests while loading start exactly one more load', () async {
      var coverLoads = 0;
      var continueLoads = 0;
      var heavyLoads = 0;
      Completer<void>? hold = Completer<void>();
      final controller = HomecomingController(
        covers: ({required referenceLocal, required charts}) async {
          coverLoads++;
          await hold?.future;
          return threeCoverIssue();
        },
        continueListening:
            ({required referenceLocal, excludeSongId, dismissals}) async {
              continueLoads++;
              return continueSnapshot();
            },
        heavyRotation: ({required referenceLocal}) async {
          heavyLoads++;
          return rotationSnapshot();
        },
        chartWeeks: RepositoryFinalizedChartWeeksReader(
          ReadOnlyChartStore([
            chartWeek(DateTime.utc(2026, 11, 22)),
            chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
          ]),
        ),
        now: () => homeNow,
      );
      addTearDown(controller.dispose);

      final first = controller.load();
      await pumpEventQueue();
      final refreshes = [for (var i = 0; i < 4; i++) controller.refresh()];
      await pumpEventQueue();
      expect(coverLoads, 1, reason: 'nothing new starts during the load');

      hold.complete();
      hold = null;
      await first;
      await Future.wait(refreshes);

      expect(coverLoads, 2);
      expect(continueLoads, 2);
      expect(heavyLoads, 2);
      expect(controller.cover.isReady, isTrue);
      expect(controller.cover.refreshing, isFalse);

      // A refresh after that one has started is its own reload.
      await controller.refresh();
      expect(coverLoads, 3);
    });

    test(
      'a request during the shared reload waits and reloads again',
      () async {
        var coverLoads = 0;
        final holds = <Completer<void>>[];
        final controller = HomecomingController(
          covers: ({required referenceLocal, required charts}) async {
            coverLoads++;
            final hold = Completer<void>();
            holds.add(hold);
            await hold.future;
            return threeCoverIssue();
          },
          continueListening:
              ({required referenceLocal, excludeSongId, dismissals}) async =>
                  continueSnapshot(),
          heavyRotation: ({required referenceLocal}) async =>
              rotationSnapshot(),
          chartWeeks: RepositoryFinalizedChartWeeksReader(
            ReadOnlyChartStore([chartWeek(DateTime.utc(2026, 11, 22))]),
          ),
          now: () => homeNow,
        );
        addTearDown(controller.dispose);

        final first = controller.load();
        await pumpEventQueue();
        final shared = controller.refresh();
        holds[0].complete();
        await first;
        await pumpEventQueue();
        expect(coverLoads, 2, reason: 'the shared reload is running');

        final later = controller.refresh();
        await pumpEventQueue();
        expect(coverLoads, 2, reason: 'it waits for the running reload');
        holds[1].complete();
        await shared;
        await pumpEventQueue();
        expect(coverLoads, 3);
        holds[2].complete();
        await later;
        expect(controller.cover.isReady, isTrue);
      },
    );
  });

  group('Music Headlines tells Home only of real changes', () {
    HomecomingController controllerWith(FakeMomentsReader moments) =>
        HomecomingController(
          covers: ({required referenceLocal, required charts}) async =>
              threeCoverIssue(),
          continueListening:
              ({required referenceLocal, excludeSongId, dismissals}) async =>
                  continueSnapshot(),
          heavyRotation: ({required referenceLocal}) async =>
              rotationSnapshot(),
          chartWeeks: RepositoryFinalizedChartWeeksReader(
            ReadOnlyChartStore([chartWeek(DateTime.utc(2026, 11, 22))]),
          ),
          moments: moments,
          now: () => homeNow,
        );

    test('unrelated Charts changes are not passed on; a new list, or a new '
        'status, is', () async {
      final moments = FakeMomentsReader(PublishedMoments.loading);
      final controller = controllerWith(moments);
      addTearDown(controller.dispose);
      await controller.load();
      var told = 0;
      controller.addListener(() => told++);

      // The source finishes loading: Home is told.
      final stories = headlineStories();
      moments.value = PublishedMoments.ready(stories);
      expect(told, 1);
      expect(controller.headlines.value, hasLength(4));

      // Twenty notifications for other changes (chart type, week, paging):
      // the same status and the same list, so nothing to tell.
      for (var i = 0; i < 20; i++) {
        moments.value = PublishedMoments.ready(stories);
      }
      expect(told, 1);

      // A recomposed list is a change.
      final next = headlineStories().take(2).toList();
      moments.value = PublishedMoments.ready(next);
      expect(told, 2);
      expect(controller.headlines.value, hasLength(2));

      // So is a failure.
      moments.value = PublishedMoments.failed;
      expect(told, 3);
      expect(controller.headlines.hasFailed, isTrue);
    });

    test('before the first load every change is passed on, unread', () async {
      final moments = FakeMomentsReader();
      final controller = controllerWith(moments);
      addTearDown(controller.dispose);
      var told = 0;
      controller.addListener(() => told++);

      moments.value = PublishedMoments.ready(headlineStories());
      moments.value = PublishedMoments.ready(headlineStories());
      expect(told, 2);
      expect(moments.reads, 0);
    });
  });
}
