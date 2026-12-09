// App Update 1.5 Expression, acceptance item 29: a song stream milestone
// reached from the open-ended cadence's recorded start is told by
// PulsePop with its approved PulsePop lines (song-streams-p*); one reached
// before it keeps the publisher and words it was first told with.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';

import 'moment_editorial_test.dart'
    show FakeLookups, event, items, release, song;

void main() {
  final lookups = FakeLookups(artists: {'artist-a': 'Name artist-a'});
  final cadenceStart = DateTime.utc(2026, 11, 2);
  final before = DateTime.utc(2026, 11, 1, 12);
  final after = DateTime.utc(2026, 11, 3, 12);

  List<MomentStory> milestones(
    ChartMomentRules rules, {
    required DateTime at,
    List<int> values = const [150, 200, 250, 300, 350, 400],
    ChartType chartType = ChartType.songs,
  }) => MomentEditorialDesk(lookups: lookups, rules: rules).compose(
    items([
      for (final (index, value) in values.indexed)
        event(
          ChartMomentEventType.lifetimeStreamMilestone,
          entity: chartType == ChartType.songs
              ? song('s$index')
              : release('r$index'),
          chartType: chartType,
          source: 'play-$index',
          milestone: value,
          streams: value,
          at: at.add(Duration(minutes: index)),
        ),
    ]),
  );

  void expectPulsePop(List<MomentStory> stories) {
    expect(stories, isNotEmpty);
    for (final story in stories) {
      expect(story.family, MomentFamily.songStreamMilestone);
      expect(story.publisher, MomentPublisher.pulsePop, reason: story.headline);
      expect(story.variantId, startsWith('song-streams-p'));
    }
  }

  group('from the recorded start', () {
    test('refined rules: PulsePop, with its song milestone lines', () {
      expectPulsePop(
        milestones(
          ChartMomentRules(
            activatedAtUtc: DateTime.utc(2026, 1, 1),
            milestoneCadenceFromUtc: cadenceStart,
          ),
          at: after,
        ),
      );
    });

    test('earlier rules: PulsePop as well', () {
      expectPulsePop(
        milestones(
          ChartMomentRules(milestoneCadenceFromUtc: cadenceStart),
          at: after,
        ),
      );
    });

    test('the start instant itself is the new cadence', () {
      expectPulsePop(
        milestones(
          ChartMomentRules(milestoneCadenceFromUtc: cadenceStart),
          at: cadenceStart,
          values: const [150],
        ),
      );
    });

    test('a story names the milestone it reached', () {
      final story = milestones(
        ChartMomentRules(milestoneCadenceFromUtc: cadenceStart),
        at: after,
        values: const [150],
      ).single;
      expect(story.headline, contains('150 streams'));
    });
  });

  group('before the start, stories keep what they were first told with', () {
    test('refined rules: Sonus Daily, word for word as without a start', () {
      final activated = ChartMomentRules(
        activatedAtUtc: DateTime.utc(2026, 1, 1),
      );
      final withStart = ChartMomentRules(
        activatedAtUtc: DateTime.utc(2026, 1, 1),
        milestoneCadenceFromUtc: cadenceStart,
      );
      final told = milestones(withStart, at: before);
      expect(told.map((s) => s.publisher).toSet(), {
        MomentPublisher.sonusDaily,
      });
      expect(
        [for (final s in told) (s.id, s.publisher, s.variantId, s.headline)],
        [
          for (final s in milestones(activated, at: before))
            (s.id, s.publisher, s.variantId, s.headline),
        ],
      );
    });

    test('earlier rules: word for word as without a start', () {
      final told = milestones(
        ChartMomentRules(milestoneCadenceFromUtc: cadenceStart),
        at: before,
      );
      expect(
        [for (final s in told) (s.id, s.publisher, s.variantId, s.headline)],
        [
          for (final s in milestones(ChartMomentRules.legacy, at: before))
            (s.id, s.publisher, s.variantId, s.headline),
        ],
      );
    });
  });

  test('release milestones keep their publisher after the start', () {
    final rules = ChartMomentRules(
      activatedAtUtc: DateTime.utc(2026, 1, 1),
      milestoneCadenceFromUtc: cadenceStart,
    );
    final told = milestones(
      rules,
      at: after,
      values: const [100, 250],
      chartType: ChartType.albums,
    );
    expect(told.map((s) => s.family).toSet(), {
      MomentFamily.releaseStreamMilestone,
    });
    expect(told.map((s) => s.publisher).toSet(), {MomentPublisher.sonusDaily});
  });
}
