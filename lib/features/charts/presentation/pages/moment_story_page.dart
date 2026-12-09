import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../application/models/chart_moment_feed_item.dart';
import '../../domain/moments/chart_moment_scope.dart';
import '../../application/services/moment_chart_journey_service.dart';
import '../../data/services/chart_journey_jump_threshold.dart';
import '../../domain/models/chart_type.dart';
import '../../domain/services/all_time_history_replay.dart';
import '../editorial/moment_editorial_desk.dart';
import '../editorial/moment_family.dart';
import '../editorial/moment_visuals.dart';
import '../news/moment_feed_cards.dart';
import '../news/moment_story_format.dart';
import '../models/chart_week_label.dart';
import '../widgets/chart_extended_divider.dart';
import '../widgets/chart_version_badge.dart';

/// A song, release or artist the story is about, as a working link.
class MomentRelatedLink {
  const MomentRelatedLink({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.image,
    required this.onOpen,
    this.id,
  });

  /// "Song", "Album", "EP" or "Artist".
  final String kind;

  /// The linked entity, when the row can hold several of one [kind] (the
  /// suggested songs, App Update 1.3); it keeps each card's key unique.
  final String? id;
  final String title;
  final String subtitle;
  final MomentImage image;
  final VoidCallback onOpen;
}

/// The expanded story (App Update 1.1): the full headline, publisher and
/// time, the story's pictures, its recorded facts, a verified chart journey
/// and its related music. Every number is recorded or replayed from stored
/// qualified plays; anything not known is left out or said to be
/// unavailable, never estimated.
class MomentStoryPage extends StatefulWidget {
  const MomentStoryPage({
    super.key,
    required this.story,
    required this.now,
    this.journey,
    this.related = const [],
    this.changes,
    this.versionBadge,
  });

  final MomentStory story;
  final DateTime now;

  /// Loads the subject's chart journey; none for artist stories.
  final MomentJourneyLoader? journey;
  final List<MomentRelatedLink> related;

  /// Completed days the journey shows.
  static const int journeyDays = 7;

  /// Reloads the journey's live position after new listening (App Update
  /// 1.3, REF-1.3-02); the shared signal if null.
  final LibraryChangeSignal? changes;

  /// The story's song's version, shown beside the recorded headline (App
  /// Update 1.3, REF-1.3-01); null for none. The headline never changes.
  final String? versionBadge;

  @override
  State<MomentStoryPage> createState() => _MomentStoryPageState();
}

class _MomentStoryPageState extends State<MomentStoryPage> {
  Future<MomentChartJourney?>? _journey;
  LibraryChangeRefresher? _refresher;

  /// Why this story has no Chart Journey, or null when it has one. Day-by-
  /// day ranks are reconstructed only for the all-time charts (from the
  /// stored qualified plays); a weekly story never borrows them, and an
  /// artist story has no chart position to follow.
  String? get _unavailableReason {
    final story = widget.story;
    final item = story.item;
    // App Update 1.3 (REF-1.3-06): each chart named for what it is.
    final rank = story.facts.rank;
    final weekly = rank == null
        ? ChartZoneNames.chartOf(item.chartType, allTime: false)
        : ChartZoneNames.zoneOf(item.chartType, rank, allTime: false);
    final allTime = ChartZoneNames.chartOf(item.chartType, allTime: true);
    if (story.family.name.startsWith('artist') ||
        item.subjectType == ChartMomentFeedSubjectType.artist) {
      return 'Chart journeys follow songs and releases; this story is about '
          'an artist.';
    }
    if (item.scope != ChartMomentScope.allTime) {
      return 'This story is from the $weekly. Day-by-day ranks are kept '
          'only for the $allTime, so no journey is shown here.';
    }
    return null;
  }

  bool get _hasSubjectChart => _unavailableReason == null;

  @override
  void initState() {
    super.initState();
    final loader = widget.journey;
    if (loader != null && _hasSubjectChart) {
      _journey = _load(loader);
      // The live position follows new listening while the story is open.
      // A reload only reads: nothing is written to chart history.
      _refresher = LibraryChangeRefresher(
        signal: widget.changes ?? LibraryChangeSignal.shared,
        kinds: const {
          LibraryChangeKind.listeningRecorded,
          LibraryChangeKind.libraryEdited,
        },
        onChange: () {
          if (!mounted) return;
          final next = _load(loader);
          setState(() {
            _journey = next;
          });
        },
      );
    }
  }

  Future<MomentChartJourney?> _load(MomentJourneyLoader loader) => loader(
    widget.story.item.chartType,
    widget.story.item.entity.entityId,
  ).catchError((Object _) => null);

  @override
  void dispose() {
    _refresher?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final palette = MomentEditorialPalette.of(colors, tokens.decoration);
    final story = widget.story;
    final body = story.body;
    final kind = MomentKind.of(story);

    return Scaffold(
      key: ValueKey<String>('moment-story-page-${story.id}'),
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        surfaceTintColor: Colors.transparent,
        leading: const BackButton(),
      ),
      body: FutureBuilder<MomentChartJourney?>(
        future: _journey,
        builder: (context, snapshot) {
          final journey = snapshot.data;
          // A reload keeps the journey shown until the new one arrives.
          final loading =
              _journey != null &&
              snapshot.connectionState != ConnectionState.done &&
              journey == null;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              _Hero(story: story, palette: palette, kind: kind),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  story.headline,
                  key: ValueKey<String>('moment-story-headline-${story.id}'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              ),
              if (widget.versionBadge case final version?) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Semantics(
                    label: 'Version: $version',
                    excludeSemantics: true,
                    child: ChartVersionBadge(
                      key: const ValueKey<String>('moment-story-version'),
                      label: version,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _PublisherRow(story: story, now: widget.now, palette: palette),
              // App Update 1.5 Expression (B7): the exact dateline.
              const SizedBox(height: 8),
              Text(
                _dateline(story.occurredAt),
                key: ValueKey<String>('moment-story-dateline-${story.id}'),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.textSecondary,
                  letterSpacing: 0.3,
                ),
              ),
              if (body != null) ...[
                const SizedBox(height: 14),
                Text(
                  body,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              _StatTiles(story: story, journey: journey, palette: palette),
              if (_journey != null ||
                  (widget.journey != null && _unavailableReason != null)) ...[
                const SizedBox(height: 16),
                _JourneyCard(
                  story: story,
                  journey: journey,
                  loading: loading,
                  palette: palette,
                  now: widget.now,
                  unavailableReason: _unavailableReason,
                ),
                if (journey != null) ...[
                  const SizedBox(height: 16),
                  _FactsCard(story: story, journey: journey),
                ],
              ],
              if (story.updates.length > 1) ...[
                const SizedBox(height: 20),
                _Updates(story: story, now: widget.now),
              ],
              if (widget.related.isNotEmpty) ...[
                const SizedBox(height: 22),
                Semantics(
                  header: true,
                  child: Text(
                    'Related',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _RelatedRow(links: widget.related, palette: palette),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.story, required this.palette, required this.kind});

  final MomentStory story;
  final MomentEditorialPalette palette;
  final MomentKind kind;

  /// The pill over a faded hero needs gradients; High contrast, Low effects
  /// and Decoration off keep it below the pictures, on the page.
  bool get overlay => palette.gradients && !palette.highContrast;

  @override
  Widget build(BuildContext context) {
    final visual = story.visual;
    var first = visual.left;
    var second = visual.right;
    if (second != null &&
        second.kind == MomentImageKind.portrait &&
        first.kind == MomentImageKind.cover) {
      (first, second) = (second, first);
    }
    final images = [first, ?second].where((i) => i.hasImage).toList();
    final shown = images.isEmpty ? [visual.left] : images;
    final width = MediaQuery.sizeOf(context).width;
    final height = math.min(280.0, width * 0.70);
    final background = SonusTheme.of(context).colors.background;
    final artwork = SizedBox(
      key: ValueKey<String>('moment-story-artwork-${story.id}'),
      height: height,
      child: Row(
        // The pictures fill the hero's height (cover-cropped), so the fade
        // and the kind pill sit on them, not in empty space below.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              flex: shown.length == 2 && i == 0 ? 11 : 10,
              child: MomentArtwork(image: shown[i], radius: 18),
            ),
          ],
        ],
      ),
    );
    if (!overlay) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          artwork,
          const SizedBox(height: 14),
          _KindPill(kind: kind, palette: palette),
        ],
      );
    }
    // The pictures fade into the page and carry the kind pill, so the
    // artwork, badge and headline read as one composition (approved
    // hybrid). The fade covers only the lower edge of the pictures.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: -24,
          left: -16,
          right: -16,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.2),
                radius: 0.9,
                colors: [
                  palette.purple.withValues(alpha: 0.22),
                  palette.pink.withValues(alpha: 0.06),
                  background.withValues(alpha: 0),
                ],
                stops: const [0, 0.55, 1],
              ),
            ),
          ),
        ),
        artwork,
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: height * 0.42,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(18),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    background.withValues(alpha: 0),
                    background.withValues(alpha: 0.92),
                  ],
                ),
              ),
            ),
          ),
        ),
        PositionedDirectional(
          start: 12,
          bottom: 12,
          child: _KindPill(kind: kind, palette: palette, solid: true),
        ),
      ],
    );
  }
}

class _KindPill extends StatelessWidget {
  const _KindPill({
    required this.kind,
    required this.palette,
    this.solid = false,
  });

  final MomentKind kind;
  final MomentEditorialPalette palette;

  /// Over the hero: an ink backing keeps the label readable on any artwork.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final color = palette.kindColor(kind);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: palette.highContrast ? palette.outline : color,
          width: 1.5,
        ),
        color: palette.highContrast
            ? null
            : solid
            ? Color.alphaBlend(color.withValues(alpha: 0.16), palette.ink)
            : color.withValues(alpha: 0.12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(kind.icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              kind.label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PublisherRow extends StatelessWidget {
  const _PublisherRow({
    required this.story,
    required this.now,
    required this.palette,
  });

  final MomentStory story;
  final DateTime now;
  final MomentEditorialPalette palette;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          MomentPublisherMark(
            publisher: story.publisher,
            palette: palette,
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  story.publisher.label,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  momentAgeSpoken(story.occurredAt, now),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Current rank, movement and a third recorded fact (days at #1, or the
/// peak). A tile with nothing recorded is left out.
class _StatTiles extends StatelessWidget {
  const _StatTiles({
    required this.story,
    required this.journey,
    required this.palette,
  });

  final MomentStory story;
  final MomentChartJourney? journey;
  final MomentEditorialPalette palette;

  @override
  Widget build(BuildContext context) {
    final first = story.item.events.first;
    final rank = story.rank;
    final tiles = <Widget>[];
    if (rank != null) {
      tiles.add(_Tile(value: '#$rank', label: 'Current Rank'));
    }
    final climb = story.climb;
    final previous = first.previousRank;
    final current = first.currentRank;
    if (climb != null && climb > 0) {
      tiles.add(
        _Tile(
          value: '$climb',
          label: 'Movement',
          icon: Icons.arrow_upward_rounded,
          color: palette.up,
          spoken: 'Up $climb',
        ),
      );
    } else if (previous != null && current != null && current > previous) {
      tiles.add(
        _Tile(
          value: '${current - previous}',
          label: 'Movement',
          icon: Icons.arrow_downward_rounded,
          color: palette.down,
          spoken: 'Down ${current - previous}',
        ),
      );
    }
    final hold =
        story.family == MomentFamily.songNumberOneHold ||
        story.family == MomentFamily.releaseNumberOneHold;
    final daysAtOne = hold
        ? first.milestoneValue
        : journey?.totals.numberOneDays;
    if (daysAtOne != null && daysAtOne > 0) {
      tiles.add(
        _Tile(
          value: '$daysAtOne',
          label: hold ? 'Days at #1 in a row' : 'Days at #1',
          icon: Icons.workspace_premium_rounded,
          color: palette.gold,
        ),
      );
    } else if (journey?.peakRank != null) {
      tiles.add(_Tile(value: '#${journey!.peakRank}', label: 'Peak'));
    }
    if (tiles.isEmpty) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(1);
    if (scale >= 1.3) {
      return Column(
        key: ValueKey<String>('moment-story-stats-${story.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final tile in tiles) ...[tile, const SizedBox(height: 8)],
        ],
      );
    }
    return IntrinsicHeight(
      key: ValueKey<String>('moment-story-stats-${story.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.value,
    required this.label,
    this.icon,
    this.color,
    this.spoken,
  });

  final String value;
  final String label;
  final IconData? icon;
  final Color? color;
  final String? spoken;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final palette = MomentEditorialPalette.of(colors, tokens.decoration);
    return Semantics(
      label: '$label: ${spoken ?? value}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        decoration: palette.panelDecoration(
          BorderRadius.circular(16),
          lift: 0.12,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: color ?? colors.textPrimary, size: 26),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    value,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: color ?? colors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The verified chart journey: the rank at the close of each of the last
/// completed days. A day off the chart is a gap, never a guessed point.
class _JourneyCard extends StatelessWidget {
  const _JourneyCard({
    required this.story,
    required this.journey,
    required this.loading,
    required this.palette,
    required this.now,
    this.unavailableReason,
  });

  final MomentStory story;
  final MomentChartJourney? journey;
  final bool loading;
  final MomentEditorialPalette palette;
  final DateTime now;

  /// Set when no journey on this story's own chart can be reconstructed.
  final String? unavailableReason;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final journey = this.journey;
    final days = journey?.recent(MomentStoryPage.journeyDays) ?? const [];
    final chartName = ChartZoneNames.chartOf(
      story.item.chartType,
      allTime: true,
    );

    Widget content;
    var ready = false;
    final reason = unavailableReason;
    if (reason != null) {
      content = Padding(
        key: ValueKey<String>('moment-story-journey-unavailable-${story.id}'),
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          reason,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    } else if (loading) {
      content = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (journey == null ||
        (!journey.hasJourney && journey.currentRank == null) ||
        (!days.any((day) => day.rank != null) && journey.currentRank == null)) {
      // Not two ranked completed days, or none in the days shown, and not
      // charting now: nothing to draw (never an empty chart).
      content = Padding(
        key: ValueKey<String>('moment-story-journey-unavailable-${story.id}'),
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'The chart journey appears once this has finished two chart days '
          'on the $chartName.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    } else {
      ready = true;
      content = _JourneyViews(
        story: story,
        journey: journey,
        days: days,
        chartName: chartName,
        palette: palette,
        now: now,
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: palette.panelDecoration(BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Chart Journey',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (reason == null && !ready) ...[
            const SizedBox(height: 4),
            Text(
              _dailyExplanation(chartName),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
          SizedBox(height: ready ? 4 : 10),
          content,
        ],
      ),
    );
  }
}

String _dailyExplanation(String chartName) =>
    'Rank at the close of each completed day on the $chartName. '
    "LIVE is today's position so far: provisional, and never added to the "
    'finalized history.';

enum _JourneyView { daily, intraday }

/// Daily History and Intraday Movement (EXPR-1.5-ACCEPTANCE items 24-26),
/// with gold rings on notable climbs. Pink is finalized history, cyan is
/// live and provisional, gold marks a climb of at least the chosen number
/// of positions (5, 10 or 15). Every point is a real close or a position
/// observed on one of its own plays; an empty view says so.
class _JourneyViews extends StatefulWidget {
  const _JourneyViews({
    required this.story,
    required this.journey,
    required this.days,
    required this.chartName,
    required this.palette,
    required this.now,
  });

  final MomentStory story;
  final MomentChartJourney journey;
  final List<ChartDayStanding> days;
  final String chartName;
  final MomentEditorialPalette palette;
  final DateTime now;

  /// The most intraday moves drawn; earlier ones are counted, not drawn.
  static const int intradayShown = 7;

  @override
  State<_JourneyViews> createState() => _JourneyViewsState();
}

class _JourneyViewsState extends State<_JourneyViews> {
  _JourneyView _view = _JourneyView.daily;

  /// Used when no shared threshold is provided (tests, previews).
  int _localThreshold = ChartJourneyJumpThreshold.defaultValue;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final shared = context.watch<ChartJourneyJumpThreshold?>();
    final threshold = shared?.value ?? _localThreshold;
    final journey = widget.journey;
    final days = widget.days;
    final palette = widget.palette;
    final id = widget.story.id;
    final series = MomentJourneyColors.of(palette);
    final gold = series.climb;

    final Widget body;
    final String explanation;
    switch (_view) {
      case _JourneyView.daily:
        explanation = _dailyExplanation(widget.chartName);
        final live = journey.currentRank;
        final ranks = [for (final day in days) day.rank];
        final climbs = <int, int>{};
        for (var i = 1; i < ranks.length; i++) {
          final a = ranks[i - 1];
          final b = ranks[i];
          if (a != null && b != null && a - b >= threshold) climbs[i] = a - b;
        }
        final last = ranks.isEmpty ? null : ranks.last;
        if (live != null && last != null && last - live >= threshold) {
          climbs[ranks.length] = last - live;
        }
        body = Semantics(
          label: [
            for (final (i, day) in days.indexed)
              '${_date(day.dayStartLocal)}: '
                  '${day.rank == null ? 'off the chart' : '#${day.rank}'}'
                  '${_climbWords(climbs[i])}',
            live == null
                ? 'Live now: not on the chart'
                : 'Live now, provisional: #$live'
                      '${_climbWords(climbs[ranks.length])}',
          ].join(', '),
          excludeSemantics: true,
          child: _JourneyChart(
            key: ValueKey<String>('moment-story-journey-$id'),
            days: days,
            liveRank: live,
            palette: palette,
            textColor: colors.textPrimary,
            labelColor: colors.textSecondary,
            gridColor: colors.divider,
            climbs: climbs.keys.toSet(),
            series: series,
          ),
        );
      case _JourneyView.intraday:
        explanation =
            'Each position it took today on the ${widget.chartName}, '
            'observed when it was played: live and provisional until the '
            'day closes. A fall, when others pass it, is not an observation.';
        final today = journey.intraday(widget.now);
        if (today.isEmpty) {
          body = Padding(
            key: ValueKey<String>('moment-journey-intraday-empty-$id'),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No position changes observed today. A move appears here the '
              'moment one of its plays changes its position.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          );
        } else {
          final shown = today.length <= _JourneyViews.intradayShown
              ? today
              : today.sublist(today.length - _JourneyViews.intradayShown);
          final climbs = {
            for (final (i, o) in shown.indexed)
              if ((o.gain ?? 0) >= threshold) i,
          };
          final localizations = MaterialLocalizations.of(context);
          String time(DateTime at) => localizations.formatTimeOfDay(
            TimeOfDay.fromDateTime(at.toLocal()),
          );
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                label: [
                  for (final o in shown)
                    '${time(o.at)}: #${o.rank}'
                        '${o.previousRank == null ? ', entered the chart' : ''}'
                        '${_climbWords((o.gain ?? 0) >= threshold ? o.gain : null)}',
                ].join(', '),
                excludeSemantics: true,
                child: _IntradayChart(
                  key: ValueKey<String>('moment-journey-intraday-$id'),
                  observations: shown,
                  climbs: climbs,
                  palette: palette,
                  series: series,
                  textColor: colors.textPrimary,
                  labelColor: colors.textSecondary,
                  gridColor: colors.divider,
                  time: time,
                ),
              ),
              if (today.length > shown.length) ...[
                const SizedBox(height: 6),
                Text(
                  'The last ${shown.length} of ${today.length} moves today.',
                  key: ValueKey<String>('moment-journey-intraday-count-$id'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ],
          );
        }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          explanation,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        // The view switch and the climb filter share a row when they fit;
        // at large text the filter moves under the switch.
        OverflowBar(
          spacing: 8,
          overflowSpacing: 8,
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.start,
          children: [
            SegmentedButton<_JourneyView>(
              key: ValueKey<String>('moment-journey-views-$id'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: _JourneyView.daily, label: Text('Daily')),
                ButtonSegment(
                  value: _JourneyView.intraday,
                  label: Text('Intraday'),
                ),
              ],
              selected: {_view},
              onSelectionChanged: (selection) =>
                  setState(() => _view = selection.first),
            ),
            _ClimbFilter(
              key: ValueKey<String>('moment-journey-threshold-$id'),
              threshold: threshold,
              ring: gold,
              onChosen: (choice) {
                if (shared != null) {
                  shared.choose(choice);
                } else {
                  setState(() => _localThreshold = choice);
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        body,
      ],
    );
  }
}

/// The climb filter (EXPR-1.5-ACCEPTANCE-CLOSURE item 10): one small
/// button with the gold ring and the current threshold ("Climbs 10+"),
/// opening a menu of the three choices. A 48 dp target, reachable by
/// keyboard (Enter or Space opens it, the arrow keys move through it) and
/// announced as "Mark climbs of 10 or more positions"; the choices are
/// radio items.
class _ClimbFilter extends StatefulWidget {
  const _ClimbFilter({
    super.key,
    required this.threshold,
    required this.ring,
    required this.onChosen,
  });

  final int threshold;
  final Color ring;
  final ValueChanged<int> onChosen;

  @override
  State<_ClimbFilter> createState() => _ClimbFilterState();
}

class _ClimbFilterState extends State<_ClimbFilter> {
  final MenuController _menu = MenuController();
  final FocusNode _button = FocusNode(debugLabel: 'climb filter');

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  void _toggle() => _menu.isOpen ? _menu.close() : _menu.open();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final threshold = widget.threshold;
    return MenuAnchor(
      controller: _menu,
      childFocusNode: _button,
      onOpen: () => setState(() {}),
      onClose: () => setState(() {}),
      menuChildren: [
        for (final choice in ChartJourneyJumpThreshold.choices)
          KeyedSubtree(
            key: ValueKey<String>('moment-journey-threshold-$choice'),
            child: RadioMenuButton<int>(
              value: choice,
              groupValue: threshold,
              style: MenuItemButton.styleFrom(minimumSize: const Size(0, 48)),
              onChanged: (value) {
                if (value != null) widget.onChosen(value);
              },
              child: Text('$choice+ positions'),
            ),
          ),
      ],
      child: Semantics(
        container: true,
        button: true,
        expanded: _menu.isOpen,
        label: 'Mark climbs of $threshold or more positions',
        onTap: _toggle,
        excludeSemantics: true,
        child: OutlinedButton(
          focusNode: _button,
          onPressed: _toggle,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            foregroundColor: colors.textPrimary,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: widget.ring, width: 2),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Climbs $threshold+',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(Icons.arrow_drop_down_rounded, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

String _climbWords(int? gain) => gain == null
    ? ''
    : ', climbed $gain ${gain == 1 ? 'position' : 'positions'}';

/// One column's labels under a journey chart: the rank, then the date,
/// time or LIVE, always at the full text size (never shrunk to fit).
@immutable
class _ColumnLabel {
  const _ColumnLabel(
    this.rank,
    this.caption,
    this.rankStyle,
    this.captionStyle, {
    this.climbed = false,
  });

  final String rank;
  final String caption;
  final TextStyle? rankStyle;
  final TextStyle? captionStyle;

  /// Whether this column's point wears a climb ring.
  final bool climbed;
}

enum _LabelLayout { columns, wrappedColumns, table }

/// A journey chart and its labels (EXPR-1.5-ACCEPTANCE-CLOSURE item 10),
/// always at the full text size:
/// - under each point, its rank and date (or time) when they fit the
///   column whole;
/// - the same with the date over two lines ("Oct" / "30") when only that
///   fits;
/// - otherwise (large text) the chart keeps the full width and the values
///   follow it as a small table, oldest first, two to a row where they fit:
///   "Oct 30  #41", a gold ring beside a ringed climb, LIVE last.
/// The points and ranks are the same in every layout.
class _JourneyStrip extends StatelessWidget {
  const _JourneyStrip({
    required this.chart,
    required this.labels,
    required this.ring,
    this.liveKey,
  });

  /// Draws the columns evenly across the width.
  final Widget chart;
  final List<_ColumnLabel> labels;

  /// The climb ring's colour, for the table.
  final Color ring;

  /// Set on the last label (the daily view's LIVE).
  final Key? liveKey;

  static const double chartHeight = 96;
  static const double columnPadding = 4;
  static const double cellGap = 24;
  static const double ringSize = 12;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    double measure(String text, TextStyle? style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: base.merge(style)),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    var whole = 0.0;
    var words = 0.0;
    var cell = 0.0;
    var captions = 0.0;
    for (final label in labels) {
      final rank = measure(label.rank, label.rankStyle);
      final caption = measure(label.caption, label.captionStyle);
      whole = math.max(whole, math.max(rank, caption));
      words = math.max(words, rank);
      for (final word in label.caption.split(' ')) {
        words = math.max(words, measure(word, label.captionStyle));
      }
      captions = math.max(captions, caption);
      cell = math.max(cell, rank);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        final column = available / math.max(labels.length, 1);
        final layout = whole.ceil() + columnPadding <= column
            ? _LabelLayout.columns
            : words.ceil() + columnPadding <= column
            ? _LabelLayout.wrappedColumns
            : _LabelLayout.table;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: chartHeight, child: chart),
            const SizedBox(height: 6),
            if (layout == _LabelLayout.table)
              _table(available, captions.ceilToDouble(), cell.ceilToDouble())
            else
              _columns(wrapped: layout == _LabelLayout.wrappedColumns),
          ],
        );
      },
    );
  }

  Widget _columns({required bool wrapped}) => Row(
    key: const ValueKey<String>('moment-journey-labels-columns'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (i, label) in labels.indexed)
        Expanded(
          key: i == labels.length - 1 ? liveKey : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: columnPadding / 2),
            child: Column(
              children: [
                Text(
                  label.rank,
                  textAlign: TextAlign.center,
                  style: label.rankStyle,
                ),
                Text(
                  wrapped ? label.caption.replaceAll(' ', '\n') : label.caption,
                  textAlign: TextAlign.center,
                  style: label.captionStyle,
                ),
              ],
            ),
          ),
        ),
    ],
  );

  /// [captions]: the widest date, so the ranks line up; [ranks]: the
  /// widest rank.
  Widget _table(double available, double captions, double ranks) {
    final cell = captions + 8 + ringSize + 4 + ranks;
    final perRow = cell * 2 + cellGap <= available ? 2 : 1;
    final width = perRow == 2 ? (available - cellGap) / 2 : available;
    return Wrap(
      key: const ValueKey<String>('moment-journey-labels-table'),
      spacing: cellGap,
      runSpacing: 4,
      children: [
        for (final (i, label) in labels.indexed)
          SizedBox(
            key: i == labels.length - 1 ? liveKey : null,
            width: width,
            // The date and its rank sit together, the ranks lined up; the
            // space between pairs is wider than within one. Should a pair
            // not fit, the rank moves under its date.
            child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: captions),
                  child: Text(label.caption, style: label.captionStyle),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: ringSize,
                      child: label.climbed
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: ring, width: 2),
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 4),
                    Text(label.rank, style: label.rankStyle),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Today's observed positions, oldest first, in cyan (live and
/// provisional), with gold rings on notable climbs.
class _IntradayChart extends StatelessWidget {
  const _IntradayChart({
    super.key,
    required this.observations,
    required this.climbs,
    required this.palette,
    required this.series,
    required this.textColor,
    required this.labelColor,
    required this.gridColor,
    required this.time,
  });

  final List<ChartRankObservation> observations;
  final Set<int> climbs;
  final MomentEditorialPalette palette;
  final MomentJourneyColors series;
  final Color textColor;
  final Color labelColor;
  final Color gridColor;
  final String Function(DateTime) time;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rankStyle = theme.textTheme.labelLarge?.copyWith(
      color: series.liveText,
      fontWeight: FontWeight.w800,
    );
    final timeStyle = theme.textTheme.labelSmall?.copyWith(color: labelColor);
    return _JourneyStrip(
      chart: CustomPaint(
        key: const ValueKey<String>('moment-journey-intraday-paint'),
        size: Size.infinite,
        painter: _JourneyPainter(
          ranks: [for (final o in observations) o.rank],
          liveRank: null,
          liveColumn: false,
          line: series.live,
          point: series.live,
          live: series.live,
          grid: gridColor,
          glow: palette.glow,
          pulse: 0,
          climbs: climbs,
          gold: series.climb,
        ),
      ),
      ring: series.climb,
      labels: [
        for (final (i, o) in observations.indexed)
          _ColumnLabel(
            '#${o.rank}',
            time(o.at),
            rankStyle,
            timeStyle,
            climbed: climbs.contains(i),
          ),
      ],
    );
  }
}

/// The completed days, then today's provisional live position (App Update
/// 1.3, REF-1.3-02). The live position is read from the same replay as the
/// days and is never stored: it changes no peak, streak or Moment.
class _JourneyChart extends StatefulWidget {
  const _JourneyChart({
    super.key,
    required this.days,
    required this.liveRank,
    required this.palette,
    required this.textColor,
    required this.labelColor,
    required this.gridColor,
    required this.series,
    this.climbs = const {},
  });

  final List<ChartDayStanding> days;

  /// Columns (days, then the live column) that climbed at least the
  /// chosen threshold: ringed in gold.
  final Set<int> climbs;

  /// Pink history, cyan LIVE, gold climbs.
  final MomentJourneyColors series;

  /// The rank now; null when it is not on the chart now.
  final int? liveRank;
  final MomentEditorialPalette palette;
  final Color textColor;
  final Color labelColor;
  final Color gridColor;

  /// How long one pulse of the live marker takes, and how many it gives:
  /// a subtle pulse when the story opens, then a still marker.
  static const Duration pulse = Duration(milliseconds: 1400);
  static const int pulses = 3;

  @override
  State<_JourneyChart> createState() => _JourneyChartState();
}

class _JourneyChartState extends State<_JourneyChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: _JourneyChart.pulse,
  );
  bool? _reduced;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced =
        SonusTheme.of(context).motion.reduced ||
        MediaQuery.disableAnimationsOf(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    if (reduced || widget.liveRank == null) {
      _still();
    } else {
      _startPulse();
    }
  }

  @override
  void didUpdateWidget(_JourneyChart old) {
    super.didUpdateWidget(old);
    if (old.liveRank == widget.liveRank || _reduced != false) return;
    if (widget.liveRank == null) {
      _still();
    } else {
      _startPulse();
    }
  }

  void _still() {
    _pulse.stop();
    _pulse.value = 0;
  }

  void _startPulse() {
    _pulse.value = 0;
    _pulse.repeat(count: _JourneyChart.pulses).whenComplete(() {
      if (mounted) _pulse.value = 0;
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = widget.palette;
    final textColor = widget.textColor;
    final rankStyle = theme.textTheme.labelLarge?.copyWith(
      color: textColor,
      fontWeight: FontWeight.w800,
    );
    final dateStyle = theme.textTheme.labelSmall?.copyWith(
      color: widget.labelColor,
    );
    final series = widget.series;
    final live = widget.liveRank;
    return Column(
      children: [
        _JourneyStrip(
          liveKey: const ValueKey<String>('moment-journey-live'),
          chart: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) => CustomPaint(
              key: const ValueKey<String>('moment-journey-paint'),
              size: Size.infinite,
              painter: _JourneyPainter(
                ranks: [for (final day in widget.days) day.rank],
                liveRank: live,
                line: series.history,
                point: series.historyPoint,
                live: series.live,
                grid: widget.gridColor,
                glow: palette.glow,
                pulse: _pulse.value,
                climbs: widget.climbs,
                gold: series.climb,
              ),
            ),
          ),
          ring: series.climb,
          labels: [
            for (final (i, day) in widget.days.indexed)
              _ColumnLabel(
                day.rank == null ? '—' : '#${day.rank}',
                _date(day.dayStartLocal),
                rankStyle,
                dateStyle,
                climbed: widget.climbs.contains(i),
              ),
            _ColumnLabel(
              live == null ? '—' : '#$live',
              'LIVE',
              rankStyle?.copyWith(color: series.liveText),
              dateStyle?.copyWith(
                color: series.liveText,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
              climbed: widget.climbs.contains(widget.days.length),
            ),
          ],
        ),
        if (live == null) ...[
          const SizedBox(height: 8),
          Text(
            'Not on the all-time chart right now.',
            key: const ValueKey<String>('moment-journey-live-unranked'),
            style: theme.textTheme.bodySmall?.copyWith(color: series.liveText),
          ),
        ],
      ],
    );
  }
}

/// Draws the finalized days in pink (a gap stays a gap) and the live
/// position in the last column: a cyan dashed segment from the last
/// completed day, then a cyan circle.
class _JourneyPainter extends CustomPainter {
  _JourneyPainter({
    required this.ranks,
    required this.liveRank,
    required this.line,
    required this.point,
    required this.live,
    required this.grid,
    required this.glow,
    required this.pulse,
    this.liveColumn = true,
    this.climbs = const {},
    this.gold = const Color(0xFFFFC94D),
  });

  /// Whether the last column is kept for the live position (the daily
  /// view); the intraday view draws its observations only.
  final bool liveColumn;

  /// Columns ringed in gold: notable climbs (EXPR-1.5-ACCEPTANCE item 24).
  final Set<int> climbs;
  final Color gold;

  /// The completed days' ranks; null is a day off the chart.
  final List<int?> ranks;

  /// The live position, drawn in the last column; null when off the chart.
  final int? liveRank;
  final Color line;
  final Color point;
  final Color live;
  final Color grid;
  final bool glow;

  /// 0 when still; 0-1 through a pulse.
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final known = [...ranks.whereType<int>(), ?liveRank];
    final columns = ranks.length + (liveColumn ? 1 : 0);
    final step = size.width / math.max(columns, 1);
    final ring = Paint()
      ..color = gold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      gridPaint,
    );
    if (known.isEmpty) return;

    final best = known.reduce(math.min);
    final worst = known.reduce(math.max);
    const pad = 10.0;
    double y(int rank) => worst == best
        ? size.height / 2
        : pad + (rank - best) / (worst - best) * (size.height - pad * 2);
    Offset at(int index, int rank) => Offset(step * (index + 0.5), y(rank));

    final paint = Paint()
      ..color = line
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    // Only consecutive known days are joined: a gap stays a gap.
    for (var i = 1; i < ranks.length; i++) {
      final a = ranks[i - 1];
      final b = ranks[i];
      if (a == null || b == null) continue;
      canvas.drawLine(at(i - 1, a), at(i, b), paint);
    }
    final dot = Paint()..color = point;
    final halo = Paint()..color = point.withValues(alpha: 0.25);
    for (var i = 0; i < ranks.length; i++) {
      final rank = ranks[i];
      if (rank == null) continue;
      if (glow) canvas.drawCircle(at(i, rank), 9, halo);
      canvas.drawCircle(at(i, rank), 5, dot);
      if (climbs.contains(i)) canvas.drawCircle(at(i, rank), 10, ring);
    }

    final now = liveRank;
    if (now == null) return;
    final liveAt = at(ranks.length, now);
    final last = ranks.isEmpty ? null : ranks.last;
    if (last != null) {
      _dashed(
        canvas,
        at(ranks.length - 1, last),
        liveAt,
        Paint()
          ..color = live
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
    }
    if (pulse > 0) {
      canvas.drawCircle(
        liveAt,
        6 + 8 * pulse,
        Paint()
          ..color = live.withValues(alpha: 0.45 * (1 - pulse))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    } else if (glow) {
      canvas.drawCircle(
        liveAt,
        10,
        Paint()..color = live.withValues(alpha: 0.25),
      );
    }
    canvas.drawCircle(liveAt, 6, Paint()..color = live);
    if (climbs.contains(ranks.length)) canvas.drawCircle(liveAt, 11, ring);
  }

  static void _dashed(Canvas canvas, Offset from, Offset to, Paint paint) {
    const dash = 5.0;
    const gap = 4.0;
    final length = (to - from).distance;
    if (length == 0) return;
    final direction = (to - from) / length;
    for (var start = 0.0; start < length; start += dash + gap) {
      final end = math.min(start + dash, length);
      canvas.drawLine(from + direction * start, from + direction * end, paint);
    }
  }

  @override
  bool shouldRepaint(_JourneyPainter old) =>
      !_sameRanks(old.ranks, ranks) ||
      old.liveRank != liveRank ||
      old.line != line ||
      old.point != point ||
      old.live != live ||
      old.grid != grid ||
      old.glow != glow ||
      old.pulse != pulse ||
      old.liveColumn != liveColumn ||
      old.gold != gold ||
      !setEquals(old.climbs, climbs);

  static bool _sameRanks(List<int?> a, List<int?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _FactsCard extends StatelessWidget {
  const _FactsCard({required this.story, required this.journey});

  final MomentStory story;
  final MomentChartJourney journey;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final songs = story.item.chartType == ChartType.songs;
    final totals = journey.totals;
    final rows = <(IconData, String, String)>[
      (
        Icons.leaderboard_rounded,
        'Chart',
        ChartZoneNames.chartOf(story.item.chartType, allTime: true),
      ),
      if (journey.peakRank != null)
        (Icons.north_rounded, 'Peak', '#${journey.peakRank}'),
      if (journey.firstChartedAt != null)
        (
          Icons.event_rounded,
          'First Entry',
          _longDate(journey.firstChartedAt!.toLocal()),
        ),
      (Icons.bar_chart_rounded, 'Total Days on Chart', '${totals.chartDays}'),
      if (songs && totals.hot100Days > 0)
        (
          Icons.local_fire_department_rounded,
          'Days in the Sonus 100',
          '${totals.hot100Days}',
        ),
      if (totals.numberOneDays > 0)
        (
          Icons.workspace_premium_rounded,
          'Days at #1',
          '${totals.numberOneDays}',
        ),
      if (totals.longestNumberOneRun > 1)
        (
          Icons.timeline_rounded,
          'Longest run at #1',
          '${totals.longestNumberOneRun} days',
        ),
    ];
    final theme = Theme.of(context);
    return Container(
      key: ValueKey<String>('moment-story-facts-${story.id}'),
      decoration: MomentEditorialPalette.of(
        colors,
        tokens.decoration,
      ).panelDecoration(BorderRadius.circular(18), lift: 0.06),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.divider),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(rows[i].$1, size: 20, color: colors.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        rows[i].$2,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      rows[i].$3,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Days count completed chart days (local midnight), from '
              '${journey.days.isEmpty ? 'its first day' : _longDate(journey.days.first.dayStartLocal)}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Updates extends StatelessWidget {
  const _Updates({required this.story, required this.now});

  final MomentStory story;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final updates = story.updates.reversed.toList();
    return Column(
      key: ValueKey<String>('moment-story-updates-${story.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Story updates',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final update in updates)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 44,
                  child: Text(
                    momentAge(update.occurredAt, now),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    update.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RelatedRow extends StatelessWidget {
  const _RelatedRow({required this.links, required this.palette});

  final List<MomentRelatedLink> links;
  final MomentEditorialPalette palette;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    Widget card(MomentRelatedLink link) {
      final artist = link.kind == 'Artist';
      return Semantics(
        button: true,
        label: 'Open ${link.kind.toLowerCase()}, ${link.title}',
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: Ink(
            decoration: palette.panelDecoration(
              BorderRadius.circular(18),
              lift: artist ? 0.22 : 0.08,
            ),
            child: InkWell(
              key: ValueKey<String>(
                link.id == null
                    ? 'moment-story-related-${link.kind}'
                    : 'moment-story-related-${link.kind}-${link.id}',
              ),
              borderRadius: BorderRadius.circular(18),
              onTap: link.onOpen,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox.square(
                      dimension: links.length > 2 ? 72 : 88,
                      child: MomentArtwork(
                        image: link.image,
                        radius: artist ? 44 : 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      link.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      link.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final scale = MediaQuery.textScalerOf(context).scale(1);
    if (scale >= 1.3 || links.length > 3) {
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final link in links)
            SizedBox(
              width: scale >= 1.3 ? double.infinity : 160,
              child: card(link),
            ),
        ],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < links.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: card(links[i])),
          ],
        ],
      ),
    );
  }
}

const _months = [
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

String _date(DateTime local) => '${_months[local.month - 1]} ${local.day}';

String _longDate(DateTime local) =>
    '${_months[local.month - 1]} ${local.day}, ${local.year}';

/// Opens [story] as its own page.
Future<void> openMomentStory(
  BuildContext context, {
  required MomentStory story,
  required DateTime now,
  MomentJourneyLoader? journey,
  List<MomentRelatedLink> related = const [],
  String? versionBadge,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MomentStoryPage(
        story: story,
        now: now,
        journey: journey,
        related: related,
        versionBadge: versionBadge,
      ),
    ),
  );
}

/// "Dec 6, 2026 at 14:05", local time: when the story happened.
String _dateline(DateTime occurredAt) {
  final local = occurredAt.toLocal();
  final time =
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
  return '${chartShortDate(occurredAt)} at $time';
}
