import '../../../charts/domain/moments/chart_moment_scope.dart';
import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../../charts/presentation/editorial/moment_family.dart';
import '../../../charts/presentation/models/chart_week_label.dart';
import 'homecoming_section_copy.dart';

/// Which chart a Home headline's chart claim is on (App Update 1.4), shown
/// beside the story's kicker and read with it. Presentation only, from the
/// story's stored scope and week; the headline and kicker are never
/// changed.
///
/// - Career ([ChartMomentScope.allTime]): the career standings, ranked by
///   lifetime streams. Its daily #1 holds ("a 4th straight day at #1") are
///   that chart's leader at the close of each completed chart day, not a
///   chart of one day's streams, so they are labelled as career, never as
///   "daily".
/// - Weekly ([ChartMomentScope.finalized]): the finalized chart week, in
///   the local dates the Hot 100 Bulletin uses. Shown compact ("Week of
///   Nov 22–28"); screen readers hear the full period ("Week of November
///   22–28, 2026", as the Bulletin names it).
/// - Live stories and stories that make no chart claim (streaming
///   milestones, "Your artists") have no qualifier.
abstract final class MusicHeadlineQualifier {
  /// Families whose kicker is not a chart and whose story makes no claim
  /// about a chart position.
  static const Set<MomentFamily> _noChartClaim = {
    MomentFamily.artistTopArtist,
    MomentFamily.songStreamMilestone,
    MomentFamily.releaseStreamMilestone,
    MomentFamily.artistStreamMilestone,
  };

  /// The qualifier shown for [story], or null: a weekly story's week in
  /// its compact form ([compactWeek]), its year only when needed beside
  /// [now]. [toLocal] places the chart week (and [now]) in local time, as
  /// the Hot 100 Bulletin does.
  static String? of(
    MomentStory story, {
    required DateTime now,
    DateTime Function(DateTime instant)? toLocal,
  }) => _qualifier(
    story,
    (start, end) => compactWeek(start, end, now: now, toLocal: toLocal),
  );

  /// The qualifier read to screen readers, or null: a weekly story's
  /// complete period ("Week of November 22–28, 2026").
  static String? spoken(
    MomentStory story, {
    DateTime Function(DateTime instant)? toLocal,
  }) => _qualifier(
    story,
    (start, end) => chartWeekLabel(start, end, toLocal: toLocal),
  );

  static String? _qualifier(
    MomentStory story,
    String Function(DateTime weekStartUtc, DateTime weekEndUtc) week,
  ) {
    if (_noChartClaim.contains(story.family)) return null;
    final item = story.item;
    return switch (item.scope) {
      ChartMomentScope.allTime => HomecomingSectionCopy.headlineCareerStandings,
      ChartMomentScope.finalized => HomecomingSectionCopy.headlineWeekOf(
        week(item.weekStartUtc, item.weekEndUtc),
      ),
      ChartMomentScope.live => null,
    };
  }

  /// A chart week's local dates, compact: "Nov 22–28"; "Nov 29–Dec 5"
  /// across two months; with the year when the week is not in [now]'s
  /// year ("Nov 22–28, 2025"); and with both years when it spans two
  /// ("Dec 28, 2026–Jan 3, 2027"). The same local dates as
  /// [chartWeekLabel]: the week's first day to the day before its end.
  static String compactWeek(
    DateTime weekStartUtc,
    DateTime weekEndUtc, {
    required DateTime now,
    DateTime Function(DateTime instant)? toLocal,
  }) {
    final local = toLocal ?? (DateTime instant) => instant.toLocal();
    final start = local(weekStartUtc);
    final end = local(weekEndUtc);
    final last = DateTime.utc(end.year, end.month, end.day - 1);
    final first = DateTime.utc(start.year, start.month, start.day);
    if (first.year != last.year) {
      return '${_month(first.month)} ${first.day}, ${first.year}–'
          '${_month(last.month)} ${last.day}, ${last.year}';
    }
    final days = first.month == last.month
        ? '${_month(first.month)} ${first.day}–${last.day}'
        : '${_month(first.month)} ${first.day}–'
              '${_month(last.month)} ${last.day}';
    return first.year == local(now).year ? days : '$days, ${first.year}';
  }

  /// The app's short English month ("Sep"), as chartShortDate and the
  /// Moments cards write it.
  static String _month(int month) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][month - 1];
}
