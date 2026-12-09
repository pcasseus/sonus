// Render evidence for EXPR-1.5-ACCEPTANCE item 8: Homecoming's "This
// Week's Top 10" (the week in progress, ranked by its qualified streams,
// with movement against last week; and last week's final chart while the
// week has too few songs), collapsed and expanded, at the S26 Ultra and
// 360x780, text 1x and 2x. Writes PNGs only with
// --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/models/chart_week.dart';
import 'package:sonus_next/features/homecoming/application/models/magazine_cover.dart';
import 'package:sonus_next/features/homecoming/application/sources/current_chart_week.dart';
import 'package:sonus_next/features/homecoming/application/sources/finalized_chart_weeks.dart';
import 'package:sonus_next/features/homecoming/presentation/controllers/homecoming_controller.dart';
import 'package:sonus_next/features/homecoming/presentation/pages/homecoming_page.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/continue_listening_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/heavy_rotation_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/hot100_bulletin_section.dart';
import 'package:sonus_next/features/homecoming/presentation/sections/music_headlines_section.dart';

import '../features/homecoming/support/homecoming_chart_fixtures.dart';
import '../features/homecoming/support/homecoming_cover_fixtures.dart';
import '../features/homecoming/support/homecoming_page_fixtures.dart';
import '../features/homecoming/support/homecoming_playback_fakes.dart';
import '../features/homecoming/support/homecoming_section_fixtures.dart';
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

Future<void> _shot(WidgetTester tester, String name) async {
  expect(tester.takeException(), isNull, reason: name);
  if (_out.isEmpty) return;
  final element = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    final image = await captureImage(element);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_out/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

/// In the app shell, where the old section offered "View Full Sonus 100".
class _ShellActions extends RecordingActions {
  @override
  bool canOpenFullHot100(BuildContext context) => true;
}

const List<int> _streams = [14, 12, 11, 9, 8, 7, 6, 5, 5, 4, 3, 2];

/// Movement against last week, and last week's rank where it charted.
const List<(ChartMovement, int?)> _moves = [
  (ChartMovement.up, 3),
  (ChartMovement.down, 1),
  (ChartMovement.newEntry, null),
  (ChartMovement.same, 4),
  (ChartMovement.up, 9),
  (ChartMovement.reentry, null),
  (ChartMovement.down, 2),
  (ChartMovement.newEntry, null),
  (ChartMovement.up, 12),
  (ChartMovement.same, 10),
  (ChartMovement.down, 5),
  (ChartMovement.newEntry, null),
];

/// The week in progress (Sunday 29 November to Saturday 5 December, as
/// the page's fixed zone reads it), ranked by its streams so far.
CurrentChartWeek _thisWeek({required int songs}) {
  final start = DateTime.utc(2026, 11, 29);
  final end = start.add(const Duration(days: 7));
  return CurrentChartWeek(
    week: ChartWeek(startUtc: start, endUtc: end),
    snapshot: ChartSnapshot(
      id: 'chart_songs_live',
      chartType: ChartType.songs,
      weekStartUtc: start,
      weekEndUtc: end,
      finalizedAt: null,
      entries: [
        for (var i = 0; i < songs; i++)
          ChartEntry(
            entity: ChartEntitySnapshot(
              entityId: 'song-${(i + 3) % 12 + 1}',
              title: bulletinTitles[(i + 3) % 12],
              artistName: bulletinArtists[(i + 3) % 12],
            ),
            rank: i + 1,
            qualifiedStreamCount: _streams[i],
            lastQualifiedAt: start,
            previousFinalRank: _moves[i].$2,
            peakRank: i + 1,
            peakAchievedAt: start,
            weeksOnChart: 0,
            movement: _moves[i].$1,
          ),
      ],
    ),
  );
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required double scale,
  required CurrentChartWeek current,
  MagazineIssueSnapshot? issue,
}) async {
  final sources = HomePageSources();
  if (issue != null) sources.issue = issue;
  final home = HomecomingController(
    covers: ({required referenceLocal, required charts}) async => sources.issue,
    continueListening:
        ({required referenceLocal, excludeSongId, dismissals}) async =>
            sources.continueListening,
    heavyRotation: ({required referenceLocal}) async => sources.heavy,
    chartWeeks: RepositoryFinalizedChartWeeksReader(
      sources.store,
      currentWeek: () async => current,
    ),
    moments: sources.moments,
    now: () => homeNow,
  );
  addTearDown(home.dispose);
  await tester.runAsync(home.load);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: baselineTheme(const SonusAppearanceSpec()),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: ChangeNotifierProvider<HomecomingController?>.value(
          value: home,
          child: HomecomingPage(
            actions: _ShellActions(),
            now: () => DateTime.utc(2026, 12, 4, 21),
            toLocal: (instant) => instant.toUtc(),
          ),
        ),
      ),
    ),
  );
  await settleArtwork(tester);
}

final Finder _section = find.byKey(
  const ValueKey<String>('homecoming-section-bulletin'),
);
final Finder _expand = find.byKey(
  const ValueKey<String>('homecoming-bulletin-expand'),
);

Future<void> _toSection(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    _section,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  Scrollable.ensureVisible(tester.element(_section));
  await tester.pumpAndSettle();
}

void main() {
  for (final (device, size, ratio) in const [
    ('s26', s26UltraSize, s26UltraRatio),
    ('360x780', Size(360, 780), 3.0),
  ]) {
    for (final scale in const [1.0, 2.0]) {
      final tag = '${device}_text${scale.toInt()}x';

      testWidgets("This Week's Top 10, this week so far: $tag", (tester) async {
        setDevice(tester, size: size, ratio: ratio);
        await _pumpHome(tester, scale: scale, current: _thisWeek(songs: 12));
        await _toSection(tester);
        expect(find.text("This Week's Top 10"), findsOneWidget);
        expect(find.textContaining('This week so far'), findsOneWidget);
        expect(find.textContaining('Sonus 100'), findsNothing);
        await _shot(tester, '${tag}_collapsed');
        await tester.ensureVisible(_expand);
        await tester.pumpAndSettle();
        await tester.tap(_expand);
        await tester.pumpAndSettle();
        await _toSection(tester);
        await _shot(tester, '${tag}_expanded');
        await tester.ensureVisible(_expand);
        await tester.pumpAndSettle();
        await _shot(tester, '${tag}_expanded_end');
      });

      testWidgets("This Week's Top 10, last week's final chart: $tag", (
        tester,
      ) async {
        setDevice(tester, size: size, ratio: ratio);
        // No song ranked this week yet (EXPR-1.5-ACCEPTANCE-CLOSURE item 7).
        await _pumpHome(tester, scale: scale, current: _thisWeek(songs: 0));
        await _toSection(tester);
        expect(find.textContaining('Last week'), findsOneWidget);
        await _shot(tester, '${tag}_last_week_collapsed');
      });

      for (final songs in const [1, 2]) {
        testWidgets("This Week's Top 10, $songs song(s) this week: $tag", (
          tester,
        ) async {
          setDevice(tester, size: size, ratio: ratio);
          await _pumpHome(
            tester,
            scale: scale,
            current: _thisWeek(songs: songs),
          );
          await _toSection(tester);
          expect(find.textContaining('This week so far'), findsOneWidget);
          expect(find.textContaining('Last week'), findsNothing);
          await _shot(tester, '${tag}_this_week_${songs}_song');
        });
      }
    }
  }

  // Section numbers and their order around This Week's Top 10, read while
  // scrolling the whole magazine (the cover fills any viewport, so one tall
  // render cannot show them).
  testWidgets('Magazine section numbers run 01-04 in order', (tester) async {
    setDevice(tester);
    await _pumpHome(tester, scale: 1, current: _thisWeek(songs: 12));
    final seen = <String, int>{};
    void record() {
      for (final w in tester.widgetList<ContinueListeningSection>(
        find.byType(ContinueListeningSection),
      )) {
        seen['Continue Listening'] = w.number;
      }
      for (final w in tester.widgetList<Hot100BulletinSection>(
        find.byType(Hot100BulletinSection),
      )) {
        seen["This Week's Top 10"] = w.number;
      }
      for (final w in tester.widgetList<HeavyRotationSection>(
        find.byType(HeavyRotationSection),
      )) {
        seen['Heavy Rotation'] = w.number;
      }
      for (final w in tester.widgetList<MusicHeadlinesSection>(
        find.byType(MusicHeadlinesSection),
      )) {
        seen['Headlines'] = w.number;
      }
    }

    final scrollable = find.byType(Scrollable).first;
    for (var step = 0; step < 40; step++) {
      record();
      await tester.drag(scrollable, const Offset(0, -500));
      await tester.pumpAndSettle();
    }
    record();
    expect(seen, {
      'Continue Listening': 1,
      "This Week's Top 10": 2,
      'Heavy Rotation': 3,
      'Headlines': 4,
    });
    if (_out.isNotEmpty) {
      File('$_out/section_order.txt').writeAsStringSync('$seen');
    }
  });

  // A new Song cover teases the section by its new name (shown on the
  // artwork-safe field, where a side line is always readable).
  testWidgets("Song cover: Inside: This Week's Top 10", (tester) async {
    setDevice(tester);
    await _pumpHome(
      tester,
      scale: 1,
      current: _thisWeek(songs: 12),
      issue: issueOf([songCover()]),
    );
    await _shot(tester, 's26_text1x_song_cover_teaser');
  });
}
