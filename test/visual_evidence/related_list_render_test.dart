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
import 'package:sonus_next/features/charts/presentation/editorial/moment_visuals.dart';
import 'package:sonus_next/features/charts/presentation/pages/moment_story_page.dart';
import 'package:sonus_next/features/library/domain/entities/library_organization.dart';

import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';
import '../visual_baselines/support/generated_artwork.dart';

/// Evidence for the story's Related section (owner direction 2026-12-10):
/// an editorial list (small pictures, title, artist, a short line on why,
/// fine rules), never the story's own song, at S26 size, 1x and 2x text
/// and High Contrast. The input deliberately includes the story's song,
/// its own Single and a duplicate; none of them shows. Writes PNGs only
/// with --dart-define=SONUS_EVIDENCE_OUT.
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
      for (var i = 0; i < 5; i++)
        ChartDayStanding(
          dayStartLocal: today.subtract(Duration(days: 5 - i)),
          rank: 20 - i * 3,
        ),
    ],
    totals: const ChartDayTotals(chartDays: 5, hot100Days: 5),
    peakRank: 3,
    currentRank: 3,
  );

  List<MomentRelatedLink> related() {
    final art = BaselineArtworkFiles.ensure();
    MomentRelatedLink link(
      String kind,
      String title,
      BaselineArtwork cover, {
      String? id,
      String? artist = 'Madison Beer',
      required String context,
    }) => MomentRelatedLink(
      kind: kind,
      id: id,
      title: title,
      subtitle: '$kind • Madison Beer',
      artist: kind == 'Artist' ? null : artist,
      context: context,
      image: MomentImage(
        kind: kind == 'Artist'
            ? MomentImageKind.portrait
            : MomentImageKind.cover,
        entityId: id ?? title,
        path: art.path(cover),
      ),
      onOpen: () {},
    );
    return [
      // The story's own song, and its own Single: never shown.
      link(
        'Song',
        'angel wings',
        BaselineArtwork.warmCover,
        id: 'song-angel',
        context: 'Also on Locket',
      ),
      link(
        'Single',
        'angel wings - Single',
        BaselineArtwork.coolPortrait,
        context: "The single it's on",
      ),
      link(
        'Song',
        'Spinnin',
        BaselineArtwork.warmCover,
        id: 'song-spin',
        context: MomentRelatedLink.songContext(
          sameAlbum: true,
          albumTitle: 'Locket',
        ),
      ),
      // A duplicate link: shown once.
      link(
        'Song',
        'Spinnin',
        BaselineArtwork.warmCover,
        id: 'song-spin',
        context: 'Also on Locket',
      ),
      link(
        'Song',
        'Bittersweet (Live at the Greek Theatre, Los Angeles)',
        BaselineArtwork.warmCover,
        id: 'song-bitter',
        context: MomentRelatedLink.songContext(
          sameAlbum: true,
          albumTitle: 'Locket',
        ),
      ),
      link(
        'Album',
        'Locket',
        BaselineArtwork.warmCover,
        context: MomentRelatedLink.releaseContext('Album', songStory: true),
      ),
      link(
        'Artist',
        'Madison Beer',
        BaselineArtwork.neutralPortrait,
        context: 'Artist',
      ),
    ];
  }

  for (final (name, spec, scale) in [
    ('neon', const SonusAppearanceSpec(), 1.0),
    ('neon_2x', const SonusAppearanceSpec(), 2.0),
    ('hc', const SonusAppearanceSpec(highContrast: true), 1.0),
  ]) {
    testWidgets('related list $name', (tester) async {
      setDevice(tester);
      final links = await tester.runAsync(() async => related());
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
            related: links!,
            changes: LibraryChangeSignal(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byKey(
        const ValueKey<String>('moment-story-related-list'),
      );
      await tester.scrollUntilVisible(
        list,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.runAsync(
        () => Scrollable.ensureVisible(
          tester.element(find.text('Related')),
          alignment: 0.15,
          duration: Duration.zero,
        ),
      );
      for (var round = 0; round < 6; round++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: list, matching: find.text('angel wings')),
        findsNothing,
      );
      expect(
        find.descendant(of: list, matching: find.byType(InkWell)),
        findsNWidgets(4),
      );
      await _shot(tester, 'related_list_$name');
    });
  }
}
