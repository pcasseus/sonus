import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/design/widgets/playback/sonus_lyrics_view.dart';
import '../../../../core/design/widgets/sonus_artwork_atmosphere_builder.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import '../../../../core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import '../../../../core/lyrics/lyrics_provenance.dart';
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
import '../widgets/auto_lyrics/auto_lyrics_lyrics_states.dart';
import '../widgets/auto_lyrics/auto_lyrics_wording.dart';
import '../widgets/auto_lyrics/generated_lyrics_label.dart';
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

  // Sonus 1.7 AL5: the AutoLyrics status of the song on screen.
  AutoLyricsService? _autoLyrics;
  StreamSubscription<String>? _autoChanges;
  String? _statusSongId;
  AutoLyricsStatus? _autoStatus;
  bool _statusLoaded = false;

  /// Whether the song on screen was in the library when AutoLyrics was
  /// first turned on (owner decision round 2, §8.3).
  bool _existingSong = false;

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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = Provider.of<AutoLyricsService?>(context);
    if (identical(service, _autoLyrics)) return;
    unawaited(_autoChanges?.cancel());
    _autoLyrics = service;
    _autoChanges = service?.songChanges.listen((songId) {
      if (!mounted || songId != _statusSongId) return;
      unawaited(_loadStatus(songId));
      final controller = context.read<LyricsController?>();
      if (controller != null) unawaited(controller.reload());
    });
    _statusSongId = null;
  }

  @override
  void dispose() {
    unawaited(_autoChanges?.cancel());
    super.dispose();
  }

  /// Follows the song on screen: its status is read when it changes.
  void _followStatus(String? songId) {
    if (songId == _statusSongId) return;
    _statusSongId = songId;
    _autoStatus = null;
    _statusLoaded = false;
    _existingSong = false;
    if (songId != null && _autoLyrics != null) unawaited(_loadStatus(songId));
  }

  Future<void> _loadStatus(String songId) async {
    final service = _autoLyrics;
    if (service == null) return;
    AutoLyricsStatus? status;
    var existing = false;
    try {
      status = await service.statusOf(songId);
      existing = await service.isExistingSong(songId);
    } on Object catch (error, stackTrace) {
      developer.log(
        'AutoLyrics status could not be read (${error.runtimeType})',
        name: 'sonus.lyrics',
        level: 900,
        stackTrace: stackTrace,
      );
    }
    if (!mounted || songId != _statusSongId) return;
    setState(() {
      _autoStatus = status;
      _existingSong = existing;
      _statusLoaded = true;
    });
  }

  /// "Generate now" / "Try again": an immediate attempt; a refusal says
  /// why (owner decision round 2, §8.2).
  Future<void> _requestNow(
    Future<AutoLyricsRequestResult> Function(String songId) action,
  ) async {
    var result = AutoLyricsRequestResult.accepted;
    await _request((id) async => result = await action(id));
    if (!mounted) return;
    final message = switch (result) {
      AutoLyricsRequestResult.tooWarm => AutoLyricsWording.refusedTooWarm,
      AutoLyricsRequestResult.batterySaver =>
        AutoLyricsWording.refusedBatterySaver,
      AutoLyricsRequestResult.accepted ||
      AutoLyricsRequestResult.unavailable => null,
    };
    if (message == null) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs one AutoLyrics request, then shows the result.
  Future<void> _request(Future<Object?> Function(String songId) action) async {
    final songId = _statusSongId;
    if (songId == null) return;
    try {
      await action(songId);
    } on Object catch (error, stackTrace) {
      developer.log(
        'AutoLyrics request failed (${error.runtimeType})',
        name: 'sonus.lyrics',
        level: 900,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text(AutoLyricsWording.reasonGeneric)),
        );
      }
    }
    if (mounted && songId == _statusSongId) await _loadStatus(songId);
  }

  /// "Regenerate", after the listener confirmed. The store refuses when
  /// the lyrics are no longer Sonus's (the listener edited them).
  Future<void> _regenerate(
    AutoLyricsService service,
    GeneratedLyricsKind kind,
  ) async {
    final confirmed = await _confirm(
      context,
      key: 'lyrics-regenerate-confirm',
      message: kind.isTimingOnly
          ? AutoLyricsWording.regenerateTimingConfirm
          : AutoLyricsWording.regenerateLyricsConfirm,
      action: kind.isTimingOnly
          ? AutoLyricsWording.regenerateTiming
          : AutoLyricsWording.regenerateLyrics,
    );
    if (!confirmed || !mounted) return;
    final songId = _statusSongId;
    if (songId == null) return;
    var done = false;
    await _request((id) async => done = await service.regenerate(id));
    if (!mounted) return;
    await context.read<LyricsController?>()?.reload();
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          done
              ? AutoLyricsWording.regenerating
              : AutoLyricsWording.notChangedAnymore,
        ),
      ),
    );
  }

  /// "Remove lyrics" / "Remove timing": the listener clears the generated
  /// text, so AutoLyrics never fills it again (AL5 §3.5).
  Future<void> _removeGenerated(
    LyricsEditActions actions,
    GeneratedLyricsKind kind,
  ) async {
    final confirmed = await _confirm(
      context,
      key: 'lyrics-remove-confirm',
      message: kind.isTimingOnly
          ? AutoLyricsWording.removeTimingConfirm
          : AutoLyricsWording.removeLyricsConfirm,
      action: kind.isTimingOnly
          ? AutoLyricsWording.removeTiming
          : AutoLyricsWording.removeLyrics,
    );
    if (!confirmed || !mounted) return;
    // Check again after the dialog, against the stored lyrics: only text
    // that is still Sonus's is cleared, never the listener's own.
    final controller = context.read<LyricsController?>();
    await controller?.reload();
    if (!mounted) return;
    final state = controller?.state;
    final current = state?.songId == actions.songId ? state?.lyrics : null;
    final clearSynced =
        current != null &&
        current.hasSyncedLyrics &&
        current.syncedSource == LyricsSource.generated;
    final clearPlain =
        !kind.isTimingOnly &&
        current != null &&
        current.hasPlainLyrics &&
        current.plainSource == LyricsSource.generated;
    if (!clearSynced && !clearPlain) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text(AutoLyricsWording.notChangedAnymore)),
      );
      return;
    }
    try {
      if (clearSynced) {
        await actions.editing.saveText(
          actions.songId,
          LyricsTextKind.synced,
          null,
        );
      }
      if (clearPlain) {
        await actions.editing.saveText(
          actions.songId,
          LyricsTextKind.plain,
          null,
        );
      }
    } on Object catch (error, stackTrace) {
      developer.log(
        'Generated lyrics could not be removed (${error.runtimeType})',
        name: 'sonus.lyrics',
        level: 900,
        stackTrace: stackTrace,
      );
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text(AutoLyricsWording.reasonGeneric)),
        );
      }
    }
    await actions.onSaved();
  }

  static Future<bool> _confirm(
    BuildContext context, {
    required String key,
    required String message,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: ValueKey<String>(key),
          content: Text(message),
          actions: [
            TextButton(
              key: ValueKey<String>('$key-cancel'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text(AutoLyricsWording.cancel),
            ),
            TextButton(
              key: ValueKey<String>('$key-accept'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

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

  /// The AutoLyrics state for a song without lyrics, while AutoLyrics is
  /// on; null for the ordinary empty state. A loading view until the
  /// song's status is known, so the page does not flash between them.
  Widget? _autoEmptyState(
    AutoLyricsService? service,
    String? songId,
    LyricsEditActions? actions,
  ) {
    if (service == null || !service.enabled || songId == null) return null;
    if (!_statusLoaded) {
      return const SonusStateView.loading(
        key: ValueKey<String>('lyrics-auto-loading'),
      );
    }
    final status = _autoStatus;
    final kind = AutoLyricsEmptyKind.of(
      status,
      running: service.isRunning(songId),
    );
    if (kind == null || status == null) return null;
    final editor = actions;
    return AutoLyricsEmptyState(
      kind: kind,
      status: status,
      modelReady: service.model.isReady,
      requestWait: service.requestWaitOf(songId),
      existingOnRequest: _existingSong && !service.includeExisting,
      actions: AutoLyricsEmptyActions(
        cancel: () => unawaited(_request(service.cancel)),
        generateNow: () => unawaited(_requestNow(service.generateNow)),
        tryAgain: () => unawaited(_requestNow(service.tryAgain)),
        addLyrics: editor == null
            ? null
            : () => unawaited(editor.openEditor(context)),
        importFromFile: editor == null
            ? null
            : () => unawaited(editor.importFile(context)),
      ),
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
    final autoLyrics = context.watch<AutoLyricsService?>();
    _followStatus(songId);
    final generated = shown == null ? null : GeneratedLyricsKind.of(shown);
    final actions =
        editing != null && track != null && songId != null && editable
        ? LyricsEditActions(
            songId: songId,
            songTitle: track.displayTitle,
            // Draft timing is not the listener's synced lyrics.
            hasSyncedLyrics:
                (shown?.hasSyncedLyrics ?? false) &&
                !(shown?.syncedIsTranscribed ?? false),
            editing: editing,
            picker: _picker,
            onSaved: lyricsController!.reload,
          )
        : null;
    final extras = <LyricsMenuExtra>[
      if (generated != null &&
          autoLyrics != null &&
          autoLyrics.enabled &&
          _autoStatus?.state == AutoLyricsState.generated)
        LyricsMenuExtra(
          id: 'regenerate',
          label: generated.isTimingOnly
              ? AutoLyricsWording.regenerateTiming
              : AutoLyricsWording.regenerateLyrics,
          onSelected: (_) => unawaited(_regenerate(autoLyrics, generated)),
        ),
      if (generated != null && actions != null)
        LyricsMenuExtra(
          id: 'remove-generated',
          label: generated.isTimingOnly
              ? AutoLyricsWording.removeTiming
              : AutoLyricsWording.removeLyrics,
          onSelected: (_) => unawaited(_removeGenerated(actions, generated)),
        ),
    ];
    final autoEmpty = _autoEmptyState(autoLyrics, songId, actions);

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
          if (actions != null) LyricsEditMenu(actions: actions, extras: extras),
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
                autoEmpty: autoEmpty,
                header: generated == null
                    ? null
                    : GeneratedLyricsLabel(kind: generated),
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
    this.autoEmpty,
    this.header,
  });

  final LyricsState state;
  final Duration playbackPosition;
  final Color? accentColor;

  /// Ways to add lyrics, when they can be saved.
  final Widget? emptyActions;

  /// Sonus 1.7 AL5: what AutoLyrics shows instead of the empty state.
  final Widget? autoEmpty;

  /// Sonus 1.7 AL5: the generated-lyrics label, above the lines.
  final Widget? header;

  Widget get _empty => autoEmpty ?? _plainEmpty;

  Widget get _plainEmpty => SonusStateView(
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
          header: header,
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
    this.header,
  });

  final TrackLyrics lyrics;
  final Duration playbackPosition;
  final Color? accentColor;
  final Widget? header;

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
      header: widget.header,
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
