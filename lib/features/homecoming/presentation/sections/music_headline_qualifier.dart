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
/// - Weekly ([ChartMomentScope.finalized]): the finalized chart week, named
///   as the Hot 100 Bulletin names it.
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

  /// The qualifier for [story], or null. [toLocal] places the chart week
  /// in local time, as the Hot 100 Bulletin does.
  static String? of(
    MomentStory story, {
    DateTime Function(DateTime instant)? toLocal,
  }) {
    if (_noChartClaim.contains(story.family)) return null;
    final item = story.item;
    return switch (item.scope) {
      ChartMomentScope.allTime => HomecomingSectionCopy.headlineCareerStandings,
      ChartMomentScope.finalized => HomecomingSectionCopy.headlineWeekOf(
        chartWeekLabel(item.weekStartUtc, item.weekEndUtc, toLocal: toLocal),
      ),
      ChartMomentScope.live => null,
    };
  }
}
