import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/audio_lab_studio.dart';
import '../../application/studio_preview_player.dart';
import '../../application/studio_waveform_source.dart';
import '../../domain/audio_edit.dart';
import '../../domain/studio_repositories.dart';
import '../../domain/studio_time.dart';
import '../widgets/studio_panels.dart';
import '../widgets/studio_stepper.dart';
import '../widgets/studio_waveform_view.dart';
import 'audio_edits_page.dart';
import 'song_highlight_editor_page.dart';

/// Creates or edits one Audio Edit (S4): its name, trim (on the waveform or
/// with the numeric controls), fades with their curves, gain, and whether
/// it is the song's default. A new edit records the signature of the
/// song's file now, so Sonus can tell when the file changes. Pops `true`
/// when saved. Metadata only: the audio file is never changed.
class AudioEditEditorPage extends StatefulWidget {
  const AudioEditEditorPage({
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
  final int? durationMs;
  final AudioEdit? existing;

  @override
  State<AudioEditEditorPage> createState() => _AudioEditEditorPageState();
}

class _AudioEditEditorPageState extends State<AudioEditEditorPage> {
  late AudioEditDraft _draft;
  late final AudioEditDraft _initial;
  late final TextEditingController _name;
  bool _saving = false;
  List<String> _problems = const [];

  @override
  void initState() {
    super.initState();
    _initial = widget.existing?.toDraft() ?? const AudioEditDraft(name: '');
    _draft = _initial;
    _name = TextEditingController(text: _initial.name)
      ..addListener(() => _update(_draft.copyWith(name: _name.text)));
  }

  @override
  void dispose() {
    unawaited(widget.studio.preview.stop());
    _name.dispose();
    super.dispose();
  }

  bool get _dirty =>
      _draft.name != _initial.name ||
      _draft.startMs != _initial.startMs ||
      _draft.endMs != _initial.endMs ||
      _draft.fadeInMs != _initial.fadeInMs ||
      _draft.fadeOutMs != _initial.fadeOutMs ||
      _draft.fadeInCurve != _initial.fadeInCurve ||
      _draft.fadeOutCurve != _initial.fadeOutCurve ||
      _draft.gainDb != _initial.gainDb ||
      _draft.isDefault != _initial.isDefault;

  void _update(AudioEditDraft draft) => setState(() {
    _draft = draft;
    _problems = const [];
  });

  /// Where the edit ends now: its own end, or the song's.
  int? get _effectiveEnd => _draft.endMs ?? widget.durationMs;

  void _setTrimEnd(bool trim) {
    if (!trim) {
      _update(_draft.copyWith(endMs: () => null));
      return;
    }
    final end = widget.durationMs ?? _draft.startMs + 60000;
    _update(_draft.copyWith(endMs: () => end));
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
        await widget.studio.edits.create(
          widget.song.id,
          _draft,
          sourceSignature: await widget.studio.songs.primarySignature(
            widget.song.id,
          ),
          durationMs: widget.durationMs,
        );
      } else {
        await widget.studio.edits.update(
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
        'Audio Lab: saving an Audio Edit failed.',
        name: 'sonus.audio_lab',
        error: error,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(
        const SnackBar(content: Text("The edit couldn't be saved.")),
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
    final effectiveEnd = _effectiveEnd;
    final length = _draft.lengthMs(duration);
    final gap = SizedBox(height: tokens.metrics.spaceMd);

    return StudioDiscardGuard(
      dirty: _dirty && !_saving,
      child: Scaffold(
        key: const ValueKey<String>('audio-edit-editor'),
        appBar: AppBar(
          title: Text(
            widget.existing == null ? 'New Audio Edit' : 'Edit Audio Edit',
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                key: const ValueKey<String>('audio-edit-save'),
                style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                onPressed: _saving ? null : () => unawaited(_save()),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: ListView(
          key: const ValueKey<String>('audio-edit-editor-list'),
          padding: EdgeInsets.fromLTRB(
            tokens.metrics.pageGutter,
            tokens.metrics.spaceMd,
            tokens.metrics.pageGutter,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            StudioSongHeading(song: widget.song),
            gap,
            TextField(
              key: const ValueKey<String>('audio-edit-name'),
              controller: _name,
              maxLength: AudioEditDraft.maxNameLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'For example, Radio cut',
              ),
            ),
            gap,
            StudioWaveformPanel(
              waveform: widget.waveform,
              builder: (context, peaks) => StreamBuilder<Duration?>(
                stream: widget.studio.preview.positions,
                builder: (context, position) => StudioWaveformView(
                  peaks: peaks,
                  semanticLabel:
                      'Waveform of ${widget.song.title}. The edit plays '
                      'from ${StudioTime.spoken(_draft.startMs)} to '
                      '${end == null ? 'the end of the song' : StudioTime.spoken(end)}. '
                      'Use the controls below to change it.',
                  selection: StudioSelection(
                    _draft.startMs,
                    end ?? peaks.durationMs,
                  ),
                  onSelectionChanged: (selection) => _update(
                    _draft.copyWith(
                      startMs: selection.startMs,
                      endMs: () =>
                          end == null && selection.endMs == peaks.durationMs
                          ? null
                          : selection.endMs,
                    ),
                  ),
                  fades: StudioFadeShape(
                    fadeInMs: _draft.fadeInMs,
                    fadeOutMs: _draft.fadeOutMs,
                    fadeInCurve: _draft.fadeInCurve,
                    fadeOutCurve: _draft.fadeOutCurve,
                  ),
                  playheadMs: position.data?.inMilliseconds,
                ),
              ),
            ),
            SizedBox(height: tokens.metrics.spaceLg),
            _SectionTitle('Trim'),
            StudioStepper.time(
              key: const ValueKey<String>('audio-edit-start'),
              label: 'Start',
              valueMs: _draft.startMs,
              maxMs: effectiveEnd == null ? null : effectiveEnd - 100,
              onChanged: (ms) => _update(_draft.copyWith(startMs: ms)),
            ),
            SwitchListTile(
              key: const ValueKey<String>('audio-edit-trim-end'),
              contentPadding: EdgeInsets.zero,
              value: end != null,
              onChanged: _setTrimEnd,
              title: const Text('Stop before the end of the song'),
            ),
            if (end != null)
              StudioStepper.time(
                key: const ValueKey<String>('audio-edit-end'),
                label: 'End',
                valueMs: end,
                minMs: _draft.startMs + 100,
                maxMs: duration,
                onChanged: (ms) => _update(_draft.copyWith(endMs: () => ms)),
              ),
            if (length != null && length > 0) ...[
              SizedBox(height: tokens.metrics.spaceXs),
              Text(
                'Plays for ${StudioTime.format(length)}',
                semanticsLabel: 'Plays for ${StudioTime.spoken(length)}',
                style: textTheme.bodyMedium?.copyWith(
                  color: tokens.colors.textSecondary,
                ),
              ),
            ],
            SizedBox(height: tokens.metrics.spaceLg),
            _SectionTitle('Fades'),
            StudioStepper.time(
              key: const ValueKey<String>('audio-edit-fade-in'),
              label: 'Fade in',
              valueMs: _draft.fadeInMs,
              maxMs: length == null ? null : length - _draft.fadeOutMs,
              onChanged: (ms) => _update(_draft.copyWith(fadeInMs: ms)),
            ),
            SizedBox(height: tokens.metrics.spaceSm),
            _CurvePicker(
              key: const ValueKey<String>('audio-edit-fade-in-curve'),
              label: 'Fade-in curve',
              value: _draft.fadeInCurve,
              onChanged: (curve) =>
                  _update(_draft.copyWith(fadeInCurve: curve)),
            ),
            gap,
            StudioStepper.time(
              key: const ValueKey<String>('audio-edit-fade-out'),
              label: 'Fade out',
              valueMs: _draft.fadeOutMs,
              maxMs: length == null ? null : length - _draft.fadeInMs,
              onChanged: (ms) => _update(_draft.copyWith(fadeOutMs: ms)),
            ),
            SizedBox(height: tokens.metrics.spaceSm),
            _CurvePicker(
              key: const ValueKey<String>('audio-edit-fade-out-curve'),
              label: 'Fade-out curve',
              value: _draft.fadeOutCurve,
              onChanged: (curve) =>
                  _update(_draft.copyWith(fadeOutCurve: curve)),
            ),
            SizedBox(height: tokens.metrics.spaceLg),
            _SectionTitle('Level'),
            StudioStepper(
              key: const ValueKey<String>('audio-edit-gain'),
              label: 'Gain',
              value: (_draft.gainDb * 10).round(),
              min: (AudioEditDraft.minGainDb * 10).round(),
              max: (AudioEditDraft.maxGainDb * 10).round(),
              format: (tenths) => formatGainDb(tenths / 10),
              spoken: (tenths) => spokenGainDb(tenths / 10),
              steps: const [
                StudioStep(-30, '−3 dB', '3 decibels quieter'),
                StudioStep(-5, '−0.5 dB', 'half a decibel quieter'),
                StudioStep(5, '+0.5 dB', 'half a decibel louder'),
                StudioStep(30, '+3 dB', '3 decibels louder'),
              ],
              parse: (text) {
                final value = double.tryParse(
                  text
                      .replaceAll('dB', '')
                      .replaceAll('−', '-')
                      .replaceAll(',', '.')
                      .trim(),
                );
                return value == null || value.isNaN
                    ? null
                    : (value * 10).round();
              },
              typeHint: 'Decibels, like -1.5 or 2',
              onChanged: (tenths) =>
                  _update(_draft.copyWith(gainDb: tenths / 10)),
            ),
            SizedBox(height: tokens.metrics.spaceLg),
            SwitchListTile(
              key: const ValueKey<String>('audio-edit-default'),
              contentPadding: EdgeInsets.zero,
              value: _draft.isDefault,
              onChanged: (value) => _update(_draft.copyWith(isDefault: value)),
              title: const Text('Default edit'),
              subtitle: const Text(audioEditDefaultExplanation),
            ),
            SizedBox(height: tokens.metrics.spaceSm),
            StudioPreviewControl(
              player: widget.studio.preview,
              request: _draft.problems(durationMs: duration).isEmpty
                  ? StudioPreviewRequest(
                      songId: widget.song.id,
                      startMs: _draft.startMs,
                      endMs: end,
                      fadeInMs: _draft.fadeInMs,
                      fadeOutMs: _draft.fadeOutMs,
                      fadeInCurve: _draft.fadeInCurve,
                      fadeOutCurve: _draft.fadeOutCurve,
                      gainDb: _draft.gainDb,
                    )
                  : null,
            ),
            if (_problems.isNotEmpty) ...[
              gap,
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
              gap,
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

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: SonusTheme.of(context).metrics.spaceSm),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: SonusTheme.of(context).colors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _CurvePicker extends StatelessWidget {
  const _CurvePicker({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final FadeCurve value;
  final ValueChanged<FadeCurve> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<FadeCurve>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final curve in FadeCurve.values)
        DropdownMenuItem(value: curve, child: Text(curve.label)),
    ],
    onChanged: (curve) {
      if (curve != null) onChanged(curve);
    },
  );
}
