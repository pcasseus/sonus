import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../domain/models/editable_lyrics.dart';
import '../../domain/repositories/lyrics_editing_repository.dart';
import '../../domain/services/lrc_parser.dart';

/// "1 timed line" or "12 timed lines".
String timedLinesLabel(int count) =>
    count == 1 ? '1 timed line' : '$count timed lines';

/// Edits one song's plain and synchronised lyrics as text (App Update 1.7,
/// L3). Synchronised lyrics are raw LRC, checked as they are typed. Saving
/// stores each changed text as the listener's edit; pops `true` when
/// something was saved.
class LyricsEditorPage extends StatefulWidget {
  const LyricsEditorPage({
    super.key,
    required this.songId,
    required this.songTitle,
    required this.editing,
  });

  final String songId;
  final String songTitle;
  final LyricsEditingRepository editing;

  @override
  State<LyricsEditorPage> createState() => _LyricsEditorPageState();
}

class _LyricsEditorPageState extends State<LyricsEditorPage> {
  final _plain = TextEditingController();
  final _synced = TextEditingController();
  EditableLyrics? _initial;
  bool _failed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _plain.addListener(_changed);
    _synced.addListener(_changed);
    unawaited(_load());
  }

  @override
  void dispose() {
    _plain.dispose();
    _synced.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _load() async {
    try {
      final lyrics = await widget.editing.read(widget.songId);
      if (!mounted) return;
      _plain.text = lyrics.plain ?? '';
      _synced.text = lyrics.synced ?? '';
      setState(() => _initial = lyrics);
    } on Object catch (error, stackTrace) {
      _log('read', error, stackTrace);
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Each text whose content changed, with what to store (null clears).
  Map<LyricsTextKind, String?> get _edits {
    final initial = _initial;
    if (initial == null) return const {};
    final edits = <LyricsTextKind, String?>{};
    void compare(LyricsTextKind kind, String? before, String now) {
      final after = now.trim();
      if (after != (before ?? '').trim()) {
        edits[kind] = after.isEmpty ? null : after;
      }
    }

    compare(LyricsTextKind.plain, initial.plain, _plain.text);
    compare(LyricsTextKind.synced, initial.synced, _synced.text);
    return edits;
  }

  int get _timedLines => LrcParser.parse(_synced.text).length;

  bool get _syncedInvalid => _synced.text.trim().isNotEmpty && _timedLines == 0;

  bool get _canSave => !_saving && _edits.isNotEmpty && !_syncedInvalid;

  Future<void> _save() async {
    final edits = _edits;
    if (edits.containsValue(null) && !await _confirmClear()) return;
    if (!mounted) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final MapEntry(key: kind, value: text) in edits.entries) {
        await widget.editing.saveText(widget.songId, kind, text);
      }
    } on Object catch (error, stackTrace) {
      _log('save', error, stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save lyrics.')),
      );
      return;
    }
    navigator.pop(true);
  }

  Future<bool> _confirmClear() async {
    final clear = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey<String>('lyrics-editor-clear-dialog'),
        title: const Text('Clear lyrics?'),
        content: const Text(
          'Cleared lyrics stay cleared, even after a library rescan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('lyrics-editor-clear-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    return clear ?? false;
  }

  Future<void> _confirmDiscard() async {
    final navigator = Navigator.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey<String>('lyrics-editor-discard-dialog'),
        title: const Text('Discard changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const ValueKey<String>('lyrics-editor-discard'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (mounted && discard == true) navigator.pop(false);
  }

  static void _log(String action, Object error, StackTrace stackTrace) {
    developer.log(
      'Lyrics could not $action (${error.runtimeType})',
      name: 'sonus.lyrics',
      level: 900,
      stackTrace: stackTrace,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;

    return PopScope<Object?>(
      canPop: _saving || _edits.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmDiscard());
      },
      child: Scaffold(
        key: const ValueKey<String>('lyrics-editor-page'),
        appBar: AppBar(
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Edit lyrics'),
              Text(
                widget.songTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
          centerTitle: true,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                key: const ValueKey<String>('lyrics-editor-save'),
                onPressed: _canSave ? _save : null,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accentPrimary,
                  foregroundColor: colors.onAccentPrimary,
                  minimumSize: const Size(64, 48),
                ),
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: _failed
            ? const SonusStateView(
                key: ValueKey<String>('lyrics-editor-error'),
                icon: Icons.error_outline_rounded,
                title: 'Lyrics unavailable',
                message: 'The saved lyrics could not be loaded.',
                isError: true,
              )
            : _initial == null
            ? const SonusStateView.loading(
                key: ValueKey<String>('lyrics-editor-loading'),
              )
            : _EditorFields(
                plain: _plain,
                synced: _synced,
                syncedHelper: _synced.text.trim().isEmpty
                    ? null
                    : timedLinesLabel(_timedLines),
                syncedError: _syncedInvalid
                    ? 'No timed lines. Start each line with a time, '
                          'like [00:12.30].'
                    : null,
              ),
      ),
    );
  }
}

class _EditorFields extends StatelessWidget {
  const _EditorFields({
    required this.plain,
    required this.synced,
    required this.syncedHelper,
    required this.syncedError,
  });

  final TextEditingController plain;
  final TextEditingController synced;
  final String? syncedHelper;
  final String? syncedError;

  @override
  Widget build(BuildContext context) {
    final gutter = SonusTheme.of(context).metrics.pageGutter;

    return SafeArea(
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 32),
        children: [
          TextField(
            key: const ValueKey<String>('lyrics-editor-plain'),
            controller: plain,
            minLines: 6,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            maxLength: LyricsLimits.maxLength,
            buildCounter: _noCounter,
            decoration: const InputDecoration(
              labelText: 'Plain lyrics',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          TextField(
            key: const ValueKey<String>('lyrics-editor-synced'),
            controller: synced,
            minLines: 6,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            maxLength: LyricsLimits.maxLength,
            buildCounter: _noCounter,
            decoration: InputDecoration(
              labelText: 'Synced lyrics (LRC)',
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
              helperText: syncedHelper,
              errorText: syncedError,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    );
  }

  /// The limit is far above any lyrics; a counter would only be noise.
  static Widget? _noCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) => null;
}
