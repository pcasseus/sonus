import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../intelligence/application/library_intelligence_service.dart';
import '../../application/services/chart_forecast_service.dart';
import '../../data/repositories/sqlite_chart_forecast_store.dart';
import '../../domain/forecast/chart_forecast.dart';
import '../../domain/forecast/forecast_schedule.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/chart_week.dart';

/// Chart Forecasting (App Update 1.6), opened from the Sonus 100's Chart
/// Forecasting button: the week's Monday, Wednesday and Saturday editions
/// of the projected Sonus 100 and album chart. Every edition is a
/// read-only snapshot; the official chart at the close decides.
class ChartForecastPage extends StatefulWidget {
  const ChartForecastPage({super.key, this.initialChart = ChartType.songs});

  static const String routeName = 'charts/forecast';

  final ChartType initialChart;

  static Future<void> open(
    BuildContext context, {
    ChartType chart = ChartType.songs,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: routeName),
      builder: (_) => ChartForecastPage(initialChart: chart),
    ),
  );

  @override
  State<ChartForecastPage> createState() => _ChartForecastPageState();
}

class _ChartForecastPageState extends State<ChartForecastPage> {
  ChartForecastService? _service;
  late ChartType _chart = widget.initialChart;
  List<ForecastEditionSummary> _editions = const [];
  DateTime? _weekStart;
  ForecastEdition? _edition;
  ChartForecast? _forecast;
  bool _loading = true;
  Object? _error;
  int _generation = 0;
  final ScrollController _scroll = ScrollController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = context.watch<ChartForecastService?>();
    if (identical(service, _service)) return;
    _service?.removeListener(_reload);
    _service = service;
    service?.addListener(_reload);
    if (service != null) {
      unawaited(_open(service));
    }
  }

  Future<void> _open(ChartForecastService service) async {
    try {
      await service.captureDue();
    } on Object catch (error, stack) {
      // A failed publish leaves the editions already published readable.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'sonus.forecast',
          context: ErrorDescription('while publishing a forecast edition'),
        ),
      );
    }
    await _load(keepSelection: false);
  }

  void _reload() => unawaited(_load(keepSelection: true));

  Future<void> _load({required bool keepSelection}) async {
    final service = _service;
    if (service == null) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final editions = await service.editions(_chart);
      final current = service.currentWeek();
      var week = keepSelection ? _weekStart : null;
      week ??= current.startUtc;
      final inWeek = [
        for (final e in editions)
          if (e.weekStartUtc == week) e,
      ];
      var edition = keepSelection ? _edition : null;
      if (edition == null || !inWeek.any((e) => e.edition == edition)) {
        edition = inWeek.isEmpty ? null : inWeek.last.edition;
      }
      final forecast = edition == null
          ? null
          : await service.read(_chart, week, edition);
      if (!mounted || generation != _generation) return;
      setState(() {
        _editions = editions;
        _weekStart = week;
        _edition = edition;
        _forecast = forecast;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _service?.removeListener(_reload);
    _scroll.dispose();
    super.dispose();
  }

  List<DateTime> get _weeks {
    final current = _service?.currentWeek().startUtc;
    return {?current, for (final e in _editions) e.weekStartUtc}.toList()
      ..sort((a, b) => b.compareTo(a));
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    return Scaffold(
      key: const ValueKey<String>('chart-forecast-page'),
      appBar: AppBar(
        title: const Text('Chart Forecasting'),
        actions: [
          IconButton(
            key: const ValueKey<String>('chart-forecast-official'),
            tooltip: 'Back to the official chart',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.leaderboard_rounded),
          ),
        ],
      ),
      body: service == null
          ? const SonusStateView.loading(label: 'Opening forecasts')
          : _body(context, service),
    );
  }

  Widget _body(BuildContext context, ChartForecastService service) {
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final week = _weekStart ?? service.currentWeek().startUtc;
    final chartWeek = ChartWeek(
      startUtc: week,
      endUtc:
          _editions
              .where((e) => e.weekStartUtc == week)
              .firstOrNull
              ?.weekEndUtc ??
          (week == service.currentWeek().startUtc
              ? service.currentWeek().endUtc
              : week.add(const Duration(days: 7))),
    );
    final header = <Widget>[
      _ForecastHeader(week: chartWeek),
      const SizedBox(height: 12),
      SegmentedButton<ChartType>(
        key: const ValueKey<String>('chart-forecast-type'),
        segments: const [
          ButtonSegment(value: ChartType.songs, label: Text('Songs')),
          ButtonSegment(value: ChartType.albums, label: Text('Albums & EPs')),
        ],
        selected: {_chart},
        showSelectedIcon: false,
        onSelectionChanged: (v) {
          setState(() => _chart = v.single);
          unawaited(_load(keepSelection: true));
        },
      ),
      const SizedBox(height: 12),
      _EditionPicker(
        week: chartWeek,
        nowLocal: service.nowLocal(),
        published: {
          for (final e in _editions)
            if (e.weekStartUtc == week) e.edition: e,
        },
        selected: _edition,
        onSelected: (edition) {
          setState(() => _edition = edition);
          unawaited(_load(keepSelection: true));
        },
      ),
      if (_weeks.length > 1) ...[
        const SizedBox(height: 8),
        _WeekPicker(
          weeks: _weeks,
          selected: week,
          onSelected: (w) {
            setState(() {
              _weekStart = w;
              _edition = null;
            });
            unawaited(_load(keepSelection: true));
          },
        ),
      ],
    ];

    final forecast = _forecast;
    Widget? state;
    if (_loading && forecast == null) {
      state = const SonusStateView.loading(label: 'Reading the forecast');
    } else if (_error != null) {
      state = SonusStateView(
        icon: Icons.error_outline_rounded,
        title: 'This forecast could not load.',
        message: 'The official chart is unaffected. Try again in a moment.',
        isError: true,
        action: FilledButton(
          onPressed: () => unawaited(_load(keepSelection: true)),
          child: const Text('Try again'),
        ),
      );
    } else if (forecast == null) {
      final next = ForecastSchedule.nextEdition(chartWeek, service.nowLocal());
      state = SonusStateView(
        key: const ValueKey<String>('chart-forecast-none'),
        icon: Icons.query_stats_rounded,
        title: 'No forecast for this week yet',
        message: next == null
            ? 'No edition was published this week. Forecasts are published '
                  'when Sonus is open on Monday, Wednesday and Saturday.'
            : 'The ${next.title} publishes ${_weekday(ForecastSchedule.publishAtLocal(chartWeek, next))} '
                  'when Sonus is open.',
      );
    } else if (!forecast.isReady) {
      state = const SonusStateView(
        key: ValueKey<String>('chart-forecast-insufficient'),
        icon: Icons.hourglass_empty_rounded,
        title: 'Not enough listening to forecast',
        message:
            'This edition needed at least 10 qualified plays in the last '
            'four weeks and 10 ranked entries. Sonus publishes no positions '
            'it cannot support.',
      );
    }

    final artwork = _ArtworkLookup(
      context.read<LibraryIntelligenceService?>()?.latest,
      _chart,
    );
    return Scrollbar(
      controller: _scroll,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              key: _headerKey,
              padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...header,
                  if (state == null) ...[
                    const SizedBox(height: 12),
                    _EditionStatus(
                      forecast: forecast!,
                      onJump: (rank) => _jumpTo(context, rank),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (state != null)
            SliverFillRemaining(hasScrollBody: false, child: state)
          else ...[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 32),
              sliver: SliverFixedExtentList.builder(
                itemExtent: _rowExtent(context),
                itemCount: forecast!.entries.length,
                itemBuilder: (context, i) => _ForecastRow(
                  key: ValueKey<String>(
                    'forecast-row-${forecast.entries[i].rank}',
                  ),
                  entry: forecast.entries[i],
                  forecast: forecast,
                  artworkPath: artwork.pathFor(forecast.entries[i].entityId),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static double _rowExtent(BuildContext context) =>
      76 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);

  /// Scrolls to [rank]'s row: the rows have a fixed height and start
  /// right after the header, so any row can be reached before it is built.
  void _jumpTo(BuildContext context, int rank) {
    final header = _headerKey.currentContext?.size?.height ?? 0;
    final target = (header + (rank - 1) * _rowExtent(context)).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (SonusTheme.of(context).motion.reduced) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  final GlobalKey _headerKey = GlobalKey();
}

class _ForecastHeader extends StatelessWidget {
  const _ForecastHeader({required this.week});

  final ChartWeek week;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final close = week.endUtc.toLocal().subtract(const Duration(days: 1));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'PROJECTED · NOT OFFICIAL',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.6,
          ),
        ),
        const SizedBox(height: 4),
        Semantics(
          header: true,
          child: Text(
            'Sonus 100 Forecast',
            style: theme.textTheme.headlineSmall?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
        Text(
          'Week ending ${_longDate(close)} · closes Sunday at midnight',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _EditionPicker extends StatelessWidget {
  const _EditionPicker({
    required this.week,
    required this.nowLocal,
    required this.published,
    required this.selected,
    required this.onSelected,
  });

  final ChartWeek week;
  final DateTime nowLocal;
  final Map<ForecastEdition, ForecastEditionSummary> published;
  final ForecastEdition? selected;
  final ValueChanged<ForecastEdition> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final edition in ForecastEdition.values) _option(context, edition),
      ],
    );
  }

  Widget _option(BuildContext context, ForecastEdition edition) {
    final summary = published[edition];
    final publishAt = ForecastSchedule.publishAtLocal(week, edition);
    final String note;
    if (summary != null) {
      note = 'Published ${_time(summary.generatedAtUtc.toLocal())}';
    } else if (nowLocal.isBefore(publishAt)) {
      note = 'Publishes ${_weekday(publishAt)}';
    } else {
      note = 'Not published';
    }
    final selected = this.selected == edition;
    final colors = SonusTheme.of(context).colors;
    return Semantics(
      selected: selected,
      child: ListTile(
        key: ValueKey<String>('forecast-edition-${edition.storageName}'),
        enabled: summary != null,
        selected: selected,
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        selectedColor: colors.textPrimary,
        selectedTileColor: colors.accentPrimary.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
        ),
        title: Text(
          edition.title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(note),
        onTap: summary == null ? null : () => onSelected(edition),
      ),
    );
  }
}

class _WeekPicker extends StatelessWidget {
  const _WeekPicker({
    required this.weeks,
    required this.selected,
    required this.onSelected,
  });

  final List<DateTime> weeks;
  final DateTime selected;
  final ValueChanged<DateTime> onSelected;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<DateTime>(
      key: const ValueKey<String>('forecast-week'),
      initialValue: selected,
      decoration: const InputDecoration(labelText: 'Week'),
      items: [
        for (final w in weeks)
          DropdownMenuItem(
            value: w,
            child: Text(
              'Week ending '
              '${_longDate(w.toLocal().add(const Duration(days: 6)))}',
            ),
          ),
      ],
      onChanged: (w) {
        if (w != null) onSelected(w);
      },
    );
  }
}

class _EditionStatus extends StatelessWidget {
  const _EditionStatus({required this.forecast, required this.onJump});

  final ChartForecast forecast;
  final ValueChanged<int> onJump;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final n = forecast.entries.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${forecast.edition.title} · published '
          '${_time(forecast.generatedAtUtc.toLocal())} · '
          '${forecast.weekPlayCount} qualified '
          '${forecast.weekPlayCount == 1 ? 'play' : 'plays'} this week by '
          'then',
          key: const ValueKey<String>('chart-forecast-status'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              'Go to',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final rank in const [1, 10, 25, 50, 75, 100])
                      if (rank <= n)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ActionChip(
                            key: ValueKey<String>('forecast-jump-$rank'),
                            label: Text('No. $rank'),
                            onPressed: () => onJump(rank),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ForecastRow extends StatelessWidget {
  const _ForecastRow({
    super.key,
    required this.entry,
    required this.forecast,
    required this.artworkPath,
  });

  final ForecastEntry entry;
  final ChartForecast forecast;
  final String? artworkPath;

  @override
  Widget build(BuildContext context) {
    final movement = _movementLabel(entry);
    return Semantics(
      button: true,
      label:
          'Projected number ${entry.rank}, ${entry.title} by '
          '${entry.artistName ?? 'unknown artist'}. ${movement.spoken}. '
          'About ${entry.projectedTotal} lifetime streams. '
          '${entry.confidence.label}.',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _showDetails(context),
        child: LayoutBuilder(
          builder: (context, constraints) => _row(context, constraints),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, BoxConstraints constraints) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final movement = _movementLabel(entry);
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            '${entry.rank}',
            textAlign: TextAlign.center,
            style: tokens.text.chartRank.copyWith(
              color: colors.textPrimary,
              fontSize: entry.rank <= 10 ? 24 : 18,
            ),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            movement.short,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        _Thumb(path: artworkPath),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                entry.artistName ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // Large text: the trailing figures ellipsize; the row's spoken
        // label and the details sheet keep them whole.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '≈${_count(entry.projectedTotal)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tokens.text.numeric.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                entry.confidence.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _showDetails(BuildContext context) {
    final gap = forecast.gapAbove(entry);
    final rows = <(String, String)>[
      ('Projected position', 'No. ${entry.rank}'),
      ('Likely range', 'No. ${entry.bestRank} to No. ${entry.worstRank}'),
      ('Confidence', entry.confidence.label),
      (
        'Projected lifetime streams',
        '${_count(entry.projectedTotal)} (${_count(entry.lowTotal)}–'
            '${_count(entry.highTotal)})',
      ),
      ('Streams when published', _count(entry.currentTotal)),
      ('Streams this week by then', _count(entry.weekStreams)),
      (
        'Previous official position',
        entry.previousRank == null
            ? 'Not on the chart'
            : 'No. ${entry.previousRank}',
      ),
      ('Peak', entry.peakRank == null ? 'None yet' : 'No. ${entry.peakRank}'),
      ('Weeks on the chart', '${entry.weeksOnChart}'),
      if (entry.isPossibleDebut) ('Status', 'Possible debut'),
      if (entry.isPossibleReentry) ('Status', 'Possible re-entry'),
      if (entry.projectsNewPeak && entry.peakRank != null)
        ('Peak watch', 'Would be a new peak'),
      if (gap != null) ('Behind the position above', '${_count(gap)} streams'),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) {
        final theme = Theme.of(context);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text(
                entry.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(entry.artistName ?? '', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 4),
              Text(
                '${forecast.edition.title} · a projection, not an official '
                'position',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: MergeSemantics(
                    child: Row(
                      children: [
                        Expanded(child: Text(label)),
                        Text(
                          value,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    const size = 44.0;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final path = this.path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(tokens.metrics.artworkRadius),
      child: SizedBox.square(
        dimension: size,
        child: path == null
            ? ColoredBox(
                color: tokens.colors.artworkPlaceholder,
                child: Icon(
                  Icons.music_note_rounded,
                  color: tokens.colors.textSecondary,
                ),
              )
            : Image.file(
                File(path),
                cacheWidth: (size * dpr).round(),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: tokens.colors.artworkPlaceholder),
              ),
      ),
    );
  }
}

class _ArtworkLookup {
  _ArtworkLookup(this._snapshot, this._chart);

  final LibraryIntelligenceSnapshot? _snapshot;
  final ChartType _chart;
  Map<String, String>? _albums;

  String? pathFor(String entityId) {
    final snapshot = _snapshot;
    if (snapshot == null) return null;
    if (_chart == ChartType.songs) {
      return snapshot.tracksById[entityId]?.artworkPath;
    }
    _albums ??= {
      for (final t in snapshot.tracks)
        if (t.artworkPath != null) t.albumId: t.artworkPath!,
    };
    return _albums![entityId];
  }
}

({String short, String spoken}) _movementLabel(ForecastEntry e) =>
    switch (e.movement) {
      ForecastMovement.newEntry => (short: 'NEW', spoken: 'Possible debut'),
      ForecastMovement.reentry => (short: 'RE', spoken: 'Possible re-entry'),
      ForecastMovement.same => (short: '=', spoken: 'No change'),
      ForecastMovement.up => (
        short: '▲${e.placesMoved}',
        spoken: 'Up ${e.placesMoved}',
      ),
      ForecastMovement.down => (
        short: '▼${-e.placesMoved!}',
        spoken: 'Down ${-e.placesMoved!}',
      ),
    };

String _count(int n) {
  final s = n.toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _longDate(DateTime local) =>
    '${_months[local.month - 1]} ${local.day}, ${local.year}';

String _weekday(DateTime local) =>
    '${_days[local.weekday - 1]} ${_months[local.month - 1]} ${local.day}';

String _time(DateTime local) =>
    '${_weekday(local)} at ${local.hour.toString().padLeft(2, '0')}:'
    '${local.minute.toString().padLeft(2, '0')}';
