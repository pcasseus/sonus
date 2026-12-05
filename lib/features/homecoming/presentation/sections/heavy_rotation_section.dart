import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../library/application/models/library_track.dart';
import '../../application/models/heavy_rotation.dart';
import '../../application/models/home_section_state.dart';
import '../navigation/homecoming_actions.dart';
import 'homecoming_section_copy.dart';
import 'homecoming_section_frame.dart';

/// 03 Heavy Rotation (D5): this month's most-streamed songs, ranked by
/// qualified streams with the last seven days as momentum; early in a
/// month, last month's list, labelled with that month. The leader is the
/// feature, on its own panel with a visible play action; the rest form a
/// numbered index, one song per row in rank order. A tap anywhere on a
/// song plays it with the list as its queue; a long press (or the screen
/// reader's action) opens the song's actions.
class HeavyRotationSection extends StatelessWidget {
  const HeavyRotationSection({
    super.key,
    required this.number,
    this.issue,
    required this.state,
    required this.actions,
  });

  final int number;

  /// The issue for the running head ("December 2026 issue").
  final String? issue;
  final HomeSectionState<HeavyRotationSnapshot> state;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final snapshot = state.value;
    final ready = state.isReady && snapshot != null;
    return HomecomingSectionFrame(
      key: const ValueKey<String>('homecoming-section-heavy'),
      number: number,
      issue: issue,
      title: HomecomingSectionCopy.heavyTitle,
      caption: ready ? HomecomingSectionCopy.heavyCaption(snapshot) : null,
      child: !ready
          ? HomecomingSectionNotice(
              phase: state.phase,
              title: HomecomingSectionCopy.heavyTitle,
              empty: HomecomingSectionCopy.heavyEmpty,
              failed: HomecomingSectionCopy.heavyFailed,
            )
          : _Body(snapshot: snapshot, actions: actions),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.snapshot, required this.actions});

  /// Space between the featured panel and the index.
  static const double indexGap = 14;

  final HeavyRotationSnapshot snapshot;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final entries = snapshot.entries;
    final queue = [
      for (final entry in entries)
        if (entry.isPlayable) entry.track,
    ];
    final momentum = snapshot.basis == HeavyRotationBasis.currentMonth;
    final rest = entries.skip(1).toList();
    final decorated = HomecomingSectionType.showsDecoration(context);
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Feature(
            entry: entries.first,
            snapshot: snapshot,
            queue: queue,
            momentum: momentum,
            actions: actions,
            decorated: decorated,
            width: constraints.maxWidth,
          ),
          if (rest.isNotEmpty) ...[
            const SizedBox(height: indexGap),
            // One column in rank order, top to bottom (screen readers
            // follow the same order), a hairline between songs.
            for (final (i, item) in rest.indexed) ...[
              if (i > 0)
                Divider(height: 1, thickness: 1, color: colors.divider),
              _IndexEntry(
                entry: item,
                snapshot: snapshot,
                queue: queue,
                momentum: momentum,
                actions: actions,
                decorated: decorated,
                width: constraints.maxWidth,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

String _spoken(
  HeavyRotationEntry entry,
  HeavyRotationSnapshot snapshot, {
  required bool momentum,
}) {
  final track = entry.track;
  return [
    'Number ${entry.rank}, ${track.displayTitle} by ${track.artistName}',
    // Both figures name their period: the month, then the last 7 days.
    HomecomingSectionCopy.heavyMonthStreams(entry.monthStreams, snapshot),
    // Always the unambiguous form, whatever fits on screen.
    if (momentum && entry.recentStreams > 0)
      HomecomingSectionCopy.lastSevenDaysStreams(entry.recentStreams),
    if (!entry.isPlayable) HomecomingSectionCopy.unavailable.toLowerCase(),
  ].join(', ');
}

Map<CustomSemanticsAction, VoidCallback> _moreAction(
  BuildContext context,
  HomecomingActions actions,
  LibraryTrack track,
  List<LibraryTrack> queue,
) => {
  CustomSemanticsAction(label: HomecomingSectionCopy.more): () =>
      unawaited(actions.showTrackActions(context, track, queue)),
};

/// The featured song: a raised panel with the artwork, a large rank, the
/// title and artist, and the stream facts; a discreet play button on the
/// artwork's corner ("Play {Song}"). The whole panel also plays on tap.
class _Feature extends StatelessWidget {
  const _Feature({
    required this.entry,
    required this.snapshot,
    required this.queue,
    required this.momentum,
    required this.actions,
    required this.decorated,
    required this.width,
  });

  static const double padding = 14;

  /// The play button: a 36 dp disc in a 48 dp touch target.
  static const double playDisc = 36;
  static const double playTarget = 48;

  final HeavyRotationEntry entry;

  /// The ranked month, named beside each song's month streams.
  final HeavyRotationSnapshot snapshot;
  final List<LibraryTrack> queue;
  final bool momentum;
  final HomecomingActions actions;
  final bool decorated;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final track = entry.track;
    final display = HomecomingSectionType.displayScaler(context);
    final screen = MediaQuery.sizeOf(context).width;
    final art = !decorated
        ? 88.0
        : screen < 360
        ? 104.0
        : 128.0;
    final radius = BorderRadius.circular(tokens.metrics.cardRadius);
    final textWidth = width - padding * 2 - art - 16;
    final play = entry.isPlayable
        ? () => unawaited(actions.playInContext(context, track, queue))
        : null;
    // Where the disc sits: inset 5 dp from the artwork's bottom-end corner.
    const inset = 5.0;
    const offset = padding - (playTarget - playDisc) / 2 - inset;
    return Material(
      key: const ValueKey<String>('homecoming-heavy-feature'),
      color: colors.raisedSurface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      // Screen readers hear the song's sentence first, then its Play
      // button (the button is drawn over the artwork, which put it first).
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: Stack(
          children: [
            Semantics(
              sortKey: const OrdinalSortKey(0),
              button: entry.isPlayable,
              label: _spoken(entry, snapshot, momentum: momentum),
              hint: entry.isPlayable ? 'Plays ${track.displayTitle}' : null,
              excludeSemantics: true,
              customSemanticsActions: entry.isPlayable
                  ? _moreAction(context, actions, track, queue)
                  : null,
              child: InkWell(
                key: ValueKey<String>('homecoming-heavy-${entry.rank}'),
                onTap: play,
                onLongPress: entry.isPlayable
                    ? () => unawaited(
                        actions.showTrackActions(context, track, queue),
                      )
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(padding),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Opacity(
                        opacity: entry.isPlayable ? 1 : 0.5,
                        child: SonusArtworkImage(
                          path: track.artworkPath,
                          size: art,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${entry.rank}',
                              textScaler: display,
                              style: HomecomingSectionType.rank.copyWith(
                                fontSize: decorated ? 52 : 36,
                                color: colors.accentPrimary,
                                height: 0.9,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              track.displayTitle,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              textScaler: display,
                              style: HomecomingSectionType.leadFor(
                                track.displayTitle,
                              ).copyWith(color: colors.textPrimary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              track.artistName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _Facts(
                              entry: entry,
                              snapshot: snapshot,
                              momentum: momentum,
                              width: textWidth,
                              // One size down on narrow phones, so the
                              // momentum line keeps to one line.
                              large: screen >= 360,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (entry.isPlayable)
              PositionedDirectional(
                start: offset + art - playDisc,
                top: offset + art - playDisc,
                child: Semantics(
                  sortKey: const OrdinalSortKey(1),
                  child: IconButton(
                    key: const ValueKey<String>('homecoming-heavy-play'),
                    tooltip: HomecomingSectionCopy.playSong(track.displayTitle),
                    onPressed: play,
                    style: IconButton.styleFrom(
                      backgroundColor: colors.playbackControl,
                      foregroundColor: colors.onPlaybackControl,
                      fixedSize: const Size.square(playDisc),
                      minimumSize: const Size.square(playDisc),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.padded,
                      side: BorderSide(color: colors.raisedSurface, width: 2),
                    ),
                    iconSize: 22,
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A song in the index, one per row across the section: an upright index
/// numeral ("02"), the title (two lines before it is shortened, more as
/// text grows), the artist and the facts, and (as decoration, up to 1.3x
/// text) a small play glyph showing that a tap plays it.
class _IndexEntry extends StatelessWidget {
  const _IndexEntry({
    required this.entry,
    required this.snapshot,
    required this.queue,
    required this.momentum,
    required this.actions,
    required this.decorated,
    required this.width,
  });

  static const double numeralWidth = 28;

  /// Between the numeral and the text.
  static const double numeralGap = 12;

  /// Above and below each row's text; every row keeps the same rhythm.
  static const double rowPadding = 12;

  /// A row is never shorter than a comfortable touch target.
  static const double minRowHeight = 56;

  /// The title's lines before it is shortened: two at 1.0x, three up to
  /// 1.3x, six above, so long titles stay readable as text grows (the row
  /// grows with them; the facts are never clipped).
  static int titleLines(double scale) => scale <= 1
      ? 2
      : scale <= 1.3
      ? 3
      : 6;

  final HeavyRotationEntry entry;

  /// The ranked month, named beside each song's month streams.
  final HeavyRotationSnapshot snapshot;
  final List<LibraryTrack> queue;
  final bool momentum;
  final HomecomingActions actions;
  final bool decorated;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    final track = entry.track;
    final muted = entry.isPlayable ? 1.0 : 0.5;
    final glyph = decorated && entry.isPlayable;
    // The glyph sits on the title's line, so the facts keep the column.
    final scaler = MediaQuery.textScalerOf(context);
    final numeral = scaler.scale(numeralWidth);
    final textWidth = width - numeral - numeralGap;
    final large = scaler.scale(1) > 1.3;
    return Semantics(
      button: entry.isPlayable,
      label: _spoken(entry, snapshot, momentum: momentum),
      hint: entry.isPlayable ? 'Plays ${track.displayTitle}' : null,
      excludeSemantics: true,
      customSemanticsActions: entry.isPlayable
          ? _moreAction(context, actions, track, queue)
          : null,
      child: InkWell(
        key: ValueKey<String>('homecoming-heavy-${entry.rank}'),
        onTap: entry.isPlayable
            ? () => unawaited(actions.playInContext(context, track, queue))
            : null,
        onLongPress: entry.isPlayable
            ? () => unawaited(actions.showTrackActions(context, track, queue))
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minRowHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: rowPadding),
            child: Opacity(
              opacity: muted,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Grows with the text (never clipped), as the ranks do.
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: numeral),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        entry.rank.toString().padLeft(2, '0'),
                        maxLines: 1,
                        softWrap: false,
                        style: HomecomingSectionType.indexNumeral.copyWith(
                          color: colors.accentPrimary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: numeralGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                track.displayTitle,
                                maxLines: titleLines(scaler.scale(1)),
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                            ),
                            if (glyph)
                              Padding(
                                key: ValueKey<String>(
                                  'homecoming-heavy-glyph-${entry.rank}',
                                ),
                                padding: const EdgeInsetsDirectional.only(
                                  start: 4,
                                  top: 1,
                                ),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  size: 16,
                                  color: colors.textSecondary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artistName,
                          maxLines: large ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _Facts(
                          entry: entry,
                          snapshot: snapshot,
                          momentum: momentum,
                          width: textWidth,
                        ),
                      ],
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
}

/// A fact as drawn: its last two words never part ("this month", "in
/// November", "7 days"), so a label too long for one line reads
/// "31 streams / this month" or "9 in the last / 7 days", never leaving
/// "month" or "days" alone. A no-break space (U+00A0) joins them; the
/// words, and what screen readers hear, are unchanged.
String _keepPeriodTogether(String fact) {
  final last = fact.lastIndexOf(' ');
  return last < 0
      ? fact
      : '${fact.substring(0, last)}\u00A0${fact.substring(last + 1)}';
}

/// "31 streams this month" ("31 streams in November" for last month's
/// list), and momentum "↗ 9 streams in the last 7 days" this month only;
/// "↗ 9 in the last 7 days" where the longer line would not fit on one
/// line in [width]. Both forms name their period. (Screen readers always
/// hear the longer forms.)
class _Facts extends StatelessWidget {
  const _Facts({
    required this.entry,
    required this.snapshot,
    required this.momentum,
    required this.width,
    this.large = false,
  });

  final HeavyRotationEntry entry;
  final HeavyRotationSnapshot snapshot;
  final bool momentum;
  final double width;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final base = (large ? textTheme.labelLarge : textTheme.labelSmall)
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final recent = momentum && entry.recentStreams > 0;
    final iconSize = scaler.scale(large ? 16 : 13);
    final recentStyle = base?.copyWith(color: colors.textSecondary);
    String recentText() {
      final full = HomecomingSectionCopy.lastSevenDaysStreams(
        entry.recentStreams,
      );
      final painter = TextPainter(
        text: TextSpan(text: full, style: recentStyle),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final fits = painter.width <= width - iconSize - 3;
      painter.dispose();
      return _keepPeriodTogether(
        fits ? full : HomecomingSectionCopy.lastSevenDays(entry.recentStreams),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          _keepPeriodTogether(
            HomecomingSectionCopy.heavyMonthStreams(
              entry.monthStreams,
              snapshot,
            ),
          ),
          style: base?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (recent)
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.trending_up_rounded,
                size: iconSize,
                color: colors.accentPrimary,
              ),
              const SizedBox(width: 3),
              Flexible(child: Text(recentText(), style: recentStyle)),
            ],
          ),
        if (!entry.isPlayable)
          Text(
            HomecomingSectionCopy.unavailable,
            style: base?.copyWith(color: colors.textSecondary),
          ),
      ],
    );
  }
}
