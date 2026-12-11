import '../../application/models/chart_moment_feed_item.dart';
import '../../application/services/chart_moment_feed_aggregator.dart';
import '../../application/services/chart_moment_feed_pager.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_event_type.dart';
import '../../domain/moments/chart_moment_rules.dart';
import '../../domain/moments/chart_moment_scope.dart';
import '../../domain/services/all_time_history_replay.dart';
import '../../domain/services/chart_ranking_engine.dart';
import 'milestone_record_stories.dart';
import 'moment_chronicle.dart';
import 'moment_climb.dart';
import 'moment_developing.dart';
import 'moment_publisher.dart';
import 'moment_facts.dart';
import 'moment_family.dart';
import 'moment_headlines.dart';
import 'moment_story_planner.dart';
import 'new_release_debut_desk.dart';
import 'refined_headline_catalog.dart';
import 'moment_visuals.dart';

/// One published story: who wrote it, what it says, and what it shows.
class MomentStory {
  const MomentStory({
    required this.item,
    required this.family,
    required this.facts,
    required this.publisher,
    required this.variantId,
    required this.headline,
    required this.kicker,
    required this.status,
    required this.visual,
    this.body,
    this.rank,
    this.climb,
    this.updates = const [],
    this.newRelease,
  });

  final ChartMomentFeedItem item;
  final MomentFamily family;
  final MomentFacts facts;
  final MomentPublisher publisher;

  /// Which headline of the family was used.
  final String variantId;
  final String headline;

  /// A second paragraph, only when it adds a verified fact.
  final String? body;

  /// For example "SONUS HOT 100" or "SONUS BUBBLING UNDER": the card's
  /// only mention of the chart (SN-50 F-Q22).
  final String kicker;

  /// The achievement badge, for example "NUMBER ONE".
  final String status;

  /// The chart position badge. Stories about an artist show none, except
  /// the artist's own #1 among your artists (F-Q23).
  final int? rank;

  /// Places a rising song climbed, shown beside the headline; null without
  /// a comparable rise (MomentClimb). Never changes the headline itself.
  final int? climb;
  final MomentVisual visual;

  /// A developing story's thread, oldest first (DevelopingStories): every
  /// climb it tells. Empty for every other story.
  final List<MomentStoryUpdate> updates;

  /// App Update 1.3: the new-release debut this story tells, if any. Not
  /// yet [NewReleaseRewording.recorded] the first time it is composed; the
  /// controller then stores its publication, which every later telling
  /// uses.
  final NewReleaseRewording? newRelease;

  /// Updated since it was first published: a developing story with more
  /// than one climb.
  bool get isDeveloping => updates.length > 1;

  String get id => item.id;
  DateTime get occurredAt => item.occurredAt;
}

/// The Sonus Moments editorial desk (SN-45).
///
/// From recorded chart facts it decides which stories to publish, which
/// publisher writes each one, and which of the family's headlines it uses:
///
/// - **Stable:** a story's publisher and headline depend only on its own
///   recorded identity and the stories published before it, so reopening
///   the feed, restarting the app or syncing never rewrites a story.
/// - **Varied:** a story never repeats the headline of the story just
///   before it when the family has another that fits.
/// - **Truthful:** a headline is only used when the story has every fact
///   it states; otherwise another one, or the family's plain one, is used.
/// - **Not spam:** minor stories (deep debuts, Bubbling Under arrivals) are
///   limited to [minorStoriesPerDay] a day; the first ones of the day are
///   kept, so later plays never remove a story already shown. Under the
///   SN-50 rules ([MomentStoryPlanner]) chart entries are guaranteed and
///   never count toward that cap.
class MomentEditorialDesk {
  const MomentEditorialDesk({
    required this.lookups,
    this.rules = ChartMomentRules.legacy,
    this.minorStoriesPerDay = 3,
    this.refinedCatalog,
    this.refinedCatalogs,
    this.newReleases,
  });

  final MomentLookups lookups;

  /// App Update 1.3: re-words a song's first qualifying debut story as its
  /// new-release debut. Null, or not active (unapproved, or no recorded
  /// start), changes no story.
  final NewReleaseDebutDesk? newReleases;

  /// Which stories follow the SN-50 rules; none without an activation.
  final ChartMomentRules rules;
  final int minorStoriesPerDay;

  /// Headlines for stories under the refined rules;
  /// [RefinedHeadlineCatalog.standard] when null. Stories under the earlier
  /// rules always use [MomentHeadlines.legacyOf].
  final RefinedHeadlineCatalog? refinedCatalog;

  /// Refined catalogs by version, in place of
  /// [RefinedHeadlineCatalog.versions] (tests).
  final Map<int, RefinedHeadlineCatalog>? refinedCatalogs;

  /// The weekly chart's largest climb worth a story.
  static const int biggestGainerMinimumPlaces = 10;

  /// Published stories, newest first.
  List<MomentStory> compose(Iterable<ChartMomentFeedItem> items) {
    // App Update 1.5: milestone records are told on their own
    // (MilestoneRecordStories); every other story is planned and written
    // from the group's other facts exactly as before.
    final groups =
        [for (final item in items) MilestoneRecordStories.split(item)]
          ..sort((a, b) {
            final byTime = a.item.occurredAt.compareTo(b.item.occurredAt);
            return byTime != 0 ? byTime : a.item.id.compareTo(b.item.id);
          });
    final chronological = [for (final group in groups) ?group.core];
    final gainers = _biggestGainers(chronological, rules);
    final planner = MomentStoryPlanner(chronological, biggestGainers: gainers);

    final minorPerDay = <String, int>{};
    final stories = <MomentStory>[];
    String? previousVariant;

    final told = <String>{};

    // App Update 1.3: each song's one debut to tell as a new release.
    final newReleases = this.newReleases;
    final firstDebuts =
        newReleases?.select(chronological) ??
        const <String, ChartMomentEvent>{};
    final newReleaseTold = <String>{};

    // SN-50 developing stories: repeated climbs of one entity on one chart
    // in one day are one living story, told at its latest climb.
    final chains = DevelopingStories.chains([
      for (final item in chronological) ...item.events,
    ], rules);
    final chainOf = <String, String>{
      for (final MapEntry(key: key, value: chain) in chains.entries)
        for (final event in chain) event.deduplicationKey: key,
    };
    // Chains with at least one climb told only as a climb: those become a
    // developing story. A chain made only of climbs inside other news (a
    // #1, a new zone) leaves that news to tell it.
    final developing = <String>{};
    for (final item in chronological) {
      if (item.dominantEventType != ChartMomentEventType.rankRise) continue;
      for (final event in item.events) {
        final key = chainOf[event.deduplicationKey];
        if (key != null && chains[key]!.length > 1) developing.add(key);
      }
    }

    // The stories of one group's facts other than milestone records,
    // planned and written exactly as before App Update 1.5.
    void tellGroup(ChartMomentFeedItem item) {
      // SN-50 R-V: the refined catalog version the story was first told
      // with on this install; null under the earlier rules.
      final catalogVersion = rules.catalogVersionFor(
        scope: item.scope,
        occurredAt: item.occurredAt,
        weekStartUtc: item.weekStartUtc,
      );
      final refined = catalogVersion != null;
      // A refined story whose catalog this build lacks is held rather than
      // re-told with other words.
      if (refined && _catalogFor(catalogVersion) == null) return;
      // SN-50 device polish: from its start, every recorded chart
      // achievement is told, without the daily cap.
      final complete = !refined && rules.tellsEveryChartEvent(item.occurredAt);
      final desked = refined
          ? planner.plan(item)
          : _legacyPlan(item, gainers, complete: complete);
      // App Update 1.1: from the chronicle start, all-time stories are
      // planned by the chronicle; earlier stories keep their telling.
      final planned = MomentChronicle.applies(item, rules.chronicles)
          ? MomentChronicle.revise(item, desked)
          : desked;

      // The developing story whose latest climb this item holds, if any.
      String? developingHere;
      for (final event in item.events) {
        final key = chainOf[event.deduplicationKey];
        if (key != null &&
            developing.contains(key) &&
            chains[key]!.last.deduplicationKey == event.deduplicationKey &&
            told.add(key)) {
          developingHere = key;
        }
      }

      for (final moment in planned) {
        if (moment.family.isChronicle) {
          final story = MomentChronicle.write(
            moment,
            lookups,
            previousVariant: previousVariant,
          );
          previousVariant = story.variantId;
          stories.add(story);
          continue;
        }
        // Release safety: drafts never publish, not even with a plain
        // fallback headline (MomentHeadlines.approvedFamilies).
        if (!MomentHeadlines.approvedFamilies.contains(moment.family)) {
          continue;
        }
        // A climb that is part of a developing story is told in it.
        if (_isClimbFamily(moment.family) &&
            moment.item.dominantEventType == ChartMomentEventType.rankRise &&
            moment.item.events.any(
              (event) => developing.contains(chainOf[event.deduplicationKey]),
            )) {
          continue;
        }
        final facts = MomentFacts.of(
          moment.item,
          lookups,
          refined: refined,
          catalogVersion: catalogVersion,
          polished: complete,
          jump: moment.jump,
        );
        if (!moment.mandatory &&
            !complete &&
            moment.family.tierFor(facts.rank) == MomentTier.minor) {
          // The feed is paged in these same days.
          final day = ChartMomentFeedPager.localDay(item.occurredAt);
          final count = minorPerDay[day] ?? 0;
          if (count >= minorStoriesPerDay) continue;
          minorPerDay[day] = count + 1;
        }

        var rewording = newReleases?.rewordingFor(
          moment.item,
          moment.family,
          firstDebuts,
          featured: moment.item.chartType == ChartType.songs
              ? lookups.featuredOf(moment.item.entity.entityId)
              : const [],
        );
        if (rewording != null && !newReleaseTold.add(rewording.storyKey)) {
          rewording = null;
        }

        final story = _write(
          moment.item,
          moment.family,
          facts,
          previousVariant,
          excluded: moment.excludedVariants,
          rewording: rewording,
        );
        previousVariant = story.variantId;
        stories.add(story);
      }

      if (developingHere != null) {
        final story = _writeDeveloping(developingHere, chains[developingHere]!);
        previousVariant = story.variantId;
        stories.add(story);
      }
    }

    // The line the latest milestone record story used: records keep their
    // own, so the play's other stories read exactly as they would alone.
    String? previousRecordVariant;

    for (final group in groups) {
      final storiesBefore = stories.length;
      final core = group.core;
      if (core != null) tellGroup(core);
      // A play's record stories follow its other stories in the feed
      // (newest first, so they are written before them).
      final records = [
        for (final moment in MilestoneRecordStories.plan(group))
          MilestoneRecordStories.write(
            moment,
            lookups,
            previousVariant: previousRecordVariant,
          ),
      ];
      for (final story in records) {
        previousRecordVariant = story.variantId;
      }
      stories.insertAll(storiesBefore, records.reversed);
    }

    return List.unmodifiable(stories.reversed);
  }

  static bool _isClimbFamily(MomentFamily family) =>
      family == MomentFamily.songBigClimb ||
      family == MomentFamily.releaseClimb;

  /// A developing story: one entity's climbs on one chart in one day, told
  /// at the latest, with every climb kept in [MomentStory.updates].
  MomentStory _writeDeveloping(String key, List<ChartMomentEvent> chain) {
    final latest = chain.last;
    final item = ChartMomentFeedAggregator.storyItem(
      id: 'moment-developing:$key',
      events: [latest],
    );
    final family = item.chartType == ChartType.albums
        ? MomentFamily.releaseClimb
        : MomentFamily.songBigClimb;
    final facts = MomentFacts.of(item, lookups, polished: true);
    final summary = DevelopingSummary(chain);
    final updates = DevelopingStories.thread(
      chain,
      title: facts.title,
      chart: facts.chart,
      subject: facts.subject,
    );
    final daily = _hash('${item.id}|publisher').isEven;
    final publisher = daily
        ? MomentPublisher.sonusDaily
        : MomentPublisher.pulsePop;
    final s = facts.subject;
    final chart = facts.chart;
    final net = MomentClimb.placesText(summary.net.abs());
    final latestPlaces = MomentClimb.placesText(summary.latest);

    final String headline;
    if (summary.reboundedAfterSlip && summary.net <= 0) {
      // Not higher than where it began: tell the rebound, nothing more.
      headline =
          'After slipping to #${summary.latestFrom}, $s rebounds '
          '$latestPlaces to #${summary.current} on $chart.';
    } else if (summary.newHigh) {
      headline = daily
          ? '$s rises to a new career high of #${summary.current} on $chart, '
                'up $net from #${summary.start} earlier.'
          : 'New career high! $s is up $net since #${summary.start}, now '
                '#${summary.current} on $chart.';
    } else if (summary.reboundedAfterSlip) {
      headline =
          'After slipping to #${summary.latestFrom}, $s rebounds '
          '$latestPlaces to #${summary.current} on $chart, up $net from '
          '#${summary.start} earlier.';
    } else {
      headline = daily
          ? '$s rises to #${summary.current} on $chart, up $net from '
                '#${summary.start} earlier.'
          : 'Still climbing: $s is up $net since #${summary.start}, now '
                '#${summary.current} on $chart.';
    }
    final count = updates.length - 1;
    final body = [
      count == 1
          ? 'Updated once since it was first told.'
          : 'Updated $count times since it was first told.',
      if (summary.best < summary.current)
        'Its best in this story was #${summary.best}.',
    ].join(' ');

    final variant = HeadlineVariant(
      daily ? 'developing-d' : 'developing-p',
      publisher,
      (_) => headline,
      requires: const {MomentFact.rank, MomentFact.places},
    );
    return MomentStory(
      item: item,
      family: family,
      facts: facts,
      publisher: publisher,
      variantId: variant.id,
      headline: headline,
      body: body,
      kicker: _kicker(family, facts),
      status: 'CLIMBING',
      rank: summary.current,
      climb: summary.net > 0 ? summary.net : null,
      updates: List.unmodifiable(updates),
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

  /// Approved news held back until its headlines are approved (SN-50
  /// BUG-04, BLOCKED_EDITORIAL), under the same rules as [compose]. Never
  /// shown; for checks and reports only.
  List<GatedMoment> copyGated(Iterable<ChartMomentFeedItem> items) {
    final all = items.toList();
    final planner = MomentStoryPlanner(
      all,
      biggestGainers: _biggestGainers(all, rules),
    );
    return [
      for (final item in all)
        if (rules.appliesTo(
          scope: item.scope,
          occurredAt: item.occurredAt,
          weekStartUtc: item.weekStartUtc,
        )) ...[
          ...planner.copyGated(item),
          // Planned stories held by the approved-family guard.
          for (final moment in planner.plan(item))
            if (!MomentHeadlines.approvedFamilies.contains(moment.family))
              GatedMoment(
                moment.item.id,
                GatedMomentKind.unapprovedCopy,
                moment.item.events.first,
                family: moment.family,
                story: moment.item,
              ),
        ],
    ];
  }

  /// The refined catalog for [version]; null when this build lacks it.
  RefinedHeadlineCatalog? _catalogFor(int version) =>
      refinedCatalogs?[version] ??
      refinedCatalog ??
      RefinedHeadlineCatalog.forVersion(version);

  /// Before the SN-50 rules: one story per group, as first published.
  static List<PlannedMoment> _legacyPlan(
    ChartMomentFeedItem item,
    Set<String> gainers, {
    bool complete = false,
  }) {
    final family = MomentFamily.of(
      item,
      biggestGainer: gainers.contains(item.id),
      complete: complete,
    );
    return family == null ? const [] : [PlannedMoment(item, family)];
  }

  MomentStory _write(
    ChartMomentFeedItem item,
    MomentFamily family,
    MomentFacts facts,
    String? previousVariant, {
    Set<String> excluded = const {},
    NewReleaseRewording? rewording,
  }) {
    final climb = MomentClimb.of(item, family, facts);
    // From the climb wording's start on, a rising song's story under the
    // earlier rules names the places it climbed; earlier stories keep the
    // published catalog's words.
    final statesClimb =
        !facts.refined &&
        climb != null &&
        MomentClimb.headlineFamilies.contains(family) &&
        rules.statesClimb(item.occurredAt);
    final variants = [
      for (final variant
          in facts.refined
              ? _catalogFor(facts.catalogVersion!)!.of(family, facts)
              : statesClimb
              ? ClimbHeadlines.of(family)
              : MomentHeadlines.legacyOf(family))
        if (!excluded.contains(variant.id)) variant,
    ];
    // App Update 1.5: a song milestone reached under the open-ended cadence
    // (from its recorded start, by the play's own instant) is PulsePop's,
    // under either rules; earlier milestones keep their publisher.
    final publisher =
        family == MomentFamily.songStreamMilestone &&
            rules.opensMilestoneCadence(item.occurredAt)
        ? MomentPublisher.pulsePop
        : facts.refined
        ? publisherFor(family)
        : _hash('${item.id}|publisher').isEven
        ? MomentPublisher.sonusDaily
        : MomentPublisher.pulsePop;

    var candidates = [
      // App Update 1.3: a new-release debut has exactly one wording.
      if (rewording != null)
        HeadlineVariant(
          rewording.variantId,
          publisher,
          (_) => rewording.headline,
          requires: const {MomentFact.rank},
        )
      else
        for (final variant in variants)
          if (variant.publisher == publisher && variant.fits(facts)) variant,
    ];
    // A verified displacement is the story: say who was passed.
    if (facts.rivalTitle != null) {
      final naming = [
        for (final variant in candidates)
          if (variant.requires.contains(MomentFact.rival)) variant,
      ];
      if (naming.isNotEmpty) candidates = naming;
    }
    if (candidates.isEmpty) {
      candidates = [
        for (final variant in variants)
          if (variant.fits(facts)) variant,
      ];
    }
    // Plain wording when no headline's facts are all there.
    if (candidates.isEmpty) {
      candidates = [
        HeadlineVariant(
          'neutral-${family.name}',
          publisher,
          (f) => _neutralHeadline(family, f),
        ),
      ];
    }

    var index = _hash('${item.id}|headline') % candidates.length;
    if (candidates[index].id == previousVariant && candidates.length > 1) {
      index = (index + 1) % candidates.length;
    }
    final variant = candidates[index];
    final headline = variant.build(facts);

    return MomentStory(
      item: item,
      family: family,
      facts: facts,
      publisher: variant.publisher,
      variantId: variant.id,
      headline: headline,
      body: _supportingText(
        family,
        facts,
        variant,
        storyId: item.id,
        // A new-release headline already credits the featured artists as
        // published; today's credits never add to it.
        creditFeatured: rewording == null,
      ),
      kicker: _kicker(family, facts),
      status:
          facts.polished &&
              family == MomentFamily.songBigClimb &&
              (climb ?? 0) < AllTimeHistoryReplay.bigClimbPlaces
          ? 'CLIMBING'
          : _status(family),
      rank: switch (family) {
        MomentFamily.artistTopArtist => 1,
        MomentFamily.artistSimultaneous ||
        MomentFamily.artistSimultaneousReleases ||
        MomentFamily.artistChartSweep ||
        MomentFamily.artistTop10Presence ||
        MomentFamily.artistHot100Presence ||
        MomentFamily.artistJointControl ||
        MomentFamily.artistStreamMilestone => null,
        _ => facts.rank,
      },
      climb: climb,
      newRelease: rewording,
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

  /// The supporting text a story of [family] told with [variant] gets
  /// (App Update 1.5 milestone records use it as every story does).
  static String? supportingTextFor(
    MomentFamily family,
    MomentFacts facts,
    HeadlineVariant variant,
  ) => _supportingText(family, facts, variant);

  /// The kicker of streaming milestone stories.
  static const String streamingMilestoneKicker = 'Streaming milestone';

  static String _neutralHeadline(MomentFamily family, MomentFacts facts) {
    if (family.isNumberOne) return '${facts.work} is #1 on ${facts.chart}.';
    final rank = facts.rank;
    if (rank != null) return '${facts.subject} is #$rank on ${facts.chart}.';
    return '${facts.subject} has news on Sonus.';
  }

  /// At most two sentences of verified facts the headline did not state.
  static String? _supportingText(
    MomentFamily family,
    MomentFacts facts,
    HeadlineVariant variant, {
    String storyId = '',
    bool creditFeatured = true,
  }) {
    final used = variant.requires;
    final it = facts.chartType == ChartType.songs
        ? 'The song'
        : 'The ${facts.releaseWord}';
    final sentences = <String>[];

    // Device polish: a headline that names the song without its featured
    // artists is followed by them, first, so every new story credits them.
    final featuredArtists = facts.featuredArtists;
    final credited =
        creditFeatured &&
        featuredArtists.isNotEmpty &&
        !variant.build(facts).contains(featuredArtists.first);
    if (credited) {
      sentences.add('Featuring ${MomentFacts.nameList(featuredArtists)}.');
    }

    final newTop = facts.newTopArtist;
    final passed = facts.passedTopArtist;
    if (newTop != null && passed != null) {
      sentences.add(
        'The same stream makes $newTop your #1 artist, passing $passed.',
      );
    }

    if (family.isNumberOne &&
        facts.rivalTitle != null &&
        !used.contains(MomentFact.rival)) {
      sentences.add('${facts.rivalSubject} had been #1.');
    }

    final climbs = switch (family) {
      MomentFamily.songFirstNumberOne ||
      MomentFamily.songReturnsToNumberOne ||
      MomentFamily.songNewPeak ||
      MomentFamily.songHot100Breakthrough ||
      MomentFamily.releaseReachesNumberOne ||
      MomentFamily.releaseReturnsToNumberOne ||
      MomentFamily.releaseNewPeak ||
      MomentFamily.artistFirstNumberOne ||
      MomentFamily.artistNthNumberOne ||
      MomentFamily.artistFirstTop10 ||
      MomentFamily.artistNthTop10 => true,
      _ => false,
    };
    final previous = facts.previousRank;
    final peak = facts.previousPeak;
    final peakNamed =
        used.contains(MomentFact.previousPeak) && previous == peak;
    final tellsPeak =
        (family == MomentFamily.songReentry ||
            family == MomentFamily.releaseReentry ||
            family == MomentFamily.songNewPeak ||
            family == MomentFamily.releaseNewPeak) &&
        peak != null &&
        !used.contains(MomentFact.previousPeak);
    // SN-50 P-005/P-006: no single stream moved a finished week
    // (F-Q8/F-Q24), so refined weekly stories name the week before.
    final finishedWeek = facts.weekly && facts.refined;
    if (climbs &&
        previous != null &&
        previous != facts.rank &&
        !peakNamed &&
        !used.contains(MomentFact.previousRank)) {
      // One sentence when the rank before was also the best.
      final bestToo = tellsPeak && previous == peak;
      sentences.add(switch ((finishedWeek, bestToo)) {
        (true, true) =>
          '$it was at #$previous the week before, its best '
              'until then.',
        (true, false) => '$it was at #$previous the week before.',
        (false, true) =>
          '$it was at #$previous, its best so far, before this stream.',
        (false, false) => '$it was at #$previous before this stream.',
      });
    }

    if (tellsPeak && !(climbs && previous == peak && previous != null)) {
      sentences.add('Its previous best was #$peak.');
    }

    final owner = facts.ownerName;
    if (owner != null &&
        facts.chartType == ChartType.songs &&
        !used.contains(MomentFact.owner)) {
      sentences.add('${facts.work} belongs to $owner.');
    }

    final streams = facts.streams;
    final milestoneStory = switch (family) {
      MomentFamily.songStreamMilestone ||
      MomentFamily.releaseStreamMilestone ||
      MomentFamily.artistStreamMilestone => true,
      _ => false,
    };
    // A handful of streams is what every early story has; it is not worth
    // a sentence.
    if (family == MomentFamily.songHot100MajorJump ||
        family == MomentFamily.songHot100ClimbRun) {
      final sentence = _jumpStreamSentence(facts.jump, storyId);
      if (sentence != null) sentences.add(sentence);
    } else if (streams != null &&
        facts.hasNotableStreams &&
        !milestoneStory &&
        !used.contains(MomentFact.streams)) {
      sentences.add(
        family == MomentFamily.artistTopArtist
            ? '${facts.title} now has ${facts.streamsText} on Sonus.'
            : sentences.any((sentence) => sentence.startsWith(it))
            ? 'It now has ${facts.streamsText} on Sonus.'
            : '$it now has ${facts.streamsText} on Sonus.',
      );
    }

    // Device polish: guests are credited apart from featured artists.
    final guests = facts.guests;
    if (guests.isNotEmpty) {
      sentences.add(
        guests.length == 1
            ? 'With a guest appearance by ${guests.single}.'
            : 'With guest appearances by ${MomentFacts.nameList(guests)}.',
      );
    }

    if (sentences.isEmpty) return null;
    return sentences
        .take(2 + (guests.isEmpty ? 0 : 1) + (credited ? 1 : 0))
        .join(' ');
  }

  /// The approved streaming sentence of a chart-jump story (CJ-040 or
  /// CJ-041), body text only: verified comparable weeks, at least
  /// [MomentFacts.notableStreams] qualified streams this week and a gain.
  static String? _jumpStreamSentence(ChartJumpFacts? jump, String storyId) {
    final week = jump?.weekStreams;
    final gain = jump?.streamGain;
    if (week == null ||
        gain == null ||
        week < MomentFacts.notableStreams ||
        gain <= 0) {
      return null;
    }
    return _hash('$storyId|streams').isEven
        ? 'The song earned $week qualified streams in the finalized chart '
              'week, $gain more than the preceding week.'
        // CJ-041, completed-week wording (Batch 3).
        : 'Qualified streams: $week (up $gain on the week before).';
  }

  static String _kicker(MomentFamily family, MomentFacts facts) {
    switch (family) {
      case MomentFamily.artistTopArtist:
        return 'Your artists';
      case MomentFamily.songStreamMilestone ||
          MomentFamily.releaseStreamMilestone ||
          MomentFamily.artistStreamMilestone ||
          MomentFamily.editionMilestone ||
          MomentFamily.editionComplete ||
          MomentFamily.deluxeExtras ||
          MomentFamily.artistSpeedRecord:
        return streamingMilestoneKicker;
      default:
        return facts.weekly ? 'Weekly ${facts.chartName}' : facts.chartName;
    }
  }

  static String _status(MomentFamily family) => switch (family) {
    MomentFamily.songDebutNumberOne ||
    MomentFamily.releaseDebutNumberOne => '#1 DEBUT',
    MomentFamily.songFirstNumberOne ||
    MomentFamily.releaseReachesNumberOne ||
    MomentFamily.songSelfReplacement ||
    MomentFamily.releaseSelfReplacement => 'NUMBER ONE',
    MomentFamily.songReturnsToNumberOne ||
    MomentFamily.releaseReturnsToNumberOne => 'BACK AT #1',
    MomentFamily.artistFirstNumberOne ||
    MomentFamily.artistFirstNumberOneRelease => 'FIRST #1',
    MomentFamily.artistNthNumberOne ||
    MomentFamily.artistNthNumberOneRelease ||
    MomentFamily.artistRepeatNumberOne ||
    MomentFamily.artistRepeatNumberOneRelease => '#1 HIT',
    MomentFamily.songDebutTop10 ||
    MomentFamily.songDebut ||
    MomentFamily.songBubblingUnderDebut ||
    MomentFamily.releaseDebut => 'DEBUT',
    MomentFamily.songHot100Breakthrough => 'HOT 100 BREAKTHROUGH',
    MomentFamily.songNewPeak ||
    MomentFamily.releaseNewPeak ||
    MomentFamily.songFirstThreshold ||
    MomentFamily.releaseFirstThreshold ||
    MomentFamily.songThresholds ||
    MomentFamily.releaseThresholds => 'NEW PEAK',
    MomentFamily.songPeakMatch => 'PEAK MATCH',
    MomentFamily.songBigClimb ||
    MomentFamily.songHot100MajorJump ||
    MomentFamily.songHot100ClimbRun => 'BIG CLIMB',
    MomentFamily.releaseClimb => 'CLIMBING',
    MomentFamily.songBiggestGainer => 'BIGGEST GAINER',
    MomentFamily.songReentry || MomentFamily.releaseReentry => 'RE-ENTRY',
    MomentFamily.songStreamMilestone ||
    MomentFamily.releaseStreamMilestone ||
    MomentFamily.artistStreamMilestone => 'MILESTONE',
    MomentFamily.songWeeksMilestone ||
    MomentFamily.releaseWeeksMilestone => 'LONGEVITY',
    MomentFamily.artistFirstHot100 => 'FIRST HOT 100 ENTRY',
    MomentFamily.artistFirstTop10 => 'FIRST TOP 10',
    MomentFamily.artistNthTop10 => 'TOP 10 HIT',
    MomentFamily.artistTopArtist => 'TOP ARTIST',
    MomentFamily.artistSimultaneous ||
    MomentFamily.artistSimultaneousReleases => 'RECORD',
    MomentFamily.artistChartSweep => 'CHART SWEEP',
    MomentFamily.artistTop10Presence ||
    MomentFamily.artistHot100Presence => 'RECORD',
    MomentFamily.artistJointControl => 'JOINT CONTROL',
    MomentFamily.songBubblingUnderFall => 'FALL',
    MomentFamily.songHot100Exit => 'HOT 100 EXIT',
    // App Update 1.1: MomentChronicle writes these stories' status.
    MomentFamily.songChartMove || MomentFamily.releaseChartMove => 'CLIMBING',
    MomentFamily.songNumberOneHold ||
    MomentFamily.releaseNumberOneHold => '#1 HOLD',
    MomentFamily.songHot100Return => 'RE-ENTRY',
    MomentFamily.songHot100Departure => 'EXIT (HOT 100)',
    MomentFamily.songChartDeparture ||
    MomentFamily.releaseChartDeparture => 'CHART EXIT',
    // App Update 1.5: MilestoneRecordStories writes these stories' status.
    MomentFamily.editionMilestone ||
    MomentFamily.editionComplete ||
    MomentFamily.deluxeExtras ||
    MomentFamily.artistSpeedRecord => MilestoneRecordHeadlines.status(family),
    // App Update 1.6: Sonus Base's desk writes its stories' status.
    MomentFamily.sonusBase => 'SONUS BASE',
  };

  /// Who writes a story under the SN-50 rules (F-Q28), by its character
  /// rather than an even split; earlier stories keep the publisher they
  /// were first published with. When the family has no headline in that
  /// voice that fits, the other publisher's headline is used.
  ///
  /// - **Sonus Daily**, measured and factual: debuts below the Top 10 and
  ///   Bubbling Under arrivals, re-entries, chart zones, peak matches,
  ///   streaming and longevity milestones, an artist's first Hot 100 entry,
  ///   counted career records (nth Top 10, nth or repeat #1) and roundups.
  /// - **PulsePop**, expressive and energetic: #1 arrivals, returns and
  ///   self-replacements, Top 10 debuts, new peaks, big climbs, the biggest
  ///   gainer, Hot 100 breakthroughs, an artist's first Top 10 or #1, and a
  ///   new top artist.
  ///
  /// App Update 1.5: a song milestone reached from the open-ended cadence's
  /// start ([ChartMomentRules.opensMilestoneCadence]) is PulsePop's instead.
  static MomentPublisher publisherFor(MomentFamily family) => switch (family) {
    MomentFamily.songDebut ||
    MomentFamily.songBubblingUnderDebut ||
    MomentFamily.songReentry ||
    MomentFamily.songPeakMatch ||
    MomentFamily.songStreamMilestone ||
    MomentFamily.songWeeksMilestone ||
    MomentFamily.songFirstThreshold ||
    MomentFamily.songThresholds ||
    MomentFamily.releaseDebut ||
    MomentFamily.releaseReentry ||
    MomentFamily.releaseStreamMilestone ||
    MomentFamily.releaseWeeksMilestone ||
    MomentFamily.releaseFirstThreshold ||
    MomentFamily.releaseThresholds ||
    MomentFamily.artistFirstHot100 ||
    MomentFamily.artistNthTop10 ||
    MomentFamily.artistNthNumberOne ||
    MomentFamily.artistNthNumberOneRelease ||
    MomentFamily.artistRepeatNumberOne ||
    MomentFamily.artistRepeatNumberOneRelease ||
    MomentFamily.artistStreamMilestone ||
    MomentFamily.artistSimultaneous ||
    MomentFamily.artistSimultaneousReleases ||
    MomentFamily.artistChartSweep ||
    MomentFamily.artistTop10Presence ||
    MomentFamily.artistHot100Presence ||
    MomentFamily.artistJointControl ||
    MomentFamily.songHot100ClimbRun ||
    MomentFamily.songBubblingUnderFall ||
    MomentFamily.songHot100Exit ||
    MomentFamily.releaseClimb ||
    MomentFamily.songNumberOneHold ||
    MomentFamily.releaseNumberOneHold ||
    MomentFamily.songHot100Departure ||
    MomentFamily.songChartDeparture ||
    MomentFamily.releaseChartDeparture ||
    // App Update 1.5: every approved milestone record line is Sonus
    // Daily's.
    MomentFamily.editionMilestone ||
    MomentFamily.editionComplete ||
    MomentFamily.deluxeExtras ||
    MomentFamily.artistSpeedRecord => MomentPublisher.sonusDaily,
    MomentFamily.songChartMove ||
    MomentFamily.releaseChartMove ||
    MomentFamily.songHot100Return => MomentPublisher.pulsePop,
    MomentFamily.songDebutNumberOne ||
    MomentFamily.songDebutTop10 ||
    MomentFamily.songHot100Breakthrough ||
    MomentFamily.songFirstNumberOne ||
    MomentFamily.songReturnsToNumberOne ||
    MomentFamily.songNewPeak ||
    MomentFamily.songBigClimb ||
    MomentFamily.songBiggestGainer ||
    MomentFamily.songSelfReplacement ||
    MomentFamily.releaseDebutNumberOne ||
    MomentFamily.releaseReachesNumberOne ||
    MomentFamily.releaseReturnsToNumberOne ||
    MomentFamily.releaseNewPeak ||
    MomentFamily.releaseSelfReplacement ||
    MomentFamily.artistFirstTop10 ||
    MomentFamily.artistFirstNumberOne ||
    MomentFamily.artistFirstNumberOneRelease ||
    MomentFamily.artistTopArtist ||
    MomentFamily.songHot100MajorJump => MomentPublisher.pulsePop,
    // App Update 1.6: only Sonus Base tells Sonus Base's stories.
    MomentFamily.sonusBase => MomentPublisher.sonusBase,
  };

  /// Per finalized week and chart, the story with the largest verified
  /// climb, when it climbed at least [biggestGainerMinimumPlaces].
  static Set<String> _biggestGainers(
    List<ChartMomentFeedItem> items,
    ChartMomentRules rules,
  ) {
    final best = <String, (ChartMomentFeedItem, int)>{};
    for (final item in items) {
      // SN-50: a climb counts even when a new peak or zone leads its story.
      final climbed =
          rules.appliesTo(
            scope: item.scope,
            occurredAt: item.occurredAt,
            weekStartUtc: item.weekStartUtc,
          )
          ? item.contains(ChartMomentEventType.rankRise)
          : item.dominantEventType == ChartMomentEventType.rankRise;
      if (item.scope != ChartMomentScope.finalized || !climbed) continue;
      final rise = item.events.firstWhere(
        (event) => event.eventType == ChartMomentEventType.rankRise,
      );
      // SN-50 BUG-04: a move from Bubbling Under into the Hot 100 is a
      // Hot 100 arrival, not a climb on it (E-Q1).
      // The device polish follows it too, from its start.
      if (_crossesIntoHot100(rise) &&
          (rules.appliesTo(
                scope: item.scope,
                occurredAt: item.occurredAt,
                weekStartUtc: item.weekStartUtc,
              ) ||
              rules.tellsEveryChartEvent(item.occurredAt))) {
        continue;
      }
      final places = rise.movementDistance ?? 0;
      if (places < biggestGainerMinimumPlaces) continue;
      final key =
          '${item.chartType.name}:${item.weekStartUtc.millisecondsSinceEpoch}';
      final current = best[key];
      if (current == null ||
          places > current.$2 ||
          (places == current.$2 && item.id.compareTo(current.$1.id) < 0)) {
        best[key] = (item, places);
      }
    }
    return {for (final entry in best.values) entry.$1.id};
  }

  static bool _crossesIntoHot100(ChartMomentEvent rise) {
    const limit = ChartRankingEngine.officialChartLimit;
    final before = rise.previousRank;
    final now = rise.currentRank;
    return rise.chartType == ChartType.songs &&
        before != null &&
        now != null &&
        before > limit &&
        now <= limit;
  }

  /// FNV-1a: the same text always gives the same number, on every device
  /// and every run.
  static int _hash(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }
}
