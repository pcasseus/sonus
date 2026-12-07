import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/moments/chart_moment_artist_dominance.dart';
import '../../../charts/domain/moments/chart_moment_event.dart';
import '../../../charts/domain/moments/chart_moment_event_type.dart';
import '../../../charts/domain/moments/chart_moment_scope.dart';
import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../../charts/presentation/editorial/moment_family.dart';

/// One continuing run, as its stored facts identify it: the chart, the
/// song, release or artist, the story family, the achievement the run is
/// of, and the first day of the run (a local calendar day, held as a UTC
/// date; for a run of chart weeks, the first day of its first week).
typedef HomeHeadlineStreak = ({
  ChartType chart,
  String entityId,
  MomentFamily family,
  String achievement,
  DateTime runStartDay,
});

/// Turns a stored instant into local wall-clock fields.
typedef HomeHeadlineToLocal = DateTime Function(DateTime instant);

/// Home shows the newest story of each continuing streak (App Update 1.4).
/// The Moments feed publishes a story at each step of some runs: a Sonus
/// Daily story for every completed chart day a song or release finishes at
/// #1 ("spends a 4th straight day at #1", then "a 5th"), and on the weekly
/// charts a story at milestones of an unbroken run ("a second week at
/// #1", then "5 weeks in a row"). On Home only the newest story of a run
/// is shown and the older ones of the same run are skipped.
///
/// Runs grouped, each only from stored structured facts, never from the
/// headline:
/// - Daily #1 holds (songNumberOneHold, releaseNumberOneHold): career
///   scope, ChartMomentEvent.isDailyNumberOneHold; run start = the event's
///   day (`day:YYYY-MM-DD`) less its consecutive days at #1 minus one.
/// - Weekly longevity told as an unbroken run (songWeeksMilestone,
///   releaseWeeksMilestone): the weeks event the story tells is a
///   consecutiveWeeksMilestone or consecutiveThresholdWeeksMilestone and
///   the story's facts say so (consecutive, same weeks and zone). The
///   achievement is the event type and zone (#1, Top 10, Top 100 or the
///   whole chart); run start = the first day of the event's week less
///   (weeks - 1) weeks. A total-weeks story (totalWeeksMilestone,
///   totalThresholdWeeksMilestone) counts weeks across separate runs and
///   is never grouped.
/// - Consecutive weekly Hot 100 climbs (songHot100ClimbRun): the story's
///   verified climbing weeks (ChartJumpFacts.weeks, this week's rank
///   matching the climb event); run start = this week less (weeks - 1).
/// - Artist sweeps told as a streak (artistChartSweep): the dominance fact
///   the story tells has a streak context (the Nth straight week sweeping
///   at least that Top N); the achievement is the sweep size; run start =
///   this week less (N - 1) weeks.
///
/// A run that ended and began again starts on another day, so it is a
/// different streak. Presentation only: the stories are never changed,
/// removed, reordered or re-worded, and the shared list is never written
/// to; the Moments feed still shows every one.
abstract final class HomeHeadlineStreaks {
  /// The continuing streak [story] tells, or null for every story that is
  /// not a step of a continuing run. [toLocal] places a weekly story's
  /// chart week in local dates (device local time when null), as the Hot
  /// 100 Bulletin does.
  static HomeHeadlineStreak? of(
    MomentStory story, {
    HomeHeadlineToLocal? toLocal,
  }) => _told(story, toLocal ?? _deviceLocal)?.streak;

  static DateTime _deviceLocal(DateTime instant) => instant.toLocal();

  /// The streak [story] tells and the day it tells (the run's latest day,
  /// or the first day of its latest week, in this story).
  static ({HomeHeadlineStreak streak, DateTime day})? _told(
    MomentStory story,
    HomeHeadlineToLocal local,
  ) => switch (story.family) {
    MomentFamily.songNumberOneHold ||
    MomentFamily.releaseNumberOneHold => _dailyHold(story),
    MomentFamily.songWeeksMilestone ||
    MomentFamily.releaseWeeksMilestone => _weeksRun(story, local),
    MomentFamily.songHot100ClimbRun => _climbRun(story, local),
    MomentFamily.artistChartSweep => _sweepStreak(story, local),
    _ => null,
  };

  static ({HomeHeadlineStreak streak, DateTime day})? _dailyHold(
    MomentStory story,
  ) {
    final item = story.item;
    if (item.scope != ChartMomentScope.allTime) return null;
    ChartMomentEvent? hold;
    for (final event in item.events) {
      if (event.isDailyNumberOneHold) {
        hold = event;
        break;
      }
    }
    if (hold == null) return null;
    final days = hold.milestoneValue;
    final day = _day(hold.sourceId);
    if (days == null || days < 1 || day == null) return null;
    final entityId = hold.entity.entityId.trim();
    if (entityId.isEmpty) return null;
    return (
      streak: (
        chart: hold.chartType,
        entityId: entityId,
        family: story.family,
        achievement: 'daily-number-one',
        runStartDay: DateTime.utc(day.year, day.month, day.day - (days - 1)),
      ),
      day: day,
    );
  }

  /// The weeks event a longevity story tells is the first one of its
  /// events, as MomentFacts reads it.
  static ({HomeHeadlineStreak streak, DateTime day})? _weeksRun(
    MomentStory story,
    HomeHeadlineToLocal local,
  ) {
    final item = story.item;
    if (item.scope != ChartMomentScope.finalized) return null;
    ChartMomentEvent? told;
    for (final event in item.events) {
      if (_weeksTypes.contains(event.eventType)) {
        told = event;
        break;
      }
    }
    if (told == null ||
        told.scope != ChartMomentScope.finalized ||
        !_consecutiveTypes.contains(told.eventType)) {
      return null;
    }
    final weeks = told.milestoneValue;
    final facts = story.facts;
    if (weeks == null ||
        weeks < 1 ||
        !facts.consecutive ||
        facts.weeks != weeks ||
        facts.threshold != told.threshold) {
      return null;
    }
    return _weekly(
      story: story,
      event: told,
      entityId: told.entity.entityId,
      achievement: '${told.eventType.name}:${told.threshold ?? 'chart'}',
      weeks: weeks,
      local: local,
    );
  }

  static ({HomeHeadlineStreak streak, DateTime day})? _climbRun(
    MomentStory story,
    HomeHeadlineToLocal local,
  ) {
    final item = story.item;
    final jump = story.facts.jump;
    if (item.scope != ChartMomentScope.finalized || jump == null) return null;
    ChartMomentEvent? rise;
    for (final event in item.events) {
      if (event.eventType == ChartMomentEventType.rankRise) {
        rise = event;
        break;
      }
    }
    if (rise == null ||
        rise.scope != ChartMomentScope.finalized ||
        rise.currentRank != jump.toRank ||
        jump.weeks < 1) {
      return null;
    }
    return _weekly(
      story: story,
      event: rise,
      entityId: rise.entity.entityId,
      achievement: 'hot-100-climbs',
      weeks: jump.weeks,
      local: local,
    );
  }

  static ({HomeHeadlineStreak streak, DateTime day})? _sweepStreak(
    MomentStory story,
    HomeHeadlineToLocal local,
  ) {
    final item = story.item;
    if (item.scope != ChartMomentScope.finalized) return null;
    ChartMomentEvent? dominant;
    for (final event in item.events) {
      if (event.eventType == item.dominantEventType) {
        dominant = event;
        break;
      }
    }
    if (dominant == null) return null;
    final fact = ArtistDominance.of(dominant);
    final weeks = fact?.context.count;
    if (fact == null ||
        fact != story.facts.dominance ||
        fact.kind != ArtistDominanceKind.sweep ||
        fact.context.kind != DominanceContextKind.streak ||
        weeks == null ||
        weeks < 2) {
      return null;
    }
    return _weekly(
      story: story,
      event: dominant,
      entityId: dominant.entity.artistId ?? '',
      achievement: 'sweep:${fact.tier}',
      weeks: weeks,
      local: local,
    );
  }

  /// A run of [weeks] chart weeks ending with [event]'s week, read in
  /// local dates as the Hot 100 Bulletin reads its week.
  static ({HomeHeadlineStreak streak, DateTime day})? _weekly({
    required MomentStory story,
    required ChartMomentEvent event,
    required String entityId,
    required String achievement,
    required int weeks,
    required HomeHeadlineToLocal local,
  }) {
    final id = entityId.trim();
    if (id.isEmpty) return null;
    final start = local(event.weekStartUtc);
    return (
      streak: (
        chart: event.chartType,
        entityId: id,
        family: story.family,
        achievement: achievement,
        runStartDay: DateTime.utc(
          start.year,
          start.month,
          start.day - 7 * (weeks - 1),
        ),
      ),
      day: DateTime.utc(start.year, start.month, start.day),
    );
  }

  static const Set<ChartMomentEventType> _consecutiveTypes = {
    ChartMomentEventType.consecutiveWeeksMilestone,
    ChartMomentEventType.consecutiveThresholdWeeksMilestone,
  };

  static const Set<ChartMomentEventType> _weeksTypes = {
    ChartMomentEventType.consecutiveWeeksMilestone,
    ChartMomentEventType.totalWeeksMilestone,
    ChartMomentEventType.consecutiveThresholdWeeksMilestone,
    ChartMomentEventType.totalThresholdWeeksMilestone,
  };

  /// [stories] with every story skipped whose streak another story tells
  /// at a later day. The story kept for a run is the one telling its
  /// latest day, whatever order the reader gives the stories in (the first
  /// of them if two tell the same day). Every other story is kept, in the
  /// order given. [toLocal] as for [of].
  static List<MomentStory> latestOfEachStreak(
    Iterable<MomentStory> stories, {
    HomeHeadlineToLocal? toLocal,
  }) {
    final local = toLocal ?? _deviceLocal;
    final all = stories.toList(growable: false);
    final told = [for (final story in all) _told(story, local)];
    final latest = <HomeHeadlineStreak, int>{};
    for (final (i, entry) in told.indexed) {
      if (entry == null) continue;
      final kept = latest[entry.streak];
      if (kept == null || entry.day.isAfter(told[kept]!.day)) {
        latest[entry.streak] = i;
      }
    }
    return [
      for (final (i, story) in all.indexed)
        if (told[i] == null || latest[told[i]!.streak] == i) story,
    ];
  }

  /// The calendar day of a daily hold's source, `day:YYYY-MM-DD`.
  static DateTime? _day(String? sourceId) {
    const prefix = ChartMomentEvent.dailyHoldSourcePrefix;
    if (sourceId == null || !sourceId.startsWith(prefix)) return null;
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})$',
    ).firstMatch(sourceId.substring(prefix.length));
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime.utc(year, month, day);
    // Reject impossible dates rather than letting DateTime roll them over.
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }
}
