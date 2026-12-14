import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/design/widgets/playback/sonus_lyrics_view.dart';
import '../../../../core/design/widgets/sonus_artwork_atmosphere_builder.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/lyrics/sqlite_lyrics_provenance_store.dart';
import '../../application/controllers/playback_coordinator.dart';
import '../../application/services/lyrics/lyrics_file_importer.dart';
import '../../data/repositories/sqlite_lyrics_editing_repository.dart';
import '../../domain/models/lyric_line.dart';
import '../../domain/models/track_lyrics.dart';
import '../../domain/repositories/lyrics_editing_repository.dart';
import '../controllers/lyrics_controller.dart';
import '../controllers/lyrics_state.dart';
import '../controllers/playback_state_controller.dart';
import '../services/file_picker_lyrics_file_picker.dart';
import '../widgets/lyrics_edit_actions.dart';
import '../widgets/lyrics_timing_bar.dart';

class LyricsPage extends StatefulWidget {
  const LyricsPage({super.key});

  /// Whether lyrics can be saved from here: a provided editing repository
  /// (tests) or the library database. The Full Player keeps its Lyrics
  /// action for a song without lyrics when this holds, so the empty state's
  /// Import from file and Add lyrics stay reachable (App Update 1.7, L3).
  static bool canSaveLyrics(BuildContext context) =>
      Provider.of<LyricsEditingRepository?>(context, listen: false) != null ||
      Provider.of<AppDatabase?>(context, listen: false) != null;

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  /// Null where nothing can be saved (no library database); the editing
  /// controls are then not shown.
  late final LyricsEditingRepository? _editing;
  late final LyricsFilePicker _picker;
  bool _showTiming = false;

  @override
  void initState() {
    super.initState();
    _editing = _editingFor(context);
    _picker =
        context.read<LyricsFilePicker?>() ?? const FilePickerLyricsFilePicker();
    // Lyrics can be imported or changed while a song plays; opening the
    // page reads them again (unless a read is already under way).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = context.read<LyricsController?>();
      if (controller != null &&
          controller.state.status != LyricsStatus.loading) {
        unawaited(controller.reload());
      }
    });
  }

  /// A provided repository (tests), otherwise one over the library
  /// database's provenance store.
  static LyricsEditingRepository? _editingFor(BuildContext context) {
    final provided = context.read<LyricsEditingRepository?>();
    if (provided != null) return provided;
    final database = context.read<AppDatabase?>();
    return database == null
        ? null
        : SqliteLyricsEditingRepository(
            SqliteLyricsProvenanceStore(appDatabase: database),
          );
  }

  @override
  Widget build(BuildContext context) {
    final playbackState = context.watch<PlaybackStateController>().state;
    final lyricsController = context.watch<LyricsController?>();
    final track = playbackState.queue.currentTrack;
    final lyricsState = lyricsController?.state;
    final editing = _editing;
    final status = lyricsState?.status;
    final shown = status == LyricsStatus.loaded ? lyricsState?.lyrics : null;
    final timing =
        editing != null && track != null && (shown?.hasSyncedLyrics ?? false)
        ? shown
        : null;
    final songId = lyricsState?.songId;
    final editable =
        status == LyricsStatus.loaded || status == LyricsStatus.empty;
    final actions =
        editing != null && track != null && songId != null && editable
        ? LyricsEditActions(
            songId: songId,
            songTitle: track.displayTitle,
            hasSyncedLyrics: shown?.hasSyncedLyrics ?? false,
            editing: editing,
            picker: _picker,
            onSaved: lyricsController!.reload,
          )
        : null;

    return Scaffold(
      key: const ValueKey<String>('lyrics-page'),
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey<String>('lyrics-close'),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Lyrics'),
            if (track != null)
              Text(
                track.displayTitle,
                key: const ValueKey<String>('lyrics-track-title'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium,
              ),
          ],
        ),
        centerTitle: true,
        actions: [
          if (timing != null)
            IconButton(
              key: const ValueKey<String>('lyrics-timing-toggle'),
              tooltip: _showTiming ? 'Hide timing' : 'Adjust timing',
              isSelected: _showTiming,
              onPressed: () => setState(() => _showTiming = !_showTiming),
              icon: const Icon(Icons.av_timer_rounded),
            ),
          if (actions != null) LyricsEditMenu(actions: actions),
        ],
      ),
      bottomNavigationBar: timing != null && _showTiming
          ? _LyricsTiming(
              songId: timing.songId,
              stored: timing.offset,
              editing: editing!,
              onSaved: () => lyricsController!.reload(),
            )
          : null,
      body: track == null
          ? const SonusStateView(
              key: ValueKey<String>('lyrics-no-track'),
              icon: Icons.music_note_rounded,
              title: 'Nothing is playing',
              message: 'Play a song to view its lyrics.',
            )
          : lyricsController == null
          ? const SonusStateView.loading(
              key: ValueKey<String>('lyrics-initializing'),
            )
          : SonusArtworkAtmosphereBuilder(
              artworkPath: track.artworkPath,
              builder: (context, atmosphere) => _LyricsBody(
                state: lyricsController.state,
                playbackPosition: playbackState.position,
                accentColor: atmosphere.isTinted ? atmosphere.accent : null,
                emptyActions: actions == null
                    ? null
                    : LyricsEmptyActions(actions: actions),
              ),
            ),
    );
  }
}

class _LyricsBody extends StatelessWidget {
  const _LyricsBody({
    required this.state,
    required this.playbackPosition,
    required this.accentColor,
    this.emptyActions,
  });

  final LyricsState state;
  final Duration playbackPosition;
  final Color? accentColor;

  /// Ways to add lyrics, when they can be saved.
  final Widget? emptyActions;

  Widget get _empty => SonusStateView(
    key: const ValueKey<String>('lyrics-empty'),
    icon: Icons.lyrics_outlined,
    title: 'No lyrics available',
    message: 'Lyrics have not been saved for this song yet.',
    action: emptyActions,
  );

  @override
  Widget build(BuildContext context) {
    switch (state.status) {
      case LyricsStatus.idle:
      case LyricsStatus.loading:
        return const SonusStateView.loading(
          key: ValueKey<String>('lyrics-loading'),
        );

      case LyricsStatus.empty:
        return _empty;

      case LyricsStatus.failed:
        return SonusStateView(
          key: const ValueKey<String>('lyrics-error'),
          icon: Icons.error_outline_rounded,
          title: 'Lyrics unavailable',
          message: 'The saved lyrics could not be loaded.',
          isError: true,
          action: TextButton(
            key: const ValueKey<String>('lyrics-retry'),
            onPressed: () {
              unawaited(context.read<LyricsController?>()?.reload());
            },
            child: const Text('Try again'),
          ),
        );

      case LyricsStatus.loaded:
        final lyrics = state.lyrics;

        if (lyrics == null || !lyrics.hasLyrics) return _empty;

        return _LyricsLines(
          lyrics: lyrics,
          playbackPosition: playbackPosition,
          accentColor: accentColor,
        );
    }
  }
}

/// Maps saved lyrics onto the Sonus lyrics view. Timings are passed through
/// unchanged, and the current line is the one [TrackLyrics.activeLineAt]
/// chooses, as before.
class _LyricsLines extends StatefulWidget {
  const _LyricsLines({
    required this.lyrics,
    required this.playbackPosition,
    required this.accentColor,
  });

  final TrackLyrics lyrics;
  final Duration playbackPosition;
  final Color? accentColor;

  @override
  State<_LyricsLines> createState() => _LyricsLinesState();
}

class _LyricsLinesState extends State<_LyricsLines> {
  TrackLyrics? _mappedFrom;
  List<SonusLyricLine> _lines = const [];

  /// Mapped once per lyrics, not on every position update, so the view
  /// only re-follows when the song's lines really change.
  List<SonusLyricLine> _linesFor(TrackLyrics lyrics) {
    if (!identical(lyrics, _mappedFrom)) {
      _mappedFrom = lyrics;
      final aligned = lyrics.hasSyncedLyrics ? lyrics.alignedText : null;
      _lines = aligned != null
          ? [
              // Generated timing with its plain text: an untimed line shows
              // in place, with no time.
              for (final line in aligned)
                SonusLyricLine(
                  text: line.text,
                  start: line.syncedIndex == null
                      ? null
                      : lyrics.syncedLines[line.syncedIndex!].timestamp,
                ),
            ]
          : lyrics.hasSyncedLyrics
          ? [
              for (final line in lyrics.syncedLines)
                SonusLyricLine(text: line.text, start: line.timestamp),
            ]
          : [SonusLyricLine(text: lyrics.plainText!.trim())];
    }
    return _lines;
  }

  /// The shown line of the current synced line [active] (-1 before the
  /// first): with generated timing, its place among the plain text's lines.
  static int _shownIndex(TrackLyrics lyrics, LyricLine? active) {
    if (active == null) return -1;
    final synced = lyrics.syncedLines.indexOf(active);
    final aligned = lyrics.alignedText;
    if (aligned == null || synced < 0) return synced;
    return aligned.indexWhere((line) => line.syncedIndex == synced);
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final synced = lyrics.hasSyncedLyrics;
    final coordinator = context.read<PlaybackCoordinator>();
    final active = synced ? lyrics.activeLineAt(widget.playbackPosition) : null;

    return SonusLyricsView(
      lines: _linesFor(lyrics),
      position: widget.playbackPosition,
      activeIndex: synced ? _shownIndex(lyrics, active) : null,
      accentColor: widget.accentColor,
      scrollKey: ValueKey<String>(
        synced ? 'synced-lyrics-list' : 'plain-lyrics-scroll',
      ),
      lineKeyPrefix: 'lyrics',
      plainTextKey: const ValueKey<String>('plain-lyrics-text'),
      onSeek: (position) {
        unawaited(coordinator.seek(position));
      },
    );
  }
}

/// The timing bar for one song: shows the chosen offset at once and saves
/// each change in order, reading the lyrics again after each save so the
/// lines move with it.
class _LyricsTiming extends StatefulWidget {
  const _LyricsTiming({
    required this.songId,
    required this.stored,
    required this.editing,
    required this.onSaved,
  });

  final String songId;

  /// The offset of the lyrics on screen.
  final Duration stored;
  final LyricsEditingRepository editing;
  final Future<void> Function() onSaved;

  @override
  State<_LyricsTiming> createState() => _LyricsTimingState();
}

class _LyricsTimingState extends State<_LyricsTiming> {
  /// The latest choice while it is being saved.
  Duration? _pending;
  Future<void> _writes = Future<void>.value();

  @override
  void didUpdateWidget(covariant _LyricsTiming oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId) _pending = null;
  }

  void _change(Duration offset) {
    setState(() => _pending = offset);
    final songId = widget.songId;
    _writes = _writes.then((_) => _save(songId, offset));
  }

  Future<void> _save(String songId, Duration offset) async {
    try {
      await widget.editing.setOffset(songId, offset);
      await widget.onSaved();
    } on Object catch (error, stackTrace) {
      developer.log(
        'Lyrics timing could not be saved (${error.runtimeType})',
        name: 'sonus.lyrics',
        level: 900,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _pending = null);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not save the timing.')),
      );
      return;
    }
    if (mounted && _pending == offset) setState(() => _pending = null);
  }

  @override
  Widget build(BuildContext context) {
    return LyricsTimingBar(
      offset: _pending ?? widget.stored,
      onChanged: _change,
    );
  }
}
