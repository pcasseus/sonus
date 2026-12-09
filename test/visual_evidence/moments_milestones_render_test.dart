// Render evidence for EXPR-1.5-ACCEPTANCE item 29: song stream milestone
// cards before the open-ended cadence's recorded start (today's
// publisher and words, unchanged) and after it (150, 200 and 1,050
// streams, by PulsePop). Real Moments cards from the editorial desk.
// Writes PNGs only with --dart-define=SONUS_EVIDENCE_OUT=<folder>; never a
// golden.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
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
}
