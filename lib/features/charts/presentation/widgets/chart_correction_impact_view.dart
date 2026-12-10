// CHART-ADMIN PHASE 1 (owner-approved 2026-12-10): the full impact of a
// correction, in Chart Administration's review, before it is confirmed.
// Every line is listed in the Phase 1 wording file for owner review.
import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/services/correction_impact/chart_correction_impact.dart';
import '../../domain/moments/chart_moment_event.dart';
import '../../domain/moments/chart_moment_event_type.dart';
import '../models/chart_week_label.dart';

/// Works out the impact (on a copy) and shows it; while it works, says so.
class ChartCorrectionImpactLoader extends StatefulWidget {
  const ChartCorrectionImpactLoader({super.key, required this.load});

  final Future<ChartCorrectionImpact> Function() load;

  @override
  State<ChartCorrectionImpactLoader> createState() =>
      _ChartCorrectionImpactLoaderState();
}

class _ChartCorrectionImpactLoaderState
    extends State<ChartCorrectionImpactLoader> {
  late final Future<ChartCorrectionImpact> _impact = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ChartCorrectionImpact>(
      future: _impact,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return ChartCorrectionImpactView(impact: snapshot.data!);
        }
        if (snapshot.hasError) {
          return const _Line(
            'The full impact could not be worked out. The lifetime total '
            'above is exact.',
            key: ValueKey<String>('chart-admin-impact-failed'),
          );
        }
        return const Column(
          key: ValueKey<String>('chart-admin-impact-working'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Line('Working out what changes…'),
            SizedBox(height: 6),
            LinearProgressIndicator(),
          ],
        );
      },
    );
  }
}

/// The impact, restrained: only what changes, with exact figures, and a
/// plain note for what cannot be worked out here.
class ChartCorrectionImpactView extends StatelessWidget {
  const ChartCorrectionImpactView({super.key, required this.impact});

  final ChartCorrectionImpact impact;

  static const _listed = 5;

  @override
  Widget build(BuildContext context) {
    final i = impact;
    // CHART-ADMIN PHASE 2: the headline first; the details grouped and
    // expandable, closed until asked for.
    final rows = <Widget>[
      if (i.otherSongsMoved > 0)
        _Line(
          i.otherSongsMoved == 1
              ? '1 other song moves.'
              : '${i.otherSongsMoved} other songs move.',
        ),
      if (i.album case final album? when album.changes)
        _Change(
          'Albums & EPs · ${i.albumTitle}',
          album.rank,
          format: _rank,
          key: const ValueKey<String>('chart-admin-impact-albums'),
        ),
      if (i.albumStreams.changes)
        _Change('Release streams', i.albumStreams, format: _count),
      if (i.artistLifetime.changes || i.artistLifetimeStreams.changes)
        _Change(
          'Artist ranking · ${i.artistName}',
          i.artistLifetime,
          format: _rank,
          key: const ValueKey<String>('chart-admin-impact-artist'),
        ),
      if (i.artistLifetimeStreams.changes)
        _Change('Artist streams', i.artistLifetimeStreams, format: _count),
      if (i.artistMonth.changes)
        _Change('Artist ranking, that month', i.artistMonth, format: _rank),
      if (i.artistWeek.changes)
        _Change('Artist ranking, that week', i.artistWeek, format: _rank),
      if (i.otherArtistsMoved > 0)
        _Line(
          i.otherArtistsMoved == 1
              ? '1 other artist moves.'
              : '${i.otherArtistsMoved} other artists move.',
        ),
    ];

    final history = <Widget>[
      if (i.journeyPeak.changes)
        _Change('Chart Journey peak', i.journeyPeak, format: _rank),
      if (i.journeyNumberOneDays.changes)
        _Change('Days at #1', i.journeyNumberOneDays, format: _count),
      if (i.journeyDaysChanged > 0 &&
          !i.journeyPeak.changes &&
          !i.journeyNumberOneDays.changes)
        _Line(
          i.journeyDaysChanged == 1
              ? 'Chart Journey: 1 day changes.'
              : 'Chart Journey: ${i.journeyDaysChanged} days change.',
        ),
      if (i.songWeeksChanged > 0 || i.songMonthsChanged > 0)
        _Line(
          'Song Stats: ${_plural(i.songWeeksChanged, 'week')} and '
          '${_plural(i.songMonthsChanged, 'month')} change.',
          key: const ValueKey<String>('chart-admin-impact-song-stats'),
        ),
      for (final week in i.weeks.take(_listed)) _WeekChange(week),
      if (i.weeks.length > _listed)
        _Line('And ${i.weeks.length - _listed} more weeks.'),
      if (i.weeks.any((week) => week.recorded))
        const _Line(
          'Recorded weeks keep their record and show a correction note.',
        ),
      if (i.weeklyMomentsKept > 0)
        const _Line('Weekly chart Moments in these weeks stay as published.'),
      if (i.weeks.isEmpty)
        const _Line(
          'No completed chart week changes.',
          key: ValueKey<String>('chart-admin-impact-no-weeks'),
        ),
    ];

    final retracted = i.retracted.toList();
    final revised = i.revised.toList();
    final implied = i.implied.toList();
    final momentsChange =
        retracted.isNotEmpty || revised.isNotEmpty || implied.isNotEmpty;

    return Column(
      key: const ValueKey<String>('chart-admin-impact'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Change(
          'Sonus 100',
          i.sonus100.rank,
          format: _chartPlace,
          key: const ValueKey<String>('chart-admin-impact-sonus100'),
        ),
        if (i.sonus100.peak.changes)
          _Change('Peak', i.sonus100.peak, format: _rank),
        _Line(
          momentsChange
              ? _momentSummary(retracted.length, revised.length, implied.length)
              : 'No Moment changes.',
          key: const ValueKey<String>('chart-admin-impact-summary'),
        ),
        if (rows.isNotEmpty)
          _Group(
            'Charts and rankings',
            key: const ValueKey<String>('chart-admin-impact-group-charts'),
            children: rows,
          ),
        _Group(
          'History',
          key: const ValueKey<String>('chart-admin-impact-group-history'),
          children: history,
        ),
        _Group(
          'Moments',
          key: const ValueKey<String>('chart-admin-impact-group-moments'),
          children: [
            if (!momentsChange)
              const _Line(
                'No Moment changes.',
                key: ValueKey<String>('chart-admin-impact-moments-none'),
              ),
            if (retracted.isNotEmpty) ...[
              _Line(
                'No longer supported by the corrected history '
                '(${retracted.length}):',
                key: const ValueKey<String>('chart-admin-impact-retracted'),
              ),
              ..._moments(retracted, told: true),
              const _Line(
                'They stop being official results. Chart Audit keeps them, '
                'marked superseded.',
              ),
            ],
            if (revised.isNotEmpty) ...[
              _Line(
                'Details change (${revised.length}):',
                key: const ValueKey<String>('chart-admin-impact-revised'),
              ),
              ..._moments(revised, told: true),
              const _Line('They show the corrected details.'),
            ],
            if (implied.isNotEmpty) ...[
              _Line(
                'Newly implied by the corrected history (${implied.length}):',
                key: const ValueKey<String>('chart-admin-impact-implied'),
              ),
              ..._moments(implied, told: false),
              const _Line(
                'They are recognised in the corrected history, not told as '
                'new stories or dated as if they had happened live.',
              ),
            ],
            if (i.momentsKept > 0)
              _Line(
                i.momentsKept == 1
                    ? '1 Moment stays as it is.'
                    : '${i.momentsKept} Moments stay as they are.',
              ),
          ],
        ),
        _Group(
          'Not worked out here',
          key: const ValueKey<String>(
            'chart-admin-impact-group-not-worked-out',
          ),
          children: const [
            _Line(
              'Homecoming covers and headlines already published stay as they '
              'are; later ones use the corrected figures.',
              key: ValueKey<String>('chart-admin-impact-not-reconstructed'),
            ),
          ],
        ),
      ],
    );
  }

  static String _momentSummary(int retracted, int revised, int implied) => [
    if (retracted > 0) '${_plural(retracted, 'Moment')} superseded',
    if (revised > 0) '$revised revised',
    if (implied > 0) '$implied recognised',
  ].join(' · ');

  List<Widget> _moments(List<ImpactMoment> moments, {required bool told}) => [
    for (final moment in moments.take(_listed))
      _Line(
        '· ${_momentLine(told ? moment.told ?? moment.corrected : moment.corrected)}',
      ),
    if (moments.length > _listed)
      _Line('· And ${moments.length - _listed} more.'),
  ];

  static String _momentLine(ChartMomentEvent? event) {
    if (event == null) return 'A chart Moment';
    return '${_momentKind(event)} · ${event.entity.title} · '
        '${chartShortDate(event.occurredAt)}';
  }

  /// A short, neutral name for the kind of Moment.
  static String _momentKind(ChartMomentEvent event) {
    final threshold = event.threshold;
    final milestone = event.milestoneValue;
    return switch (event.eventType) {
      ChartMomentEventType.debut => 'Debut',
      ChartMomentEventType.reentry => 'Re-entry',
      ChartMomentEventType.chartExit => 'Chart exit',
      ChartMomentEventType.newPeak ||
      ChartMomentEventType.peakMatch => 'New peak',
      ChartMomentEventType.firstThresholdEntry =>
        threshold == null ? 'Zone entry' : 'Top $threshold entry',
      ChartMomentEventType.thresholdReturn =>
        threshold == null ? 'Zone return' : 'Back in the Top $threshold',
      ChartMomentEventType.thresholdExit =>
        threshold == null ? 'Zone exit' : 'Left the Top $threshold',
      ChartMomentEventType.firstNumberOne => 'First #1',
      ChartMomentEventType.returnToNumberOne => 'Back at #1',
      ChartMomentEventType.losesNumberOne => 'Lost #1',
      ChartMomentEventType.lifetimeStreamMilestone ||
      ChartMomentEventType.artistStreamMilestone =>
        milestone == null ? 'Stream milestone' : '$milestone streams',
      ChartMomentEventType.artistBecomesTopArtist => 'Top artist',
      ChartMomentEventType.editionTrackMilestone ||
      ChartMomentEventType.editionComplete ||
      ChartMomentEventType.artistFastestToStreams => 'Milestone record',
      final type when type.name.startsWith('artist') => 'Artist chart record',
      ChartMomentEventType.consecutiveWeeksMilestone ||
      ChartMomentEventType.totalWeeksMilestone ||
      ChartMomentEventType.consecutiveThresholdWeeksMilestone ||
      ChartMomentEventType.totalThresholdWeeksMilestone => 'Chart weeks',
      _ => 'Chart movement',
    };
  }

  static String _plural(int count, String noun) =>
      '$count ${count == 1 ? noun : '${noun}s'}';

  static String _rank(int? rank) => rank == null ? 'not ranked' : '#$rank';

  static String _chartPlace(int? rank) => rank == null
      ? 'not ranked'
      : rank <= 100
      ? '#$rank'
      : '#$rank, Bubbling Under';

  static String _count(int? count) => '${count ?? 0}';
}

class _Line extends StatelessWidget {
  const _Line(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
      ),
    );
  }
}

/// "Label: before → after"; screen readers hear "from … to …".
class _Change extends StatelessWidget {
  const _Change(
    this.label,
    this.figure, {
    super.key,
    String Function(int? value)? format,
  }) : format = format ?? _plain;

  final String label;
  final ImpactFigure<int> figure;
  final String Function(int? value) format;

  static String _plain(int? value) => '${value ?? 0}';

  @override
  Widget build(BuildContext context) {
    final before = format(figure.before);
    final after = format(figure.after);
    final text = figure.changes
        ? '$label: $before → $after'
        : '$label: $after, unchanged';
    final spoken = figure.changes
        ? '$label: from $before to $after'
        : '$label: $after, unchanged';
    final colors = SonusTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        semanticsLabel: spoken,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: colors.textPrimary,
          fontWeight: figure.changes ? FontWeight.w700 : null,
        ),
      ),
    );
  }
}

/// "Week of Nov 8, 2026: #1 → #3 · 12 → 10 streams"; the rank alone when
/// it is all that changes, the streams with the rank kept when only they
/// change; screen readers hear "from … to …".
class _WeekChange extends StatelessWidget {
  const _WeekChange(this.week);

  final ImpactWeek week;

  @override
  Widget build(BuildContext context) {
    final label = 'Week of ${chartShortDate(week.weekStartUtc)}';
    final rankBefore = ChartCorrectionImpactView._chartPlace(week.rank.before);
    final rankAfter = ChartCorrectionImpactView._chartPlace(week.rank.after);
    final streamsBefore = week.lifetime.before ?? 0;
    final streamsAfter = week.lifetime.after ?? 0;
    final rank = week.rank.changes ? '$rankBefore → $rankAfter' : rankAfter;
    final rankSpoken = week.rank.changes
        ? 'from $rankBefore to $rankAfter'
        : rankAfter;
    final streams = week.lifetime.changes
        ? ' · $streamsBefore → $streamsAfter streams'
        : '';
    final streamsSpoken = week.lifetime.changes
        ? ', streams from $streamsBefore to $streamsAfter'
        : '';
    final colors = SonusTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        '$label: $rank$streams',
        semanticsLabel: '$label: $rankSpoken$streamsSpoken',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// CHART-ADMIN PHASE 2: one expandable group of the review, closed until
/// asked for.
class _Group extends StatelessWidget {
  const _Group(this.title, {super.key, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        expandedAlignment: Alignment.centerLeft,
        title: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        children: children,
      ),
    );
  }
}
