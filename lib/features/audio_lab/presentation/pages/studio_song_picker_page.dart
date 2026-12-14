import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../application/audio_lab_studio.dart';
import '../../domain/studio_repositories.dart';
import 'audio_edits_page.dart';
import 'song_highlights_page.dart';

/// The two Audio Lab tools that work on one song.
enum StudioTool {
  songHighlights(
    'Song Highlights',
    'highlight',
    'highlights',
    Icons.bookmark_border_rounded,
  ),
  audioEdits('Audio Edits', 'edit', 'edits', Icons.content_cut_rounded);

  const StudioTool(this.title, this.one, this.many, this.icon);

  final String title;
  final IconData icon;
  final String one;
  final String many;

  String count(int n) => '$n ${n == 1 ? one : many}';
}

/// Opens [tool] for [songId]: its Song Highlights or Audio Edits.
Future<void> openStudioTool(
  BuildContext context, {
  required AudioLabStudio studio,
  required StudioTool tool,
  required String songId,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: RouteSettings(name: 'audio-lab/${tool.name}'),
    builder: (_) => switch (tool) {
      StudioTool.songHighlights => SongHighlightsPage(
        studio: studio,
        songId: songId,
      ),
      StudioTool.audioEdits => AudioEditsPage(studio: studio, songId: songId),
    },
  ),
);

/// Chooses the song to work on: songs that already have something first,
/// then every song, with a search field.
class StudioSongPickerPage extends StatefulWidget {
  const StudioSongPickerPage({
    super.key,
    required this.studio,
    required this.tool,
  });

  final AudioLabStudio studio;
  final StudioTool tool;

  @override
  State<StudioSongPickerPage> createState() => _StudioSongPickerPageState();
}

class _StudioSongPickerPageState extends State<StudioSongPickerPage> {
  final TextEditingController _search = TextEditingController();
  List<StudioSong>? _songs;
  Map<String, int> _counts = const {};
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final songs = await widget.studio.songs.songs();
      final counts = await switch (widget.tool) {
        StudioTool.songHighlights => widget.studio.marks.liveCounts(),
        StudioTool.audioEdits => widget.studio.edits.liveCounts(),
      };
      if (!mounted) return;
      setState(() {
        _songs = songs;
        _counts = counts;
        _failed = false;
      });
    } catch (error, stackTrace) {
      developer.log(
        'Audio Lab: loading songs failed.',
        name: 'sonus.audio_lab',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(StudioSong song) async {
    await openStudioTool(
      context,
      studio: widget.studio,
      tool: widget.tool,
      songId: song.id,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final textTheme = Theme.of(context).textTheme;
    final songs = _songs;
    final query = _search.text.trim().toLowerCase();
    final matching = songs == null
        ? const <StudioSong>[]
        : [
            for (final song in songs)
              if (query.isEmpty ||
                  song.title.toLowerCase().contains(query) ||
                  song.artistName.toLowerCase().contains(query))
                song,
          ];
    final withItems = [
      for (final song in matching)
        if ((_counts[song.id] ?? 0) > 0) song,
    ];

    return Scaffold(
      key: const ValueKey<String>('studio-song-picker'),
      appBar: AppBar(title: Text(widget.tool.title)),
      body: Builder(
        builder: (context) {
          if (_failed) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(tokens.metrics.pageGutter),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "Your songs couldn't be loaded.",
                      textAlign: TextAlign.center,
                      style: textTheme.bodyLarge,
                    ),
                    SizedBox(height: tokens.metrics.spaceMd),
                    OutlinedButton(
                      onPressed: () => unawaited(_load()),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          if (songs == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            key: const ValueKey<String>('studio-song-list'),
            padding: EdgeInsets.fromLTRB(
              tokens.metrics.pageGutter,
              tokens.metrics.spaceMd,
              tokens.metrics.pageGutter,
              32 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Text(
                'Choose a song.',
                style: textTheme.bodyLarge?.copyWith(
                  color: tokens.colors.textPrimary,
                ),
              ),
              SizedBox(height: tokens.metrics.spaceMd),
              TextField(
                key: const ValueKey<String>('studio-song-search'),
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Search songs',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              SizedBox(height: tokens.metrics.spaceMd),
              if (songs.isEmpty)
                const Text('Your library has no songs yet.')
              else if (matching.isEmpty)
                const Text('No songs match your search.'),
              if (withItems.isNotEmpty) ...[
                _Heading('With ${widget.tool.title}'),
                for (final song in withItems) _songTile(song, 'with'),
                SizedBox(height: tokens.metrics.spaceMd),
              ],
              if (matching.isNotEmpty) ...[
                const _Heading('All songs'),
                for (final song in matching) _songTile(song, 'all'),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _songTile(StudioSong song, String section) {
    final count = _counts[song.id] ?? 0;
    return ListTile(
      key: ValueKey<String>('studio-song-$section-${song.id}'),
      contentPadding: EdgeInsets.zero,
      minTileHeight: 56,
      title: Text(song.title),
      subtitle: Text(
        [
          if (song.artistName.isNotEmpty) song.artistName,
          if (count > 0) widget.tool.count(count),
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => unawaited(_open(song)),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: SonusTheme.of(context).colors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
