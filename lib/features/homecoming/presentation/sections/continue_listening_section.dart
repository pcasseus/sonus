import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../application/models/continue_listening.dart';
import '../../application/models/home_section_state.dart';
import '../navigation/homecoming_actions.dart';
import 'homecoming_section_copy.dart';
import 'homecoming_section_frame.dart';

/// 01 Continue Listening (D10): the songs with a genuine resume position,
/// newest first, led by the latest; then recent songs that start from the
/// beginning, under their own clearly labelled heading.
class ContinueListeningSection extends StatelessWidget {
  const ContinueListeningSection({
    super.key,
    required this.number,
    this.issue,
    required this.state,
    required this.actions,
  });

  final int number;

  /// The issue for the running head ("December 2026 issue").
  final String? issue;
  final HomeSectionState<ContinueListeningSnapshot> state;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final snapshot = state.value;
    return HomecomingSectionFrame(
      key: const ValueKey<String>('homecoming-section-continue'),
      number: number,
      issue: issue,
      title: HomecomingSectionCopy.continueTitle,
      caption: HomecomingSectionCopy.continueCaption,
      child: !state.isReady || snapshot == null
          ? HomecomingSectionNotice(
              phase: state.phase,
              title: HomecomingSectionCopy.continueTitle,
              empty: HomecomingSectionCopy.continueEmpty,
              failed: HomecomingSectionCopy.continueFailed,
            )
          : _Body(snapshot: snapshot, actions: actions),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.snapshot, required this.actions});

  final ContinueListeningSnapshot snapshot;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final resumable = snapshot.resumable.toList();
    final fromStart = snapshot.fromStart.toList();
    final lead = resumable.isNotEmpty ? resumable.first : null;
    final rest = resumable.skip(1).toList();
    final colors = SonusTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lead != null) _Lead(item: lead, actions: actions),
        for (final item in rest) ...[
          Divider(height: 1, color: colors.divider),
          _Row(item: item, actions: actions),
        ],
        if (fromStart.isNotEmpty) ...[
          if (lead != null) const SizedBox(height: 22),
          Semantics(
            header: true,
            child: Text(
              HomecomingSectionCopy.playAgainHeading.toUpperCase(),
              style: HomecomingSectionType.caps.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            HomecomingSectionCopy.playAgainNote,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 6),
          for (final (i, item) in fromStart.indexed) ...[
            if (i > 0) Divider(height: 1, color: colors.divider),
            _Row(item: item, actions: actions),
          ],
        ],
      ],
    );
  }
}

/// The latest resumable song, given the most room.
class _Lead extends StatelessWidget {
  const _Lead({required this.item, required this.actions});

  final ContinueListeningItem item;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final track = item.track;
    final position = item.resumePosition ?? Duration.zero;
    final width = MediaQuery.sizeOf(context).width;
    final art = width < 360 ? 92.0 : 112.0;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: HomecomingSectionCopy.resumeSpoken(
                track.displayTitle,
                position,
              ),
              value:
                  '${track.artistName}, '
                  '${HomecomingSectionCopy.resumeAt(position, item.trackDuration)}',
              excludeSemantics: true,
              child: InkWell(
                key: ValueKey<String>('homecoming-continue-${track.songId}'),
                borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
                onTap: () => unawaited(actions.resume(context, item)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        SonusArtworkImage(path: track.artworkPath, size: art),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: _PlayBadge(color: colors.accentPrimary),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            HomecomingSectionCopy.resumeKicker.toUpperCase(),
                            style: HomecomingSectionType.caps.copyWith(
                              color: colors.accentPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            track.displayTitle,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textScaler: HomecomingSectionType.displayScaler(
                              context,
                            ),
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
                          _Progress(
                            position: position,
                            length: item.trackDuration,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            HomecomingSectionCopy.resumeAt(
                              position,
                              item.trackDuration,
                            ),
                            style: textTheme.labelMedium?.copyWith(
                              color: colors.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          HomecomingMoreButton(
            title: track.displayTitle,
            onPressed: () =>
                unawaited(actions.showTrackActions(context, track, [track])),
          ),
        ],
      ),
    );
  }
}

/// Any other song: resumable ones show their position, from-start ones
/// say so in their label.
class _Row extends StatelessWidget {
  const _Row({required this.item, required this.actions});

  final ContinueListeningItem item;
  final HomecomingActions actions;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final track = item.track;
    final textTheme = Theme.of(context).textTheme;
    final position = item.resumePosition;
    final resumable = item.isResumable && position != null;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: resumable
                ? HomecomingSectionCopy.resumeSpoken(
                    track.displayTitle,
                    position,
                  )
                : HomecomingSectionCopy.playAgainSpoken(track.displayTitle),
            value: track.artistName,
            excludeSemantics: true,
            child: InkWell(
              key: ValueKey<String>('homecoming-continue-${track.songId}'),
              onTap: () => unawaited(actions.resume(context, item)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      SonusArtworkImage(path: track.artworkPath, size: 48),
                      const SizedBox(width: 14),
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
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              resumable
                                  ? '${track.artistName} · '
                                        '${HomecomingSectionCopy.resumeAt(position, item.trackDuration)}'
                                  : track.artistName,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            if (resumable) ...[
                              const SizedBox(height: 6),
                              _Progress(
                                position: position,
                                length: item.trackDuration,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        HomecomingMoreButton(
          title: track.displayTitle,
          onPressed: () =>
              unawaited(actions.showTrackActions(context, track, [track])),
        ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.position, required this.length});

  final Duration position;
  final Duration length;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final fraction = length.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: colors.progressInactive),
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: fraction,
              child: ColoredBox(color: colors.progressActive),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayBadge extends StatelessWidget {
  const _PlayBadge({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    final on = ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(Icons.play_arrow_rounded, color: on, size: 22),
    );
  }
}
