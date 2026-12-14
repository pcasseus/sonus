import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../application/audio_lab_studio.dart';
import 'studio_song_picker_page.dart';

/// Audio Lab (App Update 1.7, N1): the creative workspace the header opens,
/// never a dock destination.
///
/// S3/S4: Song Highlights and Audio Edits open here (choose a song, then
/// work on it). The other tools arrive in later tickets, so each is listed
/// with what it will do and marked as coming later; those cannot be opened
/// yet. Nothing here changes an audio file. Automatic playback options are
/// not Audio Lab's: they live in Settings → Audio & Playback (D1).
class AudioLabPage extends StatelessWidget {
  const AudioLabPage({super.key, this.studio});

  /// The studio to work with; by default the one the library scope
  /// provides ([AudioLabStudio.maybeOf]).
  final AudioLabStudio? studio;

  /// The tools that open now (D2 names), with the song tool each opens.
  static const List<(AudioLabTool, StudioTool)> availableTools = [
    (
      AudioLabTool(
        key: 'audio-lab-tool-song-highlights',
        icon: Icons.bookmark_border_rounded,
        title: 'Song Highlights',
        description:
            'Save the passages you love, with their times and your notes.',
      ),
      StudioTool.songHighlights,
    ),
    (
      AudioLabTool(
        key: 'audio-lab-tool-audio-edits',
        icon: Icons.content_cut_rounded,
        title: 'Audio Edits',
        description:
            'Trim a song and shape your own edits of it on its waveform. '
            'The original file is never changed.',
      ),
      StudioTool.audioEdits,
    ),
  ];

  /// The tools on their way, in the order they are planned (D2 names).
  static const List<AudioLabTool> upcomingTools = [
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
    final studio = this.studio ?? AudioLabStudio.maybeOf(context);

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
            'A space for working creatively with your songs. What you make '
            'here is saved alongside your songs; your audio files are never '
            'changed. More tools arrive in later updates.',
            key: const ValueKey<String>('audio-lab-intro'),
            style: textTheme.bodyLarge?.copyWith(
              color: tokens.colors.textPrimary,
            ),
          ),
          SizedBox(height: metrics.spaceXl),
          const _SectionHeading('Your tools'),
          for (final (tool, songTool) in availableTools) ...[
            _OpenToolCard(
              tool: tool,
              onOpen: studio == null
                  ? null
                  : () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          settings: RouteSettings(
                            name: 'audio-lab/${songTool.name}/songs',
                          ),
                          builder: (_) => StudioSongPickerPage(
                            studio: studio,
                            tool: songTool,
                          ),
                        ),
                      ),
                    ),
            ),
            SizedBox(height: metrics.spaceMd),
          ],
          SizedBox(height: metrics.spaceMd),
          const _SectionHeading('Coming later'),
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

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: tokens.metrics.spaceXs,
        bottom: tokens.metrics.spaceSm,
      ),
      child: Semantics(
        container: true,
        header: true,
        child: Text(
          text,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: tokens.colors.textSecondary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }
}

/// A tool that opens now: one button, read as its title and what it does.
/// [onOpen] is null where no studio is provided; the card then says it
/// cannot be opened here.
class _OpenToolCard extends StatelessWidget {
  const _OpenToolCard({required this.tool, required this.onOpen});

  final AudioLabTool tool;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(tokens.metrics.cardRadius);

    // One node: the card's words and its tap, read as a button.
    return MergeSemantics(
      child: Semantics(
        button: onOpen != null,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey<String>(tool.key),
            borderRadius: radius,
            onTap: onOpen,
            child: SonusSurfaceCard(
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
                        if (onOpen == null) ...[
                          SizedBox(height: tokens.metrics.spaceSm),
                          Text(
                            "Can't be opened here.",
                            style: textTheme.labelMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onOpen != null)
                    ExcludeSemantics(
                      child: Icon(
                        Icons.chevron_right_rounded,
                        color: colors.textPrimary,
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
