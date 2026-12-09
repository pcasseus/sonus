import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/application/services/moment_chart_journey_service.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/services/all_time_history_replay.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_facts.dart';
import 'package:sonus_next/features/charts/presentation/pages/moment_story_page.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

/// EXPR-1.5-ACCEPTANCE evidence: the Chart Journey's Daily History and
/// Intraday views with gold climb rings, at S26 size, 1x and 2x text and
/// High Contrast. Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT.
class _Lookups implements MomentLookups {
  @override
  String? artistName(String artistId) => 'Madison Beer';
  @override
  ReleaseFormat? formatOf(String albumId) => ReleaseFormat.album;
  @override
  ReleaseFormat? songReleaseFormat(String songId) => ReleaseFormat.album;
  @override
  List<String> featuredOf(String songId) => const [];
  @override
  List<String> guestsOf(String songId) => const [];
  @override
  String? artistIdNamed(String name) => null;
  @override
  String? songCover(String songId) => null;
  @override
  String? releaseCover(String albumId) => null;
  @override
  String? currentSongCover(String songId) => null;
  @override
  String? currentReleaseCover(String albumId) => null;
  @override
  String? artistPortrait(String artistId) => null;
}

const _song = ChartEntitySnapshot(
  entityId: 'song-angel',
  title: 'angel wings',
  artistId: 'artist-madison',
  artistName: 'Madison Beer',
);

final _at = DateTime.utc(2026, 11, 6, 15);

ChartMomentEvent _event(
  ChartMomentScope scope,
  ChartMomentEventType type, {
  ChartEntitySnapshot entity = _song,
  ChartEntitySnapshot? related,
  int? previousRank,
  int? currentRank,
  int? threshold,
}) {
  final key = '${scope.name}|${type.name}|${entity.entityId}';
  return ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: 'play-1',
    chartType: ChartType.songs,
    scope: scope,
    eventType: type,
    entity: entity,
    relatedEntity: related,
    weekStartUtc: DateTime.utc(2026, 10, 25, 4),
    weekEndUtc: DateTime.utc(2026, 11, 1, 4),
    occurredAt: _at,
    createdAt: _at,
    previousRank: previousRank,
    currentRank: currentRank,
    threshold: threshold,
    previousPeakRank: 9,
    currentPeakRank: currentRank,
    qualifiedStreamCount: 30,
  );
}

MomentStory _story(List<ChartMomentEvent> events) => MomentEditorialDesk(
  lookups: _Lookups(),
  rules: ChartMomentRules(devicePolishFromUtc: DateTime.utc(2026, 11, 1)),
).compose(const ChartMomentFeedAggregator().aggregate(events)).first;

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

void main() {
  final story = _story([
    _event(
      ChartMomentScope.allTime,
      ChartMomentEventType.rankRise,
      previousRank: 20,
      currentRank: 3,
    ),
  ]);
  final local = _at.toLocal();
  final today = DateTime(local.year, local.month, local.day);
  final journey = MomentChartJourney(
    chartType: ChartType.songs,
    entityId: 'song-angel',
    days: [
      for (final (i, rank) in const [41, 37, 36, 22, 19, 18, 12].indexed)
        ChartDayStanding(
          dayStartLocal: today.subtract(Duration(days: 7 - i)),
          rank: rank,
        ),
    ],
    totals: const ChartDayTotals(chartDays: 7, hot100Days: 7),
    peakRank: 3,
    currentRank: 3,
    observations: [
      ChartRankObservation(
        rank: 12,
        at: today.subtract(const Duration(hours: 5)).toUtc(),
        previousRank: 18,
      ),
      // Today: +2, then +7 (gold at 5+, not at 10+).
      ChartRankObservation(
        rank: 10,
        at: today.add(const Duration(hours: 1)).toUtc(),
        previousRank: 12,
      ),
      ChartRankObservation(
        rank: 3,
        at: today.add(const Duration(hours: 2, minutes: 10)).toUtc(),
        previousRank: 10,
      ),
    ],
  );

  for (final (name, spec, scale) in [
    ('neon', const SonusAppearanceSpec(), 1.0),
    ('neon_1.3x', const SonusAppearanceSpec(), 1.3),
    ('neon_2x', const SonusAppearanceSpec(), 2.0),
    ('hc', const SonusAppearanceSpec(highContrast: true), 1.0),
    ('hc_2x', const SonusAppearanceSpec(highContrast: true), 2.0),
  ]) {
    testWidgets('chart journey $name', (tester) async {
      setDevice(tester);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: baselineTheme(spec),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              highContrast: spec.highContrast,
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: MomentStoryPage(
            story: story,
            now: today.add(const Duration(hours: 4)),
            journey: (_, _) async => journey,
            changes: LibraryChangeSignal(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(
        ValueKey<String>('moment-journey-views-${story.id}'),
      );
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      // The card's title at the top of the screen, under the back button.
      final title = find.text('Chart Journey');
      await tester.runAsync(
        () => Scrollable.ensureVisible(
          tester.element(title),
          alignment: 0.0,
          duration: Duration.zero,
        ),
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 90));
      await tester.pumpAndSettle();
      await _shot(tester, 'journey_daily_$name');
      // The labels under the chart, in full.
      final live = find.byKey(const ValueKey<String>('moment-journey-live'));
      await tester.runAsync(
        () => Scrollable.ensureVisible(
          tester.element(live),
          alignment: 0.85,
          duration: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      await _shot(tester, 'journey_daily_labels_$name');
      await tester.runAsync(
        () => Scrollable.ensureVisible(
          tester.element(title),
          alignment: 0.0,
          duration: Duration.zero,
        ),
      );
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 90));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Intraday'));
      await tester.pumpAndSettle();
      await _shot(tester, 'journey_intraday_$name');
      final five = find.byKey(
        const ValueKey<String>('moment-journey-threshold-5'),
      );
      if (five.evaluate().isEmpty) {
        // The compact climb filter: open its menu first.
        await tester.tap(
          find.byKey(ValueKey<String>('moment-journey-threshold-${story.id}')),
        );
        await tester.pumpAndSettle();
        await _shot(tester, 'journey_intraday_menu_$name');
      }
      await tester.tap(five);
      await tester.pumpAndSettle();
      await _shot(tester, 'journey_intraday_5plus_$name');
    });
  }
}
