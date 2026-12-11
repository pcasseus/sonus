import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_page_header.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../application/models/playlist_summary.dart';
import '../../application/services/living_playlist_service.dart';
import '../../application/services/playlist_service.dart';
import '../../domain/living/sonus_collections.dart';
import '../../domain/presentation/playlist_sleeve_style.dart';
import '../controllers/playlists_controller.dart';
import '../living/living_playlist_page.dart';
import '../living/living_rule_builder_page.dart';
import '../widgets/playlist_sleeve.dart';
import '../widgets/sleeve_customizer.dart';
import 'playlist_detail_page.dart';

class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({super.key});

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
  PlaylistService? _service;
  PlaylistsController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final service = context.watch<PlaylistService?>();

    if (identical(service, _service)) {
      return;
    }

    _controller?.dispose();
    _controller = null;
    _service = service;

    if (service == null) {
      return;
    }

    final controller = PlaylistsController(service: service);

    _controller = controller;

    unawaited(controller.load());
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    // App Update 1.6: Living Playlists and Made by Sonus, when provided.
    final living = context.watch<LivingPlaylistService?>();

    if (controller == null) {
      return const SizedBox(
        key: ValueKey<String>('app-destination-playlists'),
        child: Center(child: Text('Loading playlists...')),
      );
    }

    return SizedBox(
      key: const ValueKey<String>('app-destination-playlists'),
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          if (controller.isLoading && controller.playlists.isEmpty) {
            return const SonusStateView.loading();
          }

          if (controller.hasError && controller.playlists.isEmpty) {
            return _PlaylistsLoadError(onRetry: controller.load);
          }

          final gutter = SonusTheme.of(context).metrics.pageGutter;

          return RefreshIndicator(
            onRefresh: controller.refresh,
            child: CustomScrollView(
              key: const PageStorageKey<String>('playlists-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _PlaylistsHeader(
                    playlistCount: controller.playlists.length,
                    isBusy: controller.isMutating,
                    onCreate: () => living == null
                        ? _createPlaylist(controller)
                        : _chooseCreation(controller),
                  ),
                ),
                if (controller.hasError)
                  SliverToBoxAdapter(
                    child: _RefreshErrorBanner(onRetry: controller.refresh),
                  ),
                if (living != null) ...[
                  _SectionTitle(
                    key: const ValueKey<String>('playlists-section-yours'),
                    title: 'Your Playlists',
                  ),
                  if (controller.isEmpty && living.livingPlaylists.isEmpty)
                    const SliverToBoxAdapter(child: _YoursEmpty()),
                  if (living.livingPlaylists.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 0),
                      sliver: SliverList.builder(
                        itemCount: living.livingPlaylists.length,
                        itemBuilder: (context, i) {
                          final p = living.livingPlaylists[i];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _LivingCard(
                              service: living,
                              playlistKey: p.id,
                              title: p.name,
                              typeLabel: 'LIVING',
                            ),
                          );
                        },
                      ),
                    ),
                ],
                if (controller.isEmpty && living == null)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyPlaylistsState(),
                  )
                else if (!controller.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      4,
                      gutter,
                      living == null
                          ? 120 + MediaQuery.paddingOf(context).bottom
                          : 8,
                    ),
                    sliver: SliverLayoutBuilder(
                      builder: (context, constraints) {
                        // One card per row on phones; wide screens place
                        // cards side by side instead of stretching them.
                        // Cards sharing a row take the tallest card's
                        // height, so no text size can overflow them.
                        final columns = (constraints.crossAxisExtent / 360)
                            .floor()
                            .clamp(1, 3);
                        final playlists = controller.playlists;
                        final rows = (playlists.length / columns).ceil();

                        Widget card(int index) {
                          final summary = playlists[index];

                          return _PlaylistCard(
                            summary: summary,
                            style:
                                living?.styleFor(summary.playlist.id) ??
                                PlaylistSleeveStyle.standard,
                            artworkPaths: sleevePaths(
                              summary.artworkPaths,
                              living?.styleFor(summary.playlist.id) ??
                                  PlaylistSleeveStyle.standard,
                              living?.intelligence.latest,
                            ),
                            onCustomize: living == null
                                ? null
                                : () => _customize(living, summary),
                            isBusy: controller.isMutating,
                            onOpen: () => _openPlaylist(controller, summary),
                            onRename: () =>
                                _renamePlaylist(controller, summary),
                            onDelete: () =>
                                _deletePlaylist(controller, summary),
                          );
                        }

                        return SliverList.builder(
                          itemCount: rows,
                          itemBuilder: (context, row) {
                            final first = row * columns;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: columns == 1
                                  ? card(first)
                                  : IntrinsicHeight(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (var c = 0; c < columns; c++) ...[
                                            if (c > 0)
                                              const SizedBox(width: 10),
                                            Expanded(
                                              child:
                                                  first + c < playlists.length
                                                  ? card(first + c)
                                                  : const SizedBox.shrink(),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                if (living != null) ...[
                  _SectionTitle(
                    key: const ValueKey<String>('playlists-section-sonus'),
                    title: 'Made by Sonus',
                    subtitle:
                        'Collections that update themselves from your '
                        'listening and your charts.',
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      4,
                      gutter,
                      120 + MediaQuery.paddingOf(context).bottom,
                    ),
                    sliver: SliverList.builder(
                      itemCount: SonusCollection.values.length,
                      itemBuilder: (context, i) {
                        final c = SonusCollection.values[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _LivingCard(
                            service: living,
                            playlistKey: c.key,
                            title: c.title,
                            description: c.description,
                            typeLabel: 'MADE BY SONUS',
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// App Update 1.6: a playlist you fill yourself, or one that fills
  /// itself from rules.
  Future<void> _chooseCreation(PlaylistsController controller) async {
    final choice = await showModalBottomSheet<_Creation>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const ValueKey<String>('playlist-create-manual'),
              leading: const Icon(Icons.queue_music_rounded),
              title: const Text('Playlist'),
              subtitle: const Text('Choose the songs and their order.'),
              onTap: () => Navigator.of(sheetContext).pop(_Creation.manual),
            ),
            ListTile(
              key: const ValueKey<String>('playlist-create-living'),
              leading: const Icon(Icons.auto_awesome_rounded),
              title: const Text('Living Playlist'),
              subtitle: const Text(
                'Set rules; the songs update as you listen.',
              ),
              onTap: () => Navigator.of(sheetContext).pop(_Creation.living),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _Creation.manual:
        await _createPlaylist(controller);
      case _Creation.living:
        final id = await LivingRuleBuilderPage.open(context);
        if (mounted && id != null) {
          await LivingPlaylistPage.open(context, id);
        }
    }
  }

  Future<void> _customize(
    LivingPlaylistService living,
    PlaylistSummary summary,
  ) async {
    final service = _service;
    if (service == null) return;
    final detail = await service.getPlaylist(summary.playlist.id);
    if (!mounted) return;
    final style = await showSleeveCustomizer(
      context,
      playlistName: summary.playlist.name,
      initial: living.styleFor(summary.playlist.id),
      covers: sleeveCoversOf(detail.tracks.map((t) => t.track)),
      typeLabel: 'PLAYLIST',
    );
    if (style == null) return;
    await living.saveStyle(summary.playlist.id, style);
  }

  Future<void> _createPlaylist(PlaylistsController controller) async {
    final name = await _showPlaylistNameDialog(
      context,
      title: 'New playlist',
      actionLabel: 'Create',
    );

    if (!mounted || name == null) {
      return;
    }

    final created = await controller.createPlaylist(name);

    if (!mounted) {
      return;
    }

    if (!created) {
      _showError('Could not create playlist.');
    }
  }

  Future<void> _renamePlaylist(
    PlaylistsController controller,
    PlaylistSummary summary,
  ) async {
    final name = await _showPlaylistNameDialog(
      context,
      title: 'Rename playlist',
      actionLabel: 'Save',
      initialValue: summary.playlist.name,
    );

    if (!mounted || name == null) {
      return;
    }

    final renamed = await controller.renamePlaylist(
      playlistId: summary.playlist.id,
      name: name,
    );

    if (!mounted) {
      return;
    }

    if (!renamed) {
      _showError('Could not rename playlist.');
    }
  }

  Future<void> _deletePlaylist(
    PlaylistsController controller,
    PlaylistSummary summary,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete playlist?'),
          content: Text(
            'Delete "${summary.playlist.name}"? '
            'Your music files will not be deleted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('playlist-delete-confirm-button'),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) {
      return;
    }

    final living = context.read<LivingPlaylistService?>();
    final deleted = await controller.deletePlaylist(summary.playlist.id);
    if (deleted && living != null) {
      // Its sleeve design goes with it.
      await living.forgetPlaylist(summary.playlist.id);
    }

    if (!mounted) {
      return;
    }

    if (!deleted) {
      _showError('Could not delete playlist.');
    }
  }

  Future<void> _openPlaylist(
    PlaylistsController controller,
    PlaylistSummary summary,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailPage(
          playlistId: summary.playlist.id,
          initialName: summary.playlist.name,
        ),
      ),
    );

    if (mounted) {
      await controller.refresh();
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}

class _PlaylistsHeader extends StatelessWidget {
  const _PlaylistsHeader({
    required this.playlistCount,
    required this.isBusy,
    required this.onCreate,
  });

  final int playlistCount;
  final bool isBusy;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);

    return SonusPageHeader(
      title: 'Playlists',
      titleKey: const ValueKey<String>('playlists-page-title'),
      subtitle: playlistCount == 1 ? '1 playlist' : '$playlistCount playlists',
      subtitleKey: const ValueKey<String>('playlists-count-label'),
      trailing: FilledButton.icon(
        key: const ValueKey<String>('playlists-create-button'),
        onPressed: isBusy ? null : onCreate,
        style: FilledButton.styleFrom(
          backgroundColor: tokens.colors.accentPrimary,
          foregroundColor: tokens.colors.onAccentPrimary,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.metrics.controlRadius),
          ),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New'),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.summary,
    required this.style,
    required this.artworkPaths,
    required this.onCustomize,
    required this.isBusy,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
  });

  final PlaylistSummary summary;
  final PlaylistSleeveStyle style;
  final List<String> artworkPaths;

  /// Opens the sleeve designer; null when it is not available.
  final VoidCallback? onCustomize;
  final bool isBusy;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final playlist = summary.playlist;

    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        side: BorderSide(color: colors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('playlist-card-${playlist.id}'),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 2, 10),
          child: Row(
            children: [
              PlaylistSleeve(
                artworkPaths: artworkPaths,
                size: 64,
                style: style,
                typeLabel: 'PLAYLIST',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      summary.trackCount == 1
                          ? '1 song'
                          : '${summary.trackCount} songs',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_PlaylistAction>(
                key: ValueKey<String>('playlist-menu-${playlist.id}'),
                enabled: !isBusy,
                tooltip: 'Playlist options',
                onSelected: (action) {
                  switch (action) {
                    case _PlaylistAction.rename:
                      onRename();
                    case _PlaylistAction.customize:
                      onCustomize?.call();
                    case _PlaylistAction.delete:
                      onDelete();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: _PlaylistAction.rename,
                    child: ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Rename'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  if (onCustomize != null)
                    const PopupMenuItem(
                      value: _PlaylistAction.customize,
                      child: ListTile(
                        leading: Icon(Icons.palette_outlined),
                        title: Text('Design the sleeve'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  const PopupMenuItem(
                    value: _PlaylistAction.delete,
                    child: ListTile(
                      leading: Icon(Icons.delete_outline_rounded),
                      title: Text('Delete'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyPlaylistsState extends StatelessWidget {
  const _EmptyPlaylistsState();

  @override
  Widget build(BuildContext context) {
    return const SonusStateView(
      icon: Icons.playlist_add_rounded,
      title: 'No playlists yet',
      message: 'Create a playlist to organize songs your way.',
    );
  }
}

class _PlaylistsLoadError extends StatelessWidget {
  const _PlaylistsLoadError({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return SonusStateView(
      icon: Icons.error_outline_rounded,
      isError: true,
      title: 'Could not load your playlists.',
      action: FilledButton.tonalIcon(
        onPressed: () {
          unawaited(onRetry());
        },
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Try again'),
      ),
    );
  }
}

class _RefreshErrorBanner extends StatelessWidget {
  const _RefreshErrorBanner({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.metrics.pageGutter,
        0,
        tokens.metrics.pageGutter,
        12,
      ),
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            child: Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Playlists could not refresh.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    unawaited(onRetry());
                  },
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _PlaylistAction { rename, customize, delete }

enum _Creation { manual, living }

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final theme = Theme.of(context);
    final gutter = tokens.metrics.pageGutter;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 6),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: tokens.colors.textPrimary,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            if (subtitle case final subtitle?)
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.colors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _YoursEmpty extends StatelessWidget {
  const _YoursEmpty();

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: tokens.metrics.pageGutter),
      child: Text(
        'No playlists yet. Create one to organize songs your way, or a '
        'Living Playlist that fills itself.',
        key: const ValueKey<String>('playlists-yours-empty'),
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: tokens.colors.textSecondary),
      ),
    );
  }
}

/// A Living Playlist or Made by Sonus collection: its sleeve shows the
/// songs it chooses right now.
class _LivingCard extends StatelessWidget {
  const _LivingCard({
    required this.service,
    required this.playlistKey,
    required this.title,
    required this.typeLabel,
    this.description,
  });

  final LivingPlaylistService service;
  final String playlistKey;
  final String title;
  final String? description;
  final String typeLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final style = service.styleFor(playlistKey);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        side: BorderSide(color: colors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey<String>('living-card-$playlistKey'),
        onTap: () => unawaited(LivingPlaylistPage.open(context, playlistKey)),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: FutureBuilder(
            future: service.evaluate(playlistKey),
            builder: (context, snapshot) {
              final e = snapshot.data;
              final covers = e == null
                  ? const <SleeveCover>[]
                  : sleeveCoversOf(e.members.map((m) => m.track));
              final count = e?.members.length;
              return Row(
                children: [
                  PlaylistSleeve(
                    artworkPaths: sleevePaths(
                      [for (final c in covers.take(4)) c.path],
                      style,
                      service.intelligence.latest,
                    ),
                    size: 64,
                    style: style,
                    living: true,
                    typeLabel: typeLabel,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (count != null)
                              count == 1 ? '1 song' : '$count songs',
                            'Living',
                          ].join(' · '),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (description case final description?)
                          Text(
                            description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

Future<String?> _showPlaylistNameDialog(
  BuildContext context, {
  required String title,
  required String actionLabel,
  String initialValue = '',
}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return _PlaylistNameDialog(
        title: title,
        actionLabel: actionLabel,
        initialValue: initialValue,
      );
    },
  );
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.actionLabel,
    required this.initialValue,
  });

  final String title;
  final String actionLabel;
  final String initialValue;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();

    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  Widget build(BuildContext context) {
    final value = _controller.text.trim();

    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey<String>('playlist-name-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 120,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(labelText: 'Playlist name'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) {
          final submitted = _controller.text.trim();

          if (submitted.isNotEmpty) {
            Navigator.of(context).pop(submitted);
          }
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: value.isEmpty
              ? null
              : () => Navigator.of(context).pop(value),
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
