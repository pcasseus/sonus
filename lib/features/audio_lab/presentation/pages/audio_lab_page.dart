import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';

/// Audio Lab (App Update 1.7, N1): the creative workspace the header opens,
/// never a dock destination.
///
/// This is the workspace's foundation. Its tools arrive in later tickets,
/// so each is listed with what it will do and marked as coming later; none
/// of them can be opened yet, and nothing here changes a song. Automatic
/// playback options are not Audio Lab's: they live in Settings → Audio &
/// Playback (D1).
class AudioLabPage extends StatelessWidget {
  const AudioLabPage({super.key});

  /// The tools on their way, in the order they are planned (D2 names).
  static const List<AudioLabTool> upcomingTools = [
    AudioLabTool(
      key: 'audio-lab-tool-audio-edits',
      icon: Icons.content_cut_rounded,
      title: 'Audio Edits',
      description:
          'Trim a song and shape your own edits of it on its waveform. '
          'The original file is never changed.',
    ),
    AudioLabTool(
      key: 'audio-lab-tool-song-highlights',
      icon: Icons.bookmark_border_rounded,
      title: 'Song Highlights',
      description:
          'Save the passages you love, with their times and your notes.',
    ),
    AudioLabTool(
      key: 'audio-lab-tool-lyrics-studio',
      icon: Icons.lyrics_outlined,
      title: 'Lyrics Studio',
      description: 'Write, correct and time the lyrics of your songs.',
    ),
    AudioLabTool(
      key: 'audio-lab-tool-transitions',
      icon: Icons.swap_horiz_rounded,
      title: 'Transitions',
      description:
          'Shape by hand how one song hands over to the next, when you '
          'want to.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final metrics = tokens.metrics;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      key: const ValueKey<String>('audio-lab-page'),
      appBar: AppBar(title: const Text('Audio Lab')),
      body: ListView(
        key: const ValueKey<String>('audio-lab-list'),
        padding: EdgeInsets.fromLTRB(
          metrics.pageGutter,
          metrics.spaceLg,
          metrics.pageGutter,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            'A space for working creatively with your songs. Its tools are '
            'being built and arrive in later updates; nothing here changes '
            'your music yet.',
            key: const ValueKey<String>('audio-lab-intro'),
            style: textTheme.bodyLarge?.copyWith(
              color: tokens.colors.textPrimary,
            ),
          ),
          SizedBox(height: metrics.spaceXl),
          Padding(
            padding: EdgeInsets.only(
              left: metrics.spaceXs,
              bottom: metrics.spaceSm,
            ),
            child: Semantics(
              container: true,
              header: true,
              child: Text(
                'Coming later',
                style: textTheme.titleSmall?.copyWith(
                  color: tokens.colors.textSecondary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ),
          for (final tool in upcomingTools) ...[
            _ToolCard(tool: tool),
            SizedBox(height: metrics.spaceMd),
          ],
          SizedBox(height: metrics.spaceMd),
          const _PlaybackPointer(),
        ],
      ),
    );
  }
}

/// A tool Audio Lab will offer.
@immutable
class AudioLabTool {
  const AudioLabTool({
    required this.key,
    required this.icon,
    required this.title,
    required this.description,
  });

  final String key;
  final IconData icon;
  final String title;
  final String description;
}

/// One upcoming tool: what it will do and that it is coming later. Not a
/// button: it has no action, so it never looks or reads as one.
class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.tool});

  final AudioLabTool tool;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;

    return SonusSurfaceCard(
      key: ValueKey<String>(tool.key),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Icon(tool.icon, color: colors.textPrimary, size: 28),
            ),
            SizedBox(width: tokens.metrics.spaceLg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tool.title,
                    style: textTheme.titleMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: tokens.metrics.spaceXs),
                  Text(
                    tool.description,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  SizedBox(height: tokens.metrics.spaceSm),
                  const _ComingLaterTag(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Coming later", in words and with an icon, never by colour alone.
class _ComingLaterTag extends StatelessWidget {
  const _ComingLaterTag();

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.schedule_rounded,
                size: 16,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Coming later',
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Points to where automatic playback options live, so they are not
/// looked for here.
class _PlaybackPointer extends StatelessWidget {
  const _PlaybackPointer();

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;

    return MergeSemantics(
      child: Row(
        key: const ValueKey<String>('audio-lab-playback-pointer'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Icon(
              Icons.info_outline_rounded,
              size: 20,
              color: colors.textSecondary,
            ),
          ),
          SizedBox(width: tokens.metrics.spaceSm),
          Expanded(
            child: Text(
              'Automatic playback options are in Settings → Audio & '
              'Playback.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
