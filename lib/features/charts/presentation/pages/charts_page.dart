import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../intelligence/application/sonus_base_service.dart';
import '../../../intelligence/presentation/pages/records_ledger_page.dart';
import '../../application/services/chart_forecast_service.dart';
import 'chart_forecast_page.dart';
import '../../../../core/design/sonus_count_label.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/sonus_text_scale.dart';
import '../../../../core/design/widgets/sonus_scroll_to_top.dart';
import '../../../../core/design/widgets/sonus_segmented_selector.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../../../core/design/widgets/sonus_display_text.dart';
import '../../../song_stats/presentation/song_stats_navigation.dart';
import '../../../library/application/models/library_album.dart';
import '../../../library/application/models/library_track.dart';
import '../../../library/application/models/song_display_title.dart';
import '../../../library/presentation/pages/album_profile_page.dart';
import '../../../library/presentation/pages/artist_profile_page.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../playlists/presentation/widgets/add_to_playlist_sheet.dart';

import '../../application/models/chart_moment_feed_item.dart';
import '../../domain/models/sonus100_week.dart';
import '../../domain/entities/chart_entry.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/models/chart_view_size.dart';
import '../../application/services/moment_chart_journey_service.dart';
import '../editorial/moment_visuals.dart';
import '../news/moment_feed_cards.dart';
import '../news/moment_story_format.dart';
import 'moment_story_page.dart';
import '../editorial/moment_category.dart';
import '../editorial/moment_editorial_desk.dart';
import '../editorial/moment_publisher.dart';
import '../models/chart_week_label.dart';
import '../models/charts_presentation_mode.dart';
import '../controllers/charts_controller.dart';
import '../models/chart_entry_text.dart';
import '../widgets/chart_board_rows.dart';
import '../widgets/chart_entry_details.dart';
import '../widgets/chart_row_expansion.dart';
import '../widgets/chart_extended_divider.dart';
import '../widgets/chart_info_sheet.dart';

class ChartsPage extends StatelessWidget {
  const ChartsPage({super.key, this.momentsArchive = false});

  /// The Moments archive alone (App Update 1.5 Expression, B7: opened from
  /// Settings), without the Charts / Moments switch. Shown by
  /// [MomentsArchivePage], which puts the controller on the archive.
  final bool momentsArchive;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<ChartsController?>();

    if (controller == null) {
      return const _ChartsMessage(
        key: ValueKey<String>('charts-initializing'),
        icon: Icons.bar_chart_rounded,
        title: 'Sonus 100 is getting ready',
        message: 'Your chart data is still initializing.',
      );
    }

    final hasChart = controller.hasChart;

    if (controller.isLoading && !hasChart) {
      return const Center(
        key: ValueKey<String>('charts-loading'),
        child: CircularProgressIndicator(),
      );
    }

    if (controller.hasError && !hasChart) {
      return _ChartsError(
        key: const ValueKey<String>('charts-error'),
        onRetry: controller.load,
      );
    }

    final entries = controller.isShowingCharts
        ? controller.boardEntries
        : const <ChartEntry>[];

    // Each chart board keeps its own scroll position (Charts 2.0 C3).
    final scrollKey = controller.isShowingCharts
        ? 'charts-scroll-${controller.chartType.name}-${controller.board.name}'
        : 'charts-scroll';

    // One expanded row per chart view (App Update 1.3 Chart Studio).
    final expansionView = [
      scrollKey,
      if (controller.isViewingThisWeek) 'this-week',
      if (controller.selectedHistoricalSnapshot case final week?)
        week.weekStartUtc.toIso8601String(),
      if (controller.lifetimeWeekStartUtc case final start?)
        'lifetime-${start.toIso8601String()}',
    ].join('/');

    return ChartRowExpansionHost(
      view: expansionView,
      child: _ScrollToTopHost(
        builder: (scroll, rows) => RefreshIndicator(
          onRefresh: controller.refresh,
          child: _ChartScrollRail(
            controller: scroll,
            enabled: entries.length > 25,
            child: CustomScrollView(
              key: PageStorageKey<String>(scrollKey),
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                  sliver: SliverList.list(
                    children: [
                      _ChartsHeader(
                        moments: controller.isShowingMoments,
                        archive: momentsArchive,
                        controller: controller,
                      ),
                      const SizedBox(height: 18),
                      if (!momentsArchive) ...[
                        _ChartsPresentationSelector(controller: controller),
                        const SizedBox(height: 20),
                      ],

                      if (controller.isShowingCharts) ...[
                        _ChartTypeSelector(controller: controller),
                        const SizedBox(height: 18),
                        _WeekNavigator(controller: controller),
                        const SizedBox(height: 18),
                        _ChartBoardSelector(controller: controller),
                        if (controller.board == ChartBoard.top100) ...[
                          const SizedBox(height: 14),
                          _ViewSizeSelector(controller: controller),
                        ],

                        const SizedBox(height: 22),

                        if (controller.hasError && hasChart) ...[
                          _RefreshErrorBanner(onRetry: controller.refresh),
                          const SizedBox(height: 16),
                        ],

                        if (controller.isLoadingLifetimeWeek)
                          const Padding(
                            key: ValueKey<String>('charts-week-loading'),
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (entries.isEmpty &&
                            controller.board == ChartBoard.extended)
                          _ChartsMessage(
                            key: const ValueKey<String>('charts-board-empty'),
                            icon: Icons.bubble_chart_outlined,
                            title: controller.chartType == ChartType.songs
                                ? 'Nothing is bubbling under yet'
                                : 'No positions below #100 yet',
                            message: controller.chartType == ChartType.songs
                                ? 'Songs ranked #101–200 appear here once more than 100 songs have qualified listens.'
                                : 'Releases ranked #101–200 appear here once more than 100 releases have qualified listens.',
                          )
                        else if (entries.isEmpty)
                          controller.isViewingThisWeek
                              ? const _ChartsMessage(
                                  key: ValueKey<String>('charts-empty'),
                                  icon: Icons.leaderboard_outlined,
                                  title: 'No chart entries this week yet',
                                  message:
                                      'Qualified listens this week will appear here as you listen.',
                                )
                              : const _ChartsMessage(
                                  key: ValueKey<String>('charts-empty'),
                                  icon: Icons.leaderboard_outlined,
                                  title: 'No chart entries yet',
                                  message:
                                      'Every qualified listen counts toward your lifetime Sonus 100.',
                                )
                        else ...[
                          _ChartSummary(
                            chartType: controller.chartType,
                            board: controller.board,
                            positionCount: entries.length,
                            onJump: () => _jumpToRank(
                              context,
                              scroll: scroll,
                              rows: rows,
                              entries: entries,
                            ),
                            isWeeklyHistory:
                                controller.isViewingHistory &&
                                !controller.isViewingLifetimeWeek,
                            isThisWeek: controller.isViewingThisWeek,
                          ),
                          const SizedBox(height: 14),
                        ],
                      ] else
                        _MomentsFeedHeader(
                          controller: controller,
                          archive: momentsArchive,
                        ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                  sliver: controller.isShowingMoments
                      ? _momentsFeedSliver(controller, archive: momentsArchive)
                      : SliverList.builder(
                          // Built lazily: only the rows on screen exist.
                          itemCount: entries.length,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            return _RankAnchor(
                              rank: entry.rank,
                              rows: rows,
                              child: Padding(
                                // Every position the same (Chart Studio).
                                padding: const EdgeInsets.only(bottom: 6),
                                child: _ChartEntryItem(
                                  entry: entry,
                                  controller: controller,
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hosts a scroll view with a floating "Back to top" button that appears
/// once the page is scrolled well down (Charts 2.0 C1). The button sits in
/// the page, which ends above the mini-player, so it never covers it.
class _ScrollToTopHost extends StatefulWidget {
  const _ScrollToTopHost({required this.builder});

  final Widget Function(ScrollController controller, _ChartRows rows) builder;

  @override
  State<_ScrollToTopHost> createState() => _ScrollToTopHostState();
}

class _ScrollToTopHostState extends State<_ScrollToTopHost> {
  final ScrollController _scroll = ScrollController();
  final _ChartRows _rows = _ChartRows();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Shared with Tracks (App Update 1.2, BUG-04). Its visibility also
    // follows content changes without a scroll: another board, Moments
    // or the Archive, a filter or a search.
    return SonusScrollToTop(
      controller: _scroll,
      buttonKey: const ValueKey<String>('charts-scroll-to-top'),
      child: widget.builder(_scroll, _rows),
    );
  }
}

class _ChartsHeader extends StatelessWidget {
  const _ChartsHeader({
    this.moments = false,
    this.archive = false,
    this.controller,
  });

  final ChartsController? controller;

  /// App Update 1.1: the Moments masthead ("SONUS HOT 100 / Moments / Your
  /// chart story, in real time.") while Moments is shown.
  final bool moments;

  /// The Moments archive's own masthead.
  final bool archive;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final theme = Theme.of(context);
    if (moments) {
      return _MomentsMasthead(
        tokens: tokens,
        theme: theme,
        archive: archive,
        today: controller?.currentTime().toLocal(),
      );
    }

    final colors = tokens.colors;
    final dateline = _dateline(controller);
    final since = controller?.lifetimeCalendar.firstListeningWeekStartUtc;

    // App Update 1.5 Expression (B7): the chart's masthead. The official
    // name, the date the standings stand at, and what they count. The
    // page's featured header carries the theme's texture and motif.
    return Stack(
      children: [
        const Positioned.fill(child: SonusSurfaceTexture()),
        Column(
          key: const ValueKey<String>('charts-header'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'THE LIFETIME CHART',
              key: const ValueKey<String>('charts-eyebrow'),
              style: theme.textTheme.labelLarge?.copyWith(
                letterSpacing: 2.4,
                fontWeight: FontWeight.w800,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 3),
            Semantics(
              header: true,
              child: SonusDisplayText(
                'Sonus 100',
                key: const ValueKey<String>('charts-title'),
                style: tokens.text.pageTitle.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
            ),
            if (dateline != null) ...[
              const SizedBox(height: 8),
              Text(
                dateline,
                key: const ValueKey<String>('charts-dateline'),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                since == null
                    ? 'Every qualified stream, never reset.'
                    : 'Every qualified stream since '
                          '${_monthYear(since)}, never reset.',
                key: const ValueKey<String>('charts-lifetime-context'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
            if (tokens.decoration.showMarks) ...[
              SizedBox(height: tokens.metrics.spaceSm),
              const SonusMotifMark(),
            ],
            const _ChartToolsRow(),
          ],
        ),
      ],
    );
  }
}

/// App Update 1.6: the way into Chart Forecasting and the Records Ledger,
/// one compact row under the masthead. The forecast is a page of its own:
/// the official chart below is never mixed with projections.
class _ChartToolsRow extends StatelessWidget {
  const _ChartToolsRow();

  @override
  Widget build(BuildContext context) {
    final forecasts = context.read<ChartForecastService?>();
    final records = context.read<SonusBaseService?>();
    if (forecasts == null && records == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (forecasts != null)
            OutlinedButton.icon(
              key: const ValueKey<String>('charts-forecast-button'),
              onPressed: () => unawaited(ChartForecastPage.open(context)),
              icon: const Icon(Icons.query_stats_rounded, size: 18),
              label: const Text('Chart Forecasting'),
            ),
          if (records != null)
            TextButton.icon(
              key: const ValueKey<String>('charts-records-button'),
              onPressed: () => unawaited(RecordsLedgerPage.open(context)),
              icon: const Icon(Icons.emoji_events_outlined, size: 18),
              label: const Text('Records'),
            ),
        ],
      ),
    );
  }
}

/// The Moments masthead (App Update 1.1, approved hybrid design): the
/// chart's name as an eyebrow, "Moments" and the line under it.
class _MomentsMasthead extends StatelessWidget {
  const _MomentsMasthead({
    required this.tokens,
    required this.theme,
    this.archive = false,
    this.today,
  });

  final SonusThemeData tokens;
  final ThemeData theme;

  /// The archive's masthead (App Update 1.5 Expression, B7).
  final bool archive;

  /// Today's edition, for the dateline.
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final colors = tokens.colors;
    final palette = MomentEditorialPalette.of(colors, tokens.decoration);
    return Stack(
      children: [
        const Positioned.fill(child: SonusSurfaceTexture()),
        Column(
          key: const ValueKey<String>('charts-header'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'SONUS 100',
              key: const ValueKey<String>('charts-moments-eyebrow'),
              style: theme.textTheme.labelLarge?.copyWith(
                letterSpacing: 2.2,
                fontWeight: FontWeight.w800,
                color: palette.purpleText,
              ),
            ),
            const SizedBox(height: 3),
            Semantics(
              header: true,
              child: SonusDisplayText(
                archive ? 'Moments archive' : 'Moments',
                key: const ValueKey<String>('charts-title'),
                // The theme's page title (tokens.text.pageTitle is built
                // from the same headlineMedium).
                style: (theme.textTheme.headlineMedium ?? tokens.text.pageTitle)
                    .copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                    ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              archive
                  ? 'Every story from finalized chart weeks.'
                  : 'Your chart story, in real time.',
              key: const ValueKey<String>('charts-moments-subtitle'),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            // B7: a newspaper dateline under the masthead.
            if (today case final day? when !archive) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey<String>('charts-moments-dateline'),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  border: Border.symmetric(
                    horizontal: BorderSide(color: colors.divider),
                  ),
                ),
                child: Text(
                  '${_weekdayName(day)}, ${chartShortDate(day, toLocal: (d) => d)}'
                  ' · Sonus Daily and PulsePop',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.textSecondary,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Selector styling for the Charts page only. It is applied locally so the
/// global theme, and every other screen's selectors, stay unchanged.
ButtonStyle _chartsSegmentedStyle(SonusThemeData tokens) {
  final colors = tokens.colors;

  return SegmentedButton.styleFrom(
    foregroundColor: colors.textSecondary,
    selectedForegroundColor: colors.textPrimary,
    selectedBackgroundColor: colors.selection,
    side: BorderSide(color: colors.border),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
    ),
  );
}

/// A decorative segment icon, dropped with large text so labels such as
/// "Moments" keep their width instead of breaking mid-word. The selection
/// checkmark stays, so the selected segment never relies on colour alone.
Widget? _segmentIcon(BuildContext context, IconData icon) {
  final isLargeText =
      MediaQuery.textScalerOf(context).scale(1) > sonusLargeTextScale;

  return isLargeText ? null : Icon(icon);
}

class _ChartsPresentationSelector extends StatelessWidget {
  const _ChartsPresentationSelector({required this.controller});

  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    final hasNewMoments = controller.hasNewMoments;

    return SegmentedButton<ChartsPresentationMode>(
      key: const ValueKey<String>('charts-presentation-selector'),
      style: _chartsSegmentedStyle(SonusTheme.of(context)),
      segments: [
        ButtonSegment<ChartsPresentationMode>(
          value: ChartsPresentationMode.charts,
          label: Text('Charts'),
          icon: _segmentIcon(context, Icons.leaderboard_rounded),
        ),
        ButtonSegment<ChartsPresentationMode>(
          value: ChartsPresentationMode.moments,
          label: hasNewMoments
              ? Semantics(
                  label: 'Moments, new stories',
                  excludeSemantics: true,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: Text('Moments')),
                      SizedBox(width: 6),
                      _NewMomentsDot(),
                    ],
                  ),
                )
              : const Text('Moments'),
          icon: _segmentIcon(context, Icons.auto_awesome_rounded),
        ),
      ],
      selected: {controller.presentationMode},
      onSelectionChanged: (selection) {
        if (selection.isEmpty) {
          return;
        }

        controller.selectPresentationMode(selection.first);
      },
    );
  }
}

/// Moments has stories newer than when it was last open (SN-50 F-Q26). The
/// segment also says "new stories" to screen readers.
class _NewMomentsDot extends StatelessWidget {
  const _NewMomentsDot();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;

    return Container(
      key: const ValueKey<String>('charts-moments-new-dot'),
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: colors.accentPrimary,
        shape: BoxShape.circle,
        border: Border.all(color: colors.textPrimary, width: 1.5),
      ),
    );
  }
}

/// Above the stories: the feed's error and empty states, its filters and
/// the refresh banner.
class _MomentsFeedHeader extends StatelessWidget {
  const _MomentsFeedHeader({required this.controller, this.archive = false});

  final ChartsController controller;

  /// The archive page (B7): its search and week menu, no Recent / Archive
  /// switch (the archive opens from Settings).
  final bool archive;

  @override
  Widget build(BuildContext context) {
    if (controller.hasMomentFeedError && !controller.hasMomentFeedItems) {
      return _ChartsMessage(
        key: const ValueKey<String>('charts-moments-error'),
        icon: Icons.error_outline_rounded,
        title: 'Moments could not be loaded',
        message:
            'Your chart is still available. Try loading your Moments again.',
        action: FilledButton.icon(
          onPressed: controller.refresh,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      );
    }

    final hasMore = controller.hasMoreMoments;

    if (controller.momentStories.isEmpty && !hasMore) {
      return const _ChartsMessage(
        key: ValueKey<String>('charts-moments-empty'),
        icon: Icons.auto_awesome_outlined,
        title: 'No Moments yet',
        message:
            'Debuts, new peaks and number ones on your Sonus 100 will appear here as they happen.',
      );
    }

    final narrowed =
        controller.isFilteringMoments ||
        (archive &&
            (controller.momentQuery.trim().isNotEmpty ||
                controller.momentWeek != null));
    final complete = !controller.hasMoreForSection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.hasMomentFeedError) ...[
          _MomentsRefreshErrorBanner(onRetry: controller.refresh),
          const SizedBox(height: 14),
        ],
        if (archive) ...[
          _MomentsArchiveSearch(controller: controller),
          const SizedBox(height: 10),
        ],
        _MomentsFilters(controller: controller),
        const SizedBox(height: 16),
        if (controller.sectionMomentStories.isEmpty && complete && !narrowed)
          _ChartsMessage(
            key: ValueKey<String>(
              'charts-moments-${archive ? 'archive' : 'recent'}-empty',
            ),
            icon: archive
                ? Icons.inventory_2_outlined
                : Icons.auto_awesome_outlined,
            // EXPR-1.5-FINAL-POLISH: the Sonus 100 does not reset weekly,
            // so nothing here speaks of a new chart week.
            title: archive ? 'No archived Moments yet' : 'No new Moments yet',
            message: archive
                ? 'Stories move here once the week they happened is over.'
                : 'New Moments appear when a song reaches a Sonus 100 '
                      'milestone. Earlier stories are in the Moments archive, '
                      'in Settings under Listening & Charts.',
          ),
        if (controller.sectionMomentStories.isEmpty && complete && narrowed)
          _ChartsMessage(
            key: const ValueKey<String>('charts-moments-filtered-empty'),
            icon: Icons.filter_list_off_rounded,
            title: 'No Moments match these filters',
            message: 'Try another category or publisher.',
            action: OutlinedButton(
              onPressed: () {
                controller.selectMomentCategory(null);
                controller.selectMomentPublisher(null);
                controller.searchMoments('');
                controller.selectMomentWeek(null);
              },
              child: const Text('Show all Moments'),
            ),
          ),
      ],
    );
  }
}

/// One chronological feed, narrowed by category and publisher (F-Q25),
/// with one compact menu each (Charts 2.0 C1). Both apply together.
///
/// Category and Publisher sit side by side, sharing the width, on phone
/// widths; they stack when the text is too large or the screen too narrow
/// for two readable menus. The Archive's week menu follows on its own row.
class _MomentsFilters extends StatelessWidget {
  const _MomentsFilters({required this.controller});

  final ChartsController controller;

  /// The width, in unscaled text units, two menus need side by side.
  static const double sideBySideWidth = 300;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      key: const ValueKey<String>('charts-moments-filters'),
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth / scale >= sideBySideWidth;
        // App Update 1.1: at standard text sizes the side-by-side menus
        // show only their value on one line ("All stories", "All
        // publishers"), as the approved design does; screen readers still
        // hear "Category: All stories". Larger text keeps the caption.
        final bare = sideBySide && scale < 1.15;
        final category = _MomentsMenu<MomentCategory>(
          label: 'Category',
          allLabel: 'All stories',
          values: MomentCategory.values,
          labelOf: (category) => category.label,
          selected: controller.momentCategory,
          onSelected: controller.selectMomentCategory,
          fill: true,
          captioned: sideBySide && !bare,
          bare: bare,
        );
        final publisher = _MomentsMenu<MomentPublisher>(
          label: 'Publisher',
          allLabel: 'All publishers',
          values: MomentPublisher.values,
          labelOf: (publisher) => publisher.label,
          selected: controller.momentPublisher,
          onSelected: controller.selectMomentPublisher,
          fill: true,
          captioned: sideBySide && !bare,
          bare: bare,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (sideBySide)
              Row(
                key: const ValueKey<String>('charts-moments-filters-row'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: category),
                  const SizedBox(width: 8),
                  Expanded(child: publisher),
                ],
              )
            else ...[
              category,
              const SizedBox(height: 8),
              publisher,
            ],
            if (controller.momentsSection == MomentsSection.archive) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _MomentsWeekMenu(controller: controller),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MomentsMenu<T extends Enum> extends StatelessWidget {
  const _MomentsMenu({
    required this.label,
    required this.allLabel,
    required this.values,
    required this.labelOf,
    required this.selected,
    required this.onSelected,
    this.fill = false,
    this.captioned = false,
    this.bare = false,
  });

  final bool bare;

  final String label;
  final String allLabel;
  final List<T> values;
  final String Function(T value) labelOf;
  final T? selected;
  final void Function(T? value) onSelected;
  final bool fill;
  final bool captioned;

  @override
  Widget build(BuildContext context) {
    final current = selected;
    return _MenuButton<T?>(
      key: ValueKey<String>('charts-moments-filter-$label'),
      label: label,
      value: current == null ? allLabel : labelOf(current),
      active: current != null,
      fill: fill,
      captioned: captioned,
      bare: bare,
      items: [
        (null, allLabel),
        for (final value in values) (value, labelOf(value)),
      ],
      itemKey: (value) =>
          ValueKey<String>('charts-moments-filter-$label-${value?.name}'),
      selected: current,
      onSelected: onSelected,
    );
  }
}

class _MomentsWeekMenu extends StatelessWidget {
  const _MomentsWeekMenu({required this.controller});

  final ChartsController controller;

  static String _week(DateTime startUtc) {
    const months = [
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
    ];
    final local = startUtc.toLocal();
    return 'Week of ${local.day} ${months[local.month - 1]} ${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final week = controller.momentWeek;
    return _MenuButton<DateTime?>(
      key: const ValueKey<String>('charts-moments-week'),
      label: 'Week',
      value: week == null ? 'All weeks' : _week(week),
      active: week != null,
      items: [
        (null, 'All weeks'),
        for (final start in controller.archivedMomentWeeks)
          (start, _week(start)),
      ],
      itemKey: (value) => ValueKey<String>(
        'charts-moments-week-${value?.millisecondsSinceEpoch}',
      ),
      selected: week,
      onSelected: controller.selectMomentWeek,
    );
  }
}

/// A compact "Label: value" menu button, at least 44 dp tall.
class _MenuButton<V> extends StatelessWidget {
  const _MenuButton({
    super.key,
    required this.label,
    required this.value,
    required this.active,
    required this.items,
    required this.itemKey,
    required this.selected,
    required this.onSelected,
    this.fill = false,
    this.captioned = false,
    this.bare = false,
  });

  /// Only the value, on one line; the label is still spoken.
  final bool bare;

  final String label;
  final String value;
  final bool active;
  final List<(V, String)> items;
  final Key Function(V value) itemKey;
  final V selected;
  final void Function(V value) onSelected;

  /// Takes the width it is given, rather than its text's width.
  final bool fill;

  /// The label as a small caption above the value, so a half-width menu
  /// keeps the selection readable; otherwise "Label: value" on one line.
  final bool captioned;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    return Semantics(
      button: true,
      label: '$label: $value',
      excludeSemantics: true,
      child: PopupMenuButton<int>(
        tooltip: label,
        onSelected: (index) => onSelected(items[index].$1),
        itemBuilder: (_) => [
          for (var i = 0; i < items.length; i++)
            CheckedPopupMenuItem<int>(
              key: itemKey(items[i].$1),
              value: i,
              checked: items[i].$1 == selected,
              child: Text(items[i].$2),
            ),
        ],
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            // Moments menus sit on the page, not on a grey panel.
            color: active
                ? colors.accentPrimary.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: active ? colors.accentPrimary : colors.border,
            ),
          ),
          child: Row(
            mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Flexible(
                fit: fill ? FlexFit.tight : FlexFit.loose,
                child: bare
                    ? Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : captioned
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: colors.textSecondary),
                          ),
                          Text(
                            value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      )
                    : Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$label: ',
                              style: TextStyle(color: colors.textSecondary),
                            ),
                            TextSpan(
                              text: value,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              Icon(Icons.arrow_drop_down_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Archive search by headline, song, artist or release.
class _MomentsArchiveSearch extends StatefulWidget {
  const _MomentsArchiveSearch({required this.controller});

  final ChartsController controller;

  @override
  State<_MomentsArchiveSearch> createState() => _MomentsArchiveSearchState();
}

class _MomentsArchiveSearchState extends State<_MomentsArchiveSearch> {
  late final TextEditingController _text = TextEditingController(
    text: widget.controller.momentQuery,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: const ValueKey<String>('charts-moments-search'),
      controller: _text,
      onChanged: widget.controller.searchMoments,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search artist, song, release or headline',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _text.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  _text.clear();
                  widget.controller.searchMoments('');
                  setState(() {});
                },
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
        isDense: true,
      ),
    );
  }
}

/// The stories, built as they scroll into view, then the next page.
///
/// App Update 1.5 Expression (B7), editorial order: the newest story leads
/// the recent feed as the top story, and stories are set under the local
/// day they happened (Today, Yesterday, then dates).
Widget _momentsFeedSliver(ChartsController controller, {bool archive = false}) {
  final stories = controller.sectionMomentStories;
  final hasFooter = controller.hasMoreForSection;
  final now = controller.currentTime();
  final today = DateUtils.dateOnly(now.toLocal());
  final lead = !archive && !controller.isFilteringMoments;

  // Day headings and stories, in order.
  final items = <Object>[];
  DateTime? day;
  for (final (index, story) in stories.indexed) {
    final storyDay = DateUtils.dateOnly(story.occurredAt.toLocal());
    if (!(lead && index == 0) && storyDay != day) {
      items.add(storyDay);
    }
    day = storyDay;
    items.add(story);
  }

  return SliverList.builder(
    key: const ValueKey<String>('charts-moments-feed'),
    itemCount: items.length + (hasFooter ? 1 : 0),
    itemBuilder: (context, index) {
      if (index == items.length) {
        return _MomentsPageFooter(controller: controller);
      }
      final item = items[index];
      if (item is DateTime) {
        return _MomentsDayHeading(day: item, today: today);
      }
      final story = item as MomentStory;
      final isLead = lead && identical(story, stories.first);

      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _MomentPost(
          story: story,
          now: now,
          controller: controller,
          lead: isLead,
        ),
      );
    },
  );
}

/// "Today", "Yesterday", or the date: a section of the feed.
class _MomentsDayHeading extends StatelessWidget {
  const _MomentsDayHeading({required this.day, required this.today});

  final DateTime day;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final difference = today.difference(day).inDays;
    final label = switch (difference) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => '${_weekdayName(day)}, ${chartShortDate(day, toLocal: (d) => d)}',
    };
    final iso =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-'
        '${day.day.toString().padLeft(2, '0')}';
    return Padding(
      key: ValueKey<String>('charts-moments-day-$iso'),
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Semantics(
        header: true,
        // The day over a rule, as a newspaper section; long dates wrap.
        child: Container(
          padding: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.divider)),
          ),
          child: Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

String _weekdayName(DateTime day) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][day.weekday - 1];

/// Built only near the end of the loaded stories: reads the next page, or
/// offers a retry when that failed.
class _MomentsPageFooter extends StatelessWidget {
  const _MomentsPageFooter({required this.controller});

  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.momentPageError != null) {
      return Padding(
        key: const ValueKey<String>('charts-moments-page-error'),
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            const Text(
              'Older Moments could not be loaded.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => unawaited(controller.loadMoreMoments()),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      );
    }

    if (!controller.isLoadingMoreMoments) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(controller.loadMoreMoments()),
      );
    }

    return const Padding(
      key: ValueKey<String>('charts-moments-loading-more'),
      padding: EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: CircularProgressIndicator(
          semanticsLabel: 'Loading older Moments',
        ),
      ),
    );
  }
}

class _MomentPost extends StatelessWidget {
  const _MomentPost({
    required this.story,
    required this.now,
    required this.controller,
    this.lead = false,
  });

  final MomentStory story;
  final DateTime now;
  final ChartsController controller;

  /// The top story (B7): told as a feature, under its own label.
  final bool lead;

  @override
  Widget build(BuildContext context) {
    final item = story.item;
    final track = controller.trackForMoment(item);
    final album = controller.albumForMoment(item);
    final artist = controller.artistForMoment(item);

    // App Update 1.1: the card opens the expanded story, where the song,
    // release and artist links live (the approved hybrid design).
    final release = controller.relatedReleaseForMoment(item);
    final portrait = controller.artistPortraitPathForMoment(item);
    // App Update 1.3 (REF-1.3-03): the Related row never suggests the
    // story's own recording, only other songs of its album, else of its
    // primary artist, else none (MomentRelatedSongs).
    // A song the listener blocked suggests nothing; one whose file is
    // missing still suggests its album's other songs.
    final suggestions = track != null && !track.isBlocked
        ? controller.relatedSongsForMoment(item)
        : const <LibraryTrack>[];
    final related = <MomentRelatedLink>[
      for (final song in suggestions)
        MomentRelatedLink(
          kind: 'Song',
          id: song.songId,
          title: song.displayTitle,
          subtitle: 'Song • ${song.artistName}',
          artist: song.artistName,
          context: MomentRelatedLink.songContext(
            sameAlbum: song.albumId == track!.albumId,
            albumTitle: album?.displayTitle,
          ),
          image: MomentImage(
            kind: MomentImageKind.cover,
            entityId: song.songId,
            path: controller.momentLookups.currentSongCover(song.songId),
          ),
          onOpen: () =>
              unawaited(_showChartTrackContext(context, song, [song])),
        ),
      if (album != null && release != null)
        MomentRelatedLink(
          kind: story.facts.releaseLabel,
          title: release.title,
          subtitle: '${story.facts.releaseLabel} • ${album.artistName}',
          artist: album.artistName,
          context: MomentRelatedLink.releaseContext(
            story.facts.releaseLabel,
            songStory: item.chartType == ChartType.songs,
          ),
          image: MomentImage(
            kind: MomentImageKind.cover,
            entityId: album.albumId,
            path: release.cover,
          ),
          onOpen: () =>
              unawaited(_openMomentRelease(context, controller, item)),
        ),
      if (artist != null)
        MomentRelatedLink(
          kind: 'Artist',
          title: artist.name,
          subtitle: 'Artist',
          context: 'Artist',
          image: MomentImage(
            kind: MomentImageKind.portrait,
            entityId: artist.artistId,
            path: portrait,
          ),
          onOpen: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ArtistProfilePage(
                artistId: artist.artistId,
                initialArtistName: artist.name,
              ),
            ),
          ),
        ),
    ];
    final journey = context.read<MomentJourneyLoader?>();

    return MomentFeedCard(
      key: ValueKey<String>('charts-moment-${item.id}'),
      story: story,
      now: now,
      lead: lead,
      credit: controller.creditForMoment(story),
      onOpen: () => unawaited(
        openMomentStory(
          context,
          story: story,
          now: now,
          journey: journey,
          related: related,
          // App Update 1.3 (REF-1.3-01): the song's version as a badge;
          // the recorded headline is unchanged.
          versionBadge: track == null
              ? null
              : songVersionQualifier(
                  title: item.entity.title,
                  versionLabel: track.versionLabel,
                  characteristics: track.versionCharacteristics,
                ),
        ),
      ),
    );
  }
}

/// Opens the edition a Moment happened on, or the primary edition with a
/// note when that edition was removed (SN-50 A-Q29).
Future<void> _openMomentRelease(
  BuildContext context,
  ChartsController controller,
  ChartMomentFeedItem item,
) async {
  final target = await controller.releaseTargetForMoment(item);

  if (target == null || !context.mounted) return;

  if (target.editionRemoved) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'The edition from this story was removed; showing the main edition.',
        ),
      ),
    );
  }

  _openAlbum(context, target.album, editionId: target.editionId);
}

class _MomentsRefreshErrorBanner extends StatelessWidget {
  const _MomentsRefreshErrorBanner({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey<String>('charts-moments-refresh-error'),
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Moments refresh failed. Showing the last available feed.',
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _ChartTypeSelector extends StatelessWidget {
  const _ChartTypeSelector({required this.controller});

  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<ChartType>(
      key: const ValueKey<String>('charts-type-selector'),
      style: _chartsSegmentedStyle(SonusTheme.of(context)),
      segments: [
        ButtonSegment<ChartType>(
          value: ChartType.songs,
          label: Text('Songs'),
          icon: _segmentIcon(context, Icons.music_note_rounded),
        ),
        ButtonSegment<ChartType>(
          value: ChartType.albums,
          label: Text('Albums & EPs'),
          icon: _segmentIcon(context, Icons.album_rounded),
        ),
      ],
      selected: {controller.chartType},
      onSelectionChanged: (selection) {
        if (selection.isEmpty) {
          return;
        }

        controller.selectChartType(selection.first);
      },
    );
  }
}

class _WeekNavigator extends StatelessWidget {
  const _WeekNavigator({required this.controller});

  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.hasLifetimeHistory) {
      return _LifetimeWeekNavigator(controller: controller);
    }

    final snapshot = controller.snapshot;
    final thisWeek = controller.thisWeekSnapshot;

    if (!controller.hasChart) {
      return const SizedBox.shrink();
    }

    final status = snapshot != null
        ? _ChartStatus.finalized
        : thisWeek != null
        ? _ChartStatus.inProgress
        : _ChartStatus.current;

    return Row(
      key: const ValueKey<String>('charts-week-navigation'),
      children: [
        IconButton(
          key: const ValueKey<String>('charts-older-week'),
          tooltip: 'Older chart week',
          onPressed: controller.canGoToOlderWeek
              ? controller.showOlderWeek
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                switch (status) {
                  _ChartStatus.current => 'Career standings',
                  _ChartStatus.inProgress => 'This week',
                  _ChartStatus.finalized ||
                  _ChartStatus.recorded ||
                  _ChartStatus.reconstructed => chartWeekLabel(
                    snapshot!.weekStartUtc,
                    snapshot.weekEndUtc,
                  ),
                },
                key: const ValueKey<String>('charts-week-label'),
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              _ChartStatusBadge(status: status),
              // App Update 1.2 (D4): told apart from the week as first
              // published.
              if (snapshot != null &&
                  controller.isSelectedWeekRecalculated) ...[
                const SizedBox(height: 6),
                Text(
                  'Recalculated after a permanent deletion.',
                  key: const ValueKey<String>('charts-recalculated-note'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: SonusTheme.of(context).colors.textSecondary,
                  ),
                ),
              ],
              if (thisWeek != null) ...[
                const SizedBox(height: 6),
                Text(
                  _provisionalNote(thisWeek.weekEndUtc),
                  key: const ValueKey<String>('charts-this-week-note'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: SonusTheme.of(context).colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          key: const ValueKey<String>('charts-calendar'),
          tooltip: 'Choose chart week',
          onPressed: controller.history.isEmpty
              ? null
              : () => _showWeekCalendar(context, controller),
          icon: const Icon(Icons.calendar_month_rounded),
        ),
        IconButton(
          key: const ValueKey<String>('charts-newer-week'),
          tooltip: 'Newer chart week',
          onPressed: controller.canGoToNewerWeek
              ? controller.showNewerWeek
              : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// The Sonus 100's weeks (App Update 1.5 Expression, B7): the current
/// standings, or the lifetime chart at an earlier week's close, recorded
/// then or reconstructed now (and labelled so).
class _LifetimeWeekNavigator extends StatelessWidget {
  const _LifetimeWeekNavigator({required this.controller});

  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    final start = controller.lifetimeWeekStartUtc;
    final week = controller.lifetimeWeek;
    final calendarWeek = start == null
        ? null
        : controller.lifetimeCalendar.weekStarting(start);
    final reconstructed =
        controller.isShowingCorrectedView ||
        (week?.source ?? calendarWeek?.source) ==
            Sonus100WeekSource.reconstructed;
    final status = start == null
        ? _ChartStatus.current
        : reconstructed
        ? _ChartStatus.reconstructed
        : _ChartStatus.recorded;
    final historyStart = controller.lifetimeCalendar.historyStartUtc;
    final recordRemoved =
        start != null && historyStart != null && !start.isBefore(historyStart);
    final note = switch (status) {
      // B7 release hardening: listening that arrived late, not a correction.
      _ChartStatus.reconstructed when controller.isShowingRevisedView =>
        'Current view: rebuilt from your listening record as it is now, '
            'with listening that arrived after the week was recorded. The '
            'recorded week is kept as it was.',
      _ChartStatus.reconstructed when controller.isShowingCorrectedView =>
        'Corrected view: rebuilt from your listening record with every '
            'correction made since. The recorded week is kept as it was.',
      // A week after recording began that has no record: its record went
      // with permanently deleted music.
      _ChartStatus.reconstructed when recordRemoved =>
        "Reconstructed from your listening record. This week's record was "
            'removed with permanently deleted music.',
      _ChartStatus.reconstructed =>
        'Reconstructed from your listening record. The Sonus 100 began '
            'recording weeks after this one.',
      _ChartStatus.recorded when week?.correctedSinceRecorded ?? false =>
        'A chart correction has changed this week\'s listening since it '
            'was recorded. The record is kept as it was.',
      _ChartStatus.recorded when week?.revisedSinceRecorded ?? false =>
        'Listening from before this week closed reached Sonus after it was '
            'recorded, for example from another device. The record is kept '
            'as it was.',
      _ChartStatus.recorded => 'Recorded when the week closed.',
      _ => 'Updates as you listen.',
    };
    final showToggle =
        start != null &&
        (controller.isShowingCorrectedView ||
            (week?.changedSinceRecorded ?? false));
    final revision =
        controller.isShowingRevisedView ||
        (!controller.isShowingCorrectedView &&
            (week?.revisedSinceRecorded ?? false) &&
            !(week?.correctedSinceRecorded ?? false));

    return Row(
      key: const ValueKey<String>('charts-week-navigation'),
      children: [
        IconButton(
          key: const ValueKey<String>('charts-older-week'),
          tooltip: 'Earlier week',
          onPressed: controller.canGoToOlderWeek
              ? controller.showOlderWeek
              : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                start == null
                    ? 'Current standings'
                    : 'Week ending ${_weekEndingLabel(start, calendarWeek?.weekEndUtc ?? week?.weekEndUtc)}',
                key: const ValueKey<String>('charts-week-label'),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              _ChartStatusBadge(status: status),
              const SizedBox(height: 6),
              Text(
                note,
                key: const ValueKey<String>('charts-week-note'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              if (showToggle)
                TextButton(
                  key: const ValueKey<String>('charts-corrected-toggle'),
                  onPressed: () => unawaited(
                    controller.showCorrectedView(
                      !controller.isShowingCorrectedView,
                    ),
                  ),
                  child: Text(
                    controller.isShowingCorrectedView
                        ? 'Show as recorded'
                        : revision
                        ? 'Show current view'
                        : 'Show corrected view',
                  ),
                ),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey<String>('charts-calendar'),
          tooltip: 'Choose a week',
          onPressed: controller.lifetimeCalendar.weeks.isEmpty
              ? null
              : () => unawaited(_showLifetimeCalendar(context, controller)),
          icon: const Icon(Icons.calendar_month_rounded),
        ),
        IconButton(
          key: const ValueKey<String>('charts-newer-week'),
          tooltip: 'Later week',
          onPressed: start == null ? null : controller.showNewerWeek,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// "Nov 21, 2026": the last local day of the week that closed at
/// [weekEndUtc] (Sunday 00:00 local).
String _weekEndingLabel(DateTime weekStartUtc, DateTime? weekEndUtc) {
  final end = (weekEndUtc ?? weekStartUtc.add(const Duration(days: 7)))
      .toLocal();
  return chartShortDate(DateTime(end.year, end.month, end.day - 1));
}

String _monthYear(DateTime instant) {
  final local = instant.toLocal();
  final month = chartShortDate(local).split(' ').first;
  return '$month ${local.year}';
}

/// The masthead's date: today for the current standings, or the week's
/// close.
String? _dateline(ChartsController? controller) {
  if (controller == null || !controller.hasLifetimeHistory) return null;
  final start = controller.lifetimeWeekStartUtc;
  if (start == null) {
    return 'As of ${chartShortDate(controller.currentTime().toLocal())}';
  }
  final week = controller.lifetimeCalendar.weekStarting(start);
  return 'Week ending ${_weekEndingLabel(start, week?.weekEndUtc)}';
}

/// Every completed week, newest first, with how each is known.
Future<void> _showLifetimeCalendar(
  BuildContext context,
  ChartsController controller,
) async {
  final calendar = controller.lifetimeCalendar;
  final selected = controller.lifetimeWeekStartUtc;
  final chosen = await showModalBottomSheet<DateTime?>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final colors = SonusTheme.of(sheetContext).colors;
      final began = calendar.historyStartUtc;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: Column(
            key: const ValueKey<String>('charts-lifetime-calendar'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Choose a Sonus 100 week',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      began == null
                          ? 'The lifetime chart as it stood when each week '
                                'closed.'
                          : 'Recorded weeks were stored when they closed, '
                                'from the week of '
                                '${chartShortDate(began)}. Earlier weeks are '
                                'reconstructed from your listening record.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ListTile(
                      key: const ValueKey<String>('charts-calendar-current'),
                      title: const Text('Current standings'),
                      subtitle: const Text('Updates as you listen'),
                      selected: selected == null,
                      trailing: selected == null
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(_current),
                    ),
                    for (final week in calendar.weeks)
                      ListTile(
                        key: ValueKey<String>(
                          'charts-calendar-week-'
                          '${week.weekStartUtc.toIso8601String()}',
                        ),
                        title: Text(
                          'Week ending '
                          '${_weekEndingLabel(week.weekStartUtc, week.weekEndUtc)}',
                        ),
                        subtitle: Text(
                          week.source == Sonus100WeekSource.recorded
                              ? 'Recorded'
                              : 'Reconstructed',
                        ),
                        selected: selected == week.weekStartUtc,
                        trailing: selected == week.weekStartUtc
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () =>
                            Navigator.of(sheetContext).pop(week.weekStartUtc),
                      ),
                    if (calendar.firstListeningWeekStartUtc != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                        child: Text(
                          'Nothing before the week of '
                          '${chartShortDate(calendar.firstListeningWeekStartUtc!)}: '
                          'your first qualified stream.',
                          key: const ValueKey<String>(
                            'charts-calendar-unavailable',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (!context.mounted) return;
  // Dismissed without a choice: nothing changes.
  if (chosen == null) {
    return;
  }
  if (chosen == _current) {
    controller.showAllTime();
    return;
  }
  controller.selectHistoricalWeek(chosen);
}

/// The calendar's "Current standings" choice.
final DateTime _current = DateTime.utc(1970);

/// "Updates as you listen. Final after Oct 31, 2026.": the week's last
/// local day, as the week label reads it.
String _provisionalNote(DateTime weekEndUtc) {
  final end = weekEndUtc.toLocal();
  final lastDay = DateTime(end.year, end.month, end.day - 1);

  return 'Updates as you listen. Final after ${chartShortDate(lastDay)}.';
}

enum _ChartStatus { current, inProgress, finalized, recorded, reconstructed }

/// LIVE for the career standings, IN PROGRESS for This Week, FINAL for a
/// finalized weekly chart.
class _ChartStatusBadge extends StatelessWidget {
  const _ChartStatusBadge({required this.status});

  final _ChartStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final isCurrent = status == _ChartStatus.current;
    final isInProgress =
        status == _ChartStatus.inProgress ||
        status == _ChartStatus.reconstructed;
    final foreground = isCurrent
        ? colors.onAccentPrimary
        : isInProgress
        ? colors.textPrimary
        : colors.textSecondary;

    // LIVE is filled with the accent, IN PROGRESS is outlined in the
    // accent with a clock, and FINAL is outlined plainly, so the three read
    // differently by shape and text as well as colour.
    return Container(
      key: const ValueKey<String>('charts-snapshot-status'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: isCurrent ? colors.accentPrimary : Colors.transparent,
        border: isCurrent
            ? null
            : Border.all(
                color: isInProgress ? colors.accentPrimary : colors.border,
                width: isInProgress ? 1.5 : 1,
              ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isInProgress) ...[
            Icon(
              status == _ChartStatus.reconstructed
                  ? Icons.history_rounded
                  : Icons.schedule_rounded,
              size: 14,
              color: foreground,
            ),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              switch (status) {
                // EXPR-1.5-ACCEPTANCE item 23: the live standings say LIVE once,
                // here, instead of on every badge.
                _ChartStatus.current => 'LIVE',
                _ChartStatus.inProgress => 'IN PROGRESS',
                _ChartStatus.finalized => 'FINAL',
                _ChartStatus.recorded => 'RECORDED',
                _ChartStatus.reconstructed => 'RECONSTRUCTED',
              },
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w900,
                letterSpacing: 1.2,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewSizeSelector extends StatelessWidget {
  const _ViewSizeSelector({required this.controller});

  final ChartsController controller;

  /// Positions 101–200 have their own board.
  static final _top100Sizes = [
    for (final size in ChartViewSize.values)
      if (size.limit <= 100) size,
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final current = controller.viewSize.limit > 100
        ? ChartViewSize.top100
        : controller.viewSize;

    // Its own scroll storage: without it, this horizontal scroller shares the
    // chart list's slot and reopens at the list's vertical offset.
    return KeyedSubtree(
      key: const PageStorageKey<String>('charts-size-selector-scroll'),
      child: SingleChildScrollView(
        key: const ValueKey<String>('charts-size-selector'),
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final size in _top100Sizes) ...[
              // Styled here only; the checkmark marks the selection without
              // relying on colour.
              ChoiceChip(
                key: ValueKey<String>('charts-size-${size.limit}'),
                label: Text('Top ${size.limit}'),
                selected: current == size,
                showCheckmark: true,
                selectedColor: colors.selection,
                backgroundColor: Colors.transparent,
                checkmarkColor: colors.textPrimary,
                labelStyle: TextStyle(
                  color: current == size
                      ? colors.textPrimary
                      : colors.textSecondary,
                  fontWeight: current == size
                      ? FontWeight.w800
                      : FontWeight.w500,
                ),
                side: BorderSide(color: colors.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    tokens.metrics.controlRadius,
                  ),
                ),
                onSelected: (_) {
                  controller.selectViewSize(size);
                },
              ),
              if (size != _top100Sizes.last) const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _ChartSummary extends StatelessWidget {
  const _ChartSummary({
    required this.chartType,
    required this.board,
    required this.onJump,
    required this.positionCount,
    required this.isWeeklyHistory,
    required this.isThisWeek,
  });

  final ChartType chartType;
  final ChartBoard board;
  final VoidCallback onJump;
  final int positionCount;
  final bool isWeeklyHistory;
  final bool isThisWeek;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;

    final name = _boardName(
      chartType,
      board,
      allTime: !isWeeklyHistory && !isThisWeek,
    );

    // The name and count wrap under each other with large text instead of
    // overflowing; the information button stays at the end of the row.
    return Row(
      key: const ValueKey<String>('charts-snapshot-summary'),
      children: [
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Semantics(
                header: true,
                child: Text(
                  name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                sonusCount(positionCount, 'position'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        if (positionCount > 10)
          IconButton(
            key: const ValueKey<String>('charts-jump-to-rank'),
            tooltip: 'Jump to a position',
            icon: Icon(Icons.pin_outlined, color: colors.textSecondary),
            onPressed: onJump,
          ),
        IconButton(
          key: const ValueKey<String>('charts-info-button'),
          // The sheet it opens is about the whole chart.
          tooltip: 'About the ${ChartZoneNames.chart(chartType)}',
          icon: Icon(Icons.info_outline_rounded, color: colors.textSecondary),
          onPressed: () => showChartInfoSheet(
            context,
            chartType,
            isWeeklyHistory: isWeeklyHistory,
            isThisWeek: isThisWeek,
          ),
        ),
      ],
    );
  }
}

/// Maps one chart entry and the controller's view of it onto a card:
/// artwork, title, interactivity, status badges and longevity.
class _ChartEntryItem extends StatelessWidget {
  const _ChartEntryItem({required this.entry, required this.controller});

  final ChartEntry entry;
  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    final track = controller.trackForEntry(entry);
    final album = controller.albumForEntry(entry);
    final chartType = controller.chartType;

    final canInteract = switch (chartType) {
      ChartType.songs => controller.isTrackInteractive(entry),
      ChartType.albums => controller.isAlbumInteractive(entry),
    };

    final presentation = controller.albumPresentationFor(entry);
    final song = controller.songPresentationFor(entry);
    final version = controller.versionBadgeFor(entry);
    final artworkPath = switch (chartType) {
      // The song's usual artwork, never a Single's own cover (App Update
      // 1.3 chart artwork correction; see SingleCoverPolicy).
      ChartType.songs => track?.artworkPath,
      ChartType.albums =>
        presentation == null ? album?.artworkPath : presentation.artworkPath,
    };
    final longevity = controller.longevityFor(entry);

    final unavailableLiveTrack =
        !controller.isViewingHistory &&
        chartType == ChartType.songs &&
        track != null &&
        !controller.isTrackInteractive(entry);

    // Songs and releases no longer in the library keep their verified
    // listening in every view; they show as heard, without playback
    // (SN-50 R1).
    final missingCurrentEntity = switch (chartType) {
      ChartType.songs => track == null,
      ChartType.albums => album == null,
    };

    final ChartEntryStatus? status = unavailableLiveTrack
        ? (track.isBlocked
              ? ChartEntryStatus.blacklisted
              : ChartEntryStatus.unavailable)
        : missingCurrentEntity
        ? ChartEntryStatus.historical
        : null;

    // Charts 2.0 C4: a song row opens Song Stats, whatever the song's
    // status (its chart history stays). Playback stays a separate action:
    // Play on Song Stats, or the song's actions on a long press.
    final VoidCallback? onTap = switch (chartType) {
      ChartType.songs => () => unawaited(
        openSongStats(
          context,
          songId: entry.entity.entityId,
          initialTitle: song?.title ?? entry.entity.title,
          playContext: controller.entryTracks,
        ),
      ),
      ChartType.albums =>
        canInteract && album != null
            ? () =>
                  _openAlbum(context, album, editionId: presentation?.editionId)
            : null,
    };
    final VoidCallback? onLongPress =
        chartType == ChartType.songs && canInteract && track != null
        ? () => unawaited(
            _showChartTrackContext(context, track, controller.entryTracks),
          )
        : null;

    final id = entry.entity.entityId;
    final movement = controller.movementFor(entry);
    final allTime = controller.allTimeChart;
    final isCareer = controller.isViewingAllTime && allTime != null;

    // Built only while the row is expanded (App Update 1.3 Chart Studio).
    Widget details(BuildContext context) {
      final trend = controller.weeklyRankTrendFor(entry);
      final title = presentation?.title ?? song?.title ?? entry.entity.title;
      final lifetimeWeek = controller.lifetimeWeek;
      final data = lifetimeWeek != null
          ? ChartDetailsData.lifetimeWeek(
              entry: entry,
              chartType: chartType,
              isSingle: track?.isSingle ?? false,
              status: status,
              movementNote: movement.crossChartNote ?? movement.percentLabel,
            )
          : isCareer
          ? ChartDetailsData.career(
              entry: entry,
              chartType: chartType,
              stats: allTime.statsFor(entry),
              weeklyPeakRank: controller.weeklyPeakFor(entry),
              longevity: longevity,
              isSingle: track?.isSingle ?? false,
              status: status,
              trend: trend,
              movementNote: movement.crossChartNote ?? movement.percentLabel,
              onShowZones: () => showZoneWeeksSheet(
                context,
                title: title,
                zones: allTime.statsFor(entry).zones,
              ),
            )
          : ChartDetailsData.weekly(
              entry: entry,
              chartType: chartType,
              previousExtendedRank: controller.previousExtendedRankFor(entry),
              bestSoFarRank: controller.bestSoFarRankFor(entry),
              weeklyPeakRank: controller.isViewingThisWeek
                  ? controller.weeklyPeakFor(entry)
                  : null,
              longevity: longevity,
              isSingle: track?.isSingle ?? false,
              status: status,
              trend: trend,
              movementNote: movement.crossChartNote ?? movement.percentLabel,
            );
      return ChartEntryDetails(
        entityId: id,
        data: data,
        openLabel: chartType == ChartType.songs ? 'Song stats' : 'Open release',
        onOpen: onTap,
      );
    }

    final tier = _rowTier(controller, entry);
    final row = ChartCompactRow(
      key: ValueKey<String>('charts-entry-$id'),
      entry: entry,
      movement: movement,
      title: presentation?.title ?? song?.title ?? entry.entity.title,
      subtitle: song?.subtitle ?? ChartEntryText.subtitleFor(entry, chartType),
      artworkPath: artworkPath,
      fallbackIcon: chartType == ChartType.songs
          ? Icons.music_note_rounded
          : Icons.album_rounded,
      status: status,
      details: details,
      onTap: onTap,
      onLongPress: onLongPress,
      tier: tier,
      versionBadge: version,
    );
    return tier == ChartRowTier.featured
        ? Semantics(
            key: const ValueKey<String>('charts-featured-frame'),
            container: true,
            label: 'No. 1 · ${ChartZoneNames.chart(chartType)}',
            child: row,
          )
        : row;
  }
}

class _ChartsError extends StatelessWidget {
  const _ChartsError({super.key, required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return _ChartsMessage(
      icon: Icons.error_outline_rounded,
      title: 'Sonus 100 could not be loaded',
      message: 'Try loading your chart again.',
      action: FilledButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Retry'),
      ),
    );
  }
}

class _RefreshErrorBanner extends StatelessWidget {
  const _RefreshErrorBanner({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey<String>('charts-refresh-error'),
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded),
            const SizedBox(width: 10),
            const Expanded(child: Text('Chart refresh failed.')),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _ChartsMessage extends StatelessWidget {
  const _ChartsMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

Future<void> _showWeekCalendar(
  BuildContext context,
  ChartsController controller,
) async {
  final history = controller.history;

  if (history.isEmpty) {
    return;
  }

  final availableDates = {
    for (final snapshot in history)
      DateUtils.dateOnly(snapshot.weekStartUtc.toLocal()),
  };

  final earliest = history.last.weekStartUtc.toLocal();
  final latest = history.first.weekStartUtc.toLocal();

  final selected = await showDatePicker(
    context: context,
    helpText: 'Choose a Sonus 100 week',
    initialDate:
        controller.selectedHistoricalSnapshot?.weekStartUtc.toLocal() ?? latest,
    firstDate: DateUtils.dateOnly(earliest),
    lastDate: DateUtils.dateOnly(latest),
    selectableDayPredicate: (date) {
      return availableDates.contains(DateUtils.dateOnly(date));
    },
  );

  if (selected == null) {
    return;
  }

  for (final snapshot in history) {
    final localStart = DateUtils.dateOnly(snapshot.weekStartUtc.toLocal());

    if (localStart == DateUtils.dateOnly(selected)) {
      controller.selectHistoricalWeek(snapshot.weekStartUtc);
      return;
    }
  }
}

/// [chartTracks] is the chart on screen, in rank order: Play queues the
/// chart from this song, so Previous and Next follow the standings.
Future<void> _showChartTrackContext(
  BuildContext context,
  LibraryTrack track,
  List<LibraryTrack> chartTracks,
) async {
  if (track.isBlocked ||
      !track.isAvailable ||
      track.filePath == null ||
      track.filePath!.trim().isEmpty) {
    return;
  }

  final playback = context.read<PlaybackCoordinator?>();

  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(
                  track.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${track.creditLine} \u2022 ${track.albumDisplayTitle}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.play_arrow_rounded),
                title: const Text('Play'),
                enabled: playback != null,
                onTap: playback == null
                    ? null
                    : () {
                        Navigator.of(sheetContext).pop();
                        unawaited(playback.playInContext(track, chartTracks));
                      },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: const Text('Play next'),
                enabled: playback != null,
                onTap: playback == null
                    ? null
                    : () {
                        Navigator.of(sheetContext).pop();
                        unawaited(playback.playNext(track));
                      },
              ),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: const Text('Add to queue'),
                enabled: playback != null,
                onTap: playback == null
                    ? null
                    : () {
                        Navigator.of(sheetContext).pop();
                        unawaited(playback.addToQueue(track));
                      },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text('Add to playlist'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showAddToPlaylistFlow(context, track));
                },
              ),
              ListTile(
                key: ValueKey<String>('charts-track-stats-${track.songId}'),
                leading: const Icon(Icons.insights_rounded),
                title: const Text('View Stats'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(
                    openSongStats(
                      context,
                      songId: track.songId,
                      initialTitle: track.displayTitle,
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.album_outlined),
                title: const Text('Go to album'),
                onTap: () {
                  Navigator.of(sheetContext).pop();

                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AlbumProfilePage(
                        albumId: track.albumId,
                        initialAlbumTitle: track.albumTitle,
                        initialEditionId: track.albumEditionId,
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: const Text('Go to artist'),
                onTap: () {
                  Navigator.of(sheetContext).pop();

                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ArtistProfilePage(
                        artistId: track.artistId,
                        initialArtistName: track.artistName,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

void _openAlbum(BuildContext context, LibraryAlbum album, {String? editionId}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AlbumProfilePage(
        albumId: album.albumId,
        initialAlbumTitle: album.title,
        initialEditionId: editionId,
      ),
    ),
  );
}

/// The row's frame: #1 and #2–10 on the Top 100 board; Bubbling Under
/// and #101–200 rows are never framed.
ChartRowTier _rowTier(ChartsController controller, ChartEntry entry) =>
    controller.board == ChartBoard.extended
    ? ChartRowTier.compact
    : ChartRowTier.of(entry);

/// App Update 1.3 (REF-1.3-06): the board's zone, named with its chart:
/// "Career Hot 100", "Weekly Bubbling Under".
String _boardName(ChartType type, ChartBoard board, {required bool allTime}) =>
    ChartZoneNames.zoneOf(
      type,
      board == ChartBoard.top100 ? 1 : 101,
      allTime: allTime,
    );

/// Sonus 100 | Bubbling Under (Albums & EPs: Top 100 | #101–200).
class _ChartBoardSelector extends StatelessWidget {
  const _ChartBoardSelector({required this.controller});

  final ChartsController controller;

  @override
  Widget build(BuildContext context) {
    final songs = controller.chartType == ChartType.songs;
    return SonusSegmentedSelector<ChartBoard>(
      key: const ValueKey<String>('charts-board-selector'),
      segments: [
        SonusSegment(
          value: ChartBoard.top100,
          icon: Icons.local_fire_department_rounded,
          label: songs ? 'Sonus 100' : 'Top 100',
        ),
        SonusSegment(
          value: ChartBoard.extended,
          icon: Icons.bubble_chart_outlined,
          label: songs ? 'Bubbling Under' : '#101–200',
        ),
      ],
      selected: controller.board,
      onChanged: controller.selectBoard,
    );
  }
}

/// The built rows, by rank, so jump-to-rank can find one.
class _ChartRows {
  final Map<int, BuildContext> byRank = {};
}

class _RankAnchor extends StatefulWidget {
  const _RankAnchor({
    required this.rank,
    required this.rows,
    required this.child,
  });

  final int rank;
  final _ChartRows rows;
  final Widget child;

  @override
  State<_RankAnchor> createState() => _RankAnchorState();
}

class _RankAnchorState extends State<_RankAnchor> {
  @override
  Widget build(BuildContext context) {
    widget.rows.byRank[widget.rank] = context;
    return widget.child;
  }

  @override
  void dispose() {
    if (identical(widget.rows.byRank[widget.rank], context)) {
      widget.rows.byRank.remove(widget.rank);
    }
    super.dispose();
  }
}

/// A draggable scroll thumb for long boards (the fast-scroll rail). It
/// shows while scrolling only, so nothing stays on screen at rest.
class _ChartScrollRail extends StatelessWidget {
  const _ChartScrollRail({
    required this.controller,
    required this.enabled,
    required this.child,
  });

  final ScrollController controller;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Scrollbar(
      key: const ValueKey<String>('charts-scroll-rail'),
      controller: controller,
      interactive: true,
      thickness: 6,
      radius: const Radius.circular(3),
      child: child,
    );
  }
}

/// Asks for a position and scrolls to it (Charts 2.0 C3).
Future<void> _jumpToRank(
  BuildContext context, {
  required ScrollController scroll,
  required _ChartRows rows,
  required List<ChartEntry> entries,
}) async {
  if (entries.isEmpty) return;
  final first = entries.first.rank;
  final last = entries.last.rank;
  final rank = await showDialog<int>(
    context: context,
    builder: (context) => _JumpToRankDialog(first: first, last: last),
  );
  if (rank == null || !scroll.hasClients || !context.mounted) return;
  final target = entries.indexWhere((entry) => entry.rank >= rank);
  if (target < 0) return;
  final targetRank = entries[target].rank;
  final motion = SonusTheme.of(context).motion;

  // Rows are built lazily: step towards the row using the heights of the
  // rows already built, then bring it into view.
  for (var pass = 0; pass < 8; pass++) {
    final built = rows.byRank[targetRank];
    if (built != null && built.mounted) {
      await Scrollable.ensureVisible(
        built,
        alignment: 0.15,
        duration: motion.medium,
        curve: motion.curve,
      );
      return;
    }
    final known = [
      for (final entry in rows.byRank.entries)
        if (entry.value.mounted && entry.value.findRenderObject() is RenderBox)
          entry,
    ];
    if (known.isEmpty) return;
    var heights = 0.0;
    for (final entry in known) {
      heights += (entry.value.findRenderObject()! as RenderBox).size.height;
    }
    final average = heights / known.length;
    known.sort((a, b) => a.key.compareTo(b.key));
    final anchor = targetRank < known.first.key ? known.first : known.last;
    final anchorIndex = entries.indexWhere((e) => e.rank == anchor.key);
    final delta = (target - anchorIndex) * average;
    final position = scroll.position;
    scroll.jumpTo(
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted) return;
  }
}

class _JumpToRankDialog extends StatefulWidget {
  const _JumpToRankDialog({required this.first, required this.last});

  final int first;
  final int last;

  @override
  State<_JumpToRankDialog> createState() => _JumpToRankDialogState();
}

class _JumpToRankDialogState extends State<_JumpToRankDialog> {
  final TextEditingController _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = int.tryParse(_text.text.trim());
    if (value == null || value < widget.first || value > widget.last) {
      setState(
        () => _error = 'Enter a number from ${widget.first} to ${widget.last}',
      );
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Jump to position'),
      content: TextField(
        key: const ValueKey<String>('charts-jump-field'),
        controller: _text,
        autofocus: true,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.go,
        decoration: InputDecoration(
          labelText: 'Position (${widget.first}–${widget.last})',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('charts-jump-go'),
          onPressed: _submit,
          child: const Text('Go'),
        ),
      ],
    );
  }
}
