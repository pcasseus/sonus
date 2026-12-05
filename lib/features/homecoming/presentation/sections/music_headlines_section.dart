import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../charts/presentation/editorial/moment_publisher.dart';
import '../../../charts/presentation/editorial/moment_visuals.dart';
import '../../../charts/presentation/news/moment_story_format.dart';
import '../../application/models/home_headline.dart';
import '../../application/models/home_section_state.dart';
import '../navigation/homecoming_actions.dart';
import 'homecoming_section_copy.dart';
import 'homecoming_section_frame.dart';

/// 04 Music Headlines (D8): the newest Sonus Daily and PulsePop stories,
/// exactly as published in the Hot 100 Moments feed, as a front page: a
/// lead story, then the next ones. A story opens the Moments story page.
class MusicHeadlinesSection extends StatelessWidget {
  const MusicHeadlinesSection({
    super.key,
    required this.number,
    this.issue,
    required this.state,
    required this.actions,
    required this.now,
  });

  final int number;

  /// The issue for the running head ("December 2026 issue").
  final String? issue;
  final HomeSectionState<List<HomeHeadline>> state;
  final HomecomingActions actions;

  /// For each story's age.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final headlines = state.value;
    final ready = state.isReady && headlines != null && headlines.isNotEmpty;
    final colors = SonusTheme.of(context).colors;
    return HomecomingSectionFrame(
      key: const ValueKey<String>('homecoming-section-headlines'),
      number: number,
      issue: issue,
      title: HomecomingSectionCopy.headlinesTitle,
      caption: HomecomingSectionCopy.headlinesCaption,
      child: !ready
          ? HomecomingSectionNotice(
              phase: state.phase,
              title: HomecomingSectionCopy.headlinesTitle,
              empty: HomecomingSectionCopy.headlinesEmpty,
              failed: HomecomingSectionCopy.headlinesFailed,
              unavailable: HomecomingSectionCopy.headlinesUnavailable,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Lead(headline: headlines.first, actions: actions, now: now),
                if (headlines.length > 1) const _StoryBreak(),
                for (final (i, headline) in headlines.skip(1).indexed) ...[
                  if (i > 0) Divider(height: 1, color: colors.divider),
                  _Story(headline: headline, actions: actions, now: now),
                ],
              ],
            ),
    );
  }
}

/// Between the lead story and the next ones: space and a light double
/// hairline, so the lead reads as the front-page story.
class _StoryBreak extends StatelessWidget {
  const _StoryBreak();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Padding(
      key: const ValueKey<String>('homecoming-headlines-break'),
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 1,
            color: colors.textSecondary.withValues(alpha: 0.55),
          ),
          const SizedBox(height: 2),
          Container(height: 1, color: colors.divider),
        ],
      ),
    );
  }
}

Color _publisherColor(BuildContext context, MomentPublisher publisher) {
  final colors = SonusTheme.of(context).colors;
  return switch (publisher) {
    MomentPublisher.sonusDaily => colors.accentPrimary,
    MomentPublisher.pulsePop => colors.accentSecondary,
  };
}

String _spoken(HomeHeadline headline, DateTime now) =>
    '${headline.publisher.label}, ${momentAgeSpoken(headline.occurredAt, now)}. '
    '${headline.kicker}. ${headline.headline}';

/// The publisher, the kicker and the age, in small capitals.
class _Dateline extends StatelessWidget {
  const _Dateline({required this.headline, required this.now});

  final HomeHeadline headline;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final caps = HomecomingSectionType.caps;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: headline.publisher.label.toUpperCase(),
            style: caps.copyWith(
              color: _publisherColor(context, headline.publisher),
            ),
          ),
          TextSpan(
            text: '  ·  ${headline.kicker.toUpperCase()}',
            style: caps.copyWith(color: colors.textPrimary),
          ),
          TextSpan(
            text: '  ·  ${momentAge(headline.occurredAt, now).toUpperCase()}',
            style: caps.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Lead extends StatelessWidget {
  const _Lead({
    required this.headline,
    required this.actions,
    required this.now,
  });

  final HomeHeadline headline;
  final HomecomingActions actions;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final image = headline.story.visual.left;
    final path = image.path?.trim();
    return Semantics(
      button: true,
      label: _spoken(headline, now),
      hint: 'Opens the story',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>('homecoming-headline-${headline.id}'),
        borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        onTap: () => actions.openStory(context, headline),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Dateline(headline: headline, now: now),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      headline.headline,
                      textScaler: HomecomingSectionType.displayScaler(context),
                      style: HomecomingSectionType.headlineFor(
                        headline.headline,
                      ).copyWith(color: colors.textPrimary),
                    ),
                  ),
                  if (path != null && path.isNotEmpty) ...[
                    const SizedBox(width: 14),
                    SonusArtworkImage(
                      path: path,
                      size: 84,
                      circular: image.kind == MomentImageKind.portrait,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Story extends StatelessWidget {
  const _Story({
    required this.headline,
    required this.actions,
    required this.now,
  });

  final HomeHeadline headline;
  final HomecomingActions actions;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Semantics(
      button: true,
      label: _spoken(headline, now),
      hint: 'Opens the story',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>('homecoming-headline-${headline.id}'),
        onTap: () => actions.openStory(context, headline),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Dateline(headline: headline, now: now),
                const SizedBox(height: 6),
                Text(
                  headline.headline,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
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
