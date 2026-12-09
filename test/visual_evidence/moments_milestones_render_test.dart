// Render evidence for EXPR-1.5-ACCEPTANCE item 29: song stream milestone
// cards before the open-ended cadence's recorded start (today's
// publisher and words, unchanged) and after it (150, 200 and 1,050
// streams, by PulsePop). Real Moments cards from the editorial desk.
//
// EXPR-1.5-ACCEPTANCE-CLOSURE item 12: the PROPOSED (not approved)
// album-edition, Deluxe-exclusive and artist speed-record lines, filled
// with the Locket fixture by Ayo Nova and shown on the real Moments card.
// Evidence only: the lines live here, not in the app, and no story uses
// them until the owner approves the wording.
//
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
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
// EXPR-1.5-ACCEPTANCE-CLOSURE item 12: PROPOSED wording, evidence only.
// The same lines, word for word, as docs/expression/design/
// MOMENTS_MILESTONES.md ("Proposed wording"). Not approved.
// ---------------------------------------------------------------------

/// Proposed lines by id; d: Sonus Daily, p: PulsePop.
const Map<String, String> proposedLines = {
  'ED-d1': '{work} is the first track on {edition} to reach {n} streams.',
  'ED-d2': '{work} is the {ordinal} track on {edition} to reach {n} streams.',
  'ED-d3':
      '{edition} now has {count} of its {trackCount} tracks at {n} streams, '
      'with {work} the latest.',
  'ED-p1': 'First one there: {work} leads {edition} to {n} streams.',
  'ED-p2':
      'Track number {count} at {n} streams: {work} keeps {edition} moving.',
  'ED-p3':
      '{count} down, {remaining} to go: {work} reaches {n} streams on '
      '{edition}.',
  'EC-d1':
      'Every track on {edition} has now reached {n} streams, completed by '
      '{work}.',
  'EC-d2':
      'With {work} at {n} streams, all {trackCount} tracks on {edition} have '
      'reached the mark.',
  'EC-p1': 'Clean sweep! Every track on {edition} has now hit {n} streams.',
  'EC-p2':
      '{work} completes the set: all {trackCount} tracks on {edition} are at '
      '{n} streams.',
  'EX-d1':
      '{work} is the first of the {trackCount} {label}-exclusive tracks from '
      '{release} to reach {n} streams.',
  'EX-d2':
      '{work} is the {ordinal} {label}-exclusive track from {release} to '
      'reach {n} streams.',
  'EX-p1':
      '{count} of {trackCount} {label} extras at {n} streams: {work} is '
      'the latest.',
  'EXC-d1':
      'All {trackCount} {label}-exclusive tracks from {release} have now '
      'reached {n} streams, completed by {work}.',
  'EXC-p1':
      'Extras complete! {work} brings every {label}-exclusive track from '
      '{release} to {n} streams.',
  'FR-d1':
      '{work} is the fastest {artist} song to reach {n} streams, within '
      '{time} of its first play.',
  'FR-d2':
      '{work} reaches {n} streams within {time} of its first play, a new '
      'record for {artist}, ahead of {previousWork}.',
  'FR-p1': "New record! {work} is {artist's} fastest song to {n} streams.",
  'FR-p2':
      "Within {time}: {work} passes {previousWork} as {artist's} quickest "
      'song to {n} streams.',
};

String fillProposed(String id, Map<String, String> values) {
  var line = proposedLines[id]!;
  for (final MapEntry(:key, :value) in values.entries) {
    line = line.replaceAll('{$key}', value);
  }
  if (line.contains('{')) throw StateError('$id left unfilled: $line');
  return line;
}

/// One filled example: which case it shows, the line, its values and the
/// sentence expected (the same as in MOMENTS_MILESTONES.md).
typedef ProposedExample = ({
  String label,
  String id,
  String song,
  String status,
  Map<String, String> values,
  String expected,
});

const _std = 'Locket (Standard)';
const _dlx = 'Locket (Deluxe)';

const List<ProposedExample> proposedExamples = [
  (
    label: 'First Standard track',
    id: 'ED-d1',
    song: 'Silver Thread',
    status: 'EDITION MILESTONE',
    values: {'work': '"Silver Thread"', 'edition': _std, 'n': '25'},
    expected:
        '"Silver Thread" is the first track on Locket (Standard) to reach 25 '
        'streams.',
  ),
  (
    label: 'First Standard track',
    id: 'ED-p1',
    song: 'Silver Thread',
    status: 'EDITION MILESTONE',
    values: {'work': '"Silver Thread"', 'edition': _std, 'n': '25'},
    expected:
        'First one there: "Silver Thread" leads Locket (Standard) to 25 '
        'streams.',
  ),
  (
    label: 'Second Standard track',
    id: 'ED-d2',
    song: 'Keep It Close',
    status: 'EDITION MILESTONE',
    values: {
      'work': '"Keep It Close"',
      'ordinal': 'second',
      'edition': _std,
      'n': '25',
    },
    expected:
        '"Keep It Close" is the second track on Locket (Standard) to reach 25 '
        'streams.',
  ),
  (
    label: 'Second Standard track',
    id: 'ED-d3',
    song: 'Keep It Close',
    status: 'EDITION MILESTONE',
    values: {
      'work': '"Keep It Close"',
      'edition': _std,
      'count': '2',
      'trackCount': '11',
      'n': '25',
    },
    expected:
        'Locket (Standard) now has 2 of its 11 tracks at 25 streams, with '
        '"Keep It Close" the latest.',
  ),
  (
    label: 'Second Standard track',
    id: 'ED-p2',
    song: 'Keep It Close',
    status: 'EDITION MILESTONE',
    values: {
      'work': '"Keep It Close"',
      'edition': _std,
      'count': '2',
      'n': '25',
    },
    expected:
        'Track number 2 at 25 streams: "Keep It Close" keeps Locket '
        '(Standard) moving.',
  ),
  (
    label: 'Last Standard track',
    id: 'EC-d1',
    song: 'The Long Way Home',
    status: 'EDITION COMPLETE',
    values: {'work': '"The Long Way Home"', 'edition': _std, 'n': '25'},
    expected:
        'Every track on Locket (Standard) has now reached 25 streams, '
        'completed by "The Long Way Home".',
  ),
  (
    label: 'Last Standard track',
    id: 'EC-p2',
    song: 'The Long Way Home',
    status: 'EDITION COMPLETE',
    values: {
      'work': '"The Long Way Home"',
      'trackCount': '11',
      'edition': _std,
      'n': '25',
    },
    expected:
        '"The Long Way Home" completes the set: all 11 tracks on Locket '
        '(Standard) are at 25 streams.',
  ),
  (
    label: 'Standard edition completion',
    id: 'EC-d2',
    song: 'The Long Way Home',
    status: 'EDITION COMPLETE',
    values: {
      'work': '"The Long Way Home"',
      'trackCount': '11',
      'edition': _std,
      'n': '25',
    },
    expected:
        'With "The Long Way Home" at 25 streams, all 11 tracks on Locket '
        '(Standard) have reached the mark.',
  ),
  (
    label: 'Standard edition completion',
    id: 'EC-p1',
    song: 'The Long Way Home',
    status: 'EDITION COMPLETE',
    values: {'edition': _std, 'n': '25'},
    expected:
        'Clean sweep! Every track on Locket (Standard) has now hit 25 '
        'streams.',
  ),
  (
    label: 'Deluxe edition order',
    id: 'ED-d2',
    song: 'Small Hours',
    status: 'EDITION MILESTONE',
    values: {
      'work': '"Small Hours"',
      'ordinal': 'third',
      'edition': _dlx,
      'n': '50',
    },
    expected:
        '"Small Hours" is the third track on Locket (Deluxe) to reach 50 '
        'streams.',
  ),
  (
    label: 'Deluxe edition order',
    id: 'ED-p3',
    song: 'Small Hours',
    status: 'EDITION MILESTONE',
    values: {
      'work': '"Small Hours"',
      'count': '3',
      'remaining': '12',
      'edition': _dlx,
      'n': '50',
    },
    expected:
        '3 down, 12 to go: "Small Hours" reaches 50 streams on Locket '
        '(Deluxe).',
  ),
  (
    label: 'Deluxe-exclusive tracks',
    id: 'EX-d1',
    song: 'Open Locket',
    status: 'DELUXE EXTRAS',
    values: {
      'work': '"Open Locket"',
      'trackCount': '4',
      'label': 'Deluxe',
      'release': 'Locket',
      'n': '25',
    },
    expected:
        '"Open Locket" is the first of the 4 Deluxe-exclusive tracks from '
        'Locket to reach 25 streams.',
  ),
  (
    label: 'Deluxe-exclusive tracks',
    id: 'EX-d2',
    song: 'Late Bloom',
    status: 'DELUXE EXTRAS',
    values: {
      'work': '"Late Bloom"',
      'ordinal': 'second',
      'label': 'Deluxe',
      'release': 'Locket',
      'n': '25',
    },
    expected:
        '"Late Bloom" is the second Deluxe-exclusive track from Locket to '
        'reach 25 streams.',
  ),
  (
    label: 'Deluxe-exclusive tracks',
    id: 'EX-p1',
    song: 'Late Bloom',
    status: 'DELUXE EXTRAS',
    values: {
      'work': '"Late Bloom"',
      'count': '2',
      'trackCount': '4',
      'label': 'Deluxe',
      'n': '25',
    },
    expected: '2 of 4 Deluxe extras at 25 streams: "Late Bloom" is the latest.',
  ),
  (
    label: 'Deluxe-exclusive tracks complete',
    id: 'EXC-d1',
    song: 'Clasp (Acoustic)',
    status: 'DELUXE EXTRAS',
    values: {
      'work': '"Clasp (Acoustic)"',
      'trackCount': '4',
      'label': 'Deluxe',
      'release': 'Locket',
      'n': '25',
    },
    expected:
        'All 4 Deluxe-exclusive tracks from Locket have now reached 25 '
        'streams, completed by "Clasp (Acoustic)".',
  ),
  (
    label: 'Deluxe-exclusive tracks complete',
    id: 'EXC-p1',
    song: 'Clasp (Acoustic)',
    status: 'DELUXE EXTRAS',
    values: {
      'work': '"Clasp (Acoustic)"',
      'label': 'Deluxe',
      'release': 'Locket',
      'n': '25',
    },
    expected:
        'Extras complete! "Clasp (Acoustic)" brings every Deluxe-exclusive '
        'track from Locket to 25 streams.',
  ),
  (
    label: 'Deluxe edition completion',
    id: 'EC-d2',
    song: 'Silver Thread (Live at the Harbour Hall)',
    status: 'EDITION COMPLETE',
    values: {
      'work': '"Silver Thread (Live at the Harbour Hall)"',
      'trackCount': '15',
      'edition': _dlx,
      'n': '100',
    },
    expected:
        'With "Silver Thread (Live at the Harbour Hall)" at 100 streams, all '
        '15 tracks on Locket (Deluxe) have reached the mark.',
  ),
  (
    label: 'Deluxe edition completion',
    id: 'EC-d1',
    song: 'Silver Thread (Live at the Harbour Hall)',
    status: 'EDITION COMPLETE',
    values: {
      'work': '"Silver Thread (Live at the Harbour Hall)"',
      'edition': _dlx,
      'n': '100',
    },
    expected:
        'Every track on Locket (Deluxe) has now reached 100 streams, '
        'completed by "Silver Thread (Live at the Harbour Hall)".',
  ),
  (
    label: 'Fastest Ayo Nova song to 25',
    id: 'FR-d1',
    song: 'Late Bloom',
    status: 'SPEED RECORD',
    values: {
      'work': '"Late Bloom"',
      'artist': 'Ayo Nova',
      'n': '25',
      'time': '3 days',
    },
    expected:
        '"Late Bloom" is the fastest Ayo Nova song to reach 25 streams, '
        'within 3 days of its first play.',
  ),
  (
    label: 'Fastest Ayo Nova song to 50',
    id: 'FR-p1',
    song: 'Open Locket',
    status: 'SPEED RECORD',
    values: {"artist's": "Ayo Nova's", 'work': '"Open Locket"', 'n': '50'},
    expected:
        'New record! "Open Locket" is Ayo Nova\'s fastest song to 50 '
        'streams.',
  ),
  (
    label: 'Fastest Ayo Nova song to 100',
    id: 'FR-d1',
    song: 'Photograph in Gold',
    status: 'SPEED RECORD',
    values: {
      'work': '"Photograph in Gold"',
      'artist': 'Ayo Nova',
      'n': '100',
      'time': '12 days',
    },
    expected:
        '"Photograph in Gold" is the fastest Ayo Nova song to reach 100 '
        'streams, within 12 days of its first play.',
  ),
  (
    label: 'A later song breaks the record',
    id: 'FR-d2',
    song: 'Night Swim',
    status: 'SPEED RECORD',
    values: {
      'work': '"Night Swim"',
      'n': '50',
      'time': '2 days',
      'artist': 'Ayo Nova',
      'previousWork': '"Open Locket"',
    },
    expected:
        '"Night Swim" reaches 50 streams within 2 days of its first play, a '
        'new record for Ayo Nova, ahead of "Open Locket".',
  ),
  (
    label: 'A later song breaks the record',
    id: 'FR-p2',
    song: 'Night Swim',
    status: 'SPEED RECORD',
    values: {
      'time': '2 days',
      'work': '"Night Swim"',
      'previousWork': '"Open Locket"',
      "artist's": "Ayo Nova's",
      'n': '50',
    },
    expected:
        'Within 2 days: "Night Swim" passes "Open Locket" as Ayo Nova\'s '
        'quickest song to 50 streams.',
  ),
  (
    label: 'Large threshold (no maximum)',
    id: 'ED-d1',
    song: 'Silver Thread',
    status: 'EDITION MILESTONE',
    values: {'work': '"Silver Thread"', 'edition': _std, 'n': '650'},
    expected:
        '"Silver Thread" is the first track on Locket (Standard) to reach 650 '
        'streams.',
  ),
];

/// A real song milestone card for [example]'s song, carrying the proposed
/// line, publisher and badge instead of its own: evidence only.
MomentStory proposedCard(ProposedExample example, int index) {
  final base =
      MomentEditorialDesk(
            lookups: fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'}),
            rules: ChartMomentRules(
              activatedAtUtc: DateTime.utc(2026, 1, 1),
              milestoneCadenceFromUtc: _start,
            ),
          )
          .compose(
            fixtures.items([
              fixtures.event(
                ChartMomentEventType.lifetimeStreamMilestone,
                entity: ChartEntitySnapshot(
                  entityId: 'locket-$index',
                  title: example.song,
                  artistId: 'ayo',
                  artistName: 'Ayo Nova',
                  albumTitle: 'Locket',
                ),
                source: 'proposed-$index',
                milestone: 150,
                streams: 150,
                at: _start.add(Duration(hours: 1, minutes: index)),
              ),
            ]),
          )
          .single;
  return MomentStory(
    item: base.item,
    family: base.family,
    facts: base.facts,
    publisher: example.id.contains('-p')
        ? MomentPublisher.pulsePop
        : MomentPublisher.sonusDaily,
    variantId: example.id,
    headline: fillProposed(example.id, example.values),
    kicker: base.kicker,
    status: example.status,
    visual: base.visual,
  );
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

  group('PROPOSED item 12 lines (not approved; evidence only)', () {
    test('every proposed line is used, and each example fills exactly', () {
      expect(proposedLines, hasLength(19));
      expect({
        for (final e in proposedExamples) e.id,
      }, proposedLines.keys.toSet());
      for (final example in proposedExamples) {
        expect(
          fillProposed(example.id, example.values),
          example.expected,
          reason: '${example.label} ${example.id}',
        );
      }
    });

    final cards = [
      for (final (index, example) in proposedExamples.indexed)
        (example, proposedCard(example, index)),
    ];
    final pages = <List<(ProposedExample, MomentStory)>>[
      for (var i = 0; i < cards.length; i += 3)
        cards.sublist(i, i + 3 > cards.length ? cards.length : i + 3),
    ];

    for (final (device, size, ratio, scale) in const [
      ('s26', s26UltraSize, s26UltraRatio, 1.0),
      ('s26', s26UltraSize, s26UltraRatio, 2.0),
      ('360x780', Size(360, 780), 3.0, 1.0),
    ]) {
      for (final (page, entries) in pages.indexed) {
        testWidgets('proposed cards page ${page + 1}, $device, text $scale', (
          tester,
        ) async {
          // A long screenshot: the device's width, tall enough for the
          // page's three cards.
          setDevice(
            tester,
            size: Size(size.width, size.height * (scale > 1 ? 3.9 : 2.4)),
            ratio: ratio,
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
                            color: const Color(0xFFFFE08A),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            child: Text(
                              'PROPOSED, NOT APPROVED · ${example.id} · '
                              '${example.label}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF3A2A00),
                              ),
                            ),
                          ),
                          MomentPostCard(
                            story: story,
                            now: _start.add(const Duration(hours: 3)),
                            releaseTitle: example.values['edition'],
                            onOpenSong: () {},
                            onOpenAlbum: () {},
                            onOpenArtist: () {},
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
          await _shot(
            tester,
            'item12_proposed/p${page + 1}_${device}_${scale}x',
          );
        });
      }
    }
  });
}
