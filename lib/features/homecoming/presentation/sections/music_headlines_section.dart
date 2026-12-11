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
import 'music_headline_qualifier.dart';

/// 04 Music Headlines (D8): the newest Sonus Daily and PulsePop stories,
/// exactly as published in the Hot 100 Moments feed, as a front page: a
/// lead story, then the next ones. A story opens the Moments story page.
///
/// App Update 1.4: only the newest story of each continuing streak (daily
/// #1 holds and unbroken weekly runs) is listed (HomeHeadlinesAdapter);
/// the deck names only the publishers of the stories shown; and each
/// story's dateline says which chart its claim is on
/// (MusicHeadlineQualifier): a weekly story's week compact on screen
/// ("Week of Nov 22–28") and in full for screen readers. The stories
/// themselves are untouched.
class MusicHeadlinesSection extends StatelessWidget {
  const MusicHeadlinesSection({
    super.key,
    required this.number,
    this.issue,
    required this.state,
    required this.actions,
    required this.now,
    this.toLocal,
  });

  final int number;

  /// The issue for the running head ("December 2026 issue").
  final String? issue;
  final HomeSectionState<List<HomeHeadline>> state;
  final HomecomingActions actions;

  /// For each story's age, and whether a weekly story's week needs its
  /// year.
  final DateTime now;

  /// Places a weekly story's chart week in local time (device local time
  /// when null), as the Hot 100 Bulletin does.
  final DateTime Function(DateTime instant)? toLocal;

  /// Everything this section shows that depends on [now]: each story's
  /// qualifier, age and spoken age. Home keeps the section as it is while
  /// these (and its other inputs) are unchanged.
  static List<String?> nowDependentText(
    HomeSectionState<List<HomeHeadline>> state, {
    required DateTime now,
    DateTime Function(DateTime instant)? toLocal,
  }) => [
    for (final headline in state.value ?? const <HomeHeadline>[]) ...[
      _qualifier(headline, now, toLocal),
      momentAge(headline.occurredAt, now),
      momentAgeSpoken(headline.occurredAt, now),
    ],
  ];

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
      caption: ready
          ? HomecomingSectionCopy.headlinesCaptionFor(
              sonusDaily: headlines.any(
                (h) => h.publisher == MomentPublisher.sonusDaily,
              ),
              pulsePop: headlines.any(
                (h) => h.publisher == MomentPublisher.pulsePop,
              ),
              sonusBase: headlines.any(
                (h) => h.publisher == MomentPublisher.sonusBase,
              ),
            )
          : HomecomingSectionCopy.headlinesCaption,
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
                _Lead(
                  headline: headlines.first,
                  actions: actions,
                  now: now,
                  toLocal: toLocal,
                ),
                if (headlines.length > 1) const _StoryBreak(),
                for (final (i, headline) in headlines.skip(1).indexed) ...[
                  if (i > 0) Divider(height: 1, color: colors.divider),
                  _Story(
                    headline: headline,
                    actions: actions,
                    now: now,
                    toLocal: toLocal,
                  ),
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
    // App Update 1.6: Sonus Base reads in the text colour, apart from both.
    MomentPublisher.sonusBase => colors.textPrimary,
  };
}

typedef _ToLocal = DateTime Function(DateTime instant)?;

/// The qualifier shown: a weekly story's week in compact form.
String? _qualifier(HomeHeadline headline, DateTime now, _ToLocal toLocal) =>
    MusicHeadlineQualifier.of(headline.story, now: now, toLocal: toLocal);

/// The story read as one label: a weekly story's week in full.
String _spoken(HomeHeadline headline, DateTime now, _ToLocal toLocal) {
  final qualifier = MusicHeadlineQualifier.spoken(
    headline.story,
    toLocal: toLocal,
  );
  return '${headline.publisher.label}, '
      '${momentAgeSpoken(headline.occurredAt, now)}. '
      '${headline.kicker}. ${qualifier == null ? '' : '$qualifier. '}'
      '${headline.headline}';
}

/// The publisher, the kicker, which chart the claim is on, and the age, in
/// small capitals.
class _Dateline extends StatelessWidget {
  const _Dateline({
    required this.headline,
    required this.now,
    required this.toLocal,
  });

  final HomeHeadline headline;
  final DateTime now;
  final _ToLocal toLocal;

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
          if (_qualifier(headline, now, toLocal) case final qualifier?)
            TextSpan(
              text: '  ·  ${_unbroken(qualifier.toUpperCase())}',
              style: caps.copyWith(color: colors.textPrimary),
            ),
          TextSpan(
            // The age stays with the item before it, never alone on a line.
            text:
                '  ·  '
                '${momentAge(headline.occurredAt, now).toUpperCase()}',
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
    required this.toLocal,
  });

  final HomeHeadline headline;
  final HomecomingActions actions;
  final DateTime now;
  final _ToLocal toLocal;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final image = headline.story.visual.left;
    final path = image.path?.trim();
    return Semantics(
      button: true,
      label: _spoken(headline, now, toLocal),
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
              _Dateline(headline: headline, now: now, toLocal: toLocal),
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
    required this.toLocal,
  });

  final HomeHeadline headline;
  final HomecomingActions actions;
  final DateTime now;
  final _ToLocal toLocal;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return Semantics(
      button: true,
      label: _spoken(headline, now, toLocal),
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
                _Dateline(headline: headline, now: now, toLocal: toLocal),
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

/// [text] kept on one line: no-break spaces, and a word joiner after each
/// en dash, so a week such as "WEEK OF DEC 4–10" never wraps inside its
/// range (screen readers get the full period separately).
String _unbroken(String text) =>
    text.replaceAll(' ', ' ').replaceAll('–', '–⁠');
