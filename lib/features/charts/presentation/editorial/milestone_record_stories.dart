import '../../application/models/chart_moment_feed_item.dart';
import '../../application/services/chart_moment_feed_aggregator.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/milestone_record_fact.dart';
import 'moment_editorial_desk.dart';
import 'moment_facts.dart';
import 'moment_family.dart';
import 'moment_headlines.dart';
import 'moment_publisher.dart';
import 'moment_story_planner.dart';
import 'moment_visuals.dart';

/// One approved line of the App Update 1.5 milestone records.
class MilestoneRecordLine {
  const MilestoneRecordLine(this.id, this.family, this.build);

  /// The id the owner approved it under (MOMENTS_MILESTONES.md).
  final String id;
  final MomentFamily family;
  final String Function(MilestoneRecordWords w) build;
}

/// The values a milestone record line is filled with, from the story's
/// recorded facts: never guessed.
class MilestoneRecordWords {
  const MilestoneRecordWords({
    required this.work,
    required this.n,
    this.edition,
    this.label,
    this.release,
    this.ordinal,
    this.trackCount,
    this.artist,
    this.time,
    this.previousWork,
  });

  /// The song, in quotes.
  final String work;

  /// The stream milestone, with thousands separators: "25", "1,050".
  final String n;

  /// The edition as its stories name it: "Locket (Standard)".
  final String? edition;

  /// The edition label of a Deluxe-exclusive set: "Deluxe".
  final String? label;

  /// The release title: "Locket".
  final String? release;

  /// "second", "third", … "tenth", then "11th".
  final String? ordinal;

  /// The tracks in the edition or exclusive set, as a number.
  final String? trackCount;

  /// The artist whose speed record it is.
  final String? artist;

  /// The time from the song's first play: "3 days", "5 hours", "1 minute".
  final String? time;

  /// The song whose record was broken, in quotes.
  final String? previousWork;
}

/// The App Update 1.5 milestone record lines the owner approved on
/// 2026-12-09 (MOMENTS_MILESTONES.md, "Approved wording"), all in the
/// Sonus Daily voice, word for word. The proposed lines that were not
/// adopted (ED-d3, ED-p*, EC-p*, EX-p1, EXC-p1, FR-p*) are not here.
///
/// Kept out of MomentHeadlines' catalog and the refined catalogs, whose
/// published lines and goldens never change.
abstract final class MilestoneRecordHeadlines {
  static const MomentPublisher publisher = MomentPublisher.sonusDaily;

  static final List<MilestoneRecordLine> lines = [
    // Edition track order: ED-d1 for the first track, ED-d2 for every
    // later one but the final (told as the completion).
    MilestoneRecordLine(
      'ED-d1',
      MomentFamily.editionMilestone,
      (w) =>
          '${w.work} is the first track on ${w.edition} to reach ${w.n} '
          'streams.',
    ),
    MilestoneRecordLine(
      'ED-d2',
      MomentFamily.editionMilestone,
      (w) =>
          '${w.work} is the ${w.ordinal} track on ${w.edition} to reach '
          '${w.n} streams.',
    ),
    // Edition completion, told once for the final track's play.
    MilestoneRecordLine(
      'EC-d1',
      MomentFamily.editionComplete,
      (w) =>
          'Every track on ${w.edition} has now reached ${w.n} streams, '
          'completed by ${w.work}.',
    ),
    MilestoneRecordLine(
      'EC-d2',
      MomentFamily.editionComplete,
      (w) =>
          'With ${w.work} at ${w.n} streams, all ${w.trackCount} tracks on '
          '${w.edition} have reached the mark.',
    ),
    // Deluxe-exclusive tracks: EX-d1 for the first, EX-d2 for every later
    // one but the final, EXC-d1 for the final.
    MilestoneRecordLine(
      'EX-d1',
      MomentFamily.deluxeExtras,
      (w) =>
          '${w.work} is the first of the ${w.trackCount} ${w.label}-exclusive '
          'tracks from ${w.release} to reach ${w.n} streams.',
    ),
    MilestoneRecordLine(
      'EX-d2',
      MomentFamily.deluxeExtras,
      (w) =>
          '${w.work} is the ${w.ordinal} ${w.label}-exclusive track from '
          '${w.release} to reach ${w.n} streams.',
    ),
    MilestoneRecordLine(
      'EXC-d1',
      MomentFamily.deluxeExtras,
      (w) =>
          'All ${w.trackCount} ${w.label}-exclusive tracks from ${w.release} '
          'have now reached ${w.n} streams, completed by ${w.work}.',
    ),
    // Artist speed records: FR-d1 for the song setting the benchmark,
    // FR-d2 for a later, faster song, naming the one it beat.
    MilestoneRecordLine(
      'FR-d1',
      MomentFamily.artistSpeedRecord,
      (w) =>
          '${w.work} is the fastest ${w.artist} song to reach ${w.n} streams, '
          'within ${w.time} of its first play.',
    ),
    MilestoneRecordLine(
      'FR-d2',
      MomentFamily.artistSpeedRecord,
      (w) =>
          '${w.work} reaches ${w.n} streams within ${w.time} of its first '
          'play, a new record for ${w.artist}, ahead of ${w.previousWork}.',
    ),
  ];

  static MilestoneRecordLine line(String id) =>
      lines.firstWhere((line) => line.id == id);

  /// The approved badges (owner approval 2026-12-09).
  static String status(MomentFamily family) => switch (family) {
    MomentFamily.editionMilestone => 'EDITION MILESTONE',
    MomentFamily.editionComplete => 'EDITION COMPLETE',
    MomentFamily.deluxeExtras => 'DELUXE EXTRAS',
    MomentFamily.artistSpeedRecord => 'SPEED RECORD',
    _ => throw ArgumentError.value(family, 'family', 'Not a record family.'),
  };

  /// The family a record is told in: Deluxe-exclusive ordinals and their
  /// completion are both Deluxe extras.
  static MomentFamily familyOf(MilestoneRecordFact fact) => switch (fact.kind) {
    MilestoneRecordKind.editionTrack => MomentFamily.editionMilestone,
    MilestoneRecordKind.editionComplete => MomentFamily.editionComplete,
    MilestoneRecordKind.exclusiveTrack ||
    MilestoneRecordKind.exclusiveComplete => MomentFamily.deluxeExtras,
    MilestoneRecordKind.fastest => MomentFamily.artistSpeedRecord,
  };

  /// The lines that tell [fact]: one, except a completion, which the
  /// desk picks from EC-d1 and EC-d2 by the story's id.
  static List<MilestoneRecordLine> linesFor(
    MilestoneRecordFact fact, {
    required bool beatsRecord,
  }) => [
    for (final id in switch (fact.kind) {
      MilestoneRecordKind.editionTrack => [
        fact.ordinal == 1 ? 'ED-d1' : 'ED-d2',
      ],
      MilestoneRecordKind.editionComplete => ['EC-d1', 'EC-d2'],
      MilestoneRecordKind.exclusiveTrack => [
        fact.ordinal == 1 ? 'EX-d1' : 'EX-d2',
      ],
      MilestoneRecordKind.exclusiveComplete => ['EXC-d1'],
      MilestoneRecordKind.fastest => [beatsRecord ? 'FR-d2' : 'FR-d1'],
    })
      line(id),
  ];

  /// `{time}`: whole days from 2 days, otherwise whole hours from 2 hours,
  /// otherwise minutes, always rounded up (so "within" is always true) and
  /// never "0".
  static String time(Duration elapsed) {
    final seconds = elapsed.inSeconds < 0 ? 0 : elapsed.inSeconds;
    int up(int unit) => (seconds + unit - 1) ~/ unit;
    const minute = 60;
    const hour = 60 * minute;
    const day = 24 * hour;
    if (seconds >= 2 * day) return '${up(day)} days';
    if (seconds >= 2 * hour) return '${up(hour)} hours';
    final minutes = up(minute) < 1 ? 1 : up(minute);
    return minutes == 1 ? '1 minute' : '$minutes minutes';
  }

  /// `{n}` and `{trackCount}`: thousands separated, "1,050".
  static String number(int value) {
    final digits = '${value.abs()}';
    final out = StringBuffer(value < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }
}

/// The record events of one recorded group, apart from its other facts.
class MilestoneRecordSplit {
  const MilestoneRecordSplit({
    required this.item,
    required this.core,
    required this.records,
  });

  /// The group as recorded.
  final ChartMomentFeedItem item;

  /// The group without its record events: exactly [item] when it has
  /// none, null when it has nothing else.
  final ChartMomentFeedItem? core;

  /// Its record events, oldest key first.
  final List<ChartMomentEvent> records;
}

/// How the App Update 1.5 milestone records are told (owner approval
/// 2026-12-09):
///
/// - Every recorded record is a story of its own, beside whatever else the
///   same play is told as: a song's 25th stream on Locket is its song
///   milestone story, and also its edition milestone, its Deluxe extras
///   and its speed record when it set them. The other stories of the play
///   are planned from the play's other facts exactly as before ([split]),
///   so a record never hides one, is never hidden by one, and never
///   changes one's words.
/// - A completion is told once, as the completion: its final track's
///   ordinal is never recorded.
/// - Every story is Sonus Daily's, with the approved line for its facts;
///   every story is mandatory (never capped).
abstract final class MilestoneRecordStories {
  /// [item] apart into its record events and everything else.
  static MilestoneRecordSplit split(ChartMomentFeedItem item) {
    if (!item.events.any(MilestoneRecordFact.isRecord)) {
      return MilestoneRecordSplit(item: item, core: item, records: const []);
    }
    final others = [
      for (final event in item.events)
        if (!MilestoneRecordFact.isRecord(event)) event,
    ];
    return MilestoneRecordSplit(
      item: item,
      core: others.isEmpty
          ? null
          : ChartMomentFeedAggregator.storyItem(id: item.id, events: others),
      records: [
        for (final event in item.events)
          if (MilestoneRecordFact.isRecord(event)) event,
      ]..sort((a, b) => a.deduplicationKey.compareTo(b.deduplicationKey)),
    );
  }

  /// The stories of [split]'s records, in the order the feed shows them
  /// (newest first, after the play's other stories): editions, then
  /// Deluxe extras, then speed records. Families not approved in
  /// [approved] are held.
  static List<PlannedMoment> plan(
    MilestoneRecordSplit split, {
    Set<MomentFamily> approved = MomentHeadlines.approvedFamilies,
  }) {
    final planned = <(int, PlannedMoment)>[];
    for (final event in split.records) {
      final fact = MilestoneRecordFact.of(event);
      if (fact == null) continue;
      final family = MilestoneRecordHeadlines.familyOf(fact);
      if (!approved.contains(family)) continue;
      planned.add((
        _order(family),
        PlannedMoment(
          ChartMomentFeedAggregator.storyItem(
            id: '${split.item.id}#record:${event.deduplicationKey}',
            events: [event],
          ),
          family,
          mandatory: true,
        ),
      ));
    }
    planned.sort((a, b) {
      final byFamily = a.$1.compareTo(b.$1);
      return byFamily != 0 ? byFamily : a.$2.item.id.compareTo(b.$2.item.id);
    });
    return [for (final (_, moment) in planned) moment];
  }

  static int _order(MomentFamily family) => switch (family) {
    MomentFamily.editionComplete => 0,
    MomentFamily.editionMilestone => 1,
    MomentFamily.deluxeExtras => 2,
    _ => 3,
  };

  /// The story for a record [moment]. [previousVariant] is the line the
  /// record story told just before used, so two completions in a row do
  /// not read alike.
  static MomentStory write(
    PlannedMoment moment,
    MomentLookups lookups, {
    required String? previousVariant,
  }) {
    final item = moment.item;
    final event = item.events.single;
    final fact = MilestoneRecordFact.of(event)!;
    final family = moment.family;
    final facts = MomentFacts.of(item, lookups, polished: true);
    final related = event.relatedEntity;
    final beats = fact.kind == MilestoneRecordKind.fastest && related != null;
    final words = MilestoneRecordWords(
      work: facts.work,
      n: MilestoneRecordHeadlines.number(fact.threshold),
      edition: related?.title,
      label: related?.title,
      release: related?.albumTitle,
      ordinal: fact.ordinal == null
          ? null
          : MomentFacts.ordinalWord(fact.ordinal!),
      trackCount: fact.trackCount == null
          ? null
          : MilestoneRecordHeadlines.number(fact.trackCount!),
      artist: facts.careerArtist,
      time: fact.elapsed == null
          ? null
          : MilestoneRecordHeadlines.time(fact.elapsed!),
      previousWork: beats ? '"${related.title}"' : null,
    );
    final options = MilestoneRecordHeadlines.linesFor(fact, beatsRecord: beats);
    var index = _hash('${item.id}|headline') % options.length;
    if (options[index].id == previousVariant && options.length > 1) {
      index = (index + 1) % options.length;
    }
    final line = options[index];
    final headline = line.build(words);
    final variant = HeadlineVariant(
      line.id,
      MilestoneRecordHeadlines.publisher,
      (_) => headline,
      requires: {
        // A speed record naming the song it beat shows both covers.
        if (beats) MomentFact.rival,
        // A speed record names the artist the song counts for.
        if (fact.kind == MilestoneRecordKind.fastest && facts.ownerName != null)
          MomentFact.owner,
      },
    );
    return MomentStory(
      item: item,
      family: family,
      facts: facts,
      publisher: MilestoneRecordHeadlines.publisher,
      variantId: line.id,
      headline: headline,
      body: MomentEditorialDesk.supportingTextFor(family, facts, variant),
      kicker: MomentEditorialDesk.streamingMilestoneKicker,
      status: MilestoneRecordHeadlines.status(family),
      visual: MomentVisuals.select(
        item: item,
        family: family,
        facts: facts,
        variant: variant,
        lookups: lookups,
        headline: headline,
      ),
    );
  }

  /// FNV-1a, as the desk hashes: the same on every device and run.
  static int _hash(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }
}
