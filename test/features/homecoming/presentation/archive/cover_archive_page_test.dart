// App Update 1.4: the Sonus Cover Archive pages. Reached from Settings ›
// Home; the week in progress above the finalized weeks, newest first;
// unpublished weeks with their reason; an issue's detail with only its
// stored facts; empty, loading and unavailable states; large text.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/homecoming/application/models/cover_archive.dart';
import 'package:sonus_next/features/homecoming/application/services/cover_archive_service.dart';
import 'package:sonus_next/features/homecoming/data/sqlite_cover_archive_repository.dart';
import 'package:sonus_next/features/homecoming/presentation/archive/cover_archive_page.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/home_settings_page.dart';
import 'package:sonus_next/features/homecoming/presentation/covers/magazine_cover_view.dart';

import '../../support/homecoming_fakes.dart';

class _MemoryStore implements CoverArchiveStore {
  _MemoryStore({this.state, this.issues = const [], this.gate});

  CoverArchiveState? state;
  List<CoverArchiveIssue> issues;
  final Completer<void>? gate;

  @override
  int get restoreGeneration => 0;

  @override
  Future<CoverArchiveState?> readState() async {
    await gate?.future;
    return state;
  }

  @override
  Future<CoverArchiveState> begin({
    required DateTime nowUtc,
    required CoverArchiveWeek firstWeek,
  }) async =>
      state ??= CoverArchiveState(activatedAtUtc: nowUtc, firstWeek: firstWeek);

  @override
  Future<List<CoverArchiveIssue>> readIssues() async => issues;

  @override
  Future<List<CoverArchiveIssue>> finalize(
    List<CoverArchiveIssue> decided, {
    required int restoreGeneration,
  }) async => const [];
}

final _now = DateTime(2026, 12, 9, 12); // Wed; this week is Dec 7 - 13
final _week = CoverArchiveWeek.containing(DateTime(2026, 11, 30));
final _earlier = CoverArchiveWeek.containing(DateTime(2026, 11, 23));

CoverArchiveIssue _issue({String? artwork}) => CoverArchiveIssue(
  week: _week,
  status: CoverArchiveStatus.published,
  issueNumber: 2,
  finalizedAtUtc: DateTime.utc(2026, 12, 7, 9),
  artistId: 'artist-1',
  artistName: 'dUSK & co.',
  artworkPath: artwork,
  headlineId: 'AR-001',
  headline: 'Front and center',
  streams: 1204,
  listeningTime: const Duration(hours: 6, minutes: 59),
  isOutrightLeader: true,
  topSongId: 'song-1',
  topSongTitle: 'Glass Hour',
  topSongStreams: 31,
  chart: CoverArchiveChartContext(
    weekStartUtc: DateTime.utc(2026, 11, 29, 12),
    weekEndUtc: DateTime.utc(2026, 12, 6, 12),
    songId: 'song-4',
    songTitle: 'Overpass',
    rank: 4,
  ),
);

CoverArchiveService _service(_MemoryStore store) {
  final writes = WriteLog();
  return CoverArchiveService(
    store: store,
    library: FakeLibrary(),
    qualifiedPlays: FakeQualifiedPlays(writes),
    playbackSessions: FakeSessions(writes),
    listeningSegments: FakeSegments(writes),
    now: () => _now,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  CoverArchiveService? service,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    Provider<CoverArchiveService?>.value(
      value: service,
      child: MaterialApp(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
}

void main() {
  // B3 S7: finalized issues keep their look. They are drawn in the theme's
  // colours, never the live covers' category inks, so changing the inks
  // never recolours an archived issue.
  testWidgets('an archived issue never uses the cover inks', (tester) async {
    await _pump(tester, CoverArchiveIssuePage(issue: _issue()));
    final inks = {
      MagazineCoverColors.artist,
      MagazineCoverColors.song,
      MagazineCoverColors.album,
    };
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(inks.contains(text.style?.color), isFalse, reason: text.data);
    }
  });

  test('wording: week ranges, counts and dates', () {
    expect(CoverArchiveCopy.weekRange(_week), 'Nov 30 – Dec 6, 2026');
    expect(
      CoverArchiveCopy.weekRange(CoverArchiveWeek.containing(_now)),
      'Dec 7 – 13, 2026',
    );
    expect(
      CoverArchiveCopy.weekRange(
        CoverArchiveWeek.containing(DateTime(2026, 12, 30)),
      ),
      'Dec 28, 2026 – Jan 3, 2027',
    );
    expect(CoverArchiveCopy.streams(1), '1 stream');
    expect(CoverArchiveCopy.streams(1204), '1,204 streams');
    expect(
      CoverArchiveCopy.listened(const Duration(hours: 6, minutes: 59)),
      '6 hours listened',
    );
    expect(
      CoverArchiveCopy.listened(const Duration(minutes: 42)),
      '42 minutes listened',
    );
    expect(CoverArchiveCopy.listened(const Duration(seconds: 40)), isNull);
  });

  testWidgets('Settings › Home opens the Cover Archive', (tester) async {
    final store = _MemoryStore();
    await _pump(tester, const HomeSettingsPage(), service: _service(store));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-settings-cover-archive')),
      100,
    );
    expect(find.text(CoverArchiveCopy.settingsDetail), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home-settings-cover-archive')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cover-archive-page')), findsOneWidget);
  });

  testWidgets('a new archive: this week in progress, the empty state, and '
      'when it began', (tester) async {
    final store = _MemoryStore();
    await _pump(tester, const CoverArchivePage(), service: _service(store));
    await tester.pumpAndSettle();
    expect(find.text('This week · Dec 7 – 13, 2026'), findsOneWidget);
    expect(find.text(CoverArchiveCopy.inProgress), findsOneWidget);
    expect(find.byKey(const ValueKey('cover-archive-empty')), findsOneWidget);
    expect(
      find.text('Archive started the week of Dec 7 – 13, 2026.'),
      findsOneWidget,
    );
    expect(store.state!.firstWeek, CoverArchiveWeek.containing(_now));
  });

  testWidgets('finalized weeks newest first: published issues with their '
      'number, artist and headline; unpublished weeks with their reason; '
      'an issue opens its detail with only its stored facts', (tester) async {
    final store = _MemoryStore(
      state: CoverArchiveState(
        activatedAtUtc: DateTime.utc(2026, 11, 25),
        firstWeek: _earlier,
        decidedThrough: _week,
        lastIssueNumber: 2,
      ),
      issues: [
        _issue(),
        CoverArchiveIssue.unpublished(
          week: _earlier,
          reason: CoverArchiveUnpublishedReason.belowThreshold,
          finalizedAtUtc: DateTime.utc(2026, 11, 30, 9),
        ),
      ],
    );
    final semantics = tester.ensureSemantics();
    await _pump(tester, const CoverArchivePage(), service: _service(store));
    await tester.pumpAndSettle();

    final published = find.byKey(ValueKey('cover-archive-week-${_week.id}'));
    final unpublished = find.byKey(
      ValueKey('cover-archive-week-${_earlier.id}'),
    );
    expect(
      tester.getTopLeft(published).dy,
      lessThan(tester.getTopLeft(unpublished).dy),
    );
    expect(find.text('dUSK & co.'), findsOneWidget);
    expect(
      find.text('No. 2 · Nov 30 – Dec 6, 2026\nFRONT AND CENTER'),
      findsOneWidget,
    );
    expect(
      find.text('Not published · not enough listening that week'),
      findsOneWidget,
    );
    expect(find.text('No. 3'), findsNothing);

    await tester.tap(published);
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('cover-archive-issue-${_week.id}')),
      findsOneWidget,
    );
    expect(find.text('SONUS COVER ARCHIVE · NO. 2'), findsOneWidget);
    expect(find.text('Top artist · Nov 30 – Dec 6, 2026'), findsOneWidget);
    expect(find.text('FRONT AND CENTER'), findsOneWidget);
    expect(CoverArchiveIssuePage.factsOf(_issue()), [
      '1,204 streams',
      '6 hours listened',
      'Most-played artist that week',
      'Most played: Glass Hour (31 streams)',
      'Overpass · #4 on the Sonus Hot 100, week of Nov 29',
    ]);
    for (final fact in [
      ...CoverArchiveIssuePage.factsOf(_issue()),
      'Finalized December 7, 2026',
    ]) {
      await tester.scrollUntilVisible(
        find.text(fact),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(fact), findsOneWidget);
    }
    // The headline is read in sentence case; the chart in words.
    expect(find.bySemanticsLabel(RegExp('Front and center')), findsWidgets);
    expect(
      find.bySemanticsLabel(
        'Overpass was number 4 on the Sonus Hot 100, week of Nov 29',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('an issue without chart context or listening time claims '
      'neither; a missing picture shows the placeholder', (tester) async {
    final bare = CoverArchiveIssue(
      week: _week,
      status: CoverArchiveStatus.published,
      issueNumber: 1,
      finalizedAtUtc: DateTime.utc(2026, 12, 7),
      artistId: 'a',
      artistName: 'Ines Vale',
      artworkPath: 'Z:/missing.png',
      headlineId: 'AR-002',
      headline: 'Center stage',
      streams: 3,
    );
    expect(CoverArchiveIssuePage.factsOf(bare), ['3 streams']);
    await _pump(tester, CoverArchiveIssuePage(issue: bare));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('3 streams'), 100);
    expect(find.text('3 streams'), findsOneWidget);
    expect(find.textContaining('Hot 100'), findsNothing);
  });

  testWidgets('loading, then unavailable without an archive', (tester) async {
    final gate = Completer<void>();
    await _pump(
      tester,
      const CoverArchivePage(),
      service: _service(_MemoryStore(gate: gate)),
    );
    await tester.pump();
    expect(find.bySemanticsLabel(CoverArchiveCopy.loading), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cover-archive-list')), findsOneWidget);

    await _pump(tester, const CoverArchivePage(key: ValueKey('none')));
    await tester.pumpAndSettle();
    expect(find.text(CoverArchiveCopy.unavailable), findsOneWidget);
  });

  testWidgets('large text: no overflow on a small screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final store = _MemoryStore(
      state: CoverArchiveState(
        activatedAtUtc: DateTime.utc(2026, 11, 25),
        firstWeek: _week,
        decidedThrough: _week,
        lastIssueNumber: 2,
      ),
      issues: [_issue()],
    );
    await _pump(
      tester,
      const CoverArchivePage(),
      service: _service(store),
      textScale: 2,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await _pump(tester, CoverArchiveIssuePage(issue: _issue()), textScale: 2);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
