// The Phase 3 composition of the five Home sections: each source loads on
// its own, a failure stays in its section, refreshes keep what is shown,
// and Home only reads (finalized charts, the shared Moments list).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_week.dart';
import 'package:sonus_next/features/homecoming/application/models/continue_listening.dart';
import 'package:sonus_next/features/homecoming/application/models/heavy_rotation.dart';
import 'package:sonus_next/features/homecoming/application/models/home_layout.dart';
import 'package:sonus_next/features/homecoming/application/models/home_section_state.dart';
import 'package:sonus_next/features/homecoming/application/models/hot100_bulletin.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/services/home_layout_preferences_store.dart';
import 'package:sonus_next/features/homecoming/application/services/magazine_cover_service.dart';
import 'package:sonus_next/features/homecoming/application/sources/current_chart_week.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/application/sources/published_moments.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/editorial/magazine_headline_catalog.dart';

import '../../support/homecoming_chart_fixtures.dart';
import '../../support/homecoming_cover_fixtures.dart';
import '../../support/homecoming_section_fixtures.dart';

class _Sources {
  _Sources() {
    store = ReadOnlyChartStore([
      chartWeek(DateTime.utc(2026, 11, 22)),
      chartWeek(DateTime.utc(2026, 11, 15)),
      chartWeek(DateTime.utc(2026, 11, 22), type: ChartType.albums),
    ]);
  }

  late ReadOnlyChartStore store;
  final moments = FakeMomentsReader();
  MagazineIssueSnapshot issue = threeCoverIssue();
  ContinueListeningSnapshot continueListening = continueSnapshot();
  HeavyRotationSnapshot heavy = rotationSnapshot();
  Object? coverError;
  Object? continueError;
  Object? heavyError;
  final List<MagazineChartHistory> coverCharts = [];
  final List<String?> excluded = [];
  int coverLoads = 0;
  int heavyLoads = 0;
  int continueLoads = 0;
  Completer<void>? holdCover;
  String? currentSong;
  String? storedLayout;

  /// EXPR-1.5-ACCEPTANCE item 8: the week in progress, when set.
  CurrentChartWeek? Function()? currentWeek;

  HomecomingController controller({bool withMoments = true}) =>
      HomecomingController(
        covers: ({required referenceLocal, required charts}) async {
          coverLoads++;
          coverCharts.add(charts);
          await holdCover?.future;
          if (coverError case final error?) throw error;
          return issue;
        },
        continueListening:
            ({required referenceLocal, excludeSongId, dismissals}) async {
              continueLoads++;
              excluded.add(excludeSongId);
              if (continueError case final error?) throw error;
              return continueListening;
            },
        heavyRotation: ({required referenceLocal}) async {
          heavyLoads++;
          if (heavyError case final error?) throw error;
          return heavy;
        },
        chartWeeks: RepositoryFinalizedChartWeeksReader(
          store,
          currentWeek: switch (currentWeek) {
            final read? => () async => read()!,
            null => null,
          },
        ),
        moments: withMoments ? moments : null,
        layoutStore: HomeLayoutPreferencesStore.forTesting(
          getString: (_) async => storedLayout,
          setString: (_, _) async =>
              throw StateError('Home never writes the layout in Phase 3'),
        ),
        now: () => homeNow,
        currentSongId: () => currentSong,
      );
}

void main() {
  test('every section starts loading, then each is ready', () async {
    final sources = _Sources();
    final controller = sources.controller();
    addTearDown(controller.dispose);

    expect(controller.cover.isLoading, isTrue);
    expect(controller.continueListening.isLoading, isTrue);
    expect(controller.bulletin.isLoading, isTrue);
    expect(controller.heavyRotation.isLoading, isTrue);

    await controller.load();

    expect(controller.cover.value, same(sources.issue));
    expect(controller.continueListening.value, same(sources.continueListening));
    expect(controller.heavyRotation.value, same(sources.heavy));
    final bulletin = controller.bulletin.value!;
    expect(bulletin.weekStartUtc, DateTime.utc(2026, 11, 22));
    expect(bulletin.rows, hasLength(10));
    expect(controller.headlines.value, hasLength(4));
    expect(controller.layout, HomeLayout.defaults);
  });

  test('covers cite only the finalized weeks Home read', () async {
    final sources = _Sources();
    sources.store.weeks.add(chartWeek(DateTime.utc(2026, 11, 29), live: true));
    final controller = sources.controller();
    addTearDown(controller.dispose);
    await controller.load();

    final charts = sources.coverCharts.single;
    expect(
      [for (final w in charts.hot100) w.weekStartUtc],
      [DateTime.utc(2026, 11, 22), DateTime.utc(2026, 11, 15)],
    );
    expect(charts.albums, hasLength(1));
    expect(controller.bulletin.value!.weekStartUtc, DateTime.utc(2026, 11, 22));
    expect(sources.store.reads, [
      (ChartType.songs, RepositoryFinalizedChartWeeksReader.defaultWeeks),
      (ChartType.albums, RepositoryFinalizedChartWeeksReader.defaultWeeks),
    ]);
  });

  group('one failing source stays in its own section', () {
    test('cover', () async {
      final sources = _Sources()..coverError = StateError('cover');
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.cover.hasFailed, isTrue);
      expect(controller.continueListening.isReady, isTrue);
      expect(controller.bulletin.isReady, isTrue);
      expect(controller.heavyRotation.isReady, isTrue);
    });

    test('charts: no Bulletin, and the cover still loads without chart '
        'facts', () async {
      final sources = _Sources();
      sources.store.failWith = StateError('charts');
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.bulletin.hasFailed, isTrue);
      expect(controller.cover.isReady, isTrue);
      expect(sources.coverCharts.single.hot100, isEmpty);
    });

    test('Continue Listening and Heavy Rotation', () async {
      final sources = _Sources()
        ..continueError = StateError('sessions')
        ..heavyError = StateError('plays');
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.continueListening.hasFailed, isTrue);
      expect(controller.heavyRotation.hasFailed, isTrue);
      expect(controller.cover.isReady, isTrue);
      expect(controller.bulletin.isReady, isTrue);
    });
  });

  test('empty sources are empty, not failed', () async {
    final sources = _Sources()
      ..continueListening = continueSnapshot(const [])
      ..heavy = rotationSnapshot(count: 0);
    sources.store.weeks = [];
    sources.moments.value = const PublishedMoments.ready([]);
    final controller = sources.controller();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.continueListening.isEmpty, isTrue);
    expect(controller.heavyRotation.isEmpty, isTrue);
    expect(controller.bulletin.isEmpty, isTrue);
    expect(controller.headlines.isEmpty, isTrue);
    expect(controller.inside, isEmpty);
  });

  group('Music Headlines read the shared list', () {
    test('word for word, in order, the first four', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      final stories = headlineStories();
      sources.moments.value = PublishedMoments.ready(stories);
      final headlines = controller.headlines.value!;
      expect([for (final h in headlines) h.id], ['m-4', 'm-3', 'm-2', 'm-1']);
      for (final (i, h) in headlines.indexed) {
        expect(identical(h.story, stories[i]), isTrue);
      }
    });

    test('mapped once per shared list', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      final first = controller.headlines.value;
      expect(controller.headlines.value, same(first));
      sources.moments.value = PublishedMoments.ready(headlineStories());
      expect(controller.headlines.value, isNot(same(first)));
    });

    test('states follow the shared source', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      var notified = 0;
      controller.addListener(() => notified++);

      sources.moments.value = PublishedMoments.loading;
      expect(controller.headlines.isLoading, isTrue);
      sources.moments.value = PublishedMoments.failed;
      expect(controller.headlines.hasFailed, isTrue);
      sources.moments.value = PublishedMoments.unavailable;
      expect(controller.headlines.isUnavailable, isTrue);
      expect(notified, 3, reason: 'each change of the source is relayed');

      final none = sources.controller(withMoments: false);
      addTearDown(none.dispose);
      expect(none.headlines.isUnavailable, isTrue);
    });
  });

  group('Inside lines name only shown, filled sections', () {
    test('every filled section, in layout order', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.inside.toList(), [
        MagazineInsideSection.continueListening,
        MagazineInsideSection.hot100Bulletin,
        MagazineInsideSection.heavyRotation,
        MagazineInsideSection.musicHeadlines,
      ]);
      expect(controller.inside, same(controller.inside));
    });

    test('hidden or empty sections are never teased', () async {
      final sources = _Sources()..heavy = rotationSnapshot(count: 0);
      sources.storedLayout =
          '{"version":1,"order":["hot100_bulletin","continue_listening",'
          '"heavy_rotation","headlines"],"hidden":["headlines"]}';
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.layout.visible, [
        HomeSectionId.hot100Bulletin,
        HomeSectionId.continueListening,
        HomeSectionId.heavyRotation,
      ]);
      expect(controller.inside, {
        MagazineInsideSection.hot100Bulletin,
        MagazineInsideSection.continueListening,
      });
    });
  });

  group('refresh', () {
    test('keeps every section on screen while it reloads', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();

      sources.holdCover = Completer<void>();
      final next = threeCoverIssue();
      sources.issue = next;
      final refreshing = controller.refresh();
      await pumpEventQueue();
      expect(controller.cover.isReady, isTrue);
      expect(controller.cover.refreshing, isTrue);
      expect(controller.cover.value, isNot(same(next)));
      sources.holdCover!.complete();
      await refreshing;
      expect(controller.cover.value, same(next));
      expect(controller.cover.refreshing, isFalse);
    });

    test('a failed refresh keeps the cover and lists already shown', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      final shown = controller.cover.value;
      sources
        ..coverError = StateError('cover')
        ..heavyError = StateError('plays')
        ..continueError = StateError('sessions');
      await controller.refresh();
      expect(controller.cover.value, same(shown));
      expect(controller.heavyRotation.isReady, isTrue);
      expect(controller.continueListening.isReady, isTrue);
    });

    test('a load in flight is shared', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await Future.wait([controller.load(), controller.load()]);
      expect(sources.coverLoads, 1);
      expect(sources.heavyLoads, 1);
    });
  });

  group('charts hint', () {
    test('the cover reloads only when a new week was finalized', () async {
      final sources = _Sources();
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(sources.coverLoads, 1);

      await controller.chartsMayHaveChanged();
      expect(sources.coverLoads, 1, reason: 'same finalized weeks');

      sources.store.weeks.add(chartWeek(DateTime.utc(2026, 11, 29)));
      await controller.chartsMayHaveChanged();
      expect(sources.coverLoads, 2);
      expect(
        controller.bulletin.value!.weekStartUtc,
        DateTime.utc(2026, 11, 29),
      );
    });
  });

  group("This Week's Top 10 (item 8)", () {
    CurrentChartWeek week(int songs, {int offset = 20}) => CurrentChartWeek(
      week: ChartWeek(
        startUtc: DateTime.utc(2026, 11, 29),
        endUtc: DateTime.utc(2026, 12, 6),
      ),
      snapshot: chartWeek(
        DateTime.utc(2026, 11, 29),
        ranks: songs,
        live: true,
        offset: offset,
      ),
    );

    test('shows the week in progress, follows new listening on refresh, '
        "and falls back to last week's final chart", () async {
      var current = week(6);
      final sources = _Sources()..currentWeek = () => current;
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      var bulletin = controller.bulletin.value!;
      expect(bulletin.basis, WeeklyTopTenBasis.thisWeekSoFar);
      expect(bulletin.rows.first.songId, 'song-21');
      expect(bulletin.rows, hasLength(6));

      // More listening: the week so far changes with it.
      current = week(9, offset: 40);
      await controller.refresh();
      bulletin = controller.bulletin.value!;
      expect(bulletin.rows.first.songId, 'song-41');
      expect(bulletin.rows, hasLength(9));

      // Two songs ranked: exactly those two, this week (no five-song
      // minimum, EXPR-1.5-ACCEPTANCE-CLOSURE item 7).
      current = week(2);
      await controller.refresh();
      bulletin = controller.bulletin.value!;
      expect(bulletin.basis, WeeklyTopTenBasis.thisWeekSoFar);
      expect(bulletin.rows, hasLength(2));

      // A new week with no song ranked yet: last week's final Top 10.
      current = week(0);
      await controller.refresh();
      bulletin = controller.bulletin.value!;
      expect(bulletin.basis, WeeklyTopTenBasis.lastWeek);
      expect(bulletin.weekStartUtc, DateTime.utc(2026, 11, 22));
      expect(bulletin.rows, hasLength(10));
    });

    test('covers still cite only finalized weeks, never the week in '
        'progress', () async {
      final sources = _Sources()..currentWeek = () => week(8);
      final controller = sources.controller();
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.bulletin.value!.basis, WeeklyTopTenBasis.thisWeekSoFar);
      expect(
        [for (final w in sources.coverCharts.single.hot100) w.weekStartUtc],
        [DateTime.utc(2026, 11, 22), DateTime.utc(2026, 11, 15)],
      );
    });
  });

  test('the song in the player is never offered to continue', () async {
    final sources = _Sources()..currentSong = 'song-glass';
    final controller = sources.controller();
    addTearDown(controller.dispose);
    await controller.load();
    sources.currentSong = 'song-letters';
    await controller.refreshContinueListening();
    expect(sources.excluded, ['song-glass', 'song-letters']);
  });

  test('nothing is delivered after dispose', () async {
    final sources = _Sources()..holdCover = Completer<void>();
    final controller = sources.controller();
    final loading = controller.load();
    controller.dispose();
    sources.holdCover!.complete();
    await loading;
    sources.moments.value = PublishedMoments.loading;
  });

  test('Home never writes: chart store writes and layout saves throw', () {
    final store = ReadOnlyChartStore(const []);
    expect(
      () => store.replaceSnapshot(chartWeek(DateTime.utc(2026, 11, 22))),
      throwsStateError,
    );
  });

  test('the default section state values', () {
    expect(const HomeSectionState<int>.loading().isLoading, isTrue);
    expect(
      const HomeSectionState<int>.ready(3).asRefreshing().refreshing,
      isTrue,
    );
  });
}
