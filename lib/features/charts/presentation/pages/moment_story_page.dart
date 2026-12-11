import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../intelligence/presentation/pages/sonus_base_story_page.dart';
import '../../../intelligence/presentation/sonus_base_feed.dart';
import '../editorial/sonus_base_stories.dart';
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
    this.artist,
    this.context,
  });

  /// At most this many links show (owner direction 2026-12-10).
  static const int maxShown = 5;

  /// The links a story's Related section shows (owner direction
  /// 2026-12-10), in the order of their relevance: the release, then
  /// other songs, then the artist; each link once; never the story's own
  /// song (a song story's song by its id, or a link to it under its title,
  /// such as its own Single), at most [maxShown]. Empty when nothing is
  /// left: the section is then left out.
  static List<MomentRelatedLink> curate(
    Iterable<MomentRelatedLink> links, {
    required ChartType chartType,
    required String entityId,
    required String entityTitle,
  }) {
    final storySong = chartType == ChartType.songs;
    final ownTitle = _titleKey(entityTitle);
    bool isOwnSong(MomentRelatedLink link) {
      if (!storySong || link.kind == 'Artist') return false;
      if (link.kind == 'Song') {
        return link.id == entityId || _titleKey(link.title) == ownTitle;
      }
      // A Single of the song, under the song's own title, is the song.
      return link.kind == 'Single' && _titleKey(link.title) == ownTitle;
    }

    int priority(MomentRelatedLink link) => switch (link.kind) {
      'Song' => 1,
      'Artist' => 2,
      _ => 0,
    };

    final seen = <String>{};
    final kept = <(int, int, MomentRelatedLink)>[];
    var order = 0;
    for (final link in links) {
      if (isOwnSong(link)) continue;
      final identity = link.id ?? _titleKey(link.title);
      if (!seen.add('${link.kind}\u0000$identity')) continue;
      kept.add((priority(link), order++, link));
    }
    kept.sort((a, b) {
      final byPriority = a.$1.compareTo(b.$1);
      return byPriority != 0 ? byPriority : a.$2.compareTo(b.$2);
    });
    return [for (final (_, _, link) in kept.take(maxShown)) link];
  }

  /// The context line of a suggested song: "Also on [albumTitle]" for a
  /// song of the story's album, otherwise "More by this artist".
  static String songContext({required bool sameAlbum, String? albumTitle}) =>
      !sameAlbum
      ? 'More by this artist'
      : albumTitle == null || albumTitle.trim().isEmpty
      ? 'From the same album'
      : 'Also on ${albumTitle.trim()}';

  /// The context line of the release: "The album it's on" ("The EP it's
  /// on") on a song's story, the format ("Album", "EP") on the release's
  /// own.
  static String releaseContext(String label, {required bool songStory}) =>
      songStory
      ? "The ${label == label.toUpperCase() ? label : label.toLowerCase()} "
            "it's on"
      : label;

  /// A title as the curation compares it: case, spacing and a trailing
  /// " - Single" ignored.
  static String _titleKey(String title) => title
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'\s*[-–(]\s*single\)?$'), '');

  /// "Song", "Album", "EP" or "Artist".
  final String kind;

  /// The artist the row names under its title (null for an artist).
  final String? artist;

  /// A short line on why it is here, such as "Also on Housewife"; the
  /// [subtitle] stands in without it.
  final String? context;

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
    final related = MomentRelatedLink.curate(
      widget.related,
      chartType: story.item.chartType,
      entityId: story.item.entity.entityId,
      entityTitle: story.item.entity.title,
    );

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
              if (related.isNotEmpty) ...[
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
                _RelatedList(links: related, palette: palette),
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

/// The verified chart journey: every completed day's close since it first
/// charted, today's observed climbs and the live position, on one
/// scrollable timeline. A day off the chart is a gap, never a guessed point.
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
    final days = journey?.days ?? const <ChartDayStanding>[];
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
      content = _UnifiedJourney(
        story: story,
        journey: journey,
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
    'Rank at the close of each completed day on the $chartName, and the '
    "climbs observed today. LIVE is today's position so far: provisional, "
    'and never added to the finalized history.';

/// What one point on the unified Chart Journey is.
enum _PointKind {
  /// A completed day's close: finalized history, pink. Never provisional.
  close,

  /// A climb observed today on one of its own plays, at least the chosen
  /// threshold: yellow, with its time.
  jump,

  /// The position now: provisional, blue, at the live end.
  live,
}

/// One point of the unified Chart Journey (owner direction 2026-12-10):
/// every point is a real close, a real observation or the live rank;
/// nothing is interpolated or invented to smooth the line.
@immutable
class _JourneyPoint {
  const _JourneyPoint.close(this.at, this.rank)
    : kind = _PointKind.close,
      gain = null;
  const _JourneyPoint.jump(this.at, int this.rank, int this.gain)
    : kind = _PointKind.jump;
  const _JourneyPoint.live(this.at, this.rank)
    : kind = _PointKind.live,
      gain = null;

  final _PointKind kind;

  /// The day (close), the observed instant (jump) or now (live), local.
  final DateTime at;

  /// Null for a completed day off the chart, or LIVE when it is not on the
  /// chart now: a gap, never a point.
  final int? rank;

  /// Positions gained in an observed climb.
  final int? gain;
}

/// The unified Chart Journey (owner direction 2026-12-10, replacing the
/// separate Daily and Intraday views): one horizontally scrollable
/// timeline of the completed days' closes (pink circles), today's observed
/// climbs of at least the chosen threshold (yellow triangles, with their
/// times) and the live position (a blue ringed dot at the live end,
/// pulsing gently unless motion is reduced). It opens at the newest end;
/// earlier days scroll in from the left. Each marker kind has its own
/// shape, so none depends on colour or animation alone.
class _UnifiedJourney extends StatefulWidget {
  const _UnifiedJourney({
    required this.story,
    required this.journey,
    required this.chartName,
    required this.palette,
    required this.now,
  });

  final MomentStory story;
  final MomentChartJourney journey;
  final String chartName;
  final MomentEditorialPalette palette;
  final DateTime now;

  /// One pulse of the live marker.
  static const Duration pulse = Duration(milliseconds: 1600);

  /// The narrowest column; wider when its labels need it.
  static const double minColumn = 56;
  static const double chartHeight = 112;

  @override
  State<_UnifiedJourney> createState() => _UnifiedJourneyState();
}

class _UnifiedJourneyState extends State<_UnifiedJourney>
    with SingleTickerProviderStateMixin {
  /// Used when no shared threshold is provided (tests, previews).
  int _localThreshold = ChartJourneyJumpThreshold.defaultValue;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: _UnifiedJourney.pulse,
  );
  bool _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        SonusTheme.of(context).motion.reduced ||
        MediaQuery.disableAnimationsOf(context);
    _syncPulse();
  }

  @override
  void didUpdateWidget(_UnifiedJourney old) {
    super.didUpdateWidget(old);
    _syncPulse();
  }

  /// A continuous, subtle pulse while there is a live position and motion
  /// is allowed; otherwise a still marker (its ring still marks it).
  void _syncPulse() {
    final pulsing = !_reduced && widget.journey.currentRank != null;
    if (pulsing && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!pulsing && (_pulse.isAnimating || _pulse.value != 0)) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final shared = context.watch<ChartJourneyJumpThreshold?>();
    final threshold = shared?.value ?? _localThreshold;
    final journey = widget.journey;
    final id = widget.story.id;
    final series = MomentJourneyColors.of(widget.palette);
    final localizations = MaterialLocalizations.of(context);
    String time(DateTime at) =>
        localizations.formatTimeOfDay(TimeOfDay.fromDateTime(at.toLocal()));

    final live = journey.currentRank;
    final points = <_JourneyPoint>[
      for (final day in journey.days)
        _JourneyPoint.close(day.dayStartLocal, day.rank),
      for (final o in journey.intraday(widget.now))
        if ((o.gain ?? 0) >= threshold)
          _JourneyPoint.jump(o.at.toLocal(), o.rank, o.gain!),
      // LIVE always ends the timeline; off the chart it shows "—", no marker.
      _JourneyPoint.live(widget.now.toLocal(), live),
    ];

    final rankStyle = theme.textTheme.labelLarge?.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w800,
    );
    final captionStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.textSecondary,
    );
    final labels = [
      for (final point in points)
        switch (point.kind) {
          _PointKind.close => _ColumnLabel(
            point.rank == null ? '—' : '#${point.rank}',
            _date(point.at),
            rankStyle,
            captionStyle,
          ),
          _PointKind.jump => _ColumnLabel(
            '#${point.rank}',
            time(point.at),
            rankStyle?.copyWith(color: series.climb),
            captionStyle,
            gain: '+${point.gain}',
            gainStyle: captionStyle?.copyWith(
              color: series.climb,
              fontWeight: FontWeight.w800,
            ),
          ),
          _PointKind.live => _ColumnLabel(
            point.rank == null ? '—' : '#${point.rank}',
            'LIVE',
            rankStyle?.copyWith(color: series.liveText),
            captionStyle?.copyWith(
              color: series.liveText,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        },
    ];

    final semantics = [
      for (final point in points)
        switch (point.kind) {
          _PointKind.close =>
            '${_date(point.at)}: '
                '${point.rank == null ? 'off the chart' : '#${point.rank}'}',
          _PointKind.jump =>
            'Today ${time(point.at)}: #${point.rank}${_climbWords(point.gain)}',
          _PointKind.live =>
            point.rank == null
                ? 'Live now: not on the chart'
                : 'Live now, provisional: #${point.rank}',
        },
    ].join(', ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _dailyExplanation(widget.chartName),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        // The legend and the climb filter share a row when they fit; at
        // large text the filter moves under the legend.
        OverflowBar(
          spacing: 8,
          overflowSpacing: 8,
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.start,
          children: [
            Wrap(
              key: ValueKey<String>('moment-journey-legend-$id'),
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _LegendItem(
                  kind: _PointKind.close,
                  series: series,
                  label: 'Day close',
                ),
                _LegendItem(
                  kind: _PointKind.jump,
                  series: series,
                  label: 'Climb today',
                ),
                _LegendItem(
                  kind: _PointKind.live,
                  series: series,
                  label: 'Live',
                ),
              ],
            ),
            _ClimbFilter(
              key: ValueKey<String>('moment-journey-threshold-$id'),
              threshold: threshold,
              ring: series.climb,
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
        Semantics(
          label: semantics,
          excludeSemantics: true,
          child: _Timeline(
            key: ValueKey<String>('moment-story-journey-$id'),
            scrollKey: ValueKey<String>('moment-journey-timeline-$id'),
            points: points,
            labels: labels,
            series: series,
            grid: colors.divider,
            glow: widget.palette.glow,
            pulse: _pulse,
          ),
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

/// One legend entry: the marker's own shape and colour, and its name.
class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.kind,
    required this.series,
    required this.label,
  });

  final _PointKind kind;
  final MomentJourneyColors series;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 22,
          child: CustomPaint(
            painter: _MarkerPainter(kind: kind, series: series),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}

class _MarkerPainter extends CustomPainter {
  const _MarkerPainter({required this.kind, required this.series});

  final _PointKind kind;
  final MomentJourneyColors series;

  @override
  void paint(Canvas canvas, Size size) =>
      _drawMarker(canvas, size.center(Offset.zero), kind, series, pulse: 0);

  @override
  bool shouldRepaint(_MarkerPainter old) =>
      old.kind != kind || old.series != series;
}

/// Draws one marker: a pink circle (close), a yellow upward triangle
/// (observed climb) or a blue dot in a blue ring (live), whose pulse
/// [pulse] (0-1) widens a fading halo.
void _drawMarker(
  Canvas canvas,
  Offset at,
  _PointKind kind,
  MomentJourneyColors series, {
  required double pulse,
  bool glow = false,
}) {
  switch (kind) {
    case _PointKind.close:
      if (glow) {
        canvas.drawCircle(
          at,
          9,
          Paint()..color = series.historyPoint.withValues(alpha: 0.25),
        );
      }
      canvas.drawCircle(at, 5, Paint()..color = series.historyPoint);
    case _PointKind.jump:
      const r = 7.5;
      final path = Path()
        ..moveTo(at.dx, at.dy - r)
        ..lineTo(at.dx + r * 0.95, at.dy + r * 0.65)
        ..lineTo(at.dx - r * 0.95, at.dy + r * 0.65)
        ..close();
      canvas.drawPath(path, Paint()..color = series.climb);
    case _PointKind.live:
      if (pulse > 0) {
        canvas.drawCircle(
          at,
          9 + 9 * pulse,
          Paint()..color = series.live.withValues(alpha: 0.35 * (1 - pulse)),
        );
      }
      canvas.drawCircle(
        at,
        9,
        Paint()
          ..color = series.live
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.drawCircle(at, 5, Paint()..color = series.live);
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

/// One column's labels under the timeline: the rank, the date, time or
/// LIVE, and for a climb the positions gained; always at the full text
/// size (a column widens rather than shrinking its labels).
@immutable
class _ColumnLabel {
  const _ColumnLabel(
    this.rank,
    this.caption,
    this.rankStyle,
    this.captionStyle, {
    this.gain,
    this.gainStyle,
  });

  final String rank;
  final String caption;
  final TextStyle? rankStyle;
  final TextStyle? captionStyle;
  final String? gain;
  final TextStyle? gainStyle;
}

/// The scrollable timeline: one column per point, as wide as its labels
/// need (at least [_UnifiedJourney.minColumn]), filling the width when the
/// history is short and scrolling when it is long. It opens at the newest
/// end.
class _Timeline extends StatelessWidget {
  const _Timeline({
    super.key,
    required this.scrollKey,
    required this.points,
    required this.labels,
    required this.series,
    required this.grid,
    required this.glow,
    required this.pulse,
  });

  final Key scrollKey;
  final List<_JourneyPoint> points;
  final List<_ColumnLabel> labels;
  final MomentJourneyColors series;
  final Color grid;
  final bool glow;
  final Animation<double> pulse;

  static const double columnPadding = 12;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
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

    var widest = 0.0;
    for (final label in labels) {
      widest = math.max(widest, measure(label.rank, label.rankStyle));
      widest = math.max(widest, measure(label.caption, label.captionStyle));
      if (label.gain != null) {
        widest = math.max(widest, measure(label.gain!, label.gainStyle));
      }
    }
    final column = math.max(
      _UnifiedJourney.minColumn,
      widest.ceilToDouble() + columnPadding,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final total = math.max(constraints.maxWidth, column * points.length);
        final step = total / points.length;
        return SingleChildScrollView(
          key: scrollKey,
          scrollDirection: Axis.horizontal,
          // The newest end shows first; earlier days scroll in from the left.
          reverse: true,
          child: SizedBox(
            width: total,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: _UnifiedJourney.chartHeight,
                  child: AnimatedBuilder(
                    animation: pulse,
                    builder: (context, _) => CustomPaint(
                      key: const ValueKey<String>('moment-journey-paint'),
                      size: Size.infinite,
                      painter: _TimelinePainter(
                        points: points,
                        step: step,
                        series: series,
                        grid: grid,
                        glow: glow,
                        pulse: pulse.value,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  key: const ValueKey<String>('moment-journey-labels-columns'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, label) in labels.indexed)
                      SizedBox(
                        key: points[i].kind == _PointKind.live
                            ? const ValueKey<String>('moment-journey-live')
                            : points[i].kind == _PointKind.jump
                            ? ValueKey<String>('moment-journey-jump-$i')
                            : null,
                        width: step,
                        child: Column(
                          children: [
                            Text(
                              label.rank,
                              textAlign: TextAlign.center,
                              style: label.rankStyle,
                            ),
                            Text(
                              label.caption,
                              textAlign: TextAlign.center,
                              style: label.captionStyle,
                            ),
                            if (label.gain != null)
                              Text(
                                label.gain!,
                                textAlign: TextAlign.center,
                                style: label.gainStyle,
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Draws the timeline: pink lines between consecutive ranked closes (a day
/// off the chart stays a gap), a yellow line into each observed climb, a
/// blue dashed line into the live position, then the markers.
class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.points,
    required this.step,
    required this.series,
    required this.grid,
    required this.glow,
    required this.pulse,
  });

  final List<_JourneyPoint> points;
  final double step;
  final MomentJourneyColors series;
  final Color grid;
  final bool glow;

  /// 0 when still; 0-1 through a pulse.
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      Paint()
        ..color = grid
        ..strokeWidth = 1,
    );
    final known = [for (final p in points) ?p.rank];
    if (known.isEmpty) return;
    // A logarithmic rank scale: the top places keep their detail when a
    // long history reaches far down the chart. Only real points are placed.
    final best = math.log(known.reduce(math.min));
    final worst = math.log(known.reduce(math.max));
    const pad = 14.0;
    double y(int rank) => worst == best
        ? size.height / 2
        : pad +
              (math.log(rank) - best) /
                  (worst - best) *
                  (size.height - pad * 2);
    Offset at(int i) => Offset(step * (i + 0.5), y(points[i].rank!));

    Paint stroke(Color color) => Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final b = points[i];
      // Only two real, ranked points are ever joined: a gap stays a gap.
      if (a.rank == null || b.rank == null) continue;
      switch (b.kind) {
        case _PointKind.close:
          canvas.drawLine(at(i - 1), at(i), stroke(series.history));
        case _PointKind.jump:
          canvas.drawLine(at(i - 1), at(i), stroke(series.climb));
        case _PointKind.live:
          _dashed(canvas, at(i - 1), at(i), stroke(series.live));
      }
    }
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      if (point.rank == null) continue;
      _drawMarker(
        canvas,
        at(i),
        point.kind,
        series,
        pulse: point.kind == _PointKind.live ? pulse : 0,
        glow: glow,
      );
    }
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
  bool shouldRepaint(_TimelinePainter old) =>
      !identical(old.points, points) ||
      old.step != step ||
      old.series != series ||
      old.grid != grid ||
      old.glow != glow ||
      old.pulse != pulse;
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

/// The Related section (owner direction 2026-12-10): an editorial list,
/// not boxed cards. Each row a small picture (round for an artist), the
/// title, the artist and a short line on why it is here, with fine rules
/// between rows; the whole row opens it.
class _RelatedList extends StatelessWidget {
  const _RelatedList({required this.links, required this.palette});

  final List<MomentRelatedLink> links;
  final MomentEditorialPalette palette;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final rule = palette.outline.withValues(alpha: 0.55);

    Widget row(MomentRelatedLink link) {
      final artist = link.kind == 'Artist';
      final byline = artist ? null : link.artist;
      final why = link.context ?? link.subtitle;
      return Semantics(
        button: true,
        label: [
          'Open ${link.kind.toLowerCase()}, ${link.title}',
          ?byline,
          if (why.isNotEmpty) why,
        ].join(', '),
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey<String>(
            link.id == null
                ? 'moment-story-related-${link.kind}'
                : 'moment-story-related-${link.kind}-${link.id}',
          ),
          onTap: link.onOpen,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 48,
                    child: MomentArtwork(
                      image: link.image,
                      radius: artist ? 24 : 6,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          link.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (byline != null && byline.isNotEmpty)
                          Text(
                            byline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.textPrimary.withValues(alpha: 0.86),
                            ),
                          ),
                        if (why.isNotEmpty)
                          Text(
                            why,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.textSecondary,
                              letterSpacing: 0.2,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      key: const ValueKey<String>('moment-story-related-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < links.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: rule),
          row(links[i]),
        ],
      ],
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
  // App Update 1.6: a Sonus Base story has its own page (its numbers and
  // where they came from); it has no chart journey of recorded events.
  if (SonusBaseStories.isSonusBase(story)) {
    return SonusBaseStoryPage.open(
      context,
      story: story,
      post: context.read<SonusBaseFeed?>()?.postFor(story.id),
    );
  }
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
