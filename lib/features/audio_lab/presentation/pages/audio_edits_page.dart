import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../application/audio_lab_studio.dart';
import '../../application/studio_preview_player.dart';
import '../../application/studio_waveform_source.dart';
import '../../domain/audio_edit.dart';
import '../../domain/studio_repositories.dart';
import '../../domain/studio_time.dart';
import '../widgets/studio_panels.dart';
import '../widgets/studio_waveform_view.dart';
import 'audio_edit_editor_page.dart';

/// What Audio Lab says about the default edit while playback cannot honour
/// it: it depends on the proposed D3 accounting rule A7 (not approved) and
/// the new playback engine (F3).
const String audioEditDefaultExplanation =
    'Sonus still plays the original song for now. Your default edit is '
    'saved, and plays instead once the new playback engine supports Audio '
    'Edits.';

/// A song's Audio Edits (S4): its waveform, every named edit with its trim,
/// fades and gain, which one is the default, and a warning when the song's
/// file has changed since an edit was made. Edits are metadata only: the
/// audio file is never changed.
class AudioEditsPage extends StatefulWidget {
  const AudioEditsPage({super.key, required this.studio, required this.songId});

  final AudioLabStudio studio;
  final String songId;

  @override
  State<AudioEditsPage> createState() => _AudioEditsPageState();
}

class _AudioEditsPageState extends State<AudioEditsPage> {
  StudioSong? _song;
  StudioWaveform? _waveform;
  List<AudioEdit>? _edits;
  Set<String> _signatures = const {};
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
      final edits = await widget.studio.edits.forSong(widget.songId);
      final signatures = await widget.studio.songs.currentSignatures(
        widget.songId,
      );
      if (!mounted) return;
      setState(() {
        _song = song;
        _edits = edits;
        _signatures = signatures;
        _failed = false;
      });
    } catch (error, stackTrace) {
      _log('loading Audio Edits', error, stackTrace);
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

  Future<void> _edit([AudioEdit? edit]) async {
    final song = _song;
    if (song == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: 'audio-lab/audio-edit-editor'),
        builder: (_) => AudioEditEditorPage(
          studio: widget.studio,
          song: song,
          waveform: _waveform,
          durationMs: _durationMs,
          existing: edit,
        ),
      ),
    );
    if (saved == true) await _load();
  }

  Future<void> _run(
    String step,
    Future<void> Function() action, {
    required String done,
    required String failed,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (error, stackTrace) {
      _log(step, error, stackTrace);
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
    await _load();
  }

  Future<void> _toggleDefault(AudioEdit edit) => _run(
    'changing the default Audio Edit',
    () => widget.studio.edits.setDefault(
      widget.songId,
      edit.isDefault ? null : edit.id,
    ),
    done: edit.isDefault
        ? '${edit.name} is no longer the default.'
        : '${edit.name} is now the default edit.',
    failed: "The default couldn't be changed.",
  );

  Future<void> _remove(AudioEdit edit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this Audio Edit?'),
        content: Text(
          '${edit.name} will be removed. The song and its file are not '
          'changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('audio-edit-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      'removing an Audio Edit',
      () => widget.studio.edits.delete(edit.id),
      done: 'Audio Edit removed.',
      failed: "The edit couldn't be removed.",
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final song = _song;
    final edits = _edits;
    final defaultEdit = edits?.where((e) => e.isDefault).firstOrNull;

    return Scaffold(
      key: const ValueKey<String>('audio-edits-page'),
      appBar: AppBar(title: const Text('Audio Edits')),
      body: _failed
          ? StudioLoadFailed(onRetry: () => unawaited(_load()))
          : edits == null
          ? const Center(child: CircularProgressIndicator())
          : song == null
          ? const StudioSongGone()
          : ListView(
              key: const ValueKey<String>('audio-edits-list'),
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
                      semanticLabel:
                          'Waveform of ${song.title}, '
                          '${StudioTime.spoken(peaks.durationMs)} long'
                          '${defaultEdit == null ? '' : ', showing the default edit, ${defaultEdit.name}'}',
                      selection: defaultEdit == null
                          ? null
                          : StudioSelection(
                              defaultEdit.startMs,
                              defaultEdit.endMs ?? peaks.durationMs,
                            ),
                      fades: defaultEdit == null
                          ? null
                          : StudioFadeShape(
                              fadeInMs: defaultEdit.fadeInMs,
                              fadeOutMs: defaultEdit.fadeOutMs,
                              fadeInCurve: defaultEdit.fadeInCurve,
                              fadeOutCurve: defaultEdit.fadeOutCurve,
                            ),
                      playheadMs: position.data?.inMilliseconds,
                    ),
                  ),
                ),
                SizedBox(height: tokens.metrics.spaceMd),
                const StudioNote(
                  icon: Icons.lock_outline_rounded,
                  text:
                      'Audio Edits never change your audio file. They are '
                      'saved instructions for how to play it.',
                ),
                SizedBox(height: tokens.metrics.spaceSm),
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
                    key: const ValueKey<String>('audio-edit-add'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => unawaited(_edit()),
                    icon: const Icon(Icons.content_cut_rounded),
                    label: const Text('New Audio Edit'),
                  ),
                ),
                SizedBox(height: tokens.metrics.spaceLg),
                if (edits.isEmpty)
                  Text(
                    'No Audio Edits yet. Trim the song, shape its fades or '
                    'change its level, and save it under a name.',
                    key: const ValueKey<String>('audio-edits-empty'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: tokens.colors.textSecondary,
                    ),
                  ),
                for (final edit in edits) ...[
                  _EditCard(
                    edit: edit,
                    sourceChanged: edit.sourceChanged(_signatures),
                    preview: widget.studio.preview,
                    onEdit: () => unawaited(_edit(edit)),
                    onToggleDefault: () => unawaited(_toggleDefault(edit)),
                    onRemove: () => unawaited(_remove(edit)),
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

/// The edit's values in one line, e.g. `0:01.2 – 3:01.0 · fade in 0.5 s
/// (Linear) · fade out 3.0 s (Equal power) · −1.5 dB`.
String audioEditSummary(AudioEdit edit) {
  final end = edit.endMs;
  return [
    '${StudioTime.format(edit.startMs)} – '
        '${end == null ? 'end' : StudioTime.format(end)}',
    if (edit.fadeInMs > 0)
      'fade in ${_seconds(edit.fadeInMs)} (${edit.fadeInCurve.label})',
    if (edit.fadeOutMs > 0)
      'fade out ${_seconds(edit.fadeOutMs)} (${edit.fadeOutCurve.label})',
    if (edit.gainDb != 0) formatGainDb(edit.gainDb),
  ].join(' · ');
}

/// The same, in words for a screen reader.
String audioEditSpokenSummary(AudioEdit edit) {
  final end = edit.endMs;
  return [
    'From ${StudioTime.spoken(edit.startMs)} to '
        '${end == null ? 'the end of the song' : StudioTime.spoken(end)}',
    if (edit.fadeInMs > 0)
      '${edit.fadeInCurve.label} fade in of ${StudioTime.spoken(edit.fadeInMs)}',
    if (edit.fadeOutMs > 0)
      '${edit.fadeOutCurve.label} fade out of '
          '${StudioTime.spoken(edit.fadeOutMs)}',
    if (edit.gainDb != 0) spokenGainDb(edit.gainDb),
  ].join(', ');
}

String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} s';

/// `+1.5 dB`, `−3.0 dB` or `0.0 dB`.
String formatGainDb(double db) {
  final magnitude = db.abs().toStringAsFixed(1);
  if (db > 0) return '+$magnitude dB';
  if (db < 0) return '−$magnitude dB';
  return '0.0 dB';
}

String spokenGainDb(double db) {
  final magnitude = db.abs().toStringAsFixed(1);
  if (db > 0) return '$magnitude decibels louder';
  if (db < 0) return '$magnitude decibels quieter';
  return 'original level';
}

class _EditCard extends StatelessWidget {
  const _EditCard({
    required this.edit,
    required this.sourceChanged,
    required this.preview,
    required this.onEdit,
    required this.onToggleDefault,
    required this.onRemove,
  });

  final AudioEdit edit;
  final bool sourceChanged;
  final StudioPreviewPlayer preview;
  final VoidCallback onEdit;
  final VoidCallback onToggleDefault;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final textTheme = Theme.of(context).textTheme;
    final buttonStyle = TextButton.styleFrom(minimumSize: const Size(48, 48));

    return SonusSurfaceCard(
      key: ValueKey<String>('audio-edit-${edit.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  edit.name,
                  style: textTheme.titleMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Semantics(
                  label: audioEditSpokenSummary(edit),
                  excludeSemantics: true,
                  child: Text(
                    audioEditSummary(edit),
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                if (edit.isDefault) ...[
                  SizedBox(height: tokens.metrics.spaceXs),
                  const StudioTag(
                    icon: Icons.check_circle_outline_rounded,
                    text: 'Default edit',
                  ),
                  SizedBox(height: tokens.metrics.spaceXs),
                  const StudioNote(
                    icon: Icons.info_outline_rounded,
                    text: audioEditDefaultExplanation,
                  ),
                ],
                if (sourceChanged) ...[
                  SizedBox(height: tokens.metrics.spaceXs),
                  StudioNote(
                    key: ValueKey<String>('audio-edit-changed-${edit.id}'),
                    icon: Icons.warning_amber_rounded,
                    emphasis: true,
                    text:
                        "The song's file has changed since this edit was "
                        'made. Check that its times still fit.',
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
                    songId: edit.songId,
                    startMs: edit.startMs,
                    endMs: edit.endMs,
                    fadeInMs: edit.fadeInMs,
                    fadeOutMs: edit.fadeOutMs,
                    fadeInCurve: edit.fadeInCurve,
                    fadeOutCurve: edit.fadeOutCurve,
                    gainDb: edit.gainDb,
                  ),
                ),
              TextButton.icon(
                key: ValueKey<String>('audio-edit-edit-${edit.id}'),
                style: buttonStyle,
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: Text('Edit', semanticsLabel: 'Edit ${edit.name}'),
              ),
              TextButton.icon(
                key: ValueKey<String>('audio-edit-default-${edit.id}'),
                style: buttonStyle,
                onPressed: onToggleDefault,
                icon: Icon(
                  edit.isDefault
                      ? Icons.remove_done_rounded
                      : Icons.done_all_rounded,
                ),
                label: Text(
                  edit.isDefault ? 'Stop using as default' : 'Make default',
                  semanticsLabel: edit.isDefault
                      ? 'Stop using ${edit.name} as the default'
                      : 'Make ${edit.name} the default',
                ),
              ),
              TextButton.icon(
                key: ValueKey<String>('audio-edit-remove-${edit.id}'),
                style: buttonStyle,
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text('Remove', semanticsLabel: 'Remove ${edit.name}'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
