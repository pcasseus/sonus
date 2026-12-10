import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../domain/models/chart_type.dart';
import 'chart_extended_divider.dart';

/// SN-49: what the chart's positions, badges and numbers mean, opened from
/// the information button beside the chart's name instead of taking room
/// above the chart. Every line describes how Sonus actually ranks, for the
/// view on screen (SN-50 E-Q3, E-Q4, E-Q5, E-Q7, E-Q18).
Future<void> showChartInfoSheet(
  BuildContext context,
  ChartType chartType, {
  bool isWeeklyHistory = false,
  bool isThisWeek = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => ChartInfoSheet(
    chartType: chartType,
    isWeeklyHistory: isWeeklyHistory,
    isThisWeek: isThisWeek,
  ),
);

class ChartInfoSheet extends StatelessWidget {
  const ChartInfoSheet({
    super.key,
    required this.chartType,
    this.isWeeklyHistory = false,
    this.isThisWeek = false,
  });

  final ChartType chartType;

  /// Whether a final weekly chart is on screen rather than the career
  /// standings.
  final bool isWeeklyHistory;

  /// Whether the provisional chart of the week in progress is on screen.
  final bool isThisWeek;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final name = ChartZoneNames.chart(chartType);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        key: const ValueKey<String>('charts-info-sheet'),
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Semantics(
            header: true,
            child: Text(
              'About the $name',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          for (final (title, body) in _sections(
            chartType,
            isWeeklyHistory: isWeeklyHistory,
            isThisWeek: isThisWeek,
          )) ...[
            const SizedBox(height: 18),
            Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              body,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static List<(String, String)> _sections(
    ChartType chartType, {
    required bool isWeeklyHistory,
    required bool isThisWeek,
  }) => [
    switch (chartType) {
      ChartType.songs => (
        'Positions',
        'Songs at #1–100 are the ${ChartZoneNames.sonus100}. Choose Top 200 '
            'to see #101–200 as well: those songs are '
            '${ChartZoneNames.bubblingUnder}, shown at their real positions.',
      ),
      ChartType.albums => (
        'Positions',
        'EPs and Albums are ranked by the streams of every song on them, '
            'whoever performs it, counted once even when a song is on '
            'several editions. Singles chart only through their songs, and '
            'so does a release of one to three songs until you choose its '
            'format in Edit Release. Choose '
            'Top 200 to see #101–200 at their real positions.',
      ),
    },
    (
      'Streams',
      'Only qualified streams count: at least 30 seconds of listening, or '
          'for a song shorter than 30 seconds, half of it (at least 5 '
          'seconds). Skips and short previews never move a chart.',
    ),
    (
      'A lifetime chart, week by week',
      'The Sonus 100 counts every qualified stream since you started and '
          'never resets. A chart week runs from Sunday to Saturday; when it '
          'closes (Sunday at midnight, local time) the standings are recorded '
          'as they stood, and you can open any earlier week with the week '
          'controls. A recorded week never changes. Weeks before recording '
          'began are reconstructed from your listening record and labelled '
          'so.',
    ),
    if (isThisWeek)
      (
        'This week',
        'This week is in progress: it ranks the qualified streams of the '
            'current chart week and updates as you listen. Nothing on it is '
            'final until the week ends and its final weekly chart is kept. '
            'Best so far is the highest position reached this week; it '
            'becomes a peak only if the final weekly chart confirms it.',
      ),
    if (isWeeklyHistory || isThisWeek) ...[
      (
        'NEW and RE-ENTRY',
        isThisWeek
            ? 'NEW means a first week in any weekly Top 100. RE-ENTRY means '
                  'back in the Top 100 after charting in an earlier week but '
                  'not last week, or, for a first week, after dropping out '
                  'of the Top 100 earlier this week. Both can still change '
                  'before the week ends.'
            : 'On a final weekly chart, NEW means a first week in any weekly '
                  'Top 100. RE-ENTRY means back in the Top 100 after charting '
                  'in an earlier week but not the week before, or, for a '
                  'first week, after dropping out of the Top 100 during the '
                  'week. Both are kept with the week.',
      ),
      (
        'Movement',
        'Arrows compare a position with its official Top 100 position on '
            'the previous final weekly chart, even if it dropped out of the '
            'Top 100 for a while during the week. A position in #101–200 '
            'last week is shown for context only and never counts as '
            'movement.',
      ),
    ] else ...[
      (
        'NEW and RE-ENTRY',
        'In the career standings these labels are temporary and clear when '
            'the next chart week starts. NEW: reached the Top 200 for the '
            'first time this chart week. RE-ENTRY: back in the Top 200 this '
            'chart week after being in it before but not when the week '
            'began; there is no minimum time away. A first week on the '
            'weekly chart is kept as its debut.',
      ),
      (
        'Movement',
        'Arrows compare a position with where it stood in the standings at '
            'the start of this chart week.',
      ),
    ],
    (
      'Ties',
      'On a weekly chart, equal streams are ordered by the most recent '
          'qualifying stream. In the career standings, whoever reached the '
          'total first stays ahead.',
    ),
    (
      'Chart history',
      'Weeks at #1, the longest #1 run, the current Top 10 streak, the '
          'debut and official weeks all come from final weekly charts.',
    ),
    if (!isWeeklyHistory && !isThisWeek) ...[
      (
        'Percentage change',
        'Compares streams so far this week with streams at the same time '
            'last week. "New activity" means streams this week and none at '
            'that time last week.',
      ),
      (
        'Weeks in a zone',
        'Counts completed chart weeks in the career standings in the Top 3, '
            '5, 10, 25, 50, 75, 100 and 200. A week at #3 counts for the Top '
            '3 and every larger zone.',
      ),
    ],
  ];
}
