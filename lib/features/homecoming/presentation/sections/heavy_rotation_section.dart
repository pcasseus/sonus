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
/// lead article, set on the page under a large rank numeral with a
/// discreet play action; the rest form a numbered index, one song per row
/// in rank order. A tap anywhere on a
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

  /// The compact artwork beside ranks 02-10 (App Update 1.4).
  static const double compactArtSize = _IndexEntry.artSize;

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
            const _LeadBreak(),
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

/// The featured song as the section's lead article, on the page itself
/// (no panel): a large italic rank numeral, the title as a headline and
/// the artist beneath it, the artwork set to the end beside them; then a
/// hairline and the stream facts, with a discreet play button ("Play
/// {Song}") at the end of the facts' line. A tap anywhere on the article
/// also plays it; a long press opens the song's actions. On narrow phones
/// and above 1.3x text the artwork moves up beside the numeral, so the
/// title has the full width.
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

  /// Between the artwork and the text beside it.
  static const double artGap = 16;

  /// Above the hairline over the facts.
  static const double ruleGap = 16;

  /// Below the facts, before the double rule into the index.
  static const double bottomPadding = 14;

  /// The play button: a 36 dp ring in a 48 dp touch target, its ring
  /// aligned with the artwork's end edge.
  static const double playDisc = 36;
  static const double playTarget = 48;

  /// The artwork beside the numeral, title and artist when the text
  /// column keeps at least [minColumn] dp; otherwise (narrow phones, or
  /// text above 1.3x) a smaller artwork beside the numeral alone, and the
  /// title below at the full width.
  static const double sideArt = 116;
  static const double minColumn = 200;
  static bool besideText({required bool decorated, required double width}) =>
      decorated && width - sideArt - artGap >= minColumn;
  static double artSize({required bool beside, required bool decorated}) =>
      beside
      ? sideArt
      : decorated
      ? 84
      : 72;

  /// The title's lines before it is shortened: generous, so a long live
  /// or remix title is read whole (five up to 1.3x, eight above).
  static int titleLines({required bool decorated}) => decorated ? 5 : 8;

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
    final display = HomecomingSectionType.displayScaler(context);
    final screen = MediaQuery.sizeOf(context).width;
    final beside = besideText(decorated: decorated, width: width);
    final art = artSize(beside: beside, decorated: decorated);
    final play = entry.isPlayable
        ? () => unawaited(actions.playInContext(context, track, queue))
        : null;
    // The facts keep clear of the play button at the end of their line.
    final playRoom = entry.isPlayable ? playTarget : 0.0;
    final artwork = Opacity(
      opacity: entry.isPlayable ? 1 : 0.5,
      child: SonusArtworkImage(path: track.artworkPath, size: art),
    );
    final numeral = Text(
      '${entry.rank}',
      textScaler: display,
      style: HomecomingSectionType.rank.copyWith(
        fontSize: !decorated
            ? 48
            : screen < 360
            ? 56
            : 64,
        color: colors.accentPrimary,
        height: 0.86,
        letterSpacing: -1.5,
      ),
    );
    final title = Text(
      track.displayTitle,
      maxLines: titleLines(decorated: decorated),
      overflow: TextOverflow.ellipsis,
      textScaler: display,
      style: HomecomingSectionType.headlineFor(
        track.displayTitle,
        size: screen < 360 ? 22 : 24,
      ).copyWith(color: colors.textPrimary),
    );
    final artist = Text(
      track.artistName,
      maxLines: decorated ? 2 : 3,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodyLarge?.copyWith(
        color: colors.textSecondary,
        fontWeight: FontWeight.w500,
        height: 1.3,
      ),
    );
    final headline = beside
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    numeral,
                    const SizedBox(height: 12),
                    title,
                    const SizedBox(height: 6),
                    artist,
                  ],
                ),
              ),
              const SizedBox(width: artGap),
              artwork,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The numeral sits on the artwork's lower edge, just above
              // the title it numbers.
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: numeral),
                  const SizedBox(width: artGap),
                  artwork,
                ],
              ),
              const SizedBox(height: 12),
              title,
              const SizedBox(height: 6),
              artist,
            ],
          );
    return Semantics(
      key: const ValueKey<String>('homecoming-heavy-feature'),
      container: true,
      explicitChildNodes: true,
      // Screen readers hear the song's sentence first, then its Play
      // button.
      child: Stack(
        clipBehavior: Clip.none,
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
                padding: const EdgeInsets.only(bottom: bottomPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    headline,
                    const SizedBox(height: ruleGap),
                    // A hairline, not a panel: the facts as the article's
                    // standfirst.
                    Container(height: 1, color: colors.divider),
                    ConstrainedBox(
                      // As tall as the play button beside it.
                      constraints: const BoxConstraints(minHeight: playTarget),
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(
                          top: 8,
                          end: playRoom == 0 ? 0 : playRoom + 8,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: _Facts(
                            entry: entry,
                            snapshot: snapshot,
                            momentum: momentum,
                            width: width - (playRoom == 0 ? 0 : playRoom + 8),
                            large: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (entry.isPlayable)
            PositionedDirectional(
              // The ring's end edge on the artwork's end edge.
              end: -(playTarget - playDisc) / 2,
              bottom: bottomPadding - 4,
              child: Semantics(
                sortKey: const OrdinalSortKey(1),
                child: IconButton(
                  key: const ValueKey<String>('homecoming-heavy-play'),
                  tooltip: HomecomingSectionCopy.playSong(track.displayTitle),
                  onPressed: play,
                  style: IconButton.styleFrom(
                    foregroundColor: colors.playbackControl,
                    fixedSize: const Size.square(playDisc),
                    minimumSize: const Size.square(playDisc),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.padded,
                    side: BorderSide(color: colors.playbackControl, width: 1.5),
                  ),
                  iconSize: 22,
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Between the lead article and the index: a light double hairline, as
/// under Music Headlines' lead story.
class _LeadBreak extends StatelessWidget {
  const _LeadBreak();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Column(
      key: const ValueKey<String>('homecoming-heavy-break'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 1,
          color: colors.textSecondary.withValues(alpha: 0.55),
        ),
        const SizedBox(height: 2),
        Container(height: 1, color: colors.divider),
      ],
    );
  }
}

/// A song in the index, one per row across the section: an upright index
/// numeral ("02"), the song's compact artwork (App Update 1.4; the shared
/// artwork resolver and placeholder, left out only where the text would get
/// too narrow), the title (two lines before it is shortened, more as text
/// grows), the artist and the facts, and (as decoration, up to 1.3x text) a
/// small play glyph showing that a tap plays it.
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

  /// The compact artwork beside the numeral (App Update 1.4).
  static const double artSize = 40;

  /// Between the artwork and the text.
  static const double artGap = 10;

  /// The artwork is left out when the text beside it would be narrower
  /// than this at 1.0x text (more as text grows, at half the text's rate):
  /// on narrow screens and at large text the words come first, so a long
  /// title keeps its two lines.
  static const double minTextWidthWithArt = 200;

  /// Whether a row in [width] (numeral already scaled to [numeral]) shows
  /// its artwork, at the text size of [scaler].
  static bool showsArt({
    required double width,
    required double numeral,
    required TextScaler scaler,
  }) =>
      width - numeral - numeralGap - artSize - artGap >=
      minTextWidthWithArt * (1 + (scaler.scale(1) - 1) / 2);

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
    final withArt = showsArt(width: width, numeral: numeral, scaler: scaler);
    final textWidth =
        width - numeral - numeralGap - (withArt ? artSize + artGap : 0);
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
                  if (withArt) ...[
                    // Decoration: the row's label already names the song.
                    ExcludeSemantics(
                      child: SonusArtworkImage(
                        key: ValueKey<String>(
                          'homecoming-heavy-art-${entry.rank}',
                        ),
                        path: track.artworkPath,
                        size: artSize,
                      ),
                    ),
                    const SizedBox(width: artGap),
                  ],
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
                          oneLine: withArt,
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
    this.oneLine = false,
  });

  static const double _factSpacing = 10;

  final HeavyRotationEntry entry;
  final HeavyRotationSnapshot snapshot;
  final bool momentum;
  final double width;
  final bool large;

  /// Prefer the short momentum form when it keeps both facts on one line.
  final bool oneLine;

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
    final monthText = HomecomingSectionCopy.heavyMonthStreams(
      entry.monthStreams,
      snapshot,
    );
    final monthStyle = base?.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w700,
    );
    String recentText() {
      final full = HomecomingSectionCopy.lastSevenDaysStreams(
        entry.recentStreams,
      );
      final short = HomecomingSectionCopy.lastSevenDays(entry.recentStreams);
      double widthOf(String text, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final measured = painter.width;
        painter.dispose();
        return measured;
      }

      final fullWidth = widthOf(full, recentStyle) + iconSize + 3;
      if (oneLine) {
        // App Update 1.4 (index rows beside artwork): the short form when
        // it keeps both facts on one line and the long one would not.
        final room = width - widthOf(monthText, monthStyle) - _factSpacing;
        if (fullWidth > room &&
            widthOf(short, recentStyle) + iconSize + 3 <= room) {
          return _keepPeriodTogether(short);
        }
      }
      return _keepPeriodTogether(fullWidth <= width ? full : short);
    }

    return Wrap(
      spacing: _factSpacing,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(_keepPeriodTogether(monthText), style: monthStyle),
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
