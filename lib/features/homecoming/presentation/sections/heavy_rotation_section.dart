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
/// month, last month's list, labelled with that month. The leader gets a
/// feature; the rest form a numbered index (two columns when there is
/// room). A tap plays the song with the list as its queue; a long press
/// (or the screen reader's action) opens the song's actions.
class HeavyRotationSection extends StatelessWidget {
  const HeavyRotationSection({
    super.key,
    required this.number,
    required this.state,
    required this.actions,
  });

  final int number;
  final HomeSectionState<HeavyRotationSnapshot> state;
  final HomecomingActions actions;

  /// The index uses two columns when the section is at least this wide (a
  /// 360 dp phone) and text is at most 1.3x; otherwise one.
  static const double twoColumnMinWidth = 320;

  @override
  Widget build(BuildContext context) {
    final snapshot = state.value;
    final ready = state.isReady && snapshot != null;
    return HomecomingSectionFrame(
      key: const ValueKey<String>('homecoming-section-heavy'),
      number: number,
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns =
            constraints.maxWidth >= HeavyRotationSection.twoColumnMinWidth &&
                scale <= 1.3
            ? 2
            : 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Lead(
              entry: entries.first,
              queue: queue,
              momentum: momentum,
              actions: actions,
            ),
            if (rest.isNotEmpty) ...[
              const SizedBox(height: 16),
              Divider(height: 1, color: colors.divider),
              const SizedBox(height: 4),
              if (columns == 1)
                for (final entry in rest)
                  _IndexEntry(
                    entry: entry,
                    queue: queue,
                    momentum: momentum,
                    actions: actions,
                  )
              else
                _TwoColumns(
                  children: [
                    for (final entry in rest)
                      _IndexEntry(
                        entry: entry,
                        queue: queue,
                        momentum: momentum,
                        actions: actions,
                      ),
                  ],
                ),
            ],
          ],
        );
      },
    );
  }
}

/// Two columns read down the left, then down the right (2-6, 7-10), as a
/// magazine index; screen readers follow the same order.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final half = (children.length + 1) ~/ 2;
    final colors = SonusTheme.of(context).colors;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: Column(children: children.take(half).toList())),
          VerticalDivider(width: 17, thickness: 1, color: colors.divider),
          Expanded(child: Column(children: children.skip(half).toList())),
        ],
      ),
    );
  }
}

String _spoken(HeavyRotationEntry entry, {required bool momentum}) {
  final track = entry.track;
  return [
    'Number ${entry.rank}, ${track.displayTitle} by ${track.artistName}',
    HomecomingSectionCopy.streams(entry.monthStreams),
    if (momentum && entry.recentStreams > 0)
      HomecomingSectionCopy.lastSevenDays(entry.recentStreams),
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

class _Lead extends StatelessWidget {
  const _Lead({
    required this.entry,
    required this.queue,
    required this.momentum,
    required this.actions,
  });

  final HeavyRotationEntry entry;
  final List<LibraryTrack> queue;
  final bool momentum;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final track = entry.track;
    final display = HomecomingSectionType.displayScaler(context);
    final width = MediaQuery.sizeOf(context).width;
    final art = width < 360 ? 112.0 : 136.0;
    return Semantics(
      button: entry.isPlayable,
      label: _spoken(entry, momentum: momentum),
      hint: entry.isPlayable ? 'Plays ${track.displayTitle}' : null,
      excludeSemantics: true,
      customSemanticsActions: entry.isPlayable
          ? _moreAction(context, actions, track, queue)
          : null,
      child: InkWell(
        key: ValueKey<String>('homecoming-heavy-${entry.rank}'),
        borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        onTap: entry.isPlayable
            ? () => unawaited(actions.playInContext(context, track, queue))
            : null,
        onLongPress: entry.isPlayable
            ? () => unawaited(actions.showTrackActions(context, track, queue))
            : null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: entry.isPlayable ? 1 : 0.5,
              child: SonusArtworkImage(path: track.artworkPath, size: art),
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
                      fontSize: 48,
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
                  _Facts(entry: entry, momentum: momentum, large: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IndexEntry extends StatelessWidget {
  const _IndexEntry({
    required this.entry,
    required this.queue,
    required this.momentum,
    required this.actions,
  });

  final HeavyRotationEntry entry;
  final List<LibraryTrack> queue;
  final bool momentum;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    final track = entry.track;
    final muted = entry.isPlayable ? 1.0 : 0.5;
    return Semantics(
      button: entry.isPlayable,
      label: _spoken(entry, momentum: momentum),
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
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Opacity(
              opacity: muted,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 30),
                    child: Text(
                      '${entry.rank}',
                      maxLines: 1,
                      softWrap: false,
                      textScaler: HomecomingSectionType.displayScaler(context),
                      style: HomecomingSectionType.rank.copyWith(
                        fontSize: 22,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          track.artistName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _Facts(entry: entry, momentum: momentum),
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

/// "31 streams", and momentum "↗ 9 in the last 7 days" this month only.
class _Facts extends StatelessWidget {
  const _Facts({
    required this.entry,
    required this.momentum,
    this.large = false,
  });

  final HeavyRotationEntry entry;
  final bool momentum;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final textTheme = Theme.of(context).textTheme;
    final base = (large ? textTheme.labelLarge : textTheme.labelSmall)
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final recent = momentum && entry.recentStreams > 0;
    return Wrap(
      spacing: 10,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          HomecomingSectionCopy.streams(entry.monthStreams),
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
                size: MediaQuery.textScalerOf(context).scale(large ? 16 : 13),
                color: colors.accentPrimary,
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  HomecomingSectionCopy.lastSevenDays(entry.recentStreams),
                  style: base?.copyWith(color: colors.textSecondary),
                ),
              ),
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
