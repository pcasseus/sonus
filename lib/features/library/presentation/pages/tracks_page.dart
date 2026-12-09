import '../../../player/presentation/models/now_playing_mark.dart';
import 'package:flutter/rendering.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_page_header.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/design/widgets/sonus_scroll_to_top.dart';
import '../../../../core/design/widgets/sonus_track_tile.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../../account/application/controllers/account_controller.dart';
import '../../../artwork/application/services/artwork_assignment_service.dart';
import '../../../artwork/application/services/artwork_file_picker.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../playlists/presentation/widgets/add_to_playlist_sheet.dart';
import '../../application/models/library_artist.dart';
import '../../application/services/external_metadata_application_service.dart';
import '../../application/services/external_metadata_proposal_service.dart';
import '../../application/services/metadata_provider.dart';
import '../../application/models/library_track.dart';
import '../../application/models/library_track_order.dart';
import '../models/alphabet_index.dart';
import '../widgets/alphabet_rail.dart';
import '../../application/repositories/library_query_repository.dart';
import '../../application/services/artist_creation_service.dart';
import '../../application/services/song_block_service.dart';
import '../../application/services/track_profile_editing_service.dart';
import '../../domain/repositories/song_artist_credit_repository.dart';
import '../controllers/library_tracks_controller.dart';
import '../controllers/track_selection_controller.dart';
import '../models/track_profile_edit_draft.dart';
import '../widgets/permanent_deletion/batch_song_deletion.dart';
import '../widgets/track_selection_bar.dart';
import '../widgets/track_studio_launcher.dart';
import 'album_profile_page.dart';
import 'artist_profile_page.dart';
import 'track_studio_page.dart';
import '../../../song_stats/presentation/song_stats_navigation.dart';

class TracksPage extends StatefulWidget {
  const TracksPage({
    super.key,
    this.changes,
    this.rowStyle = SonusTrackTileStyle.card,
    this.sortLabelInside = false,
  });

  /// Reloads after library edits, imports and recorded listening; the
  /// shared signal if null.
  final LibraryChangeSignal? changes;

  /// How song rows sit on the page. [SonusTrackTileStyle.card] (each song
  /// in its own rounded tile) is today's look; the lined styles are the
  /// 2026-12-09 refinement proposal (flat rows with hairlines, as Sonus
  /// 100), which also tighten the gap beside the A-Z rail.
  final SonusTrackTileStyle rowStyle;

  /// Refinement proposal: the sort field's "Sort by" label sits inside
  /// the filled field instead of floating on its top edge, in the gap
  /// under Play all and Shuffle. Off by default (today's look).
  final bool sortLabelInside;

  @override
  State<TracksPage> createState() => _TracksPageState();
}

class _TracksPageState extends State<TracksPage> {
  LibraryChangeRefresher? _refresher;
  LibraryTracksController? _controller;
  LibraryQueryRepository? _repository;

  final ScrollController _scroll = ScrollController();
  bool _canDeleteFromLibrary = false;
  final TrackSelectionController _selection = TrackSelectionController();
  final GlobalKey _listStartKey = GlobalKey();
  final GlobalKey _jumpTargetKey = GlobalKey();
  String? _jumpSongId;
  String? _scrubLetter;

  List<LibraryTrack>? _indexedTracks;
  LibraryTrackOrder? _indexedOrder;
  AlphabetIndex? _index;

  /// The song now playing, read from the player without changing it. Only
  /// changes of song or play state rebuild the list, not position updates.
  Stream<NowPlayingMark>? _nowPlaying;
  PlaybackCoordinator? _coordinator;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Deleting from the library needs the app database (App Update 1.2,
    // BUG-03); pages hosted without one only offer the other actions.
    try {
      context.read<AppDatabase>();
      _canDeleteFromLibrary = true;
    } on ProviderNotFoundException {
      _canDeleteFromLibrary = false;
    }

    final repository = context.watch<LibraryQueryRepository?>();

    if (repository == null || identical(repository, _repository)) {
      return;
    }

    _refresher?.dispose();
    _controller?.dispose();

    _repository = repository;

    final coordinator = context.read<PlaybackCoordinator>();
    if (!identical(coordinator, _coordinator)) {
      _coordinator = coordinator;
      _nowPlaying = NowPlayingMark.changes(coordinator);
    }

    _controller = LibraryTracksController(
      repository: repository,
      playbackCoordinator: coordinator,
      songArtistCreditRepository: context.read<SongArtistCreditRepository?>(),
      trackProfileEditingService: context.read<TrackProfileEditingService?>(),
      songBlockService: context.read<SongBlockService?>(),
      artworkAssignmentService: context.read<ArtworkAssignmentService?>(),
      artworkFilePicker: context.read<ArtworkFilePicker?>(),
    );

    final controller = _controller!;
    _refresher = LibraryChangeRefresher(
      signal: widget.changes ?? LibraryChangeSignal.shared,
      kinds: LibraryChangeKind.values.toSet(),
      onChange: () => unawaited(controller.refresh()),
    );
    unawaited(controller.load());
  }

  /// The letter index for the list on screen, or null when the sort is not
  /// alphabetical (date added) or there is only one letter.
  AlphabetIndex? _alphabetFor(
    List<LibraryTrack> tracks,
    LibraryTrackOrder order,
  ) {
    if (order == LibraryTrackOrder.dateAdded) return null;
    if (!identical(tracks, _indexedTracks) || order != _indexedOrder) {
      _indexedTracks = tracks;
      _indexedOrder = order;
      _index = AlphabetIndex.build([
        for (final track in tracks)
          order == LibraryTrackOrder.artist ? track.artistName : track.title,
      ]);
    }
    final index = _index;
    return index != null && index.isUseful ? index : null;
  }

  void _jumpToLetter(
    String letter,
    AlphabetIndex index,
    List<LibraryTrack> tracks,
  ) {
    final row = index.indexFor(letter);
    final start = _listStartKey.currentContext?.findRenderObject();
    if (row == null || start is! RenderBox || !_scroll.hasClients) return;

    final position = _scroll.position;
    final viewport = RenderAbstractViewport.of(start);
    final listStart = viewport.getOffsetToReveal(start, 0).offset;
    // The list's average row height, as the scroll view currently
    // estimates it; the exact row is then brought to the top.
    final listExtent =
        position.maxScrollExtent + position.viewportDimension - listStart;
    final rowHeight = tracks.isEmpty ? 0.0 : listExtent / tracks.length;
    _scroll.jumpTo(
      (listStart + row * rowHeight).clamp(0.0, position.maxScrollExtent),
    );

    setState(() => _jumpSongId = tracks[row].songId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _jumpTargetKey.currentContext;
      if (target != null && mounted) {
        Scrollable.ensureVisible(target, alignment: 0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final accountController = context.watch<AccountController?>();
    final userId = accountController?.user?.id;

    if (controller == null) {
      return const SizedBox(
        key: ValueKey<String>('app-destination-tracks'),
        child: Center(child: Text('Loading tracks...')),
      );
    }

    return SizedBox(
      key: const ValueKey<String>('app-destination-tracks'),
      child: AnimatedBuilder(
        animation: Listenable.merge([controller, _selection]),
        builder: (context, _) {
          final selecting = _selection.isActive;
          final visibleTracks = controller.tracks
              .where(_hasAvailableMedia)
              .toList(growable: false);

          if (controller.isLoading && controller.tracks.isEmpty) {
            return const SonusStateView.loading();
          }

          if (controller.hasError && controller.tracks.isEmpty) {
            return _LibraryLoadError(
              message: 'Could not load your tracks.',
              onRetry: controller.load,
            );
          }

          if (!controller.isLoading && visibleTracks.isEmpty) {
            return RefreshIndicator(
              onRefresh: controller.refresh,
              child: const CustomScrollView(
                physics: AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _EmptyTracksState(),
                  ),
                ],
              ),
            );
          }

          final gutter = SonusTheme.of(context).metrics.pageGutter;
          final alphabet = _alphabetFor(visibleTracks, controller.order);
          final railSpace = alphabet == null ? 0.0 : AlphabetRail.width + 2;
          final lined = widget.rowStyle != SonusTrackTileStyle.card;
          // Lined rows start at the page gutter, under the header; beside
          // the rail they stop 4dp short of it (the boxed rows keep a
          // gutter's width there, which narrow screens cannot spare).
          final listPadding = lined
              ? EdgeInsets.fromLTRB(
                  gutter,
                  4,
                  alphabet == null ? gutter - 8 : railSpace + 4,
                  120 + MediaQuery.paddingOf(context).bottom,
                )
              : EdgeInsets.fromLTRB(
                  gutter - 4,
                  4,
                  gutter - 4 + railSpace,
                  120 + MediaQuery.paddingOf(context).bottom,
                );

          // App Update 1.2 (BUG-04): Back to top, as on Charts, clear of the
          // A-Z rail. It only scrolls: the search, sort and selection stay.
          final list = SonusScrollToTop(
            controller: _scroll,
            buttonKey: const ValueKey<String>('tracks-scroll-to-top'),
            end: 16 + railSpace,
            child: RefreshIndicator(
              onRefresh: controller.refresh,
              child: StreamBuilder<NowPlayingMark>(
                stream: _nowPlaying,
                initialData: _coordinator == null
                    ? const NowPlayingMark()
                    : NowPlayingMark.of(_coordinator!.currentState),
                builder: (context, current) => CustomScrollView(
                  key: const PageStorageKey<String>('tracks-list'),
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: _TracksHeader(trackCount: visibleTracks.length),
                    ),
                    SliverToBoxAdapter(
                      child: _TracksControls(
                        controller: controller,
                        sortLabelInside: widget.sortLabelInside,
                        // Lined rows: the controls end where the rows do,
                        // leaving the A-Z rail its own clear column.
                        end: lined && alphabet != null ? railSpace + 4 : null,
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(key: _listStartKey, height: 0),
                    ),
                    SliverPadding(
                      padding: listPadding,
                      // Lazy: only rows on screen are built, for large libraries.
                      sliver: SliverList.builder(
                        itemCount: visibleTracks.length,
                        itemBuilder: (context, index) {
                          final track = visibleTracks[index];

                          final tile = _TrackTile(
                            track: track,
                            style: widget.rowStyle,
                            showSeparator: index < visibleTracks.length - 1,
                            isPlayable: controller.isTrackPlayable(track),
                            isCurrent:
                                current.data?.marks(track.songId) ?? false,
                            isNowPlaying: current.data?.isPlaying ?? false,
                            canEditArtwork: controller.canEditArtwork,
                            canEditTrack: controller.canEditTrack(userId),
                            canSetBlocked: controller.canSetTrackBlocked(
                              userId,
                            ),
                            selected: selecting
                                ? _selection.isSelected(track.songId)
                                : null,
                            onSelect: () => _selection.start(track.songId),
                            onToggleSelected: () =>
                                _selection.toggle(track.songId),
                            onGoToAlbum: () => _openAlbum(track),
                            onGoToArtist: () => _openArtist(track),
                            onPlay: () => controller.playTrack(track),
                            onPlayNext: () => controller.playNext(track),
                            onAddToQueue: () => controller.addToQueue(track),
                            onAddToPlaylist: () =>
                                showAddToPlaylistFlow(context, track),
                            onEditTrack: () =>
                                _editTrack(controller, track, userId),
                            onChangeArtwork: () =>
                                _changeArtwork(controller, track),
                            onClearArtwork: () =>
                                _clearArtwork(controller, track),
                            onSetBlocked: (isBlocked) => _setTrackBlocked(
                              controller,
                              track,
                              userId,
                              isBlocked,
                            ),
                          );

                          return track.songId == _jumpSongId
                              ? KeyedSubtree(key: _jumpTargetKey, child: tile)
                              : tile;
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );

          final scrubLetter = _scrubLetter;
          return TrackSelectionScope(
            controller: _selection,
            visibleTracks: visibleTracks,
            onDeleteFromLibrary: _canDeleteFromLibrary ? _deleteSelected : null,
            child: alphabet == null
                ? list
                : Stack(
                    children: [
                      list,
                      Positioned(
                        right: 2,
                        top: 8,
                        bottom: 16,
                        child: AlphabetRail(
                          available: alphabet.available,
                          onLetter: (letter) =>
                              _jumpToLetter(letter, alphabet, visibleTracks),
                          onScrubbing: (letter) =>
                              setState(() => _scrubLetter = letter),
                        ),
                      ),
                      if (scrubLetter != null)
                        Center(child: AlphabetScrubBubble(letter: scrubLetter)),
                    ],
                  ),
          );
        },
      ),
    );
  }

  /// App Update 1.2 (BUG-03): deletes the selected songs from the library
  /// after the batch confirmation; their files on the device are kept.
  /// Selection ends only when every song was deleted: after a partial
  /// result the songs kept stay selected (the deleted ones leave the
  /// list), as the message says.
  Future<void> _deleteSelected(List<LibraryTrack> tracks) async {
    final outcome = await showBatchSongDeletion(context, tracks);
    if (outcome != null && outcome.isComplete && mounted) _selection.exit();
  }

  void _openAlbum(LibraryTrack track) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AlbumProfilePage(
          albumId: track.albumId,
          initialAlbumTitle: track.albumTitle,
          initialEditionId: track.albumEditionId,
        ),
      ),
    );
  }

  void _openArtist(LibraryTrack track) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistProfilePage(
          artistId: track.artistId,
          initialArtistName: track.artistName,
        ),
      ),
    );
  }

  bool _hasAvailableMedia(LibraryTrack track) {
    return track.isAvailable &&
        track.filePath != null &&
        track.filePath!.trim().isNotEmpty;
  }

  Future<void> _editTrack(
    LibraryTracksController controller,
    LibraryTrack track,
    String? userId,
  ) async {
    try {
      final repository = _repository;

      if (repository == null) {
        return;
      }

      final artists = await trackStudioArtists(context, repository);
      final albums = await repository.getAlbums();
      final structuredCredits = await controller.getTrackAdditionalCredits(
        track.songId,
      );

      if (!mounted) {
        return;
      }

      final initialAdditionalCredits = trackStudioInitialCredits(
        credits: structuredCredits,
        legacyFeaturedArtists: track.featuredArtists,
        primaryArtistId: track.artistId,
        primaryArtistName: track.artistName,
      );
      final artistCreationService = context.read<ArtistCreationService?>();
      final metadataProvider = context.read<MetadataProvider?>();
      final externalMetadataApplicationService = context
          .read<ExternalMetadataApplicationService?>();
      final externalMetadataProposalService = context
          .read<ExternalMetadataProposalService?>();

      final draft = await Navigator.of(context).push<TrackProfileEditDraft>(
        MaterialPageRoute<TrackProfileEditDraft>(
          builder: (routeContext) {
            return TrackStudioPage(
              track: track,
              userId: userId,
              metadataProvider: metadataProvider,
              externalMetadataApplicationService:
                  externalMetadataApplicationService,
              externalMetadataProposalService: externalMetadataProposalService,
              onMetadataApplied: controller.refresh,
              artists: artists,
              albums: albums,
              initialAdditionalCredits: initialAdditionalCredits,
              canEditDetails: controller.canEditTrack(userId),
              onSaveCredits: controller.canEditTrack(userId)
                  ? trackStudioCreditSaver(
                      track: track,
                      save: (credits) => controller.saveTrackCredits(
                        userId: userId,
                        track: track,
                        additionalCredits: credits,
                      ),
                    )
                  : null,
              onCreateArtist: artistCreationService == null
                  ? null
                  : (name) async {
                      final artist = await artistCreationService.createOrReuse(
                        userId: userId,
                        name: name,
                      );

                      return LibraryArtist(
                        artistId: artist.id,
                        name: artist.name,
                        albumCount: 0,
                        songCount: 0,
                        dateAdded: artist.createdAt,
                      );
                    },
              onChangeArtwork: controller.canEditArtwork
                  ? () => _changeArtwork(controller, track)
                  : null,
              onClearArtwork: controller.canEditArtwork
                  ? () => _clearArtwork(controller, track)
                  : null,
            );
          },
        ),
      );
      if (!mounted || draft == null) {
        return;
      }

      final changed = await controller.updateTrackWithCredits(
        userId: userId,
        track: track,
        title: draft.title,
        trackNumber: draft.trackNumber,
        discNumber: draft.discNumber,
        additionalCredits: draft.additionalCredits.map(
          (credit) => credit.toInput(),
        ),
        isSingle: draft.isSingle,
        versionLabel: draft.versionLabel,
        versionCharacteristics: draft.versionCharacteristics,
        releaseStatus: draft.releaseStatus,
        isLeak: draft.isLeak,
        artistId: draft.artistId,
        albumId: draft.albumId,
        albumEditionId: draft.moveToEditionId,
        placementEditionId: draft.placementEditionId,
      );

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Song details updated.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update song details.')),
      );
    }
  }

  Future<void> _setTrackBlocked(
    LibraryTracksController controller,
    LibraryTrack track,
    String? userId,
    bool isBlocked,
  ) async {
    if (!controller.canSetTrackBlocked(userId)) {
      return;
    }

    try {
      final changed = await controller.setTrackBlocked(
        userId: userId,
        track: track,
        isBlocked: isBlocked,
      );

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isBlocked ? 'Song blacklisted.' : 'Removed from blacklist.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update blacklist.')),
      );
    }
  }

  Future<void> _changeArtwork(
    LibraryTracksController controller,
    LibraryTrack track,
  ) async {
    try {
      final changed = await controller.changeArtwork(track);

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Song artwork updated.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update song artwork.')),
      );
    }
  }

  Future<void> _clearArtwork(
    LibraryTracksController controller,
    LibraryTrack track,
  ) async {
    try {
      final changed = await controller.clearArtwork(track);

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Song artwork cleared.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update song artwork.')),
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _selection.dispose();
    _refresher?.dispose();
    _controller?.dispose();
    super.dispose();
  }
}

class _TracksHeader extends StatelessWidget {
  const _TracksHeader({required this.trackCount});

  final int trackCount;

  @override
  Widget build(BuildContext context) {
    return SonusPageHeader(
      title: 'Tracks',
      titleKey: const ValueKey<String>('tracks-page-title'),
      subtitle: trackCount == 1
          ? '1 song in your library'
          : '$trackCount songs in your library',
      subtitleKey: const ValueKey<String>('tracks-count-label'),
    );
  }
}

class _TracksControls extends StatelessWidget {
  const _TracksControls({
    required this.controller,
    this.sortLabelInside = false,
    this.end,
  });

  final LibraryTracksController controller;
  final bool sortLabelInside;

  /// The space after the controls; the page gutter if null (today).
  final double? end;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final radius = BorderRadius.circular(tokens.metrics.controlRadius);
    final gutter = tokens.metrics.pageGutter;

    final playAll = FilledButton.icon(
      key: const ValueKey<String>('tracks-play-all-button'),
      onPressed: controller.playAll,
      icon: const Icon(Icons.play_arrow_rounded),
      label: const Text('Play all', maxLines: 1),
      style: FilledButton.styleFrom(
        backgroundColor: colors.accentPrimary,
        foregroundColor: colors.onAccentPrimary,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    );
    final shuffleStyle = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      foregroundColor: colors.textPrimary,
      side: BorderSide(color: colors.border),
      shape: RoundedRectangleBorder(borderRadius: radius),
    );
    final shuffle = controller.isShuffleEnabled
        ? FilledButton.tonalIcon(
            key: const ValueKey<String>('tracks-shuffle-button'),
            onPressed: () {
              unawaited(controller.toggleShuffle());
            },
            icon: const Icon(Icons.shuffle_on_rounded),
            label: const Text('Shuffle on', maxLines: 1),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: radius),
            ),
          )
        : OutlinedButton.icon(
            key: const ValueKey<String>('tracks-shuffle-button'),
            onPressed: () {
              unawaited(controller.toggleShuffle());
            },
            icon: const Icon(Icons.shuffle_rounded),
            label: const Text('Shuffle', maxLines: 1),
            style: shuffleStyle,
          );
    final sort = DropdownButtonFormField<LibraryTrackOrder>(
      key: const ValueKey<String>('tracks-order-dropdown'),
      initialValue: controller.order,
      isExpanded: true,
      decoration: sortLabelInside
          ? InputDecoration(
              labelText: 'Sort by',
              prefixIcon: const Icon(Icons.sort_rounded),
              filled: true,
              fillColor: colors.raisedSurface,
              // A filled field's label floats inside it, above the value.
              border: UnderlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide.none,
              ),
              enabledBorder: UnderlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide.none,
              ),
              focusedBorder: UnderlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: colors.focus, width: 2),
              ),
              isDense: true,
            )
          : InputDecoration(
              labelText: 'Sort by',
              prefixIcon: const Icon(Icons.sort_rounded),
              filled: true,
              fillColor: colors.raisedSurface,
              border: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: colors.focus, width: 2),
              ),
              isDense: true,
            ),
      items: const [
        DropdownMenuItem(
          value: LibraryTrackOrder.title,
          child: Text('Song name'),
        ),
        DropdownMenuItem(
          value: LibraryTrackOrder.artist,
          child: Text('Artist name'),
        ),
        DropdownMenuItem(
          value: LibraryTrackOrder.dateAdded,
          child: Text('Date added'),
        ),
      ],
      onChanged: (order) {
        if (order != null) {
          unawaited(controller.setOrder(order));
        }
      },
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 0, end ?? gutter, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // One row when there is room; otherwise sort sits under the
          // playback buttons.
          if (constraints.maxWidth >= 640) {
            return Row(
              children: [
                Expanded(child: playAll),
                const SizedBox(width: 10),
                Expanded(child: shuffle),
                const SizedBox(width: 10),
                Expanded(child: sort),
              ],
            );
          }

          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: playAll),
                  const SizedBox(width: 10),
                  Expanded(child: shuffle),
                ],
              ),
              const SizedBox(height: 10),
              sort,
            ],
          );
        },
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    this.style = SonusTrackTileStyle.card,
    this.showSeparator = true,
    required this.isPlayable,
    required this.isCurrent,
    this.isNowPlaying = false,
    required this.canEditArtwork,
    required this.canEditTrack,
    required this.canSetBlocked,
    required this.selected,
    required this.onSelect,
    required this.onToggleSelected,
    required this.onGoToAlbum,
    required this.onGoToArtist,
    required this.onPlay,
    required this.onPlayNext,
    required this.onAddToQueue,
    required this.onAddToPlaylist,
    required this.onEditTrack,
    required this.onChangeArtwork,
    required this.onClearArtwork,
    required this.onSetBlocked,
  });

  final LibraryTrack track;
  final SonusTrackTileStyle style;
  final bool showSeparator;
  final bool isPlayable;
  final bool isCurrent;
  final bool isNowPlaying;
  final bool canEditArtwork;
  final bool canEditTrack;
  final bool canSetBlocked;

  /// Null outside selection mode.
  final bool? selected;
  final VoidCallback onSelect;
  final VoidCallback onToggleSelected;
  final VoidCallback onGoToAlbum;
  final VoidCallback onGoToArtist;

  final Future<void> Function() onPlay;
  final Future<void> Function() onPlayNext;
  final Future<void> Function() onAddToQueue;
  final Future<void> Function() onAddToPlaylist;
  final Future<void> Function() onEditTrack;
  final Future<void> Function() onChangeArtwork;
  final Future<void> Function() onClearArtwork;
  final Future<void> Function(bool isBlocked) onSetBlocked;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final theme = Theme.of(context);
    final albumTitle = track.albumDisplayTitle.trim();

    return SonusTrackTile(
      style: style,
      showSeparator: showSeparator,
      inkKey: ValueKey<String>('track-${track.songId}'),
      title: track.displayTitle,
      subtitle: track.creditLine,
      detail: albumTitle,
      artworkPath: track.artworkPath,
      duration: sonusFormatDuration(track.durationSeconds),
      durationKey: ValueKey<String>('track-duration-${track.songId}'),
      enabled: isPlayable,
      isCurrent: isCurrent,
      isPlaying: isNowPlaying,
      tileColor: style == SonusTrackTileStyle.card
          ? tokens.colors.surface
          : null,
      selected: selected,
      onLongPress: selected == null ? onSelect : onToggleSelected,
      onTap: selected == null ? () => unawaited(onPlay()) : onToggleSelected,
      status: isPlayable
          ? null
          : Text(
              track.isBlocked ? 'Blacklisted' : 'Unavailable',
              key: ValueKey<String>(
                track.isBlocked
                    ? 'track-blocked-${track.songId}'
                    : 'track-unavailable-${track.songId}',
              ),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w700,
              ),
            ),
      trailing: PopupMenuButton<_TrackMenuAction>(
        key: ValueKey<String>('track-menu-${track.songId}'),
        tooltip: 'Song options',
        // Lined rows: a quieter overflow, as the album tracklists.
        iconColor: style == SonusTrackTileStyle.card
            ? null
            : tokens.colors.textSecondary,
        onSelected: (action) {
          switch (action) {
            case _TrackMenuAction.playNext:
              unawaited(onPlayNext());
            case _TrackMenuAction.addToQueue:
              unawaited(onAddToQueue());
            case _TrackMenuAction.addToPlaylist:
              unawaited(onAddToPlaylist());
            case _TrackMenuAction.viewStats:
              unawaited(
                openSongStats(
                  context,
                  songId: track.songId,
                  initialTitle: track.displayTitle,
                ),
              );
            case _TrackMenuAction.goToAlbum:
              onGoToAlbum();
            case _TrackMenuAction.goToArtist:
              onGoToArtist();
            case _TrackMenuAction.select:
              onSelect();
            case _TrackMenuAction.trackStudio:
              unawaited(onEditTrack());
            case _TrackMenuAction.toggleBlocked:
              unawaited(onSetBlocked(!track.isSongBlocked));
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _TrackMenuAction.playNext,
            enabled: isPlayable,
            child: const ListTile(
              leading: Icon(Icons.skip_next_rounded),
              title: Text('Play next'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          PopupMenuItem(
            value: _TrackMenuAction.addToQueue,
            enabled: isPlayable,
            child: const ListTile(
              leading: Icon(Icons.queue_music_rounded),
              title: Text('Add to queue'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: _TrackMenuAction.addToPlaylist,
            child: const ListTile(
              leading: Icon(Icons.playlist_add_rounded),
              title: Text('Add to playlist'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          songStatsMenuItem(
            _TrackMenuAction.viewStats,
            key: ValueKey<String>('track-stats-${track.songId}'),
          ),
          const PopupMenuItem(
            value: _TrackMenuAction.goToAlbum,
            child: ListTile(
              leading: Icon(Icons.album_outlined),
              title: Text('Go to album'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          const PopupMenuItem(
            value: _TrackMenuAction.goToArtist,
            child: ListTile(
              leading: Icon(Icons.person_outline_rounded),
              title: Text('Go to artist'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          const PopupMenuItem(
            value: _TrackMenuAction.select,
            child: ListTile(
              leading: Icon(Icons.check_box_outlined),
              title: Text('Select'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: _TrackMenuAction.trackStudio,
            enabled: canEditTrack || canEditArtwork,
            child: const ListTile(
              leading: Icon(Icons.edit_outlined),
              title: Text('Track Studio'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          PopupMenuItem(
            value: _TrackMenuAction.toggleBlocked,
            enabled: canSetBlocked,
            child: ListTile(
              leading: Icon(
                track.isSongBlocked
                    ? Icons.lock_open_rounded
                    : Icons.block_rounded,
              ),
              title: Text(
                track.isSongBlocked
                    ? 'Remove from blacklist'
                    : 'Blacklist song',
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}

enum _TrackMenuAction {
  playNext,
  addToQueue,
  addToPlaylist,
  viewStats,
  goToAlbum,
  goToArtist,
  select,
  trackStudio,
  toggleBlocked,
}

class _EmptyTracksState extends StatelessWidget {
  const _EmptyTracksState();

  @override
  Widget build(BuildContext context) {
    return const SonusStateView(
      icon: Icons.library_music_rounded,
      title: 'No tracks yet',
      message: 'Import music to start building your library.',
    );
  }
}

class _LibraryLoadError extends StatelessWidget {
  const _LibraryLoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return SonusStateView(
      icon: Icons.error_outline_rounded,
      isError: true,
      title: message,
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
