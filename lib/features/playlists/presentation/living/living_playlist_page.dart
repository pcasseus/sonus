import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/design/widgets/sonus_track_tile.dart';
import '../../../library/application/models/library_track.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../player/presentation/models/now_playing_mark.dart';
import '../../application/services/living_playlist_service.dart';
import '../../application/services/playlist_service.dart';
import '../../domain/living/living_playlist_evaluator.dart';
import '../../domain/living/sonus_collections.dart';
import '../widgets/playlist_sleeve.dart';
import '../widgets/sleeve_customizer.dart';
import 'living_rule_builder_page.dart';
import 'living_rules_copy.dart';

/// A Living Playlist or a Made by Sonus collection (App Update 1.6): the
/// songs its rules choose right now, each with why it is there.
///
/// Its order is the rules' sort, so it has no drag to reorder; a song can
/// be left out by hand (and brought back), and the whole list can be saved
/// as an ordinary playlist that no longer changes.
class LivingPlaylistPage extends StatefulWidget {
  const LivingPlaylistPage({super.key, required this.playlistKey});

  /// A Living Playlist's id or a collection's key.
  final String playlistKey;

  static Future<void> open(BuildContext context, String playlistKey) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LivingPlaylistPage(playlistKey: playlistKey),
        ),
      );

  @override
  State<LivingPlaylistPage> createState() => _LivingPlaylistPageState();
}

class _LivingPlaylistPageState extends State<LivingPlaylistPage> {
  LivingPlaylistService? _service;
  Future<LivingPlaylistEvaluation>? _evaluation;
  bool _showExcluded = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = context.watch<LivingPlaylistService?>();
    if (!identical(service, _service)) {
      _service?.removeListener(_reload);
      _service = service;
      service?.addListener(_reload);
      _reload();
    }
  }

  void _reload() {
    final service = _service;
    if (service == null || !mounted) return;
    // A block: an arrow would hand setState the Future (a debug assert).
    setState(() {
      _evaluation = service.evaluate(widget.playlistKey);
    });
  }

  @override
  void dispose() {
    _service?.removeListener(_reload);
    super.dispose();
  }

  SonusCollection? get _collection => SonusCollection.byKey(widget.playlistKey);

  /// The type printed on the sleeve: Living Playlists say so; Made by Sonus
  /// sleeves carry no printed label, like a released album's.
  String? get _sleeveLabel => _collection == null ? 'LIVING' : null;

  String _name(LivingPlaylistService service) =>
      _collection?.title ??
      service.livingPlaylist(widget.playlistKey)?.name ??
      'Living Playlist';

  @override
  Widget build(BuildContext context) {
    final service = _service;
    final custom = service?.livingPlaylist(widget.playlistKey);
    return Scaffold(
      key: const ValueKey<String>('living-playlist-page'),
      appBar: AppBar(
        title: Text(service == null ? 'Living Playlist' : _name(service)),
        actions: [
          if (service != null)
            PopupMenuButton<_Action>(
              key: const ValueKey<String>('living-playlist-menu'),
              enabled: !_busy,
              tooltip: 'Playlist options',
              onSelected: (a) => unawaited(_act(a, service)),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: _Action.freeze,
                  child: ListTile(
                    leading: Icon(Icons.ac_unit_rounded),
                    title: Text('Save as a playlist'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: _Action.customize,
                  child: ListTile(
                    leading: Icon(Icons.palette_outlined),
                    title: Text('Design the sleeve'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                if (custom != null) ...[
                  const PopupMenuItem(
                    value: _Action.edit,
                    child: ListTile(
                      leading: Icon(Icons.tune_rounded),
                      title: Text('Edit rules'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  const PopupMenuItem(
                    value: _Action.delete,
                    child: ListTile(
                      leading: Icon(Icons.delete_outline_rounded),
                      title: Text('Delete'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
      body: service == null
          ? const SonusStateView.loading()
          : FutureBuilder<LivingPlaylistEvaluation>(
              future: _evaluation,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return SonusStateView(
                    icon: Icons.error_outline_rounded,
                    isError: true,
                    title: 'This playlist could not load.',
                    action: FilledButton(
                      onPressed: _reload,
                      child: const Text('Try again'),
                    ),
                  );
                }
                final evaluation = snapshot.data;
                if (evaluation == null) {
                  return const SonusStateView.loading();
                }
                return _body(context, service, evaluation);
              },
            ),
    );
  }

  Widget _body(
    BuildContext context,
    LivingPlaylistService service,
    LivingPlaylistEvaluation evaluation,
  ) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final rules = service.rulesFor(widget.playlistKey);
    final style = service.styleFor(widget.playlistKey);
    final members = evaluation.members;
    final covers = sleeveCoversOf(members.map((m) => m.track));
    final paths = sleevePaths(
      [for (final c in covers.take(4)) c.path],
      style,
      service.intelligence.latest,
    );
    final excluded = service.exclusionsFor(widget.playlistKey);
    final coordinator = context.read<PlaybackCoordinator?>();
    final description =
        _collection?.description ??
        (rules == null ? '' : LivingRulesCopy.summary(rules));

    final header = Padding(
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 12),
      child: LayoutBuilder(
        builder: (context, c) {
          final size = (c.maxWidth * 0.42).clamp(110.0, 190.0);
          return Column(
            children: [
              PlaylistSleeve(
                artworkPaths: paths,
                size: size,
                style: style,
                typeLabel: _sleeveLabel,
              ),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: Text(
                  _name(service),
                  key: const ValueKey<String>('living-playlist-title'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _counts(evaluation),
                key: const ValueKey<String>('living-playlist-count'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey<String>('living-play-all'),
                      onPressed: members.isEmpty || coordinator == null
                          ? null
                          : () => unawaited(
                              coordinator.playTracks([
                                for (final m in members) m.track,
                              ]),
                            ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Play all', maxLines: 1),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('living-shuffle'),
                      onPressed: members.isEmpty || coordinator == null
                          ? null
                          : () => unawaited(_shuffle(coordinator, members)),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.shuffle_rounded),
                      label: const Text('Shuffle', maxLines: 1),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );

    final excludedTracks = _showExcluded
        ? [
            for (final id in excluded)
              ?service.intelligence.latest?.tracksById[id],
          ]
        : const <LibraryTrack>[];

    return StreamBuilder<NowPlayingMark>(
      stream: coordinator == null ? null : NowPlayingMark.changes(coordinator),
      initialData: coordinator == null
          ? const NowPlayingMark()
          : NowPlayingMark.of(coordinator.currentState),
      builder: (context, mark) {
        final now = mark.data ?? const NowPlayingMark();
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: header),
            if (members.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: SonusStateView(
                  key: const ValueKey<String>('living-playlist-empty'),
                  icon: Icons.auto_awesome_outlined,
                  title: 'No songs qualify yet',
                  message: _collection != null
                      ? 'This collection fills itself as your listening and '
                            'charts grow.'
                      : 'No available song meets these rules right now. '
                            'Edit the rules or keep listening.',
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter - 6),
                sliver: SliverList.builder(
                  itemCount: members.length,
                  itemBuilder: (context, i) => _MemberTile(
                    member: members[i],
                    index: i,
                    isCurrent: now.songId == members[i].track.songId,
                    isPlaying: now.isPlaying,
                    onPlay: coordinator == null
                        ? null
                        : () => unawaited(
                            coordinator.playTracks([
                              for (final m in members) m.track,
                            ], startIndex: i),
                          ),
                    onExclude: () =>
                        unawaited(_exclude(service, members[i].track)),
                  ),
                ),
              ),
            if (excluded.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 0),
                sliver: SliverToBoxAdapter(
                  child: TextButton.icon(
                    key: const ValueKey<String>('living-show-excluded'),
                    onPressed: () =>
                        setState(() => _showExcluded = !_showExcluded),
                    icon: Icon(
                      _showExcluded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                    ),
                    label: Text(
                      _showExcluded
                          ? 'Hide left-out songs'
                          : 'Left out by you (${excluded.length})',
                    ),
                  ),
                ),
              ),
            for (final track in excludedTracks)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter - 6),
                sliver: SliverToBoxAdapter(
                  child: SonusTrackTile(
                    title: track.displayTitle,
                    subtitle: track.creditLine,
                    artworkPath: track.artworkPath,
                    enabled: false,
                    trailing: TextButton(
                      key: ValueKey<String>('living-include-${track.songId}'),
                      onPressed: () => unawaited(
                        service.include(widget.playlistKey, track.songId),
                      ),
                      child: const Text('Bring back'),
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 120 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        );
      },
    );
  }

  static String _counts(LivingPlaylistEvaluation e) {
    final shown = e.members.length;
    final songs = shown == 1 ? '1 song' : '$shown songs';
    final more = e.qualifyingCount > shown
        ? ' of ${e.qualifyingCount} that qualify'
        : '';
    final left = e.excludedCount > 0 ? ' · ${e.excludedCount} left out' : '';
    return '$songs$more$left · updates as you listen';
  }

  Future<void> _shuffle(
    PlaybackCoordinator coordinator,
    List<LivingPlaylistMember> members,
  ) {
    final order = List<int>.generate(members.length, (i) => i)
      ..shuffle(math.Random());
    return coordinator.playTracks(
      [for (final m in members) m.track],
      startIndex: order.first,
      shuffleOrder: order,
    );
  }

  Future<void> _exclude(
    LivingPlaylistService service,
    LibraryTrack track,
  ) async {
    await service.exclude(widget.playlistKey, track.songId);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${track.displayTitle} is left out of this playlist.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () =>
                unawaited(service.include(widget.playlistKey, track.songId)),
          ),
        ),
      );
  }

  Future<void> _act(_Action action, LivingPlaylistService service) async {
    switch (action) {
      case _Action.freeze:
        await _freeze(service);
      case _Action.customize:
        await _customize(service);
      case _Action.edit:
        await LivingRuleBuilderPage.open(
          context,
          editing: service.livingPlaylist(widget.playlistKey),
        );
      case _Action.delete:
        await _delete(service);
    }
  }

  Future<void> _freeze(LivingPlaylistService service) async {
    final playlists = context.read<PlaylistService?>();
    final messenger = ScaffoldMessenger.of(context);
    if (playlists == null) return;
    setState(() => _busy = true);
    try {
      final evaluation = await service.evaluate(widget.playlistKey);
      final created = await playlists.createPlaylist(
        name: '${_name(service)} (saved)',
      );
      await playlists.addSongs(
        playlistId: created.id,
        songIds: [for (final m in evaluation.members) m.track.songId],
      );
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Saved "${created.name}" with ${evaluation.members.length} '
              'songs. It will not change.',
            ),
          ),
        );
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'sonus.playlists',
          context: ErrorDescription('while saving a Living Playlist'),
        ),
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save the playlist.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _customize(LivingPlaylistService service) async {
    final evaluation = await service.evaluate(widget.playlistKey);
    if (!mounted) return;
    final style = await showSleeveCustomizer(
      context,
      playlistName: _name(service),
      initial: service.styleFor(widget.playlistKey),
      covers: sleeveCoversOf(evaluation.members.map((m) => m.track)),
      typeLabel: _sleeveLabel,
    );
    if (style == null) return;
    await service.saveStyle(widget.playlistKey, style);
  }

  Future<void> _delete(LivingPlaylistService service) async {
    final name = _name(service);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Living Playlist?'),
        content: Text(
          'Delete "$name"? Only its rules go: your songs and their history '
          'stay in your library.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('living-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final navigator = Navigator.of(context);
    await service.delete(widget.playlistKey);
    navigator.pop();
  }
}

enum _Action { freeze, customize, edit, delete }

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.index,
    required this.isCurrent,
    required this.isPlaying,
    required this.onPlay,
    required this.onExclude,
  });

  final LivingPlaylistMember member;
  final int index;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback? onPlay;
  final VoidCallback onExclude;

  @override
  Widget build(BuildContext context) {
    final track = member.track;
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SonusTrackTile(
          inkKey: ValueKey<String>('living-track-${track.songId}'),
          leadingNumber: '${index + 1}',
          title: track.displayTitle,
          subtitle: track.creditLine,
          artworkPath: track.artworkPath,
          isCurrent: isCurrent,
          isPlaying: isPlaying,
          onTap: onPlay,
          trailing: IconButton(
            key: ValueKey<String>('living-exclude-${track.songId}'),
            tooltip: 'Leave out of this playlist',
            icon: const Icon(Icons.remove_circle_outline_rounded),
            onPressed: onExclude,
          ),
        ),
        if (member.reasons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(64, 0, 12, 8),
            child: Text(
              member.reasons.join(' · '),
              key: ValueKey<String>('living-reason-${track.songId}'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}
