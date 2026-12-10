// Render evidence for EXPR-1.5-ACCEPTANCE item 29: song stream milestone
// cards before the open-ended cadence's recorded start (today's
// publisher and words, unchanged) and after it (150, 200 and 1,050
// streams, by PulsePop). Real Moments cards from the editorial desk.
//
// EXPR-1.5-ACCEPTANCE-CLOSURE item 12: the album-edition, Deluxe-exclusive
// and artist speed-record lines the owner APPROVED on 2026-12-09, filled
// from real recorded milestone records (the Locket fixture by Ayo Nova) by
// the editorial desk and shown on the real Moments card.
//
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/presentation/editorial/milestone_record_stories.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/charts/presentation/news/moment_feed_cards.dart';
import 'package:sonus_next/features/charts/presentation/news/moment_post_card.dart';

import '../features/charts/presentation/editorial/moment_editorial_test.dart'
    as fixtures;
import '../support/device_layout.dart';
import '../visual_baselines/support/baseline_app.dart';

const String _out = String.fromEnvironment('SONUS_EVIDENCE_OUT');

final _start = DateTime.utc(2026, 12, 8, 12);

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

/// Song milestone stories at [at] (one per value, a minute apart).
List<MomentStory> _stories(List<int> values, DateTime at) =>
    MomentEditorialDesk(
      lookups: fixtures.FakeLookups(artists: {'artist-a': 'Name artist-a'}),
      rules: ChartMomentRules(
        activatedAtUtc: DateTime.utc(2026, 1, 1),
        milestoneCadenceFromUtc: _start,
      ),
    ).compose(
      fixtures.items([
        for (final (index, value) in values.indexed)
          fixtures.event(
            ChartMomentEventType.lifetimeStreamMilestone,
            entity: fixtures.song('s${index + 1}'),
            source: 'play-$value',
            milestone: value,
            streams: value,
            at: at.add(Duration(minutes: index)),
          ),
      ]),
    );

// ---------------------------------------------------------------------
// EXPR-1.5-ACCEPTANCE-CLOSURE item 12: the lines APPROVED on 2026-12-09,
// word for word as docs/expression/design/MOMENTS_MILESTONES.md
// ("Approved wording") states them, told by the app
// (MilestoneRecordHeadlines).
// ---------------------------------------------------------------------

/// Approved lines by id; d: Sonus Daily.
const Map<String, String> approvedLines = {
  'ED-d1': '{work} is the first track on {edition} to reach {n} streams.',
  'ED-d2': '{work} is the {ordinal} track on {edition} to reach {n} streams.',
  'EC-d1':
      'Every track on {edition} has now reached {n} streams, completed by '
      '{work}.',
  'EC-d2':
      'With {work} at {n} streams, all {trackCount} tracks on {edition} have '
      'reached the mark.',
  'EX-d1':
      '{work} is the first of the {trackCount} {label}-exclusive tracks from '
      '{release} to reach {n} streams.',
  'EX-d2':
      '{work} is the {ordinal} {label}-exclusive track from {release} to '
      'reach {n} streams.',
  'EXC-d1':
      'All {trackCount} {label}-exclusive tracks from {release} have now '
      'reached {n} streams, completed by {work}.',
  'FR-d1':
      '{work} is the fastest {artist} song to reach {n} streams, within '
      '{time} of its first play.',
  'FR-d2':
      '{work} reaches {n} streams within {time} of its first play, a new '
      'record for {artist}, ahead of {previousWork}.',
};

/// The proposed lines the owner did not adopt: never in the app.
const Set<String> notAdoptedLines = {
  'ED-d3',
  'ED-p1',
  'ED-p2',
  'ED-p3',
  'EC-p1',
  'EC-p2',
  'EX-p1',
  'EXC-p1',
  'FR-p1',
  'FR-p2',
};

final _week = DateTime.utc(2026, 12, 6);

ChartEntitySnapshot _song(String title) => ChartEntitySnapshot(
  entityId: 'song-${title.toLowerCase().replaceAll(RegExp('[^a-z]+'), '-')}',
  title: title,
  artistId: 'ayo',
  artistName: 'Ayo Nova',
  albumTitle: title == 'Night Swim' ? 'Night Swim' : 'Locket',
);

ChartEntitySnapshot _set(String id, String title) => ChartEntitySnapshot(
  entityId: id,
  title: title,
  artistId: 'ayo',
  artistName: 'Ayo Nova',
  albumTitle: 'Locket',
);

final _std = _set('locket-standard', 'Locket (Standard)');
final _dlx = _set('locket-deluxe', 'Locket (Deluxe)');
final _extras = _set('locket-deluxe', 'Deluxe');

/// A recorded milestone record, as AllTimeMomentService saves it.
ChartMomentEvent _record(
  String key,
  ChartMomentEventType type,
  String song, {
  ChartEntitySnapshot? related,
  required int n,
  required int count,
  required int index,
  String? source,
}) {
  final at = _start.add(Duration(hours: 2, minutes: index));
  return ChartMomentEvent(
    id: key,
    deduplicationKey: key,
    sourceId: source ?? 'approved-$index',
    chartType: ChartType.songs,
    scope: ChartMomentScope.allTime,
    eventType: type,
    entity: _song(song),
    relatedEntity: related,
    weekStartUtc: _week,
    weekEndUtc: _week.add(const Duration(days: 7)),
    occurredAt: at,
    createdAt: at,
    qualifiedStreamCount: count,
    milestoneValue: n,
  );
}

MomentEditorialDesk _desk() => MomentEditorialDesk(
  lookups: fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'}),
  rules: ChartMomentRules(milestoneRecordsFromUtc: _start),
);

/// The story the app tells for [event].
MomentStory approvedStory(ChartMomentEvent event) =>
    _desk().compose(fixtures.items([event])).single;

/// A completion told with [variant]: EC-d1 and EC-d2 are picked by the
/// story's id, so the first play id that gives it is used.
ChartMomentEvent _completion(
  String variant,
  ChartEntitySnapshot set,
  String song,
  int n,
  int trackCount,
  int index,
) {
  for (var attempt = 0; ; attempt++) {
    final event = _record(
      'alltime|editions|editionComplete|${set.entityId}|$n',
      ChartMomentEventType.editionComplete,
      song,
      related: set,
      n: n,
      count: trackCount,
      index: index,
      source: 'approved-$index-$attempt',
    );
    if (approvedStory(event).variantId == variant) return event;
  }
}

/// One example: the case, the line, the recorded record, and the sentence
/// expected (the same as in MOMENTS_MILESTONES.md).
typedef ApprovedExample = ({
  String label,
  String id,
  ChartMomentEvent event,
  String expected,
});

List<ApprovedExample> approvedExamples() {
  var index = 0;
  ChartMomentEvent ordinal(
    ChartEntitySnapshot set,
    String song,
    int n,
    int ordinal,
    int trackCount, {
    bool exclusive = false,
  }) => _record(
    'alltime|editions|'
    '${exclusive ? 'exclusiveTrackMilestone' : 'trackMilestone'}'
    '|${set.entityId}|$n|$ordinal',
    ChartMomentEventType.editionTrackMilestone,
    song,
    related: set,
    n: n,
    count: trackCount,
    index: index++,
  );
  ChartMomentEvent speed(
    String song,
    int n,
    Duration elapsed, {
    String? beat,
  }) => _record(
    'alltime|artists|fastestToStreams|ayo|$n|${_song(song).entityId}',
    ChartMomentEventType.artistFastestToStreams,
    song,
    related: beat == null ? null : _song(beat),
    n: n,
    count: elapsed.inSeconds,
    index: index++,
  );
  return [
    (
      label: 'First Standard track',
      id: 'ED-d1',
      event: ordinal(_std, 'Silver Thread', 25, 1, 11),
      expected:
          '"Silver Thread" is the first track on Locket (Standard) to reach 25 '
          'streams.',
    ),
    (
      label: 'Second Standard track',
      id: 'ED-d2',
      event: ordinal(_std, 'Keep It Close', 25, 2, 11),
      expected:
          '"Keep It Close" is the second track on Locket (Standard) to reach '
          '25 streams.',
    ),
    (
      label: 'Last Standard track',
      id: 'EC-d1',
      event: _completion('EC-d1', _std, 'The Long Way Home', 25, 11, index++),
      expected:
          'Every track on Locket (Standard) has now reached 25 streams, '
          'completed by "The Long Way Home".',
    ),
    (
      label: 'Standard edition completion',
      id: 'EC-d2',
      event: _completion('EC-d2', _std, 'The Long Way Home', 25, 11, index++),
      expected:
          'With "The Long Way Home" at 25 streams, all 11 tracks on Locket '
          '(Standard) have reached the mark.',
    ),
    (
      label: 'Deluxe edition order',
      id: 'ED-d2',
      event: ordinal(_dlx, 'Small Hours', 50, 3, 15),
      expected:
          '"Small Hours" is the third track on Locket (Deluxe) to reach 50 '
          'streams.',
    ),
    (
      label: 'Deluxe-exclusive tracks',
      id: 'EX-d1',
      event: ordinal(_extras, 'Open Locket', 25, 1, 4, exclusive: true),
      expected:
          '"Open Locket" is the first of the 4 Deluxe-exclusive tracks from '
          'Locket to reach 25 streams.',
    ),
    (
      label: 'Deluxe-exclusive tracks',
      id: 'EX-d2',
      event: ordinal(_extras, 'Late Bloom', 25, 2, 4, exclusive: true),
      expected:
          '"Late Bloom" is the second Deluxe-exclusive track from Locket to '
          'reach 25 streams.',
    ),
    (
      label: 'Deluxe-exclusive complete',
      id: 'EXC-d1',
      event: _record(
        'alltime|editions|exclusiveComplete|locket-deluxe|25',
        ChartMomentEventType.editionComplete,
        'Clasp (Acoustic)',
        related: _extras,
        n: 25,
        count: 4,
        index: index++,
      ),
      expected:
          'All 4 Deluxe-exclusive tracks from Locket have now reached 25 '
          'streams, completed by "Clasp (Acoustic)".',
    ),
    (
      label: 'Deluxe edition completion',
      id: 'EC-d2',
      event: _completion(
        'EC-d2',
        _dlx,
        'Silver Thread (Live at the Harbour Hall)',
        100,
        15,
        index++,
      ),
      expected:
          'With "Silver Thread (Live at the Harbour Hall)" at 100 streams, all '
          '15 tracks on Locket (Deluxe) have reached the mark.',
    ),
    (
      label: 'Deluxe edition completion',
      id: 'EC-d1',
      event: _completion(
        'EC-d1',
        _dlx,
        'Silver Thread (Live at the Harbour Hall)',
        100,
        15,
        index++,
      ),
      expected:
          'Every track on Locket (Deluxe) has now reached 100 streams, '
          'completed by "Silver Thread (Live at the Harbour Hall)".',
    ),
    (
      label: 'First Ayo Nova song to 25 (benchmark)',
      id: 'FR-d1',
      event: speed('Late Bloom', 25, const Duration(days: 2, hours: 7)),
      expected:
          '"Late Bloom" is the fastest Ayo Nova song to reach 25 streams, '
          'within 3 days of its first play.',
    ),
    (
      label: 'First Ayo Nova song to 100 (benchmark)',
      id: 'FR-d1',
      event: speed('Photograph in Gold', 100, const Duration(days: 12)),
      expected:
          '"Photograph in Gold" is the fastest Ayo Nova song to reach 100 '
          'streams, within 12 days of its first play.',
    ),
    (
      label: 'A later song breaks the record',
      id: 'FR-d2',
      event: speed(
        'Night Swim',
        50,
        const Duration(days: 1, hours: 23),
        beat: 'Open Locket',
      ),
      expected:
          '"Night Swim" reaches 50 streams within 47 hours of its first play, '
          'a new record for Ayo Nova, ahead of "Open Locket".',
    ),
    (
      label: 'Large milestone (no maximum)',
      id: 'ED-d1',
      event: ordinal(_std, 'Silver Thread', 650, 1, 11),
      expected:
          '"Silver Thread" is the first track on Locket (Standard) to reach '
          '650 streams.',
    ),
    (
      label: 'Large milestone (no maximum)',
      id: 'FR-d1',
      event: speed('Silver Thread', 1050, const Duration(days: 40)),
      expected:
          '"Silver Thread" is the fastest Ayo Nova song to reach 1,050 '
          'streams, within 40 days of its first play.',
    ),
  ];
}

void main() {
  final before = _stories(const [
    100,
    250,
  ], _start.subtract(const Duration(days: 1)));
  final after = _stories(const [
    150,
    200,
    1050,
  ], _start.add(const Duration(hours: 1)));

  test('before the start: Sonus Daily; after it: PulsePop', () {
    expect(before.map((s) => s.publisher).toSet(), {
      MomentPublisher.sonusDaily,
    });
    expect(after.map((s) => s.publisher).toSet(), {MomentPublisher.pulsePop});
  });

  for (final (device, size, ratio) in const [
    ('s26', s26UltraSize, s26UltraRatio),
    ('360x780', Size(360, 780), 3.0),
  ]) {
    for (final scale in const [1.0, 2.0]) {
      for (final (label, stories) in [('before', before), ('after', after)]) {
        testWidgets('song milestones $label the start, $device, text $scale', (
          tester,
        ) async {
          setDevice(tester, size: size, ratio: ratio);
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
                body: SafeArea(
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final story in stories)
                          MomentPostCard(
                            story: story,
                            now: _start.add(const Duration(hours: 3)),
                            onOpenSong: () {},
                            onOpenAlbum: () {},
                            onOpenArtist: () {},
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          await _shot(tester, 'item29_${label}_${device}_${scale}x');
        });
      }
    }
  }

  group('APPROVED item 12 lines (2026-12-09), told by the app', () {
    test('the app tells exactly the approved lines, word for word', () {
      expect(approvedLines, hasLength(9));
      expect(approvedLines.keys.toSet().intersection(notAdoptedLines), isEmpty);
      const tokens = MilestoneRecordWords(
        work: '{work}',
        n: '{n}',
        edition: '{edition}',
        label: '{label}',
        release: '{release}',
        ordinal: '{ordinal}',
        trackCount: '{trackCount}',
        artist: '{artist}',
        time: '{time}',
        previousWork: '{previousWork}',
      );
      expect({
        for (final line in MilestoneRecordHeadlines.lines)
          line.id: line.build(tokens),
      }, approvedLines);
    });

    final examples = approvedExamples();
    final cards = [
      for (final example in examples) (example, approvedStory(example.event)),
    ];

    test('every approved line has an example, and the app tells each one '
        'word for word', () {
      expect({for (final e in examples) e.id}, approvedLines.keys.toSet());
      for (final (example, story) in cards) {
        expect(story.variantId, example.id, reason: example.label);
        expect(story.headline, example.expected, reason: example.label);
        expect(story.publisher, MomentPublisher.sonusDaily);
      }
    });

    final pages = <List<(ApprovedExample, MomentStory)>>[
      for (var i = 0; i < cards.length; i += 3)
        cards.sublist(i, i + 3 > cards.length ? cards.length : i + 3),
    ];

    for (final scale in const [1.0, 2.0]) {
      for (final (page, entries) in pages.indexed) {
        testWidgets('approved cards page ${page + 1}, s26, text $scale', (
          tester,
        ) async {
          // A long screenshot: the S26 Ultra's width, tall enough for the
          // page's three cards.
          setDevice(
            tester,
            size: Size(
              s26UltraSize.width,
              s26UltraSize.height * (scale > 1 ? 3.9 : 2.4),
            ),
            ratio: s26UltraRatio,
          );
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
                body: SafeArea(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (example, story) in entries) ...[
                          Container(
                            color: const Color(0xFFBFE8C8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            child: Text(
                              'APPROVED 2026-12-09 · ${example.id} · '
                              '${example.label}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF0F3A1C),
                              ),
                            ),
                          ),
                          // The card the Charts page's Moments feed shows.
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: MomentFeedCard(
                              story: story,
                              now: _start.add(const Duration(hours: 3)),
                              credit: 'Ayo Nova',
                              onOpen: () {},
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          await _shot(tester, 'p${page + 1}_s26_${scale}x');
        });
      }
    }
  });
}
