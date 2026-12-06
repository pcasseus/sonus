// Regression tests for the App Update 1.4 cold-start fixes (startup pass,
// 2026-12-05). At launch the Living Magazine's reads queue on one database
// behind the app's other startup work (Insights, the original Home,
// Charts): each read that has to wait for another read first waits its
// turn again. Measured on a copy of the owner's library (desktop, whole app
// mounted), the cover was ready only after ~445 statements from every
// caller had been issued, behind two serial chains: the finalized charts
// (~26 reads one after another) and then the cover's own (~45).
//
// These tests pin the fixes by counting "rounds": every read waits until
// the test releases all reads then waiting, together. The rounds a load
// needs are the reads on its critical path, which is what a busy database
// multiplies. The results must be exactly the ones before.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/analytics/application/services/listening_artist_attribution.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_listening_segment.dart';
import 'package:sonus_next/features/analytics/domain/entities/playback_session.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_month.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

import '../support/homecoming_chart_fixtures.dart';
import '../support/homecoming_fakes.dart';
import '../support/homecoming_section_fixtures.dart';

/// Holds every read until [drive] releases the reads waiting at that
/// moment, all together, as one round.
class _Rounds {
  final List<void Function()> _waiting = [];

  Future<T> read<T>(Future<T> Function() body) {
    final result = Completer<T>();
    _waiting.add(
      () => body().then(result.complete, onError: result.completeError),
    );
    return result.future;
  }

  /// Runs [work] to the end; returns the rounds it needed.
  Future<int> drive(Future<Object?> work) async {
    var done = false;
    unawaited(work.whenComplete(() => done = true).then<void>((_) {}));
    var rounds = 0;
    while (true) {
      await Future<void>.delayed(Duration.zero);
      if (done) return rounds;
      if (_waiting.isEmpty) throw StateError('nothing to release');
      final batch = List.of(_waiting);
      _waiting.clear();
      rounds++;
      for (final release in batch) {
        release();
      }
    }
  }
}

class _RoundLibrary extends FakeLibrary {
  _RoundLibrary(this.rounds, {super.tracks, super.albums, super.artists});

  final _Rounds rounds;

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) => rounds.read(() => super.getTracks(order: order));

  @override
  Future<LibraryTrack?> getTrackById(String songId) =>
      rounds.read(() => super.getTrackById(songId));

  @override
  Future<List<LibraryTrack>> getTracksByArtistId(
    String artistId, {
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) => rounds.read(() => super.getTracksByArtistId(artistId, order: order));

  @override
  Future<List<LibraryTrack>> getTracksByAlbumId(String albumId) =>
      rounds.read(() => super.getTracksByAlbumId(albumId));

  @override
  Future<List<LibraryAlbum>> getAlbums() => rounds.read(super.getAlbums);

  @override
  Future<LibraryAlbum?> getAlbumById(String albumId) =>
      rounds.read(() => super.getAlbumById(albumId));

  @override
  Future<LibraryArtist?> getArtistById(String artistId) =>
      rounds.read(() => super.getArtistById(artistId));
}

class _RoundPlays extends FakeQualifiedPlays {
  _RoundPlays(this.rounds, List<QualifiedPlay> plays)
    : super(WriteLog(), plays);

  final _Rounds rounds;

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) => rounds.read(
    () => super.getAll(
      qualifiedAtOrAfter: qualifiedAtOrAfter,
      qualifiedBefore: qualifiedBefore,
    ),
  );
}

class _RoundSessions extends FakeSessions {
  _RoundSessions(this.rounds) : super(WriteLog());

  final _Rounds rounds;

  @override
  Future<List<PlaybackSession>> getAll({
    DateTime? startedAtOrAfter,
    DateTime? startedBefore,
  }) => rounds.read(
    () => super.getAll(
      startedAtOrAfter: startedAtOrAfter,
      startedBefore: startedBefore,
    ),
  );
}

class _RoundSegments extends FakeSegments {
  _RoundSegments(this.rounds) : super(WriteLog());

  final _Rounds rounds;

  @override
  Future<List<PlaybackListeningSegment>> getAll({DateTime? startedBefore}) =>
      rounds.read(() => super.getAll(startedBefore: startedBefore));
}

class _RoundEligibility extends FakeReleaseEligibility {
  _RoundEligibility(this.rounds, [super.singles]);

  final _Rounds rounds;

  @override
  Future<Set<String>> excludedAlbumIds() => rounds.read(super.excludedAlbumIds);
}

class _RoundAttribution extends FakeAttribution {
  _RoundAttribution(this.rounds) : super(const {});

  final _Rounds rounds;

  @override
  Future<ArtistAttributor> load() => rounds.read(super.load);
}

final DateTime _now = DateTime(2026, 12, 10, 12);

/// An issue with all three covers, from both months, with a single that is
/// never an Album cover and a Hot 100 week the Song cover cites.
MagazineCoverService _service(_Rounds rounds) {
  final playsList = [
    ...plays('song-1', 6, DateTime(2026, 12, 2, 10)),
    ...plays('song-2', 4, DateTime(2026, 12, 3, 10)),
    ...plays('song-3', 3, DateTime(2026, 12, 4, 10)),
    // A single: its release leads the albums, but never makes an Album
    // cover (D2).
    ...plays('single-a', 4, DateTime(2026, 12, 5, 10), albumId: 'album-single'),
    ...plays('single-b', 4, DateTime(2026, 12, 6, 10), albumId: 'album-single'),
    ...plays('song-1', 5, DateTime(2026, 11, 2, 10)),
    ...plays('song-2', 4, DateTime(2026, 11, 3, 10)),
    ...plays('song-4', 3, DateTime(2026, 11, 4, 10)),
  ];
  final ids = ['song-1', 'song-2', 'song-3', 'song-4'];
  return MagazineCoverService(
    library: _RoundLibrary(
      rounds,
      tracks: [
        for (final id in ids) track(id),
        for (final id in ['single-a', 'single-b'])
          track(id, albumId: 'album-single'),
      ],
      albums: [
        for (final id in [...ids, 'single']) album('album-$id'),
      ],
      artists: [
        for (final id in [...ids, 'single-a', 'single-b']) artist('artist-$id'),
      ],
    ),
    qualifiedPlays: _RoundPlays(rounds, playsList),
    playbackSessions: _RoundSessions(rounds),
    listeningSegments: _RoundSegments(rounds),
    releaseEligibility: _RoundEligibility(rounds, {'album-single'}),
    artistAttribution: _RoundAttribution(rounds),
    releaseFormats: () =>
        rounds.read(() async => {'album-single': ReleaseFormat.single}),
  );
}

final MagazineChartHistory _charts = MagazineChartHistory(
  hot100: [chartWeek(DateTime.utc(2026, 12, 1))],
);

/// Everything an issue shows and why, to compare two loads.
String _describe(MagazineIssueSnapshot issue) => [
  'month ${issue.issue.month}',
  for (final o in issue.outcomes)
    '${o.template.name}: current ${o.currentEntries}/${o.currentLeaderStreams}'
        ' previous ${o.previousEntries}/${o.previousLeaderStreams}'
        ' need ${o.requiredCurrentEntries} omitted ${o.omittedForMissingName}',
  for (final cover in issue.covers)
    switch (cover) {
      RankedMagazineCover() =>
        '${cover.template.name} ${cover.subject.entityId} '
            '"${cover.subject.title}" ${cover.featuredMonth} '
            '${cover.status.name} ${cover.eligibility.name} '
            'streams ${cover.qualifiedStreams} outright '
            '${cover.isOutrightLeader} withheld ${cover.chartFactsWithheld} '
            'format ${cover.subject.releaseFormat} facts '
            '${[for (final f in cover.facts) '${f.kind.name}:${f.count}:${f.duration}:${f.subject?.entityId}:${f.chartWeeks}']}',
      _ => '$cover',
    },
].join('\n');

void main() {
  group('the cover load', () {
    test('reads what does not depend on another read together: at most 8 '
        'rounds (24 before), with the same issue', () async {
      final rounds = _Rounds();
      final service = _service(rounds);
      final load = service.load(referenceLocal: _now, charts: _charts);
      final needed = await rounds.drive(load);
      final issue = await load;
      // ignore: avoid_print
      print('cover load rounds: $needed');

      expect(
        issue.covers.map((c) => (c as RankedMagazineCover).template),
        MagazineCoverTemplate.values,
      );
      final song = issue.covers[1] as RankedMagazineCover;
      expect(song.subject.entityId, 'song-1');
      expect(
        song.facts.map((f) => f.kind),
        contains(MagazineFactKind.hot100Peak),
      );
      final album = issue.covers[2] as RankedMagazineCover;
      expect(album.subject.entityId, 'album-song-1', reason: 'never a single');
      // Before: 24 rounds (each read after the one before it).
      expect(needed, lessThanOrEqualTo(8));
    });

    test('begun before the charts are known, it gives the same issue and '
        'waits for the charts only to cite them', () async {
      final rounds = _Rounds();
      final reference = await () async {
        final load = _service(
          rounds,
        ).load(referenceLocal: _now, charts: _charts);
        await rounds.drive(load);
        return _describe(await load);
      }();

      final charts = Completer<MagazineChartHistory>();
      final early = _service(
        rounds,
      ).loadWhileChartsLoad(referenceLocal: _now, charts: charts.future);
      var finished = false;
      unawaited(early.then((_) => finished = true));
      // Every read is done, but the Song and Album covers wait for the
      // charts they may cite.
      while (true) {
        await Future<void>.delayed(Duration.zero);
        if (rounds._waiting.isEmpty) break;
        final batch = List.of(rounds._waiting);
        rounds._waiting.clear();
        for (final release in batch) {
          release();
        }
      }
      expect(finished, isFalse);
      charts.complete(_charts);
      await rounds.drive(early);
      expect(_describe(await early), reference);
    });
  });

  group('the finalized charts', () {
    test('both charts are read together, the Hot 100 first', () async {
      final store = _GatedChartStore();
      final reader = RepositoryFinalizedChartWeeksReader(store);
      final read = reader.read();
      await Future<void>.delayed(Duration.zero);
      // Before: the albums read began only once the Hot 100 was read.
      expect(store.requested, [ChartType.songs, ChartType.albums]);
      store.releaseAll([chartWeek(DateTime.utc(2026, 12, 1))]);
      final weeks = await read;
      expect(weeks.hot100, hasLength(1));
      expect(weeks.albums, isEmpty);
    });

    test('a failing albums read while the Hot 100 is read is reported once, '
        'as the read error, and never as uncaught', () async {
      final store = _GatedChartStore();
      final read = RepositoryFinalizedChartWeeksReader(store).read();
      await Future<void>.delayed(Duration.zero);
      store.fail(ChartType.albums, StateError('albums'));
      await Future<void>.delayed(Duration.zero);
      store.release(ChartType.songs, const []);
      await expectLater(read, throwsStateError);
    });
  });

  group('the controller', () {
    test('starts the cover while the finalized charts are read; the cover '
        'cites the weeks read', () async {
      final weeksRead = Completer<FinalizedChartWeeks>();
      final events = <String>[];
      MagazineChartHistory? cited;
      final controller = HomecomingController(
        covers: ({required referenceLocal, required charts}) =>
            throw StateError('the early loader is used'),
        coversWhileChartsLoad:
            ({required referenceLocal, required charts}) async {
              events.add('cover started');
              cited = await charts;
              events.add('cover has charts');
              return MagazineIssueSnapshot(
                issue: MagazineIssue(month: MagazineMonth(2026, 12)),
                covers: const [WelcomeMagazineCover()],
                outcomes: const [],
              );
            },
        continueListening:
            ({required referenceLocal, excludeSongId, dismissals}) async =>
                continueSnapshot(),
        heavyRotation: ({required referenceLocal}) async => rotationSnapshot(),
        chartWeeks: _CompleterWeeks(weeksRead, events),
        now: () => _now,
      );
      addTearDown(controller.dispose);

      final load = controller.load();
      await Future<void>.delayed(Duration.zero);
      expect(events, ['cover started', 'charts read started']);
      expect(controller.cover.isLoading, isTrue);

      final weeks = FinalizedChartWeeks(
        hot100: [chartWeek(DateTime.utc(2026, 12, 1))],
      );
      weeksRead.complete(weeks);
      await load;
      expect(events.last, 'cover has charts');
      expect(cited!.hot100, same(weeks.hot100));
      expect(controller.cover.isReady, isTrue);
      expect(controller.bulletin.isReady, isTrue);
    });

    test(
      'a failed charts read: the cover still loads, citing no chart',
      () async {
        MagazineChartHistory? cited;
        final controller = HomecomingController(
          covers: ({required referenceLocal, required charts}) =>
              throw StateError('the early loader is used'),
          coversWhileChartsLoad:
              ({required referenceLocal, required charts}) async {
                cited = await charts;
                return MagazineIssueSnapshot(
                  issue: MagazineIssue(month: MagazineMonth(2026, 12)),
                  covers: const [WelcomeMagazineCover()],
                  outcomes: const [],
                );
              },
          continueListening:
              ({required referenceLocal, excludeSongId, dismissals}) async =>
                  continueSnapshot(),
          heavyRotation: ({required referenceLocal}) async =>
              rotationSnapshot(),
          chartWeeks: _FailingWeeks(),
          now: () => _now,
        );
        addTearDown(controller.dispose);
        await controller.load();
        expect(controller.cover.isReady, isTrue);
        expect(controller.bulletin.isReady, isFalse);
        expect(cited!.hot100, isEmpty);
        expect(cited!.albums, isEmpty);
      },
    );

    test('of two cover loads, the one asked for last is shown, whichever '
        'finishes first', () async {
      final answers = <Completer<MagazineIssueSnapshot>>[];
      MagazineIssueSnapshot issueFor(MagazineMonth month) =>
          MagazineIssueSnapshot(
            issue: MagazineIssue(month: month),
            covers: const [WelcomeMagazineCover()],
            outcomes: const [],
          );
      final weeks = _QueuedWeeks();
      final controller = HomecomingController(
        covers: ({required referenceLocal, required charts}) {
          final answer = Completer<MagazineIssueSnapshot>();
          answers.add(answer);
          return answer.future;
        },
        coversWhileChartsLoad: ({required referenceLocal, required charts}) {
          final answer = Completer<MagazineIssueSnapshot>();
          answers.add(answer);
          return answer.future;
        },
        continueListening:
            ({required referenceLocal, excludeSongId, dismissals}) async =>
                continueSnapshot(),
        heavyRotation: ({required referenceLocal}) async => rotationSnapshot(),
        chartWeeks: weeks,
        now: () => _now,
      );
      addTearDown(controller.dispose);

      final load = controller.load();
      await Future<void>.delayed(Duration.zero);
      // The shared Charts source finishes a load meanwhile: Home reads the
      // weeks again before its first read is back.
      final hint = controller.chartsMayHaveChanged();
      weeks.answer(FinalizedChartWeeks.none);
      weeks.answer(
        FinalizedChartWeeks(hot100: [chartWeek(DateTime.utc(2026, 12, 1))]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(answers, hasLength(2));
      // The newer cover finishes first; the older one must not replace it.
      answers[1].complete(issueFor(MagazineMonth(2026, 12)));
      await Future<void>.delayed(Duration.zero);
      answers[0].complete(issueFor(MagazineMonth(2026, 11)));
      await load;
      await hint;
      expect(controller.cover.value!.issue.month, MagazineMonth(2026, 12));
    });
  });
}

class _CompleterWeeks implements FinalizedChartWeeksReader {
  _CompleterWeeks(this.result, this.events);

  final Completer<FinalizedChartWeeks> result;
  final List<String> events;

  @override
  Future<FinalizedChartWeeks> read() {
    events.add('charts read started');
    return result.future;
  }
}

class _FailingWeeks implements FinalizedChartWeeksReader {
  @override
  Future<FinalizedChartWeeks> read() async => throw StateError('charts');
}

/// Answers reads in the order they were made, when told to.
class _QueuedWeeks implements FinalizedChartWeeksReader {
  final List<Completer<FinalizedChartWeeks>> _reads = [];
  int _answered = 0;

  @override
  Future<FinalizedChartWeeks> read() {
    final read = Completer<FinalizedChartWeeks>();
    _reads.add(read);
    return read.future;
  }

  void answer(FinalizedChartWeeks weeks) => _reads[_answered++].complete(weeks);
}

/// A chart store whose reads wait until released.
class _GatedChartStore extends ReadOnlyChartStore {
  _GatedChartStore() : super(const []);

  final List<ChartType> requested = [];
  final Map<ChartType, Completer<List<ChartSnapshot>>> _pending = {};

  @override
  Future<List<ChartSnapshot>> getHistory(ChartType chartType, {int? limit}) {
    requested.add(chartType);
    return (_pending[chartType] = Completer<List<ChartSnapshot>>()).future;
  }

  void release(ChartType type, List<ChartSnapshot> weeks) =>
      _pending[type]!.complete([
        for (final week in weeks)
          if (week.chartType == type) week,
      ]);

  void fail(ChartType type, Object error) =>
      _pending[type]!.completeError(error);

  void releaseAll(List<ChartSnapshot> weeks) {
    for (final type in List.of(_pending.keys)) {
      release(type, weeks);
    }
  }
}
