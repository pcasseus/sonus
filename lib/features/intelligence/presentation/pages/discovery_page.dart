import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../application/library_intelligence_service.dart';
import '../../domain/discovery/library_discovery.dart';

/// Personal Music Discovery (App Update 1.6): music already in your
/// library that your listening suggests you return to or explore, each
/// with the reason. Nothing leaves the device.
class DiscoveryPage extends StatefulWidget {
  const DiscoveryPage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const DiscoveryPage()));

  @override
  State<DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends State<DiscoveryPage> {
  LibraryIntelligenceService? _service;
  Future<Map<DiscoveryShelf, List<DiscoveryItem>>>? _shelves;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = context.watch<LibraryIntelligenceService?>();
    if (identical(service, _service)) return;
    _service = service;
    _load();
  }

  void _load() {
    final service = _service;
    if (service == null) return;
    setState(() {
      _shelves = service.snapshot().then(LibraryDiscovery.build);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    return Scaffold(
      key: const ValueKey<String>('discovery-page'),
      appBar: AppBar(title: const Text('Discover your library')),
      body: FutureBuilder<Map<DiscoveryShelf, List<DiscoveryItem>>>(
        future: _shelves,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return SonusStateView(
              icon: Icons.error_outline_rounded,
              isError: true,
              title: 'Discovery could not load.',
              action: FilledButton(
                onPressed: _load,
                child: const Text('Try again'),
              ),
            );
          }
          final shelves = snapshot.data;
          if (shelves == null) {
            return const SonusStateView.loading(label: 'Looking through');
          }
          final filled = [
            for (final shelf in DiscoveryShelf.values)
              if (shelves[shelf]?.isNotEmpty ?? false) shelf,
          ];
          if (filled.isEmpty) {
            return const SonusStateView(
              key: ValueKey<String>('discovery-empty'),
              icon: Icons.explore_outlined,
              title: 'Nothing to suggest yet',
              message:
                  'Discovery learns from your listening. Keep playing and '
                  'it will find songs and albums worth a return.',
            );
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(
              0,
              8,
              0,
              120 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: Text(
                  'From your own library and listening, worked out on this '
                  'device.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: tokens.colors.textSecondary,
                  ),
                ),
              ),
              for (final shelf in filled)
                _Shelf(shelf: shelf, items: shelves[shelf]!),
            ],
          );
        },
      ),
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({required this.shelf, required this.items});

  final DiscoveryShelf shelf;
  final List<DiscoveryItem> items;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final theme = Theme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final coordinator = context.read<PlaybackCoordinator?>();
    return Padding(
      key: ValueKey<String>('discovery-shelf-${shelf.name}'),
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    shelf.title,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: tokens.colors.textPrimary,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  shelf.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final item in items.take(8))
            ListTile(
              key: ValueKey<String>('discovery-${shelf.name}-${item.id}'),
              contentPadding: EdgeInsets.symmetric(horizontal: gutter),
              minVerticalPadding: 10,
              leading: SonusArtworkImage(
                path: item.artworkPath,
                size: 52,
                placeholderIcon: shelf.isAlbums
                    ? Icons.album_rounded
                    : Icons.music_note_rounded,
              ),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${item.subtitle}\n${item.reason}',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              isThreeLine: true,
              trailing: coordinator == null
                  ? null
                  : IconButton(
                      tooltip: 'Play ${item.title}',
                      icon: const Icon(Icons.play_circle_outline_rounded),
                      onPressed: () =>
                          unawaited(coordinator.playTracks(item.tracks)),
                    ),
              onTap: coordinator == null
                  ? null
                  : () => unawaited(coordinator.playTracks(item.tracks)),
            ),
        ],
      ),
    );
  }
}
