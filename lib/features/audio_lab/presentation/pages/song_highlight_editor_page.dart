import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/audio_lab_studio.dart';
import '../../application/studio_preview_player.dart';
import '../../application/studio_waveform_source.dart';
import '../../domain/song_mark.dart';
import '../../domain/studio_repositories.dart';
import '../../domain/studio_time.dart';
import '../widgets/studio_panels.dart';
import '../widgets/studio_stepper.dart';
import '../widgets/studio_waveform_view.dart';

/// Creates or edits one Song Highlight (S3): a point or a passage, set on
/// the waveform or with the numeric controls, with an optional title and
/// note, and whether it is the song's preferred preview. Pops `true` when
/// saved.
class SongHighlightEditorPage extends StatefulWidget {
  const SongHighlightEditorPage({
    super.key,
    required this.studio,
    required this.song,
    required this.waveform,
    required this.durationMs,
    this.existing,
  });

  final AudioLabStudio studio;
  final StudioSong song;
  final StudioWaveform? waveform;

  /// The recording's length when known; times stay within it.
  final int? durationMs;
  final SongMark? existing;

  @override
  State<SongHighlightEditorPage> createState() =>
      _SongHighlightEditorPageState();
}

class _SongHighlightEditorPageState extends State<SongHighlightEditorPage> {
  late SongMarkDraft _draft;
  late final SongMarkDraft _initial;
  late final TextEditingController _title;
  late final TextEditingController _note;
  bool _saving = false;
  List<String> _problems = const [];

  @override
  void initState() {
    super.initState();
    final duration = widget.durationMs;
    _initial =
        widget.existing?.toDraft() ??
        SongMarkDraft(
          startMs: 0,
          endMs: duration == null ? 15000 : math.min(15000, duration),
        );
    _draft = _initial;
    _title = TextEditingController(text: _initial.title)
      ..addListener(() => _update(_draft.copyWith(title: _title.text)));
    _note = TextEditingController(text: _initial.note)
      ..addListener(() => _update(_draft.copyWith(note: _note.text)));
  }

  @override
  void dispose() {
    unawaited(widget.studio.preview.stop());
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _draft.startMs != _initial.startMs ||
      _draft.endMs != _initial.endMs ||
      _draft.title != _initial.title ||
      _draft.note != _initial.note ||
      _draft.isPreferredPreview != _initial.isPreferredPreview;

  void _update(SongMarkDraft draft) => setState(() {
    _draft = draft;
    _problems = const [];
  });

  void _setRange(bool range) {
    if (range == (_draft.endMs != null)) return;
    if (!range) {
      _update(_draft.copyWith(endMs: () => null));
      return;
    }
    final duration = widget.durationMs;
    final end = _draft.startMs + 15000;
    _update(
      _draft.copyWith(
        endMs: () => duration == null ? end : math.min(end, duration),
      ),
    );
  }

  Future<void> _save() async {
    final problems = _draft.problems(durationMs: widget.durationMs);
    if (problems.isNotEmpty) {
      setState(() => _problems = problems);
      return;
    }
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final existing = widget.existing;
      if (existing == null) {
        await widget.studio.marks.create(
          widget.song.id,
          _draft,
          durationMs: widget.durationMs,
        );
      } else {
        await widget.studio.marks.update(
          existing.id,
          _draft,
          durationMs: widget.durationMs,
        );
      }
      navigator.pop(true);
    } on StudioValidationException catch (invalid) {
      if (mounted) setState(() => _problems = invalid.problems);
    } catch (error, stackTrace) {
      developer.log(
        'Audio Lab: saving a Song Highlight failed.',
        name: 'sonus.audio_lab',
        error: error,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(
        const SnackBar(content: Text("The highlight couldn't be saved.")),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final duration = widget.durationMs;
    final end = _draft.endMs;
    final isRange = end != null;

    return StudioDiscardGuard(
      dirty: _dirty && !_saving,
      child: Scaffold(
        key: const ValueKey<String>('song-highlight-editor'),
        appBar: AppBar(
          title: Text(
            widget.existing == null
                ? 'New Song Highlight'
                : 'Edit Song Highlight',
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                key: const ValueKey<String>('song-highlight-save'),
                style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                onPressed: _saving ? null : () => unawaited(_save()),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: ListView(
          key: const ValueKey<String>('song-highlight-editor-list'),
          padding: EdgeInsets.fromLTRB(
            tokens.metrics.pageGutter,
            tokens.metrics.spaceMd,
            tokens.metrics.pageGutter,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            StudioSongHeading(song: widget.song),
            SizedBox(height: tokens.metrics.spaceMd),
            SegmentedButton<bool>(
              key: const ValueKey<String>('song-highlight-kind'),
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.place_outlined),
                  label: Text('Point'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.straighten_rounded),
                  label: Text('Passage'),
                ),
              ],
              selected: {isRange},
              onSelectionChanged: (value) => _setRange(value.single),
            ),
            SizedBox(height: tokens.metrics.spaceMd),
            StudioWaveformPanel(
              waveform: widget.waveform,
              builder: (context, peaks) => StreamBuilder<Duration?>(
                stream: widget.studio.preview.positions,
                builder: (context, position) => StudioWaveformView(
                  peaks: peaks,
                  semanticLabel:
                      'Waveform of ${widget.song.title}. '
                      '${isRange ? 'Passage from ${StudioTime.spoken(_draft.startMs)} to ${StudioTime.spoken(end)}' : 'Point at ${StudioTime.spoken(_draft.startMs)}'}. '
                      'Use the controls below to change it.',
                  selection: StudioSelection(_draft.startMs, end),
                  onSelectionChanged: (selection) => _update(
                    _draft.copyWith(
                      startMs: selection.startMs,
                      endMs: () => selection.endMs,
                    ),
                  ),
                  playheadMs: position.data?.inMilliseconds,
                ),
              ),
            ),
            SizedBox(height: tokens.metrics.spaceLg),
            StudioStepper.time(
              key: const ValueKey<String>('song-highlight-start'),
              label: isRange ? 'Start' : 'Time',
              valueMs: _draft.startMs,
              maxMs: isRange
                  ? end - 100
                  : duration == null
                  ? null
                  : duration - 1,
              onChanged: (ms) => _update(_draft.copyWith(startMs: ms)),
            ),
            if (isRange) ...[
              SizedBox(height: tokens.metrics.spaceMd),
              StudioStepper.time(
                key: const ValueKey<String>('song-highlight-end'),
                label: 'End',
                valueMs: end,
                minMs: _draft.startMs + 100,
                maxMs: duration,
                onChanged: (ms) => _update(_draft.copyWith(endMs: () => ms)),
              ),
            ],
            SizedBox(height: tokens.metrics.spaceLg),
            TextField(
              key: const ValueKey<String>('song-highlight-title'),
              controller: _title,
              maxLength: SongMarkDraft.maxTitleLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Title (optional)'),
            ),
            SizedBox(height: tokens.metrics.spaceSm),
            TextField(
              key: const ValueKey<String>('song-highlight-note'),
              controller: _note,
              maxLength: SongMarkDraft.maxNoteLength,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note (optional)'),
            ),
            SwitchListTile(
              key: const ValueKey<String>('song-highlight-preferred'),
              contentPadding: EdgeInsets.zero,
              value: _draft.isPreferredPreview,
              onChanged: (value) =>
                  _update(_draft.copyWith(isPreferredPreview: value)),
              title: const Text('Preferred preview'),
              subtitle: const Text(
                "The passage to preview this song with. It replaces the "
                "song's current one.",
              ),
            ),
            SizedBox(height: tokens.metrics.spaceSm),
            StudioPreviewControl(
              player: widget.studio.preview,
              request: _draft.problems(durationMs: duration).isEmpty
                  ? StudioPreviewRequest(
                      songId: widget.song.id,
                      startMs: _draft.startMs,
                      endMs: end,
                    )
                  : null,
            ),
            if (_problems.isNotEmpty) ...[
              SizedBox(height: tokens.metrics.spaceMd),
              for (final problem in _problems)
                Padding(
                  padding: EdgeInsets.only(bottom: tokens.metrics.spaceXs),
                  child: Semantics(
                    liveRegion: true,
                    child: StudioNote(
                      icon: Icons.error_outline_rounded,
                      text: problem,
                      emphasis: true,
                    ),
                  ),
                ),
            ],
            if (duration == null) ...[
              SizedBox(height: tokens.metrics.spaceMd),
              Text(
                "This song's length isn't known, so times aren't limited to it.",
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.colors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks before leaving an editor with unsaved changes.
class StudioDiscardGuard extends StatelessWidget {
  const StudioDiscardGuard({
    super.key,
    required this.dirty,
    required this.child,
  });

  final bool dirty;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !dirty,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final navigator = Navigator.of(context);
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard your changes?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              key: const ValueKey<String>('studio-discard-confirm'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard == true) navigator.pop();
    },
    child: child,
  );
}
