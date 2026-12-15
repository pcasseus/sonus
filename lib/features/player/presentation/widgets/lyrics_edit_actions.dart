import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/lyrics/lyrics_provenance.dart';
import '../../application/services/lyrics/lyrics_file_importer.dart';
import '../../domain/repositories/lyrics_editing_repository.dart';
import '../pages/lyrics_editor_page.dart';

/// What the Lyrics page needs to change one song's lyrics (App Update 1.7,
/// L3): import a file, or open the editor. [onSaved] reads the lyrics
/// again so the page shows the change.
class LyricsEditActions {
  const LyricsEditActions({
    required this.songId,
    required this.songTitle,
    required this.hasSyncedLyrics,
    required this.editing,
    required this.picker,
    required this.onSaved,
  });

  final String songId;
  final String songTitle;
  final bool hasSyncedLyrics;
  final LyricsEditingRepository editing;
  final LyricsFilePicker picker;
  final Future<void> Function() onSaved;

  Future<void> openEditor(BuildContext context) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => LyricsEditorPage(
          songId: songId,
          songTitle: songTitle,
          editing: editing,
        ),
      ),
    );
    if (saved == true) await onSaved();
  }

  /// Picks a `.lrc` or `.txt` file and saves its text as the listener's
  /// edit, saying what happened.
  Future<void> importFile(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String message) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));

    try {
      final file = await picker.pick();
      if (file == null) return;
      switch (await LyricsFileImporter.read(file)) {
        case LyricsFileRejected(:final problem):
          say(problemMessage(problem));
        case LyricsFileText(:final kind, :final text, :final timedLines):
          await editing.saveText(songId, kind, text);
          await onSaved();
          say(switch (kind) {
            LyricsTextKind.synced =>
              'Synced lyrics imported: ${timedLinesLabel(timedLines)}.',
            LyricsTextKind.plain when hasSyncedLyrics =>
              'Plain lyrics imported. Synced lyrics still show first.',
            LyricsTextKind.plain => 'Lyrics imported.',
          });
      }
    } on Object catch (error, stackTrace) {
      developer.log(
        'Lyrics file could not be imported (${error.runtimeType})',
        name: 'sonus.lyrics',
        level: 900,
        stackTrace: stackTrace,
      );
      say('Could not import lyrics.');
    }
  }

  static String problemMessage(LyricsFileProblem problem) => switch (problem) {
    LyricsFileProblem.unsupportedType => 'Choose a .lrc or .txt file.',
    LyricsFileProblem.tooLarge => 'This file is too large for lyrics.',
    LyricsFileProblem.notText => 'This file is not a text file.',
    LyricsFileProblem.empty => 'This file is empty.',
    LyricsFileProblem.noTimedLines => 'This .lrc file has no timed lines.',
  };
}

/// One more entry of the Lyrics page's menu (Sonus 1.7 AL5: regenerate or
/// remove generated lyrics).
class LyricsMenuExtra {
  const LyricsMenuExtra({
    required this.id,
    required this.label,
    required this.onSelected,
  });

  /// Keys the entry as `lyrics-menu-<id>`.
  final String id;
  final String label;
  final void Function(BuildContext context) onSelected;
}

/// The Lyrics page's menu: edit or import, then any [extras].
class LyricsEditMenu extends StatelessWidget {
  const LyricsEditMenu({
    super.key,
    required this.actions,
    this.extras = const [],
  });

  final LyricsEditActions actions;
  final List<LyricsMenuExtra> extras;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<Object>(
      key: const ValueKey<String>('lyrics-menu'),
      tooltip: 'Lyrics options',
      onSelected: (item) {
        switch (item) {
          case _LyricsMenuItem.edit:
            unawaited(actions.openEditor(context));
          case _LyricsMenuItem.import:
            unawaited(actions.importFile(context));
          case LyricsMenuExtra():
            item.onSelected(context);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          key: ValueKey<String>('lyrics-menu-edit'),
          value: _LyricsMenuItem.edit,
          child: Text('Edit lyrics'),
        ),
        const PopupMenuItem(
          key: ValueKey<String>('lyrics-menu-import'),
          value: _LyricsMenuItem.import,
          child: Text('Import from file'),
        ),
        for (final extra in extras)
          PopupMenuItem(
            key: ValueKey<String>('lyrics-menu-${extra.id}'),
            value: extra,
            child: Text(extra.label),
          ),
      ],
    );
  }
}

enum _LyricsMenuItem { edit, import }

/// The buttons under "No lyrics available".
class LyricsEmptyActions extends StatelessWidget {
  const LyricsEmptyActions({super.key, required this.actions});

  final LyricsEditActions actions;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonal(
          key: const ValueKey<String>('lyrics-empty-import'),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => unawaited(actions.importFile(context)),
          child: const Text('Import from file'),
        ),
        TextButton(
          key: const ValueKey<String>('lyrics-empty-add'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => unawaited(actions.openEditor(context)),
          child: const Text('Add lyrics'),
        ),
      ],
    );
  }
}
