import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../../../core/design/widgets/sonus_horizontal_rail.dart';
import '../../application/models/pulse/pulse_period_data.dart';
import '../../application/services/pulse/pulse_entity_directory.dart';
import 'pulse_colors.dart';
import 'pulse_format.dart';

/// How the Insights page presents its sections and ranking rails
/// (2026-12-09 visual refinement prototype, opt-in).
enum PulseInsightsLayout {
  /// Today's page: each section in its own rounded container; ranking items
  /// as cards with their numbers in a coloured panel under the artwork.
  cards,

  /// The editorial proposal: no section containers (headings, spacing and
  /// hairline dividers instead); ranking items as standalone artwork (a
  /// rounded-square cover, or a circular artist portrait) with the rank on
  /// the artwork and the words beneath, after the Artist Profile rails.
  editorial,
}

/// How a ranking states its numbers, on screen and to screen readers.
abstract final class PulseRankingFormat {
  /// The metric menu's names.
  static String metricName(PulseMeasure m) => switch (m) {
    PulseMeasure.streams => 'Streams',
    PulseMeasure.minutes => 'Minutes',
    PulseMeasure.allPlays => 'All plays',
  };

  /// A value as the detail's related rows show it: "1,234", "56 min".
  static String value(PulseMetrics m, PulseMeasure measure) =>
      switch (measure) {
        PulseMeasure.minutes =>
          '${PulseFormat.grouped(m.listened.inMinutes)} min',
        PulseMeasure.streams => PulseFormat.grouped(m.streams),
        PulseMeasure.allPlays => PulseFormat.grouped(m.allPlays),
      };

  /// A value with its unit, as a rail card shows it: "160 streams",
  /// "2,439 min", "12 plays".
  static String cardValue(PulseMetrics m, PulseMeasure measure) =>
      switch (measure) {
        PulseMeasure.minutes =>
          '${PulseFormat.grouped(m.listened.inMinutes)} min',
        PulseMeasure.streams =>
          '${PulseFormat.grouped(m.streams)} '
              '${m.streams == 1 ? 'stream' : 'streams'}',
        PulseMeasure.allPlays =>
          '${PulseFormat.grouped(m.allPlays)} '
              '${m.allPlays == 1 ? 'play' : 'plays'}',
      };

  /// A value as a screen reader says it.
  static String spokenValue(PulseMetrics m, PulseMeasure measure) =>
      switch (measure) {
        PulseMeasure.minutes =>
          '${PulseFormat.grouped(m.listened.inMinutes)} minutes',
        PulseMeasure.streams =>
          '${PulseFormat.grouped(m.streams)} '
              '${m.streams == 1 ? 'stream' : 'streams'}',
        PulseMeasure.allPlays =>
          '${PulseFormat.grouped(m.allPlays)} '
              '${m.allPlays == 1 ? 'play' : 'plays'}',
      };

  /// "8 songs", "1 release".
  static String count(int n, String noun) =>
      '${PulseFormat.grouped(n)} $noun${n == 1 ? '' : 's'}';
}

/// A rank change against the comparison period: what shows, its colour and
/// what a screen reader hears.
@immutable
class PulseRankMovement {
  const PulseRankMovement(this.shown, this.color, this.spoken);

  final String shown;
  final Color color;
  final String spoken;

  /// The movement from [previousRank] (null without a comparison; 0 when
  /// the item is new in this period) to [rank].
  static PulseRankMovement? of(
    int rank,
    int? previousRank,
    PulsePalette palette,
  ) {
    final before = previousRank;
    if (before == null) return null;
    if (before == 0) {
      return PulseRankMovement('NEW', palette.allPlays.tip, 'new this period');
    }
    final change = before - rank;
    if (change > 0) {
      return PulseRankMovement(
        '▲ $change',
        palette.chartUp,
        'up $change from $before',
      );
    }
    if (change < 0) {
      return PulseRankMovement(
        '▼ ${-change}',
        palette.chartDown,
        'down ${-change} from $before',
      );
    }
    return PulseRankMovement('=', palette.textSecondary, 'same rank');
  }
}

/// One ranking as a horizontal artwork rail (EXPR-1.5 acceptance items
/// 15-17), after the legacy Home rails: portrait artist cards with their
/// numbers below the artwork, square track and release covers with a rank
/// badge. Tapping a card opens (or closes) its detail through [onTap].
///
/// Every card is built (a ranking holds at most 25), so the rail's height
/// is its tallest card's: large text makes the rail taller, never clipped.
class PulseRankingRail extends StatelessWidget {
  const PulseRankingRail({
    super.key,
    required this.kind,
    required this.entries,
    required this.data,
    required this.directory,
    required this.measure,
    required this.palette,
    required this.onTap,
    this.previousRanks,
    this.openId,
    this.layout = PulseInsightsLayout.cards,
    this.edgeInset = inset,
  });

  final PulseEntityKind kind;
  final List<PulseRankedEntity> entries;

  /// Cards (today) or editorial tiles.
  final PulseInsightsLayout layout;

  /// The scroll view's inset from the rail's edges: [inset] inside today's
  /// card; the page gutter when the rail runs to the screen's edges.
  final double edgeInset;

  /// The period's data, for the song and release counts.
  final PulsePeriodData data;
  final PulseEntityDirectory directory;
  final PulseMeasure measure;
  final PulsePalette palette;
  final ValueChanged<PulseEntityInfo> onTap;

  /// Ranks in the comparison period by id (missing: new); null without a
  /// comparison.
  final Map<String, int>? previousRanks;

  /// The card whose detail is open, if any.
  final String? openId;

  /// Space between cards.
  static const double gap = 12;

  /// The rail's inset from the card's edges.
  static const double inset = 12;

  /// Space between editorial tiles (the Artist Profile rails' spacing).
  static const double editorialGap = 14;

  /// The most of the rail's view one card takes at large text: the first
  /// card has room for its words and the next one still peeks in.
  static const double maxViewShare = 0.82;

  /// Card width for [available] width: about two and a quarter portrait
  /// cards, or two and a half square ones, so the rail reads as scrollable.
  /// Large text widens the cards with the text scale, up to
  /// [maxViewShare] of the rail's view, so the first card's name, metric
  /// and counts wrap whole at their full size (no font is shrunk) and a
  /// partial next card still shows.
  static double cardWidth(
    PulseEntityKind kind,
    double available, {
    double textScale = 1,
    double edgeInset = inset,
    PulseInsightsLayout layout = PulseInsightsLayout.cards,
  }) {
    final view = available - edgeInset * 2;
    final room = view - gap;
    final base = layout == PulseInsightsLayout.editorial
        // As the Artist Profile release rails: about two and a half
        // tiles in view, never narrower than 140.
        ? ((view - editorialGap * 2) / 2.4).clamp(140.0, 184.0)
        : kind == PulseEntityKind.artist
        ? (room / 2.25).clamp(128.0, 184.0)
        : (room / 2.4).clamp(120.0, 176.0);
    if (textScale <= 1) return base;
    final widened = base * textScale;
    return math.max(base, math.min(widened, view * maxViewShare));
  }

  /// Artwork height : width for [kind] at [textScale]. Artist portraits are
  /// 3:4 at normal text and ease to square by 1.6x, so at large text the
  /// card's words sit closer to the top of the card; covers stay square.
  static double artworkAspect(PulseEntityKind kind, {double textScale = 1}) {
    if (kind != PulseEntityKind.artist) return 1;
    final t = ((textScale - 1) / 0.6).clamp(0.0, 1.0);
    return 1 / PulseRailCard.portraitAspectRatio * (1 - t) + t;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final width = cardWidth(
          kind,
          constraints.maxWidth,
          textScale: textScale,
          edgeInset: edgeInset,
          layout: layout,
        );
        if (layout == PulseInsightsLayout.editorial) {
          return _editorial(width);
        }
        final artworkHeight = width * artworkAspect(kind, textScale: textScale);
        return SonusHorizontalRail(
          // A new period or metric starts at #1; a Top N change keeps the
          // place.
          identity: 'pulse-rail-${kind.name}-${data.period}-${measure.name}',
          builder: (context, controller) => SingleChildScrollView(
            key: ValueKey('pulse-rail-${kind.name}'),
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: inset),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0) const SizedBox(width: gap),
                    _card(entries[i], width, artworkHeight),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Editorial tiles: top-aligned, no stretching (there is no card to fill).
  Widget _editorial(double width) {
    return SonusHorizontalRail(
      identity: 'pulse-rail-${kind.name}-${data.period}-${measure.name}',
      builder: (context, controller) => SingleChildScrollView(
        key: ValueKey('pulse-rail-${kind.name}'),
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: edgeInset),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) const SizedBox(width: editorialGap),
              _tile(entries[i], width),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tile(PulseRankedEntity entry, double width) {
    final info = directory.infoFor(kind, entry.id);
    return PulseRailTile(
      entry: entry,
      info: info,
      measure: measure,
      palette: palette,
      width: width,
      counts: _counts(entry),
      movement: PulseRankMovement.of(
        entry.rank,
        previousRanks == null ? null : (previousRanks![entry.id] ?? 0),
        palette,
      ),
      open: openId == entry.id,
      onTap: () => onTap(info),
    );
  }

  List<String> _counts(PulseRankedEntity entry) => switch (kind) {
    PulseEntityKind.artist => [
      PulseRankingFormat.count(data.songCountOfArtist(entry.id), 'song'),
      PulseRankingFormat.count(data.releaseCountOfArtist(entry.id), 'release'),
    ],
    PulseEntityKind.release => [
      PulseRankingFormat.count(data.songCountOfRelease(entry.id), 'song'),
    ],
    PulseEntityKind.track => const <String>[],
  };

  Widget _card(PulseRankedEntity entry, double width, double artworkHeight) {
    final info = directory.infoFor(kind, entry.id);
    final counts = switch (kind) {
      PulseEntityKind.artist => [
        PulseRankingFormat.count(data.songCountOfArtist(entry.id), 'song'),
        PulseRankingFormat.count(
          data.releaseCountOfArtist(entry.id),
          'release',
        ),
      ],
      PulseEntityKind.release => [
        PulseRankingFormat.count(data.songCountOfRelease(entry.id), 'song'),
      ],
      PulseEntityKind.track => const <String>[],
    };
    return PulseRailCard(
      entry: entry,
      info: info,
      measure: measure,
      palette: palette,
      width: width,
      artworkHeight: artworkHeight,
      counts: counts,
      movement: PulseRankMovement.of(
        entry.rank,
        previousRanks == null ? null : (previousRanks![entry.id] ?? 0),
        palette,
      ),
      open: openId == entry.id,
      onTap: () => onTap(info),
    );
  }
}

/// One ranked item in a [PulseRankingRail]: artwork with its rank, then
/// its name, the selected metric and its counts below. Every line wraps in
/// full, never cut off, so the rail grows taller at large text.
class PulseRailCard extends StatelessWidget {
  const PulseRailCard({
    super.key,
    required this.entry,
    required this.info,
    required this.measure,
    required this.palette,
    required this.width,
    required this.onTap,
    this.artworkHeight,
    this.counts = const [],
    this.movement,
    this.open = false,
  });

  /// Artist portraits, width : height.
  static const double portraitAspectRatio = 3 / 4;

  /// Portrait crops keep the upper part of the image, where faces usually
  /// are.
  static const Alignment portraitFocus = Alignment(0, -0.35);

  final PulseRankedEntity entry;
  final PulseEntityInfo info;
  final PulseMeasure measure;
  final PulsePalette palette;
  final double width;
  final VoidCallback onTap;

  /// The artwork's height; by default 3:4 portraits and square covers.
  final double? artworkHeight;

  /// "8 songs", "3 releases": what was heard in the period.
  final List<String> counts;
  final PulseRankMovement? movement;

  /// Whether this card's detail is open: it wears the selection ring.
  final bool open;

  bool get _artist => info.kind == PulseEntityKind.artist;

  String get semanticLabel => [
    'Rank ${entry.rank}',
    info.title,
    if (!_artist && info.subtitle.isNotEmpty) info.subtitle,
    PulseRankingFormat.spokenValue(entry.metrics, measure),
    ...counts,
    ?movement?.spoken,
    ?info.badge?.toLowerCase(),
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final theme = SonusTheme.of(context);
    final colors = theme.colors;
    final radius = BorderRadius.circular(theme.metrics.cardRadius);
    final ring = palette.itemAccent ?? colors.accentPrimary;
    final artworkHeight =
        this.artworkHeight ?? (_artist ? width / portraitAspectRatio : width);
    final secondary = TextStyle(color: colors.textSecondary, fontSize: 12);
    final badge = info.badge;
    final movement = this.movement;

    final side = open
        ? BorderSide(
            color: palette.highContrast ? colors.textPrimary : ring,
            width: palette.highContrast ? 3 : 2,
          )
        : palette.highContrast
        ? BorderSide(color: colors.border)
        : theme.decoration.showMarks
        ? BorderSide(color: colors.artworkFrame.withValues(alpha: 0.6))
        : BorderSide.none;

    return Semantics(
      button: true,
      selected: open,
      expanded: open,
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Material(
          // Opaque in every mode: the card never shows the tint through.
          color: colors.raisedSurface,
          shape: RoundedRectangleBorder(borderRadius: radius, side: side),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('pulse-row-${info.kind.name}-${entry.id}'),
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: artworkHeight,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _RailArtwork(info: info, width: width),
                      if (_artist && theme.decoration.allowGradients)
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.7, 1],
                                colors: [
                                  colors.raisedSurface.withValues(alpha: 0),
                                  colors.raisedSurface,
                                ],
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: PulseRankBadge(
                          rank: entry.rank,
                          palette: palette,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.title,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                      if (!_artist && info.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(info.subtitle, style: secondary),
                      ],
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            PulseRankingFormat.cardValue(
                              entry.metrics,
                              measure,
                            ),
                            style: TextStyle(
                              color: palette.rampFor(measure).at(0.85),
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (movement != null)
                            Text(
                              movement.shown,
                              style: TextStyle(
                                color: movement.color,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      if (counts.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        // Wraps rather than cuts off: at large text
                        // the rail grows taller.
                        Text(counts.join(' · '), style: secondary),
                      ],
                      if (badge != null) ...[
                        const SizedBox(height: 6),
                        PulseStatusBadge(badge),
                      ],
                    ],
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

/// One ranked item in an editorial [PulseRankingRail] (the 2026-12-09
/// refinement prototype, [PulseInsightsLayout.editorial]): standalone
/// artwork, no card behind it. Releases and tracks are rounded-square
/// covers; artists are circular portraits, so the three rails differ by
/// shape now that no container separates them. The rank sits on the
/// artwork's top-left corner in every rail.
///
/// Below the artwork: the title (two lines, three at large text, then an
/// ellipsis; the full title is always in the semantics label), the artist
/// or release line (tracks and releases), then the ranked metric in its
/// colour with the rank movement, then one supporting line: the other
/// measures (listening time with streams, streams with minutes) and the
/// counts, then any status badge. The numbers wrap whole, never cut off.
class PulseRailTile extends StatelessWidget {
  const PulseRailTile({
    super.key,
    required this.entry,
    required this.info,
    required this.measure,
    required this.palette,
    required this.width,
    required this.onTap,
    this.counts = const [],
    this.movement,
    this.open = false,
  });

  final PulseRankedEntity entry;
  final PulseEntityInfo info;
  final PulseMeasure measure;
  final PulsePalette palette;
  final double width;
  final VoidCallback onTap;
  final List<String> counts;
  final PulseRankMovement? movement;
  final bool open;

  bool get _artist => info.kind == PulseEntityKind.artist;

  /// The measures shown after the ranked one: listening time with streams,
  /// streams with minutes, both with all plays.
  static List<PulseMeasure> companions(PulseMeasure m) => switch (m) {
    PulseMeasure.streams => const [PulseMeasure.minutes],
    PulseMeasure.minutes => const [PulseMeasure.streams],
    PulseMeasure.allPlays => const [PulseMeasure.streams, PulseMeasure.minutes],
  };

  /// A companion measure as the tile shows it: "160 streams", "40 h 39 m".
  static String companionValue(PulseMetrics m, PulseMeasure measure) =>
      measure == PulseMeasure.minutes
      ? PulseFormat.duration(m.listened)
      : PulseRankingFormat.cardValue(m, measure);

  /// [text] with non-breaking spaces, so a figure never splits.
  static String _whole(String text) => text.replaceAll(' ', ' ');

  String get semanticLabel => [
    'Rank ${entry.rank}',
    info.title,
    if (!_artist && info.subtitle.isNotEmpty) info.subtitle,
    PulseRankingFormat.spokenValue(entry.metrics, measure),
    for (final c in companions(measure))
      PulseRankingFormat.spokenValue(entry.metrics, c),
    ...counts,
    ?movement?.spoken,
    ?info.badge?.toLowerCase(),
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final theme = SonusTheme.of(context);
    final colors = theme.colors;
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    final ring = palette.itemAccent ?? colors.accentPrimary;
    final radius = BorderRadius.circular(theme.metrics.artworkRadius);
    final side = open
        ? BorderSide(
            color: palette.highContrast ? colors.textPrimary : ring,
            width: palette.highContrast ? 3 : 2.5,
          )
        : palette.highContrast
        ? BorderSide(color: colors.border)
        : theme.decoration.showMarks
        ? BorderSide(color: colors.artworkFrame.withValues(alpha: 0.6))
        : BorderSide.none;
    final ShapeBorder shape = _artist
        ? CircleBorder(side: side)
        : RoundedRectangleBorder(borderRadius: radius, side: side);
    final align = _artist ? TextAlign.center : TextAlign.start;
    final secondary = TextStyle(color: colors.textSecondary, fontSize: 13);
    const figures = TextStyle(
      fontSize: 13,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final badge = info.badge;
    final movement = this.movement;

    return Semantics(
      button: true,
      selected: open,
      expanded: open,
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('pulse-row-${info.kind.name}-${entry.id}'),
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: _artist
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: width,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipPath(
                          clipper: ShapeBorderClipper(shape: shape),
                          child: _RailArtwork(info: info, width: width),
                        ),
                        if (side != BorderSide.none)
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: ShapeDecoration(shape: shape),
                            ),
                          ),
                        Positioned(
                          // On a circle the corner is outside the portrait,
                          // so the badge sits half on the page.
                          top: _artist ? 2 : 8,
                          left: _artist ? 2 : 8,
                          child: PulseRankBadge(
                            rank: entry.rank,
                            palette: palette,
                            lifted: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    info.title,
                    maxLines: large ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: align,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                  if (!_artist && info.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      info.subtitle,
                      maxLines: large ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: secondary,
                    ),
                  ],
                  const SizedBox(height: 4),
                  // The ranked figure in its metric colour, with the rank
                  // movement.
                  Wrap(
                    alignment: _artist
                        ? WrapAlignment.center
                        : WrapAlignment.start,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      Text(
                        _whole(
                          PulseRankingFormat.cardValue(entry.metrics, measure),
                        ),
                        style: figures.copyWith(
                          color: palette.rampFor(measure).at(0.85),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (movement != null)
                        Text(
                          _whole(movement.shown),
                          style: TextStyle(
                            color: movement.color,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                    ],
                  ),
                  // Then the supporting figures: the other measures and the
                  // counts. Each stays whole; the line breaks only after a
                  // separator and never cuts a number off.
                  const SizedBox(height: 1),
                  Text(
                    [
                      for (final c in companions(measure))
                        companionValue(entry.metrics, c),
                      ...counts,
                    ].map(_whole).join(' · '),
                    textAlign: align,
                    style: figures.copyWith(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(height: 6),
                    PulseStatusBadge(badge),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "#3" on the artwork, in the theme's accent (an outlined pill in high
/// contrast).
class PulseRankBadge extends StatelessWidget {
  const PulseRankBadge({
    super.key,
    required this.rank,
    required this.palette,
    this.lifted = false,
  });

  final int rank;
  final PulsePalette palette;

  /// A soft shadow under the pill, so its edge holds on light covers (the
  /// editorial tiles, which have no card around the artwork).
  final bool lifted;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final hc = palette.highContrast;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: hc ? colors.background : colors.accentPrimary,
        borderRadius: BorderRadius.circular(999),
        border: hc ? Border.all(color: colors.textPrimary, width: 1.5) : null,
        boxShadow: lifted && !hc
            ? const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 6,
                  offset: Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          '#$rank',
          style: TextStyle(
            color: hc ? colors.textPrimary : colors.onAccentPrimary,
            fontWeight: FontWeight.w800,
            fontSize: 12,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// "BLACKLISTED", "UNAVAILABLE" or "HISTORICAL" (the existing Insights
/// labels), outlined.
class PulseStatusBadge extends StatelessWidget {
  const PulseStatusBadge(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// A card's artwork, edge to edge: the cover or portrait from the existing
/// resolution (the directory's path), the artist's initials or the theme
/// placeholder without one.
class _RailArtwork extends StatelessWidget {
  const _RailArtwork({required this.info, required this.width});

  final PulseEntityInfo info;
  final double width;

  @override
  Widget build(BuildContext context) {
    final path = info.artworkPath?.trim();
    final artist = info.kind == PulseEntityKind.artist;
    final fallback = artist
        ? _Initials(name: info.title)
        : SonusArtworkPlaceholder(
            icon: info.kind == PulseEntityKind.track
                ? Icons.music_note_rounded
                : Icons.album_rounded,
            iconSize: width * 0.36,
          );
    if (path == null || path.isEmpty) return fallback;
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      alignment: artist ? PulseRailCard.portraitFocus : Alignment.center,
      // Decoded near its display size, never at full resolution.
      cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => fallback,
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = SonusTheme.of(context);
    final initials = name
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .map((word) => word.characters.first.toUpperCase())
        .join();
    return ColoredBox(
      color: theme.colors.artworkPlaceholder,
      child: Center(
        child: initials.isEmpty
            ? Icon(
                Icons.person_rounded,
                size: 44,
                color: theme.colors.onArtworkPlaceholder,
              )
            : Text(
                initials,
                style: theme.text.featuredStat.copyWith(
                  color: theme.colors.onArtworkPlaceholder,
                ),
              ),
      ),
    );
  }
}
