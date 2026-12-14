import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../application/audio_lab_studio.dart';
import '../../application/studio_preview_player.dart';
import '../../application/studio_waveform_source.dart';
import '../../domain/song_mark.dart';
import '../../domain/studio_repositories.dart';
import '../../domain/studio_time.dart';
import '../widgets/studio_panels.dart';
import '../widgets/studio_waveform_view.dart';
import 'song_highlight_editor_page.dart';

/// A song's Song Highlights (S3): its waveform with every highlight marked,
/// the list of highlights, and adding, editing, previewing and removing
/// them. Nothing here plays through the main player or counts as listening.
class SongHighlightsPage extends StatefulWidget {
  const SongHighlightsPage({
    super.key,
    required this.studio,
    required this.songId,
  });

  final AudioLabStudio studio;
  final String songId;

  @override
  State<SongHighlightsPage> createState() => _SongHighlightsPageState();
}

class _SongHighlightsPageState extends State<SongHighlightsPage> {
  StudioSong? _song;
  StudioWaveform? _waveform;
  List<SongMark>? _marks;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadWaveform());
  }

  @override
  void dispose() {
    unawaited(widget.studio.preview.stop());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final song = await widget.studio.songs.song(widget.songId);
      final marks = await widget.studio.marks.forSong(widget.songId);
      if (!mounted) return;
      setState(() {
        _song = song;
        _marks = marks;
        _failed = false;
      });
    } catch (error, stackTrace) {
      _log('loading Song Highlights', error, stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _loadWaveform() async {
    final waveform = await widget.studio.waveforms.waveformOf(widget.songId);
    if (mounted) setState(() => _waveform = waveform);
  }

  int? get _durationMs => switch (_waveform) {
    StudioWaveformReady(:final peaks) => peaks.durationMs,
    _ => _song?.durationMs,
  };

  Future<void> _edit([SongMark? mark]) async {
    final song = _song;
    if (song == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: 'audio-lab/song-highlight-editor'),
        builder: (_) => SongHighlightEditorPage(
          studio: widget.studio,
          song: song,
          waveform: _waveform,
          durationMs: _durationMs,
          existing: mark,
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _remove(SongMark mark) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this Song Highlight?'),
        content: Text(
          '${mark.displayTitle} (${mark.timeLabel}) will be removed. The '
          'song itself is not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('song-highlight-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.studio.marks.delete(mark.id);
      messenger.showSnackBar(
        const SnackBar(content: Text('Song Highlight removed.')),
      );
    } catch (error, stackTrace) {
      _log('removing a Song Highlight', error, stackTrace);
      messenger.showSnackBar(
        const SnackBar(content: Text("The highlight couldn't be removed.")),
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final song = _song;
    final marks = _marks;

    return Scaffold(
      key: const ValueKey<String>('song-highlights-page'),
      appBar: AppBar(title: const Text('Song Highlights')),
      body: _failed
          ? StudioLoadFailed(onRetry: () => unawaited(_load()))
          : marks == null
          ? const Center(child: CircularProgressIndicator())
          : song == null
          ? const StudioSongGone()
          : ListView(
              key: const ValueKey<String>('song-highlights-list'),
              padding: EdgeInsets.fromLTRB(
                tokens.metrics.pageGutter,
                tokens.metrics.spaceMd,
                tokens.metrics.pageGutter,
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                StudioSongHeading(song: song),
                SizedBox(height: tokens.metrics.spaceMd),
                StudioWaveformPanel(
                  waveform: _waveform,
                  builder: (context, peaks) => StreamBuilder<Duration?>(
                    stream: widget.studio.preview.positions,
                    builder: (context, position) => StudioWaveformView(
                      peaks: peaks,
                      semanticLabel: highlightsWaveformLabel(
                        song,
                        peaks,
                        marks,
                      ),
                      markers: [
                        for (final mark in marks)
                          StudioWaveformMarker(mark.startMs, mark.endMs),
                      ],
                      playheadMs: position.data?.inMilliseconds,
                    ),
                  ),
                ),
                SizedBox(height: tokens.metrics.spaceMd),
                if (!widget.studio.preview.isAvailable) ...[
                  const StudioNote(
                    icon: Icons.headphones_rounded,
                    text: UnavailableStudioPreviewPlayer.explanation,
                  ),
                  SizedBox(height: tokens.metrics.spaceMd),
                ],
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.icon(
                    key: const ValueKey<String>('song-highlight-add'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => unawaited(_edit()),
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: const Text('Add a Song Highlight'),
                  ),
                ),
                SizedBox(height: tokens.metrics.spaceLg),
                if (marks.isEmpty)
                  Text(
                    'No Song Highlights yet. Save the passages you love, '
                    'with their times and your notes.',
                    key: const ValueKey<String>('song-highlights-empty'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: tokens.colors.textSecondary,
                    ),
                  ),
                for (final mark in marks) ...[
                  _HighlightCard(
                    mark: mark,
                    preview: widget.studio.preview,
                    onEdit: () => unawaited(_edit(mark)),
                    onRemove: () => unawaited(_remove(mark)),
                  ),
                  SizedBox(height: tokens.metrics.spaceMd),
                ],
              ],
            ),
    );
  }

  static void _log(String step, Object error, StackTrace stackTrace) =>
      developer.log(
        'Audio Lab: $step failed.',
        name: 'sonus.audio_lab',
        error: error,
        stackTrace: stackTrace,
      );
}

/// The words a screen reader hears for a Song Highlights waveform.
String highlightsWaveformLabel(
  StudioSong song,
  StudioPeaks peaks,
  List<SongMark> marks,
) {
  final count = marks.length;
  return 'Waveform of ${song.title}, ${StudioTime.spoken(peaks.durationMs)} '
      'long, with ${count == 0
          ? 'no Song Highlights'
          : count == 1
          ? '1 Song Highlight'
          : '$count Song Highlights'}';
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.mark,
    required this.preview,
    required this.onEdit,
    required this.onRemove,
  });

  final SongMark mark;
  final StudioPreviewPlayer preview;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final note = mark.note;

    return SonusSurfaceCard(
      key: ValueKey<String>('song-highlight-${mark.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mark.displayTitle,
                  style: textTheme.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Semantics(
                  label: mark.isRange
                      ? 'Passage ${mark.spokenTime}'
                      : 'Point ${mark.spokenTime}',
                  excludeSemantics: true,
                  child: Text(
                    '${mark.isRange ? 'Passage' : 'Point'} · ${mark.timeLabel}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (note != null) ...[
                  SizedBox(height: tokens.metrics.spaceXs),
                  Text(
                    note,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ],
                if (mark.isPreferredPreview) ...[
                  SizedBox(height: tokens.metrics.spaceXs),
                  const StudioTag(
                    icon: Icons.star_rounded,
                    text: 'Preferred preview',
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: tokens.metrics.spaceSm),
          Wrap(
            spacing: tokens.metrics.spaceXs,
            runSpacing: tokens.metrics.spaceXs,
            children: [
              if (preview.isAvailable)
                StudioPreviewControl(
                  player: preview,
                  request: StudioPreviewRequest(
                    songId: mark.songId,
                    startMs: mark.startMs,
                    endMs: mark.endMs,
                  ),
                ),
              TextButton.icon(
                key: ValueKey<String>('song-highlight-edit-${mark.id}'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: Text(
                  'Edit',
                  semanticsLabel: 'Edit ${mark.displayTitle}',
                ),
              ),
              TextButton.icon(
                key: ValueKey<String>('song-highlight-remove-${mark.id}'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(
                  'Remove',
                  semanticsLabel: 'Remove ${mark.displayTitle}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
