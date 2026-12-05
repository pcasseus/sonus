import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/moments/chart_moment_event.dart';
import '../../../charts/domain/moments/chart_moment_scope.dart';
import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../../charts/presentation/editorial/moment_family.dart';

/// One continuing run of days at #1, as its stored facts identify it: the
/// chart, the song or release, the story family and the first day of the
/// run (a local calendar day, held as a UTC date).
typedef HomeHeadlineStreak = ({
  ChartType chart,
  String entityId,
  MomentFamily family,
  DateTime runStartDay,
});

/// Home shows the newest story of each continuing #1 streak (App Update
/// 1.4). The Moments feed publishes one Sonus Daily story for every
/// completed chart day a song or release finishes at #1 ("spends a 4th
/// straight day at #1", then "a 5th"); on Home only the newest one of a run
/// is shown and the older ones of the same run are skipped.
///
/// Presentation only: the stories are never changed, removed, reordered or
/// re-worded, and the shared list is never written to; the Moments feed
/// still shows every one.
abstract final class HomeHeadlineStreaks {
  /// The continuing streak [story] tells, or null for every story that is
  /// not a daily #1 hold. Read from the stored facts only, never from the
  /// headline: the hold event's chart and subject, the story family, and
  /// the run's first day (the event's day, `day:YYYY-MM-DD`, less its
  /// consecutive days at #1 minus one). A run that ended and began again is
  /// a different streak.
  static HomeHeadlineStreak? of(MomentStory story) => _told(story)?.streak;

  /// The streak [story] tells and the day it tells (the run's latest day
  /// in this story).
  static ({HomeHeadlineStreak streak, DateTime day})? _told(MomentStory story) {
    final family = story.family;
    if (family != MomentFamily.songNumberOneHold &&
        family != MomentFamily.releaseNumberOneHold) {
      return null;
    }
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
        family: family,
        runStartDay: DateTime.utc(day.year, day.month, day.day - (days - 1)),
      ),
      day: day,
    );
  }

  /// [stories] with every story skipped whose streak another story tells
  /// at a later day. The story kept for a run is the one telling its
  /// latest day, whatever order the reader gives the stories in (the first
  /// of them if two tell the same day). Every other story is kept, in the
  /// order given.
  static List<MomentStory> latestOfEachStreak(Iterable<MomentStory> stories) {
    final all = stories.toList(growable: false);
    final told = [for (final story in all) _told(story)];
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
