import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../player/application/services/track_analysis/track_analysis_result.dart';
import '../../application/studio_preview_player.dart';
import '../../application/studio_waveform_source.dart';
import '../../domain/studio_repositories.dart';

/// A short message with an icon, read as one item; never colour alone.
class StudioNote extends StatelessWidget {
  const StudioNote({
    super.key,
    required this.icon,
    required this.text,
    this.emphasis = false,
  });

  final IconData icon;
  final String text;

  /// A warning: the icon and text use the primary text colour and the text
  /// is bold, so it stands out without relying on colour.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final color = emphasis
        ? tokens.colors.textPrimary
        : tokens.colors.textSecondary;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 20, color: color)),
          SizedBox(width: tokens.metrics.spaceSm),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: emphasis ? FontWeight.w700 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The waveform area: the waveform when its analysis is cached, otherwise
/// an honest explanation of why there is none (S2). Audio Lab never starts
/// an analysis itself: Sonus analyses a song while it plays (F1-2).
class StudioWaveformPanel extends StatelessWidget {
  const StudioWaveformPanel({
    super.key,
    required this.waveform,
    required this.builder,
  });

  /// Null while it loads.
  final StudioWaveform? waveform;
  final Widget Function(BuildContext context, StudioPeaks peaks) builder;

  /// What Audio Lab says when there is no waveform to show.
  static String explain(StudioWaveform waveform) => switch (waveform) {
    StudioWaveformReady() => '',
    StudioWaveformNotAnalysed() =>
      'No waveform yet. Sonus analyses a song while it plays: play this '
          'song, and its waveform appears here.',
    StudioWaveformNotCacheable() =>
      'Sonus cannot keep a waveform for this recording yet. Waveforms are '
          "kept for MP3 files that haven't changed since your library last "
          'scanned them.',
    StudioWaveformFailed() =>
      "Sonus couldn't read this recording's audio, so it has no waveform.",
    StudioWaveformUnavailable(:final reason) => switch (reason) {
      TrackAnalysisUnavailableReason.noFile =>
        'This song has no audio file on this device.',
      TrackAnalysisUnavailableReason.sourceMissing =>
        "This song's file can't be found right now.",
      TrackAnalysisUnavailableReason.permissionDenied =>
        "Sonus isn't allowed to read this song's file.",
      _ => "The waveform can't be shown right now.",
    },
  };

  @override
  Widget build(BuildContext context) {
    final waveform = this.waveform;
    final tokens = SonusTheme.of(context);
    if (waveform == null) {
      return const SizedBox(
        key: ValueKey<String>('studio-waveform-loading'),
        height: 64,
        child: Center(
          child: CircularProgressIndicator(
            semanticsLabel: 'Loading the waveform',
          ),
        ),
      );
    }
    if (waveform case StudioWaveformReady(:final peaks, :final partial)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          builder(context, peaks),
          if (partial) ...[
            SizedBox(height: tokens.metrics.spaceXs),
            const StudioNote(
              key: ValueKey<String>('studio-waveform-partial'),
              icon: Icons.info_outline_rounded,
              text:
                  "Part of this recording couldn't be analysed, so its "
                  'waveform may be incomplete.',
            ),
          ],
        ],
      );
    }
    return StudioNote(
      key: const ValueKey<String>('studio-waveform-missing'),
      icon: Icons.graphic_eq_rounded,
      text: explain(waveform),
    );
  }
}

/// Plays a range through the [StudioPreviewPlayer], never through the
/// main player, so a preview never counts as listening (proposed D3 rule
/// A8). Where previews are not available yet it says so instead of
/// offering a control.
class StudioPreviewControl extends StatelessWidget {
  const StudioPreviewControl({
    super.key,
    required this.player,
    required this.request,
    this.label = 'Preview',
  });

  final StudioPreviewPlayer player;

  /// Null when the current values cannot be previewed.
  final StudioPreviewRequest? request;
  final String label;

  @override
  Widget build(BuildContext context) {
    if (!player.isAvailable) {
      return const StudioNote(
        key: ValueKey<String>('studio-preview-unavailable'),
        icon: Icons.headphones_rounded,
        text: UnavailableStudioPreviewPlayer.explanation,
      );
    }
    return StreamBuilder<Duration?>(
      stream: player.positions,
      builder: (context, snapshot) {
        final playing = snapshot.data != null;
        final request = this.request;
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.tonalIcon(
            key: const ValueKey<String>('studio-preview-button'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: playing
                ? () => unawaited(_run(context, player.stop))
                : request == null
                ? null
                : () => unawaited(_run(context, () => player.play(request))),
            icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
            label: Text(playing ? 'Stop preview' : label),
          ),
        );
      },
    );
  }

  static Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await action();
    } catch (error, stackTrace) {
      developer.log(
        'Audio Lab: a preview failed.',
        name: 'sonus.audio_lab',
        error: error,
        stackTrace: stackTrace,
      );
      messenger?.showSnackBar(
        const SnackBar(content: Text("The preview couldn't play.")),
      );
    }
  }
}

/// The song being worked on: its title and artist.
class StudioSongHeading extends StatelessWidget {
  const StudioSongHeading({super.key, required this.song});

  final StudioSong song;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            song.title,
            key: const ValueKey<String>('studio-song-title'),
            style: textTheme.titleLarge?.copyWith(
              color: tokens.colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (song.artistName.isNotEmpty)
            Text(
              song.artistName,
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }
}

/// A small label with an icon and words (never colour alone).
class StudioTag extends StatelessWidget {
  const StudioTag({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.textSecondary),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(icon, size: 16, color: colors.textPrimary),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                text,
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(color: colors.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A page whose song could not be loaded, with a way to try again.
class StudioLoadFailed extends StatelessWidget {
  const StudioLoadFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("This song's details couldn't be loaded."),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// A page whose song was deleted or merged away meanwhile.
class StudioSongGone extends StatelessWidget {
  const StudioSongGone({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text('This song is no longer in your library.'),
    ),
  );
}
