import '../../domain/services/genre_catalog.dart';
import '../../domain/profile_title/profile_title_style.dart';
import '../widgets/profile_title/sonus_styled_profile_title.dart';
import '../../domain/entities/album_edition_disc_label.dart';
import '../../domain/repositories/album_edition_disc_label_repository.dart';
import '../../../../core/design/context/sonus_context_theme.dart';
import '../../../../core/design/widgets/playback/sonus_playing_indicator.dart';
import '../../../player/presentation/models/now_playing_mark.dart';
import '../../../artwork/presentation/pages/artwork_crop_editor_page.dart';
import '../../../artwork/domain/entities/artwork_crop.dart';
import '../../../artwork/application/services/artwork_crop_service.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_artwork_palette.dart';
import '../../../../core/design/sonus_contrast.dart';
import '../../../../core/design/sonus_profile_colors.dart';
import '../../../../core/design/widgets/profile/sonus_immersive_profile.dart';
import '../../../../core/design/widgets/sonus_secondary_text_scope.dart';
import '../../../../core/design/widgets/sonus_profile_atmosphere_builder.dart';
import '../../../../core/design/sonus_atmosphere_colors.dart';
import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/sonus_text_scale.dart';
import '../../../../core/design/sonus_tokens.dart';
import '../../../../core/design/widgets/sonus_segmented_selector.dart';
import '../../../../core/events/library_change_signal.dart';
import '../../domain/repositories/song_artist_credit_repository.dart';
import '../../../account/application/controllers/account_controller.dart';
import '../../../artwork/application/services/artwork_assignment_service.dart';
import '../../../artwork/application/services/artwork_file_picker.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../playlists/presentation/widgets/add_to_playlist_sheet.dart';
import '../../application/models/library_album.dart';
import '../../application/models/library_album_edition.dart';
import '../../application/models/library_track.dart';
import '../../application/models/release_display_title.dart';
import '../../application/repositories/library_query_repository.dart';
import '../../application/services/album_profile_editing_service.dart';
import '../../application/services/external_metadata_application_service.dart';
import '../../application/services/external_metadata_proposal_service.dart';
import '../../application/services/metadata_provider.dart';
import '../../application/services/album_edition_track_ordering_service.dart';
import '../../application/services/song_block_service.dart';
import '../../application/services/album_edition_management_service.dart';
import '../../application/services/artist_creation_service.dart';
import '../../application/services/library_organization_service.dart';
import '../../domain/services/album_edition_track_order.dart';
import 'package:sonus_next/features/library/application/services/track_profile_editing_service.dart';
import '../controllers/album_profile_controller.dart';
import '../controllers/track_selection_controller.dart';
import '../models/song_credit_summary.dart';
import '../models/track_profile_edit_draft.dart';
import '../widgets/permanent_deletion/permanent_deletion_sheet.dart';
import '../../domain/deletion/permanent_deletion_impact.dart';
import '../widgets/track_selection_bar.dart';
import '../widgets/track_studio_launcher.dart';
import '../widgets/album_profile/album_artwork_stage.dart';
import '../widgets/album_profile/album_page_tone.dart';
import '../widgets/album_profile/album_profile_chrome.dart';
import '../../../shell/presentation/widgets/sonus_system_bars.dart';
import '../../domain/entities/library_organization.dart';
import 'artist_profile_page.dart';
import 'release_studio_page.dart';
import 'single_presentation_editor_page.dart';
import '../../application/models/single_cover_policy.dart';
import '../../application/services/song_single_presentation_service.dart';
import '../../domain/entities/song_single_presentation.dart';
import '../../domain/entities/release_date.dart';
import 'track_studio_page.dart';
import '../../../song_stats/presentation/song_stats_navigation.dart';

class AlbumProfilePage extends StatefulWidget {
  const AlbumProfilePage({
    super.key,
    required this.albumId,
    this.initialAlbumTitle,
    this.initialEditionId,
    this.artworkPalette,
    this.changes,
    this.singleSongId,
  });

  /// A Single release of an album track (owner direction 2026-12-10): the
  /// song [songId] on [albumId]'s edition [editionId], presented as its
  /// own release: the Single's cover and date, the one song, and a link
  /// to the album it is on. The song, its album placement and its streams
  /// stay as they are; no release record is created.
  const AlbumProfilePage.single({
    super.key,
    required String songId,
    required this.albumId,
    String? editionId,
    String? initialTitle,
    this.artworkPalette,
    this.changes,
  }) : singleSongId = songId,
       initialEditionId = editionId,
       initialAlbumTitle = initialTitle;

  final String albumId;

  /// Set for a Single release of an album track; see
  /// [AlbumProfilePage.single].
  final String? singleSongId;
  final String? initialAlbumTitle;

  /// Opens on this edition when it belongs to the album, for example the
  /// edition a linked song is on.
  final String? initialEditionId;

  /// Where artwork colours come from; the app-wide cache by default.
  final SonusArtworkPalette? artworkPalette;

  /// Reloads after library edits, imports and recorded listening; the
  /// shared signal if null.
  final LibraryChangeSignal? changes;

  @override
  State<AlbumProfilePage> createState() => _AlbumProfilePageState();
}

class _AlbumProfilePageState extends State<AlbumProfilePage> {
  LibraryChangeRefresher? _refresher;
  AlbumProfileController? _controller;
  LibraryQueryRepository? _repository;
  final TrackSelectionController _selection = TrackSelectionController();

  /// Whether this release is a soundtrack or cast recording, so rows with
  /// many performers show a compact credit summary (UI redesign C2).
  bool _compactCredits = false;
  int _releaseKindRequest = 0;

  /// The release's stated format ("Album", "EP", "Single"); null while
  /// none is stated or it could not be read.
  ReleaseFormat? _releaseFormat;

  /// Whether the hero's title has scrolled under the toolbar (Album
  /// Profile V2): the toolbar then fills in behind its controls and shows
  /// a compact title.
  final ValueNotifier<bool> _collapsed = ValueNotifier<bool>(false);

  /// The hero's title, measured to know when it has gone under the
  /// toolbar.
  final GlobalKey _heroTitleKey = GlobalKey();

  /// The hero, the start of the scrolled content.
  final GlobalKey _heroKey = GlobalKey();

  /// The cover's light as measured by the artwork stage: the toolbar's
  /// shade and control grounds adapt to it.
  final ValueNotifier<AlbumArtworkLight?> _artworkLight =
      ValueNotifier<AlbumArtworkLight?>(null);

  /// The page's colours from the cover's lower edge (Album Profile V2
  /// closure), kept for the sample and text they were toned for.
  AlbumPageTone? _tone;
  AlbumArtworkSample? _toneSample;
  Color? _toneText;

  /// The page tone for the measured cover, where the artwork environment
  /// is drawn: the page continues the cover's lower edge. Without effects,
  /// without artwork, or before the cover is measured, none.
  AlbumPageTone? _pageTone(BuildContext context, SonusProfileColors profile) {
    final sample = _artworkLight.value?.sample;
    if (sample == null ||
        _atmosphereArtwork.value == null ||
        !SonusTheme.of(context).decoration.allowGradients) {
      return null;
    }
    if (sample != _toneSample || profile.textPrimary != _toneText) {
      _toneSample = sample;
      _toneText = profile.textPrimary;
      _tone = AlbumPageTone.resolve(
        sample: sample,
        textPrimary: profile.textPrimary,
      );
    }
    return _tone;
  }

  /// The artwork the page's atmosphere comes from. Updated as soon as the
  /// controller changes (it notifies without rebuilding this State), so
  /// [SonusProfileAtmosphereBuilder] requests its colours at once.
  final ValueNotifier<String?> _atmosphereArtwork = ValueNotifier<String?>(
    null,
  );

  void _onControllerChanged() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    _atmosphereArtwork.value = _artworkOf(controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final repository = context.watch<LibraryQueryRepository?>();

    if (repository == null || identical(repository, _repository)) {
      return;
    }

    _controller?.removeListener(_onControllerChanged);
    _refresher?.dispose();
    _controller?.dispose();

    _repository = repository;
    _controller = AlbumProfileController(
      repository: repository,
      albumId: widget.albumId,
      initialEditionId: widget.initialEditionId,
      playbackCoordinator: context.read<PlaybackCoordinator?>(),
      albumProfileEditingService: context.read<AlbumProfileEditingService?>(),
      albumEditionTrackOrderingService: context
          .read<AlbumEditionTrackOrderingService?>(),
      songArtistCreditRepository: context.read<SongArtistCreditRepository?>(),
      trackProfileEditingService: context.read<TrackProfileEditingService?>(),
      songBlockService: context.read<SongBlockService?>(),
      artworkAssignmentService: context.read<ArtworkAssignmentService?>(),
      artworkFilePicker: context.read<ArtworkFilePicker?>(),
      artworkCropService: context.read<ArtworkCropService?>(),
      discLabelRepository: _optionalDiscLabels(context),
      singleSongId: widget.singleSongId,
    );

    // The artwork can change without this State rebuilding: when the album
    // loads or another edition is selected.
    _controller!.addListener(_onControllerChanged);
    final controller = _controller!;
    _refresher = LibraryChangeRefresher(
      signal: widget.changes ?? LibraryChangeSignal.shared,
      kinds: LibraryChangeKind.values.toSet(),
      onChange: () {
        unawaited(controller.refresh());
        unawaited(_loadReleaseKind());
        unawaited(_loadSingle());
      },
    );
    unawaited(controller.load());
    unawaited(_loadReleaseKind());
    unawaited(_loadSingle());
  }

  /// The Single's own presentation (its cover and date), for a Single
  /// release; read only. Without it the song's usual artwork shows and no
  /// date is given (the album's date is not the Single's).
  SongSinglePresentation? _single;

  Future<void> _loadSingle() async {
    final songId = widget.singleSongId;
    final service = context.read<SongSinglePresentationService?>();
    if (songId == null || service == null) return;
    SongSinglePresentation? single;
    try {
      single = await service.load(songId);
    } catch (error) {
      developer.log(
        'The Single presentation could not be read (${error.runtimeType})',
        name: 'sonus.library.album_profile',
        level: 900,
      );
    }
    if (!mounted) return;
    setState(() => _single = single);
    final controller = _controller;
    if (controller != null) _atmosphereArtwork.value = _artworkOf(controller);
  }

  /// The single song, once loaded; null on an album page.
  LibraryTrack? _singleTrack(AlbumProfileController controller) =>
      widget.singleSongId == null || controller.tracks.isEmpty
      ? null
      : controller.tracks.first;

  /// The cover shown: a Single's own cover, otherwise the song's usual
  /// artwork (as its card on the Artist Profile shows); an album's edition
  /// or album cover.
  String? _artworkOf(AlbumProfileController controller) {
    if (widget.singleSongId == null) {
      return _presentationArtworkPath(controller);
    }
    final track = _singleTrack(controller);
    return SingleCoverPolicy.profileCover(
          single: _single,
          existing: track?.artworkPath,
        ) ??
        _presentationArtworkPath(controller);
  }

  /// What the hero and toolbar name: the song for a Single release.
  String _titleOf(AlbumProfileController controller, LibraryAlbum album) {
    if (widget.singleSongId == null) {
      return _presentationAlbumTitle(album, controller.selectedEdition);
    }
    return _singleTrack(controller)?.displayTitle ??
        widget.initialAlbumTitle ??
        album.displayTitle;
  }

  /// The Single view of the hero, for a Single release.
  _SingleView? _singleView(
    AlbumProfileController controller,
    LibraryAlbum album,
  ) {
    final songId = widget.singleSongId;
    if (songId == null) return null;
    final track = _singleTrack(controller);
    final edition = controller.selectedEdition;
    return _SingleView(
      songId: songId,
      title: _titleOf(controller, album),
      artistName: track?.artistName ?? album.artistName,
      releaseDate: _single?.releaseDate,
      albumTitle: _presentationAlbumTitle(album, edition),
      onOpenAlbum: () => unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AlbumProfilePage(
              albumId: album.albumId,
              initialEditionId: edition?.editionId,
              initialAlbumTitle: album.displayTitle,
            ),
          ),
        ),
      ),
    );
  }

  /// Reads the release's stated kind. Read only; a failure, or no
  /// organization service, leaves the full credit lines.
  Future<void> _loadReleaseKind() async {
    final service = context.read<LibraryOrganizationService?>();
    final request = ++_releaseKindRequest;
    if (service == null) return;

    var compact = false;
    try {
      final classifications = await service.organization.getClassifications();
      for (final classification in classifications) {
        if (classification.albumId == widget.albumId) {
          compact = compactCreditReleaseKinds.contains(classification.kind);
          break;
        }
      }
    } catch (error, stackTrace) {
      developer.log(
        'Release kind could not be read (${error.runtimeType})',
        name: 'sonus.library.album_profile',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
    }

    // Album Profile V2: the stated format leads the metadata. Only a
    // stated format is named; nothing is inferred here.
    ReleaseFormat? format;
    try {
      for (final stated in await service.organization.getFormats()) {
        if (stated.albumId == widget.albumId) {
          format = stated.format;
          break;
        }
      }
    } catch (error, stackTrace) {
      developer.log(
        'Release format could not be read (${error.runtimeType})',
        name: 'sonus.library.album_profile',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
    }

    if (!mounted || request != _releaseKindRequest) return;
    if (compact != _compactCredits || format != _releaseFormat) {
      setState(() {
        _compactCredits = compact;
        _releaseFormat = format;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final accountController = context.watch<AccountController?>();
    final userId = accountController?.user?.id;
    // UI redesign P2: the artwork's own colours carry the page.
    return SonusProfileAtmosphereBuilder.listenable(
      artworkPath: _atmosphereArtwork,
      palette: widget.artworkPalette,
      // Theme architecture: the page's menus, dialogs, sheets, buttons and
      // rows take the artwork's colours, not the theme's blue and charcoal.
      builder: (context, resolved) =>
          ValueListenableBuilder<AlbumArtworkLight?>(
            valueListenable: _artworkLight,
            builder: (context, light, child) {
              // Profile Lab: lighter secondary text over the lit page.
              final environment = resolved.forEnvironment(
                effects: SonusTheme.of(context).decoration.allowGradients,
              );
              // Album Profile V2 closure: once the cover is measured, the page
              // is the colour of its lower edge, toned for the text.
              final tone = _pageTone(context, environment);
              final profile = tone?.applyTo(environment) ?? environment;
              return SonusContextTheme(
                colors: SonusContextColors.profile(
                  profile,
                  theme: SonusTheme.of(context).colors,
                ),
                child: Builder(
                  builder: (context) => _InkedPage(
                    ink: tone != null && tone.lightPage
                        ? profile.textPrimary
                        : null,
                    child: SonusSecondaryTextScope(
                      secondary: profile.textSecondary,
                      child: Builder(
                        builder: (context) => _buildPage(
                          context,
                          controller,
                          userId,
                          profile,
                          tone,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
    );
  }

  Widget _buildPage(
    BuildContext context,
    AlbumProfileController? controller,
    String? userId,
    SonusProfileColors profile,
    AlbumPageTone? tone,
  ) {
    final atmosphere = profile.atmosphere;
    return Scaffold(
      key: const ValueKey<String>('album-profile-page'),
      backgroundColor: atmosphere.background,
      // B5: the cover's atmosphere runs to the top of the screen, under a
      // clear toolbar.
      extendBodyBehindAppBar: true,
      appBar: _toolbar(context, controller, userId, profile),
      // Album Profile V2: the page's own ground is the cover's colour,
      // still behind the content; the artwork itself is the stage's
      // derived layer, which scrolls with the hero and the tracks
      // (AlbumArtworkStage). No light pools: the artwork carries the page.
      body: AlbumProfileBackdrop(
        profile: profile,
        child: controller == null
            ? const CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: Text('Loading album...')),
                  ),
                ],
              )
            : AnimatedBuilder(
                animation: Listenable.merge([controller, _selection]),
                builder: (context, _) =>
                    _content(context, controller, userId, profile, tone),
              ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    AlbumProfileController controller,
    String? userId,
    SonusProfileColors profile,
    AlbumPageTone? tone,
  ) {
    Widget message(Widget child) => CustomScrollView(
      slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
    );

    if (controller.isLoading && controller.album == null) {
      return message(const Center(child: CircularProgressIndicator()));
    }
    if (controller.hasError && controller.album == null) {
      return message(_AlbumProfileLoadError(onRetry: controller.load));
    }
    if (controller.isNotFound) {
      return message(const _AlbumNotFound());
    }
    final album = controller.album;
    if (album == null) return message(const SizedBox.shrink());

    // The page's own size, not the screen's: the same in split screen.
    return LayoutBuilder(
      builder: (context, constraints) => _loaded(
        context,
        controller,
        userId,
        profile,
        tone,
        album,
        constraints,
      ),
    );
  }

  Widget _loaded(
    BuildContext context,
    AlbumProfileController controller,
    String? userId,
    SonusProfileColors profile,
    AlbumPageTone? tone,
    LibraryAlbum album,
    BoxConstraints constraints,
  ) {
    final tokens = SonusTheme.of(context);
    final wide = constraints.maxWidth >= _AlbumHero.wideLayoutWidth;
    final artworkPath = _artworkOf(controller);
    final padding = MediaQuery.paddingOf(context);
    // The body extends behind the toolbar, so its top inset already runs
    // to the toolbar's lower edge (the status bar plus the toolbar).
    final toolbarBottom = padding.top;
    final bottomInset = 32 + padding.bottom;
    // The artwork environment where the appearance allows gradients; High
    // contrast, Low effects and Decoration Off keep a flat page and a
    // framed cover, with nothing blurred.
    final immersive = tokens.decoration.allowGradients;
    final toneMap = profile.textPrimary.computeLuminance() > 0.5
        ? AlbumToneMap.dark
        : AlbumToneMap.light;

    final tracks = _TracksSection(
      unavailableCount: controller.tracks
          .where((track) => !_hasAvailableMedia(track))
          .length,
      onReviewUnavailable: controller.canEditAlbumStudio(userId)
          ? () => _openAlbumStudio(controller, userId)
          : null,
      child: _TracksList(
        controller: controller,
        selection: _selection,
        profile: profile,
        compactCredits: _compactCredits,
        onGoToArtist: _openArtist,
        canEditTrack: controller.canEditTrack(userId),
        canSetBlocked: controller.canSetTrackBlocked(userId),
        onEditTrack: (track) => _editTrack(controller, track, userId),
        onChangeArtwork: (track) => _changeTrackArtwork(controller, track),
        onClearArtwork: (track) => _clearTrackArtwork(controller, track),
        onSetBlocked: (track, isBlocked) =>
            _setTrackBlocked(controller, track, userId, isBlocked),
        onDeletePermanently: (track) => _deletePermanently(
          PermanentDeletionTarget.song(track.songId),
          track.displayTitle,
          artworkPath: track.artworkPath,
          leaveProfile: false,
        ),
      ),
    );

    return TrackSelectionScope(
      controller: _selection,
      visibleTracks: controller.tracks
          .where(_hasAvailableMedia)
          .toList(growable: false),
      // Album Profile V2: the artwork stage lays the cover out and draws
      // its derived layer behind the scrolling hero and tracks.
      child: AlbumArtworkStage(
        path: artworkPath,
        viewport: Size(constraints.maxWidth, constraints.maxHeight),
        toolbarBottom: toolbarBottom,
        immersive: immersive,
        wide: wide,
        gutter: tokens.metrics.pageGutter,
        ground: profile.background,
        tone: toneMap,
        texts: [profile.textPrimary, profile.textSecondary],
        onLight: (light) => _artworkLight.value = light,
        builder: (context, layout, image, fade) => RefreshIndicator(
          onRefresh: controller.refresh,
          // Below the toolbar, not under the status bar.
          edgeOffset: toolbarBottom,
          child: NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) {
              if (notification.depth == 0 &&
                  notification.metrics.axis == Axis.vertical) {
                _updateCollapsed(toolbarBottom, notification.metrics.pixels);
              }
              return false;
            },
            child: CustomScrollView(
              key: const PageStorageKey<String>('album-profile-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _AlbumHero(
                    key: _heroKey,
                    album: album,
                    controller: controller,
                    profile: profile,
                    layout: layout,
                    image: image,
                    fade: fade,
                    tone: tone,
                    immersive: immersive,
                    wide: wide,
                    releaseFormat: widget.singleSongId == null
                        ? _releaseFormat
                        : ReleaseFormat.single,
                    titleKey: _heroTitleKey,
                    single: _singleView(controller, album),
                  ),
                ),
                SliverPadding(
                  // The bottom inset keeps the last track clear of anything
                  // anchored at the bottom of the app, such as a persistent
                  // mini-player that reserves its space.
                  // Close to the edges, so titles keep their width on small
                  // screens and with large text.
                  padding: EdgeInsets.fromLTRB(8, 0, 8, bottomInset),
                  sliver: SliverToBoxAdapter(child: tracks),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Whether the hero's title has gone under the toolbar at scroll offset
  /// [pixels]: the middle of the title within the scrolled content
  /// (measured against the hero, which starts the content, so it does not
  /// depend on a layout that has not caught up with the scroll yet) less
  /// the offset, above the toolbar's lower edge.
  void _updateCollapsed(double toolbarBottom, double pixels) {
    final title = _heroTitleKey.currentContext?.findRenderObject();
    final hero = _heroKey.currentContext?.findRenderObject();
    if (title is! RenderBox || hero is! RenderBox) return;
    if (!title.attached || !title.hasSize || !hero.attached) return;
    // Once most of the title is under the toolbar (its middle has passed
    // the toolbar's lower edge), also where a short release can only
    // scroll that far.
    final middle = title
        .localToGlobal(Offset(0, title.size.height / 2), ancestor: hero)
        .dy;
    _collapsed.value = middle - pixels < toolbarBottom;
  }

  /// The toolbar (Album Profile V2): clear over the artwork at first, its
  /// back and release actions on small round grounds and a soft scrim for
  /// the status bar. Once the hero's title has scrolled under it, it fills
  /// in behind the controls (frosted where effects are allowed, solid and
  /// bordered under High contrast, solid under Low effects) and shows the
  /// release's title, compact, so the page stays named and the controls
  /// stay readable over the tracks.
  PreferredSizeWidget _toolbar(
    BuildContext context,
    AlbumProfileController? controller,
    String? userId,
    SonusProfileColors profile,
  ) {
    final atmosphere = profile.atmosphere;
    final route = ModalRoute.of(context);
    return AppBar(
      key: const ValueKey<String>('album-profile-app-bar'),
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      // Back and the release actions in the page's text tone: dark ink on
      // a bright cover's light page, also in a dark theme.
      foregroundColor: SonusTheme.of(context).colors.textPrimary,
      automaticallyImplyLeading: false,
      centerTitle: true,
      titleSpacing: 0,
      // System icons in the page's text tone (light over a dark page),
      // whatever is under the clear toolbar.
      systemOverlayStyle: SonusSystemBars.styleFor(
        // Icons in the page's text tone: light on a dark page, dark on a
        // light one (a bright cover's light page, also in a dark theme).
        profile.textPrimary.computeLuminance() > 0.5
            ? Brightness.dark
            : Brightness.light,
      ),
      leading: route == null || !route.impliesAppBarDismissal
          ? null
          : AlbumToolbarDisc(
              key: const ValueKey<String>('album-profile-back'),
              background: atmosphere.background,
              collapsed: _collapsed,
              light: _artworkLight,
              child: const BackButton(),
            ),
      title: controller == null
          ? null
          : AnimatedBuilder(
              animation: controller,
              builder: (context, _) {
                final album = controller.album;
                if (album == null) return const SizedBox.shrink();
                return AlbumToolbarTitle(
                  title: _titleOf(controller, album),
                  collapsed: _collapsed,
                );
              },
            ),
      flexibleSpace: ListenableBuilder(
        listenable: Listenable.merge([_collapsed, _artworkLight]),
        builder: (context, _) => Stack(
          fit: StackFit.expand,
          children: [
            if (!_collapsed.value)
              AlbumStatusProtection(
                ground: atmosphere.background,
                icon: profile.textPrimary,
                statusBar: MediaQuery.paddingOf(context).top,
                light: _artworkLight.value,
              ),
            AlbumToolbarFill(profile: profile, visible: _collapsed.value),
          ],
        ),
      ),
      actions: [
        if (controller != null)
          AnimatedBuilder(
            animation: controller,
            builder: (context, _) => AlbumToolbarDisc(
              background: atmosphere.background,
              collapsed: _collapsed,
              light: _artworkLight,
              child: PopupMenuButton<_AlbumMenuAction>(
                key: const ValueKey<String>('album-profile-artwork-menu'),
                enabled:
                    controller.canEditArtwork ||
                    controller.canEditAlbumProfile(userId) ||
                    controller.canEditAlbumStudio(userId) ||
                    controller.album != null,
                tooltip: 'Release actions',
                onSelected: (action) {
                  unawaited(_handleAlbumAction(controller, action, userId));
                },
                // A Single release edits the Single, never the album, and
                // offers no release deletion (that would be the album's).
                itemBuilder: (context) => widget.singleSongId != null
                    ? const [
                        PopupMenuItem(
                          key: ValueKey<String>('album-profile-edit-single'),
                          value: _AlbumMenuAction.editSingle,
                          child: ListTile(
                            leading: Icon(Icons.tune_rounded),
                            title: Text('Edit Single'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          key: ValueKey<String>('album-profile-song-stats'),
                          value: _AlbumMenuAction.songStats,
                          child: ListTile(
                            leading: Icon(Icons.insights_rounded),
                            title: Text('Song Stats'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          key: ValueKey<String>('album-profile-open-album'),
                          value: _AlbumMenuAction.openAlbum,
                          child: ListTile(
                            leading: Icon(Icons.album_outlined),
                            title: Text('Go to Album'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ]
                    : [
                        PopupMenuItem(
                          value: _AlbumMenuAction.studio,
                          enabled:
                              controller.canEditAlbumStudio(userId) ||
                              controller.canEditAlbumProfile(userId) ||
                              controller.canEditArtwork,
                          child: const ListTile(
                            leading: Icon(Icons.tune_rounded),
                            title: Text('Edit Release'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        // App Update 1.2: deletes the release and its history.
                        const PopupMenuDivider(),
                        PopupMenuItem(
                          key: const ValueKey<String>(
                            'album-profile-delete-permanently-menu-item',
                          ),
                          value: _AlbumMenuAction.deletePermanently,
                          enabled: controller.album != null,
                          child: ListTile(
                            leading: Icon(
                              Icons.delete_forever_outlined,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            title: const Text('Delete release permanently…'),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
              ),
            ),
          ),
        const SizedBox(width: 8),
      ],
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

  Future<void> _handleAlbumAction(
    AlbumProfileController controller,
    _AlbumMenuAction action,
    String? userId,
  ) async {
    if (action == _AlbumMenuAction.studio) {
      await _openAlbumStudio(controller, userId);
      return;
    }

    final songId = widget.singleSongId;
    final album = controller.album;
    if (songId != null && album != null) {
      final title = _titleOf(controller, album);
      switch (action) {
        case _AlbumMenuAction.editSingle:
          await SinglePresentationEditorPage.open(
            context,
            songId: songId,
            songTitle: title,
          );
          if (mounted) await _loadSingle();
          return;
        case _AlbumMenuAction.songStats:
          await openSongStats(context, songId: songId, initialTitle: title);
          return;
        case _AlbumMenuAction.openAlbum:
          _singleView(controller, album)?.onOpenAlbum();
          return;
        default:
          break;
      }
    }

    if (action == _AlbumMenuAction.deletePermanently) {
      final album = controller.album;
      await _deletePermanently(
        PermanentDeletionTarget.album(widget.albumId),
        album?.title,
        artworkPath: album?.artworkPath,
        leaveProfile: true,
      );
      return;
    }

    await _handleArtworkAction(controller, action);
  }

  /// App Update 1.2: the permanent-deletion flow; leaves the profile when
  /// the release itself is gone.
  Future<void> _deletePermanently(
    PermanentDeletionTarget target,
    String? name, {
    String? artworkPath,
    required bool leaveProfile,
  }) async {
    if (name == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final deleted = await showPermanentDeletion(
      context,
      target: target,
      name: name,
      artworkPath: artworkPath,
    );
    if (!deleted || !mounted) return;
    if (leaveProfile) Navigator.of(context).maybePop();
    messenger?.showSnackBar(
      SnackBar(
        key: const ValueKey<String>('permanent-deletion-done'),
        content: Text('$name was permanently deleted.'),
      ),
    );
  }

  Future<void> _openAlbumStudio(
    AlbumProfileController controller,
    String? userId,
  ) async {
    if (!controller.canEditAlbumStudio(userId) &&
        !controller.canEditAlbumProfile(userId) &&
        !controller.canEditArtwork) {
      return;
    }

    final metadataProvider = context.read<MetadataProvider?>();
    final externalMetadataApplicationService = context
        .read<ExternalMetadataApplicationService?>();
    final externalMetadataProposalService = context
        .read<ExternalMetadataProposalService?>();

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (routeContext) {
          return ReleaseStudioPage(
            controller: controller,
            userId: userId,
            metadataProvider: metadataProvider,
            externalMetadataApplicationService:
                externalMetadataApplicationService,
            externalMetadataProposalService: externalMetadataProposalService,
            editionManagement: context.read<AlbumEditionManagementService?>(),
            organization: context.read<LibraryOrganizationService?>(),
            library: context.read<LibraryQueryRepository?>(),
            artistCreation: context.read<ArtistCreationService?>(),
            onChangeArtwork: controller.canEditArtwork
                ? () => _handleArtworkAction(
                    controller,
                    _AlbumMenuAction.changeArtwork,
                  )
                : null,
            onClearArtwork: controller.canEditArtwork
                ? () => _handleArtworkAction(
                    controller,
                    _AlbumMenuAction.clearArtwork,
                  )
                : null,
            onRepositionArtwork: controller.canCropArtwork
                ? () => _repositionArtwork(controller)
                : null,
          );
        },
      ),
    );
  }

  Future<void> _handleArtworkAction(
    AlbumProfileController controller,
    _AlbumMenuAction action,
  ) async {
    try {
      final changed = switch (action) {
        _AlbumMenuAction.studio ||
        _AlbumMenuAction.deletePermanently ||
        _AlbumMenuAction.editSingle ||
        _AlbumMenuAction.songStats ||
        _AlbumMenuAction.openAlbum => false,
        _AlbumMenuAction.changeArtwork =>
          controller.canCropArtwork
              ? await _pickAndCropArtwork(controller)
              : await controller.changeArtwork(),
        _AlbumMenuAction.clearArtwork => await controller.clearArtwork(),
      };

      if (!mounted || !changed) {
        return;
      }

      // Each edition has its own cover, so name it when there are several.
      final edition = controller.editions.length > 1
          ? controller.selectedEdition?.title
          : null;
      final message = switch (action) {
        _AlbumMenuAction.studio ||
        _AlbumMenuAction.deletePermanently ||
        _AlbumMenuAction.editSingle ||
        _AlbumMenuAction.songStats ||
        _AlbumMenuAction.openAlbum => '',
        _AlbumMenuAction.changeArtwork =>
          edition == null
              ? 'Album artwork updated.'
              : 'Cover updated for $edition.',
        _AlbumMenuAction.clearArtwork =>
          edition == null
              ? 'Album artwork cleared.'
              : 'Cover cleared for $edition.',
      };

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update album artwork.')),
      );
    }
  }

  /// Change artwork (SN-45): choose an image, then crop it to the cover.
  Future<bool> _pickAndCropArtwork(AlbumProfileController controller) async {
    final path = await controller.pickArtworkFile();

    if (path == null || !mounted) {
      return false;
    }

    final decision = await showArtworkCropEditor(
      context,
      imagePath: path,
      target: ArtworkCropTarget.albumEdition,
    );

    if (decision is! ArtworkCropSave) {
      return false;
    }

    return controller.applyArtworkCrop(sourcePath: path, rect: decision.rect);
  }

  /// Reposition cover: reopens the original at its saved crop.
  Future<void> _repositionArtwork(AlbumProfileController controller) async {
    final messenger = ScaffoldMessenger.of(context);

    try {
      final source = await controller.artworkRepositionSource();

      if (!mounted) {
        return;
      }

      if (source == null) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('This edition has no cover of its own to move.'),
          ),
        );
        return;
      }

      final decision = await showArtworkCropEditor(
        context,
        imagePath: source.filePath,
        target: ArtworkCropTarget.albumEdition,
        initialRect: source.rect,
        canReset: source.isRecropping,
      );

      final String? message = switch (decision) {
        ArtworkCropSave(:final rect) =>
          await controller.applyArtworkCrop(
                sourcePath: source.filePath,
                rect: rect,
              )
              ? 'Cover repositioned.'
              : null,
        ArtworkCropReset() =>
          await controller.resetArtworkCrop()
              ? 'The full original cover is back.'
              : null,
        null => null,
      };

      if (message != null && mounted) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not reposition the cover.')),
        );
      }
    }
  }

  Future<void> _editTrack(
    AlbumProfileController controller,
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
              onChangeArtwork: controller.canEditTrackArtwork
                  ? () => _changeTrackArtwork(controller, track)
                  : null,
              onClearArtwork: controller.canEditTrackArtwork
                  ? () => _clearTrackArtwork(controller, track)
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
    AlbumProfileController controller,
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

  Future<void> _changeTrackArtwork(
    AlbumProfileController controller,
    LibraryTrack track,
  ) async {
    try {
      final changed = await controller.changeTrackArtwork(track);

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

  Future<void> _clearTrackArtwork(
    AlbumProfileController controller,
    LibraryTrack track,
  ) async {
    try {
      final changed = await controller.clearTrackArtwork(track);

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
    _controller?.removeListener(_onControllerChanged);
    _selection.dispose();
    _refresher?.dispose();
    _controller?.dispose();
    _atmosphereArtwork.dispose();
    _collapsed.dispose();
    _artworkLight.dispose();
    super.dispose();
  }
}

bool _hasAvailableMedia(LibraryTrack track) => track.hasAvailableFile;

/// A light page under dark ink (closure 2: a very bright cover keeps a
/// light page, also in a dark theme): the Material text and icon themes
/// take the page's [ink], so text without its own colour (menus, sheets,
/// messages) stays readable on it, and list icons (menus, sheets) take
/// the ink too: the theme's quieter icon colour is light, made for a dark
/// page. Nothing changes where [ink] is null.
class _InkedPage extends StatelessWidget {
  const _InkedPage({required this.ink, required this.child});

  final Color? ink;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ink = this.ink;
    if (ink == null) return child;
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        textTheme: theme.textTheme.apply(bodyColor: ink, displayColor: ink),
        primaryTextTheme: theme.primaryTextTheme.apply(
          bodyColor: ink,
          displayColor: ink,
        ),
        iconTheme: theme.iconTheme.copyWith(color: ink),
        listTileTheme: theme.listTileTheme.copyWith(iconColor: ink),
      ),
      child: child,
    );
  }
}

/// The release's hero (Album Profile V2, after B5 spec 11.1 to 11.3,
/// 11.6): the cover as laid out by its own shape ([AlbumCoverLayout]),
/// part of the page's artwork stage rather than a picture on it, and one
/// info area under it (beside it on wide screens): title, artist, two
/// interpunct metadata lines, the edition selector when there are editions
/// to choose from, and compact playback. Nothing is repeated.
class _AlbumHero extends StatelessWidget {
  const _AlbumHero({
    super.key,
    required this.album,
    required this.controller,
    required this.profile,
    required this.layout,
    required this.image,
    required this.immersive,
    required this.wide,
    required this.titleKey,
    this.releaseFormat,
    this.fade,
    this.tone,
    this.single,
  });

  /// Set for a Single release of an album track.
  final _SingleView? single;

  /// Where an immersive cover dissolves into the page and the text starts
  /// (null for framed and wide layouts).
  final AlbumHeroFade? fade;

  /// The page's colours from the cover (null before it is measured and
  /// without effects): the metadata takes its accent, Play its fill.
  final AlbumPageTone? tone;

  final LibraryAlbum album;
  final AlbumProfileController controller;
  final SonusProfileColors profile;
  final AlbumCoverLayout layout;

  /// The decoded cover; null without artwork.
  final ImageProvider? image;

  /// Whether the artwork environment is drawn (see [AlbumArtworkStage]).
  final bool immersive;
  final bool wide;

  /// On the title, so the page knows when it has scrolled away.
  final GlobalKey titleKey;

  /// The release's stated format, named first in the metadata.
  final ReleaseFormat? releaseFormat;

  /// Page width from which the artwork sits beside the details
  /// (landscape and tablets), keeping the track list in view.
  static const double wideLayoutWidth = 560;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final gutter = tokens.metrics.pageGutter;
    final art = AlbumCoverArt(
      key: ValueKey<String>('album-profile-artwork-${album.albumId}'),
      imageKey: const ValueKey<String>('album-profile-artwork-image'),
      layout: layout,
      image: image,
      feather: immersive,
      borderRadius: tokens.metrics.artworkRadius,
      fallback: const _ArtworkFallback(),
      // A framed cover keeps a soft depth in the page's deep tone, where
      // glow is allowed, and a solid border under High contrast.
      shadows: tokens.decoration.allowGlow
          ? [
              BoxShadow(
                color: profile.backgroundDeep.withValues(alpha: 0.42),
                blurRadius: 40,
                offset: const Offset(0, 18),
              ),
            ]
          : null,
      border: tokens.decoration.highContrast
          ? Border.all(color: tokens.colors.border, width: 1.5)
          : null,
    );

    if (wide) {
      return Padding(
        key: const ValueKey<String>('album-profile-hero'),
        padding: EdgeInsets.fromLTRB(
          layout.rect.left,
          layout.rect.top,
          gutter,
          28,
        ),
        child: Row(
          children: [
            art,
            const SizedBox(width: 28),
            Expanded(child: _info(context, centered: false)),
          ],
        ),
      );
    }

    final fade = this.fade;
    if (fade != null) {
      // Album Profile V2 closure: the cover from the top of the screen (or
      // just under the toolbar for wide art), dissolving into the page
      // colour; the title starts in the dissolve, as far down as this
      // cover's lower edge needs for the text to read.
      final reduced = tokens.motion.reduced;
      return Column(
        key: const ValueKey<String>('album-profile-hero'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: fade.textTop),
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, textTop, child) =>
                SizedBox(height: math.max(0, textTop), child: child),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fromRect(rect: layout.rect, child: art),
                Positioned(
                  left: 0,
                  right: 0,
                  top: fade.dissolveTop,
                  height:
                      fade.fadeEnd -
                      fade.dissolveTop +
                      AlbumCoverDissolve.overrun,
                  child: AlbumCoverDissolve(
                    fade: fade,
                    ground: profile.background,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 20),
            child: _info(context, centered: true),
          ),
        ],
      );
    }

    return Column(
      key: const ValueKey<String>('album-profile-hero'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The cover at its place on the page: from the very top for a
        // poster, just under the toolbar's controls otherwise.
        SizedBox(
          height: layout.rect.bottom,
          child: Stack(
            children: [Positioned.fromRect(rect: layout.rect, child: art)],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            gutter,
            layout.composition == AlbumCoverComposition.framed
                ? 22
                : AlbumCoverArt.titleGap,
            gutter,
            24,
          ),
          child: _info(context, centered: true),
        ),
      ],
    );
  }

  Widget _info(BuildContext context, {required bool centered}) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    final align = centered ? TextAlign.center : TextAlign.start;
    final wrap = centered ? WrapAlignment.center : WrapAlignment.start;
    // Album Profile V2 closure: larger, letter-spaced metadata, the first
    // line in the cover's accent (toned to 4.5:1 on the page).
    final meta = (theme.textTheme.titleSmall ?? const TextStyle()).copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      height: 1.3,
    );

    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        KeyedSubtree(
          key: titleKey,
          child: SonusStyledProfileTitle(
            single?.title ??
                _presentationAlbumTitle(album, controller.selectedEdition),
            // Edition first, then the release: switching edition redraws.
            // A Single takes its song's title style.
            target: single != null
                ? ProfileTitleTarget.song(single!.songId)
                : ProfileTitleTarget.release(
                    album.albumId,
                    editionId: controller.selectedEdition?.editionId,
                  ),
            surface: ProfileTitleSurface.releaseHero,
            textKey: ValueKey<String>('album-profile-title-${album.albumId}'),
            textAlign: align,
            maxLines: 4,
            style: ProfileTitleSurface.releaseHero.baseStyle(context),
            grounds: [profile.background, profile.backgroundDeep],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          single?.artistName ?? album.artistName,
          key: ValueKey<String>('album-profile-artist-${album.artistId}'),
          textAlign: align,
          style: theme.textTheme.titleMedium?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.1,
          ),
        ),
        if (_hasSelector && single == null) ...[
          const SizedBox(height: 16),
          _EditionSelector(
            controller: controller,
            atmosphere: profile.atmosphere,
          ),
        ],
        const SizedBox(height: 18),
        _PlaybackControls(
          controller: controller,
          atmosphere: profile.atmosphere,
          tone: tone,
        ),
        const SizedBox(height: 16),
        SonusProfileMetaLine(
          key: const ValueKey<String>('album-profile-summary'),
          _summaryItems(),
          alignment: wrap,
          // Neutral (closure 2): the accent is kept for Play, the playing
          // song and selected states.
          style: meta.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: 2),
        SonusProfileMetaLine(
          key: const ValueKey<String>('album-profile-metadata'),
          _detailItems(),
          alignment: wrap,
          style: meta.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (single != null) ...[
          const SizedBox(height: 10),
          // Its album placement, one tap away.
          TextButton.icon(
            key: const ValueKey<String>('album-profile-single-from-album'),
            onPressed: single!.onOpenAlbum,
            style: TextButton.styleFrom(
              foregroundColor: colors.textPrimary,
              minimumSize: const Size(48, 48),
            ),
            icon: const Icon(Icons.album_outlined, size: 20),
            label: Text(
              'From the album ${single!.albumTitle}',
              textAlign: align,
            ),
          ),
        ],
      ],
    );
  }

  /// Whether the edition selector shows (two or more editions).
  bool get _hasSelector =>
      controller.editions.length > 1 && controller.chosenEditionId != null;

  /// "[format] · [edition] · 11 tracks · 33 min": the songs this edition
  /// shows, after the release's stated format ("EP · 6 tracks · 20 min").
  List<String?> _summaryItems() {
    final single = this.single;
    final visible = controller.tracks
        .where(_hasAvailableMedia)
        .toList(growable: false);
    final count = visible.length;
    final runtime = _formatRuntime(
      Duration(
        seconds: visible.fold<int>(
          0,
          (total, track) => total + track.durationSeconds,
        ),
      ),
    );
    return [
      releaseFormat?.label,
      if (single == null) _editionItem(),
      count == 1 ? '1 track' : '$count tracks',
      runtime,
    ];
  }

  /// The edition, only where nothing else names it: the selector names the
  /// chosen edition, and a plain Standard edition needs no label.
  String? _editionItem() {
    if (_hasSelector) return null;
    final edition = controller.selectedEdition;
    if (edition != null) {
      final label = _editionDisplayLabel(edition, album.title).trim();
      return label.toLowerCase() == 'standard' ? null : label;
    }
    if (controller.hasMultipleEditions) {
      return '${controller.editionCount} editions';
    }
    final title = album.primaryEditionTitle?.trim();
    if (title == null || title.isEmpty || title.toLowerCase() == 'standard') {
      return null;
    }
    return title;
  }

  /// "Pop · January 16, 2026". An edition shows its own date only
  /// (REF-12a): one without a date never borrows another edition's. Genre
  /// is shared by the release (SN-50 A1), under its canonical name when it
  /// is an exact alias (REF-14); the stored genre is not changed.
  List<String?> _detailItems() {
    final single = this.single;
    if (single != null) {
      // Only the Single's own date: the album's date is not the Single's.
      return [GenreCatalog.display(album.genre), single.releaseDate?.label];
    }
    final selected = controller.selectedEdition;
    final releaseDate = selected != null
        ? selected.releaseDateValue
        : album.releaseDateValue;
    return [GenreCatalog.display(album.genre), releaseDate?.label];
  }

  String _formatRuntime(Duration duration) {
    final totalMinutes = duration.inMinutes;

    if (totalMinutes <= 0) {
      return '';
    }

    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;

    if (hours == 0) {
      return '$minutes min';
    }

    if (minutes == 0) {
      return '$hours hr';
    }

    return '$hours hr $minutes min';
  }
}

/// How the hero presents a Single release of an album track.
@immutable
class _SingleView {
  const _SingleView({
    required this.songId,
    required this.title,
    required this.artistName,
    required this.albumTitle,
    required this.onOpenAlbum,
    this.releaseDate,
  });

  final String songId;
  final String title;
  final String artistName;

  /// The album (and edition) the song is on.
  final String albumTitle;
  final VoidCallback onOpenAlbum;

  /// The Single's own date; null when none is set.
  final ReleaseDate? releaseDate;
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback();

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;

    return ColoredBox(
      key: const ValueKey<String>('album-profile-artwork-fallback'),
      color: colors.artworkPlaceholder,
      child: Center(
        child: FractionallySizedBox(
          widthFactor: 0.5,
          heightFactor: 0.5,
          child: FittedBox(
            child: Icon(
              Icons.album_rounded,
              color: colors.onArtworkPlaceholder,
            ),
          ),
        ),
      ),
    );
  }
}

/// Switches between the album's real editions. Only shown when two or more
/// exist; the options come from the album's data and nothing else.
///
/// A segmented control when every edition fits on one line, otherwise
/// wrapping choices, so long edition titles are never clipped or hidden off
/// screen. It names the chosen edition, so the metadata does not repeat it
/// (B5, spec 11.3).
class _EditionSelector extends StatelessWidget {
  const _EditionSelector({required this.controller, required this.atmosphere});

  final AlbumProfileController controller;
  final SonusAtmosphereColors atmosphere;

  @override
  Widget build(BuildContext context) {
    final chosenEditionId = controller.chosenEditionId;
    final editions = controller.editions;

    if (chosenEditionId == null || editions.length < 2) {
      return const SizedBox.shrink();
    }
    final quiet = SonusTheme.of(context).decoration.allowGradients;

    final baseTitle = controller.album?.title ?? '';
    final labels = [
      for (final edition in editions) _editionDisplayLabel(edition, baseTitle),
    ];

    return Semantics(
      container: true,
      label: 'Album edition',
      child: LayoutBuilder(
        key: const ValueKey<String>('album-profile-edition-selector'),
        builder: (context, constraints) {
          if (_fitsOnOneLine(context, labels, constraints.maxWidth)) {
            return Center(
              // Its own scroll storage: without it, this horizontal
              // scroller shares the page list's slot and reopens at the
              // page's vertical offset.
              child: KeyedSubtree(
                key: const PageStorageKey<String>(
                  'album-profile-edition-selector-scroll',
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SonusSegmentedSelector<String>(
                    key: const ValueKey<String>(
                      'album-profile-edition-segmented-button',
                    ),
                    segments: [
                      for (final (index, edition) in editions.indexed)
                        SonusSegment<String>(
                          value: edition.editionId,
                          label: labels[index],
                        ),
                    ],
                    selected: chosenEditionId,
                    // Profile Lab: with effects, a quiet selected segment
                    // (faint accent over the surface, primary text, check)
                    // so it stays subordinate to Play.
                    selectedBackgroundColor: quiet
                        ? _quietSelected(
                            atmosphere,
                            SonusTheme.of(context).colors.textPrimary,
                            0.22,
                          )
                        : atmosphere.accent,
                    selectedForegroundColor: quiet
                        ? SonusTheme.of(context).colors.textPrimary
                        : atmosphere.onAccent,
                    onChanged: (editionId) =>
                        unawaited(_select(context, editionId)),
                  ),
                ),
              ),
            );
          }

          return _EditionChoices(
            editions: editions,
            labels: labels,
            selectedId: chosenEditionId,
            maxWidth: constraints.maxWidth,
            atmosphere: atmosphere,
            onSelected: (editionId) => unawaited(_select(context, editionId)),
          );
        },
      ),
    );
  }

  /// One switch per deliberate tap: a tap on the edition already chosen,
  /// even one still being read, does nothing (PATCH-01).
  Future<void> _select(BuildContext context, String editionId) async {
    if (editionId == controller.chosenEditionId) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (await controller.selectEdition(editionId)) return;
    messenger?.showSnackBar(
      const SnackBar(
        content: Text('That edition could not be opened. Try again.'),
      ),
    );
  }

  /// Whether a segmented control holding [labels] fits in [maxWidth]. Its
  /// segments share the widest label's width, plus padding and the
  /// selected checkmark.
  static bool _fitsOnOneLine(
    BuildContext context,
    List<String> labels,
    double maxWidth,
  ) {
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textScaler: scaler,
        textDirection: Directionality.of(context),
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    const segmentChrome = 24 + 26 + 2; // padding, checkmark, border
    return (widest + segmentChrome) * labels.length <= maxWidth;
  }
}

class _EditionChoices extends StatelessWidget {
  const _EditionChoices({
    required this.editions,
    required this.labels,
    required this.selectedId,
    required this.maxWidth,
    required this.atmosphere,
    required this.onSelected,
  });

  final List<LibraryAlbumEdition> editions;
  final List<String> labels;
  final String selectedId;
  final double maxWidth;
  final SonusAtmosphereColors atmosphere;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    // Profile Lab: with effects, a quiet selected state (faint accent fill,
    // accent edge, check and weight) instead of a filled accent chip.
    final quiet = tokens.decoration.allowGradients;

    return Wrap(
      key: const ValueKey<String>('album-profile-edition-choices'),
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (index, edition) in editions.indexed)
          () {
            final selected = edition.editionId == selectedId;
            return ChoiceChip(
              key: ValueKey<String>(
                'album-profile-edition-choice-${edition.editionId}',
              ),
              label: ConstrainedBox(
                // Long titles wrap inside the chip instead of clipping.
                constraints: BoxConstraints(maxWidth: maxWidth - 64),
                // Chips force their label onto one line; a fresh text
                // style without a line limit lets long titles wrap fully.
                child: Builder(
                  builder: (context) => DefaultTextStyle(
                    style: DefaultTextStyle.of(context).style,
                    child: Text(labels[index]),
                  ),
                ),
              ),
              selected: selected,
              showCheckmark: true,
              checkmarkColor: selected && !quiet
                  ? atmosphere.onAccent
                  : colors.textPrimary,
              selectedColor: quiet
                  ? _quietSelected(atmosphere, colors.textPrimary, 0.18)
                  : atmosphere.accent,
              backgroundColor: Colors.transparent,
              labelStyle: TextStyle(
                color: selected && !quiet
                    ? atmosphere.onAccent
                    : selected
                    ? colors.textPrimary
                    : (quiet ? colors.textSecondary : colors.textPrimary),
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              ),
              side: BorderSide(
                color: selected
                    ? (quiet
                          ? atmosphere.accent.withValues(alpha: 0.55)
                          : atmosphere.accent)
                    : colors.border,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(
                  tokens.metrics.controlRadius,
                ),
              ),
              onSelected: (_) => onSelected(edition.editionId),
            );
          }(),
      ],
    );
  }
}

/// [accent], its lightness moved away from [ground] until it keeps 4.5:1
/// on it; [fallback] if it never does.
Color _readableAccent(Color accent, Color ground, Color fallback) {
  if (SonusContrast.ratio(accent, ground) >= 4.5) return accent;
  final lighten = ground.computeLuminance() < 0.18;
  var hsl = HSLColor.fromColor(accent);
  for (var step = 0; step < 50; step++) {
    hsl = hsl.withLightness(
      (hsl.lightness + (lighten ? 0.02 : -0.02)).clamp(0.0, 1.0),
    );
    final colour = hsl.toColor();
    if (SonusContrast.ratio(colour, ground) >= 4.5) return colour;
  }
  return fallback;
}

/// A quiet selected edition: a faint [alpha] of the accent over the
/// surface, fainter where needed so [text] keeps 4.5:1 on it (a light
/// accent from the cover would otherwise wash the label out).
Color _quietSelected(
  SonusAtmosphereColors atmosphere,
  Color text,
  double alpha,
) {
  var a = alpha;
  var ground = Color.alphaBlend(
    atmosphere.accent.withValues(alpha: a),
    atmosphere.surface,
  );
  while (a > 0 && SonusContrast.ratio(text, ground) < 4.6) {
    a = math.max(0, a - 0.02);
    ground = Color.alphaBlend(
      atmosphere.accent.withValues(alpha: a),
      atmosphere.surface,
    );
  }
  return ground;
}

String? _presentationArtworkPath(AlbumProfileController controller) {
  final editionPath = controller.selectedEdition?.artworkPath?.trim();

  if (editionPath != null && editionPath.isNotEmpty) {
    return editionPath;
  }

  return controller.artworkPath;
}

String _presentationAlbumTitle(
  LibraryAlbum album,
  LibraryAlbumEdition? edition,
) {
  if (edition == null) {
    return album.displayTitle;
  }

  return releaseDisplayTitle(
    baseTitle: album.displayTitle,
    editionTitle: edition.title,
  );
}

String _editionDisplayLabel(LibraryAlbumEdition edition, String baseTitle) {
  return editionLabel(
    title: edition.title,
    type: edition.type,
    baseTitle: baseTitle,
  );
}

/// The release's playback entry points (B5, spec 11.6): a round Play and
/// a Shuffle toggle, compact rather than a control bar. Same actions and
/// keys as before; 48 dp or larger targets, named for screen readers.
class _PlaybackControls extends StatelessWidget {
  const _PlaybackControls({
    required this.controller,
    required this.atmosphere,
    this.tone,
  });

  final AlbumProfileController controller;
  final SonusAtmosphereColors atmosphere;

  /// The page's colours from the cover: Play fills with its accent where
  /// the cover has colour near the text, and is glass like Shuffle where
  /// it has none.
  final AlbumPageTone? tone;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final playable = controller.hasPlayableTracks;
    final shuffle = controller.isShuffleEnabled;
    final tone = this.tone;
    final glassPlay = tone != null && !tone.accentFill;
    final playBackground = glassPlay ? tone.glass : atmosphere.accent;
    final playForeground = glassPlay ? tone.textPrimary : atmosphere.onAccent;
    final label = Theme.of(context).textTheme.labelLarge?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: playable ? playForeground : colors.textSecondary,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A pill, named on screen (Album Profile V2 closure); the same
        // button, key, tooltip and action as before.
        IconButton.filled(
          key: const ValueKey<String>('album-profile-play-all-button'),
          tooltip: 'Play',
          constraints: const BoxConstraints(minWidth: 136, minHeight: 52),
          style: IconButton.styleFrom(
            backgroundColor: playBackground,
            foregroundColor: playForeground,
            disabledBackgroundColor: colors.border,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 22),
          ),
          onPressed: playable
              ? () {
                  unawaited(controller.playAll());
                }
              : null,
          icon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.play_arrow_rounded, size: 28),
              const SizedBox(width: 6),
              Flexible(
                child: ExcludeSemantics(
                  child: Text(
                    'Play',
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: label,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        IconButton(
          key: const ValueKey<String>('album-profile-shuffle-button'),
          tooltip: shuffle ? 'Shuffle on' : 'Shuffle off',
          isSelected: shuffle,
          constraints: BoxConstraints(
            minWidth: tone == null ? 48 : 52,
            minHeight: tone == null ? 48 : 52,
          ),
          style: ButtonStyle(
            backgroundColor: tone == null
                ? null
                : WidgetStatePropertyAll<Color>(tone.glass),
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? colors.textSecondary
                  : states.contains(WidgetState.selected)
                  ? atmosphere.accent
                  : colors.textPrimary,
            ),
          ),
          onPressed: playable
              ? () {
                  unawaited(controller.toggleShuffle());
                }
              : null,
          icon: Icon(
            shuffle ? Icons.shuffle_on_rounded : Icons.shuffle_rounded,
          ),
        ),
      ],
    );
  }
}

/// The track list directly on the page (B5, spec 11.4): no panel and no
/// heading of its own (the count is in the metadata), with the notice for
/// songs whose files are unavailable.
class _TracksSection extends StatelessWidget {
  const _TracksSection({
    this.unavailableCount = 0,
    this.onReviewUnavailable,
    required this.child,
  });

  /// Songs on this edition whose file is unavailable, which the list does
  /// not show (BUG-09): said in words so the gap is never silent.
  final int unavailableCount;

  /// Opens Edit Release, where those songs are listed; null when the user
  /// cannot edit the release.
  final VoidCallback? onReviewUnavailable;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A transparent Material, so row ripples show on the page.
    return Material(
      key: const ValueKey<String>('album-profile-tracks-section'),
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (unavailableCount > 0) ...[
            _UnavailableTracksNotice(
              count: unavailableCount,
              onReview: onReviewUnavailable,
            ),
            const SizedBox(height: 8),
          ],
          child,
        ],
      ),
    );
  }
}

/// "2 tracks aren't shown because their files are unavailable." (BUG-09)
class _UnavailableTracksNotice extends StatelessWidget {
  const _UnavailableTracksNotice({required this.count, this.onReview});

  final int count;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);

    return Padding(
      key: const ValueKey<String>('album-profile-unavailable-notice'),
      padding: const EdgeInsets.fromLTRB(26, 6, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            unavailableTracksNotice(count),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (onReview != null)
            TextButton(
              key: const ValueKey<String>('album-profile-review-unavailable'),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: onReview,
              child: const Text('Review in Edit Release'),
            ),
        ],
      ),
    );
  }
}

/// The notice for [count] songs whose files are unavailable.
@visibleForTesting
String unavailableTracksNotice(int count) => count == 1
    ? "1 track isn't shown because its file is unavailable."
    : "$count tracks aren't shown because their files are unavailable.";

class _TracksList extends StatelessWidget {
  const _TracksList({
    required this.controller,
    required this.selection,
    required this.profile,
    this.compactCredits = false,
    required this.onGoToArtist,
    required this.canEditTrack,
    required this.canSetBlocked,
    required this.onEditTrack,
    required this.onChangeArtwork,
    required this.onClearArtwork,
    required this.onSetBlocked,
    this.onDeletePermanently,
  });

  final AlbumProfileController controller;
  final TrackSelectionController selection;
  final SonusProfileColors profile;

  /// See [_TrackTile.compactCredits].
  final bool compactCredits;

  final void Function(LibraryTrack track) onGoToArtist;
  final bool canEditTrack;
  final bool canSetBlocked;
  final Future<void> Function(LibraryTrack track) onEditTrack;
  final Future<void> Function(LibraryTrack track) onChangeArtwork;
  final Future<void> Function(LibraryTrack track) onClearArtwork;
  final Future<void> Function(LibraryTrack track, bool isBlocked) onSetBlocked;

  /// App Update 1.2: "Delete song permanently...".
  final Future<void> Function(LibraryTrack track)? onDeletePermanently;

  @override
  Widget build(BuildContext context) {
    var tracks = controller.tracks
        .where(_hasAvailableMedia)
        .toList(growable: false);

    if (tracks.isEmpty) {
      return const _EmptySection(message: 'No tracks yet');
    }

    // Disc headings only when the edition really spans several discs. Each
    // disc is then shown once, in disc order, keeping the edition's order
    // within it (REF-13): a hand-made order can no longer split a disc.
    final multiDisc = spansMultipleDiscs(
      tracks.map((track) => track.discNumber),
    );
    if (multiDisc) {
      tracks = groupedByDisc(tracks, (track) => track.discNumber);
    }
    final coordinator = context.read<PlaybackCoordinator?>();

    return StreamBuilder<NowPlayingMark>(
      stream: coordinator == null ? null : NowPlayingMark.changes(coordinator),
      initialData: coordinator == null
          ? const NowPlayingMark()
          : NowPlayingMark.of(coordinator.currentState),
      builder: (context, snapshot) {
        final mark = snapshot.data ?? const NowPlayingMark();
        return _rows(context, tracks, multiDisc, mark);
      },
    );
  }

  Widget _rows(
    BuildContext context,
    List<LibraryTrack> tracks,
    bool multiDisc,
    NowPlayingMark mark,
  ) {
    return Column(
      key: const ValueKey<String>('album-profile-tracks-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, track) in tracks.indexed) ...[
          if (multiDisc &&
              (index == 0 ||
                  shownDisc(tracks[index - 1].discNumber) !=
                      shownDisc(track.discNumber)))
            _DiscHeading(
              disc: shownDisc(track.discNumber),
              label: controller.discLabels[shownDisc(track.discNumber)],
              index: index,
            )
          else if (index > 0)
            // A hairline between rows, in the glass's rim colour.
            Divider(
              height: 1,
              thickness: 0.5,
              indent: 52,
              endIndent: 12,
              color: profile.edge.withValues(alpha: 0.28),
            ),
          _TrackTile(
            numberOverride: controller.singleSongId != null ? 1 : null,
            track: track,
            profile: profile,
            compactCredits: compactCredits,
            isCurrent: mark.marks(track.songId),
            isNowPlaying: mark.isPlaying,
            selectedEditionTitle: controller.selectedEdition?.title,
            isPlayable: controller.isTrackPlayable(track),
            canEditArtwork: controller.canEditTrackArtwork,
            canEditTrack: canEditTrack,
            canSetBlocked: canSetBlocked,
            selected: selection.isActive
                ? selection.isSelected(track.songId)
                : null,
            onSelect: () => selection.start(track.songId),
            onToggleSelected: () => selection.toggle(track.songId),
            onGoToArtist: () => onGoToArtist(track),
            onPlay: () => controller.playTrack(track),
            onPlayNext: () => controller.playNext(track),
            onAddToQueue: () => controller.addToQueue(track),
            onAddToPlaylist: () => showAddToPlaylistFlow(context, track),
            onEditTrack: () => onEditTrack(track),
            onChangeArtwork: () => onChangeArtwork(track),
            onClearArtwork: () => onClearArtwork(track),
            onSetBlocked: (isBlocked) => onSetBlocked(track, isBlocked),
            onDeletePermanently: onDeletePermanently == null
                ? null
                : () => onDeletePermanently!(track),
          ),
        ],
      ],
    );
  }
}

class _DiscHeading extends StatelessWidget {
  const _DiscHeading({required this.disc, required this.index, this.label});

  final int disc;

  /// The disc's name, if it has one (REF-13c).
  final String? label;

  /// Position in the list, so a disc that appears twice keeps unique keys.
  final int index;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
      child: Semantics(
        header: true,
        child: Text(
          discTitle(disc, label: label),
          key: ValueKey<String>('album-profile-disc-heading-$index'),
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: colors.textSecondary,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({
    required this.track,
    required this.profile,
    this.compactCredits = false,
    this.isCurrent = false,
    this.isNowPlaying = false,
    this.selectedEditionTitle,
    this.numberOverride,
    required this.isPlayable,
    required this.canEditArtwork,
    required this.canEditTrack,
    required this.canSetBlocked,
    required this.selected,
    required this.onSelect,
    required this.onToggleSelected,
    required this.onGoToArtist,
    required this.onPlay,
    required this.onPlayNext,
    required this.onAddToQueue,
    required this.onAddToPlaylist,
    required this.onEditTrack,
    required this.onChangeArtwork,
    required this.onClearArtwork,
    required this.onSetBlocked,
    this.onDeletePermanently,
  });

  final LibraryTrack track;
  final SonusProfileColors profile;

  /// On soundtracks and cast recordings, a credit line naming many
  /// performers collapses to a summary the listener can expand.
  final bool compactCredits;

  final bool isCurrent;
  final bool isNowPlaying;

  /// The edition on screen; a row names its edition only when it differs.
  final String? selectedEditionTitle;

  /// The number shown in place of the track number: 1 on a Single
  /// release, whatever the song's place on the album.
  final int? numberOverride;
  final bool isPlayable;
  final bool canEditArtwork;
  final bool canEditTrack;
  final bool canSetBlocked;

  /// Null outside selection mode.
  final bool? selected;
  final VoidCallback onSelect;
  final VoidCallback onToggleSelected;
  final VoidCallback onGoToArtist;

  final Future<void> Function() onPlay;
  final Future<void> Function() onPlayNext;
  final Future<void> Function() onAddToQueue;
  final Future<void> Function() onAddToPlaylist;
  final Future<void> Function() onEditTrack;
  final Future<void> Function() onChangeArtwork;
  final Future<void> Function() onClearArtwork;
  final Future<void> Function(bool isBlocked) onSetBlocked;
  final Future<void> Function()? onDeletePermanently;

  @override
  Widget build(BuildContext context) {
    final selected = this.selected;

    if (selected == null) return _buildRow(context, null);

    return Semantics(
      checked: selected,
      selected: selected,
      child: _buildRow(context, selected),
    );
  }

  Widget _buildRow(BuildContext context, bool? selected) {
    final selecting = selected != null;
    final colors = SonusTheme.of(context).colors;
    final theme = Theme.of(context);
    const tabular = [FontFeature.tabularFigures()];
    // Above 1.3x text the duration moves onto the credit line, so the title
    // keeps enough width to wrap between words, not inside them.
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) > sonusLargeTextScale;
    final duration = _formatDuration(track.durationSeconds);
    // The playing song in the artwork's accent, toned until it reads (4.5:1)
    // on its own highlighted row; otherwise in the text colour, marked by
    // its highlight.
    final currentColour = _readableAccent(
      profile.accent,
      Color.alphaBlend(
        profile.accent.withValues(alpha: 0.22),
        profile.background,
      ),
      colors.textPrimary,
    );

    return ListTile(
      key: ValueKey<String>('album-track-${track.songId}'),
      contentPadding: const EdgeInsets.only(left: 8),
      minTileHeight: 56,
      // The playing row glows in the artwork's accent (P2, V2).
      tileColor: isCurrent ? profile.accent.withValues(alpha: 0.22) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: isCurrent && profile.isTinted
            ? BorderSide(color: profile.accent.withValues(alpha: 0.35))
            : BorderSide.none,
      ),
      enabled: isPlayable || selecting,
      selected: selected ?? false,
      textColor: colors.textPrimary,
      iconColor: colors.textSecondary,
      // At least 28px, growing with the text, so "10" never wraps.
      leading: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: MediaQuery.textScalerOf(context).scale(28),
        ),
        child: selecting
            ? ExcludeFocus(
                child: ExcludeSemantics(
                  child: Checkbox(
                    value: selected,
                    onChanged: (_) => onToggleSelected(),
                  ),
                ),
              )
            : isCurrent
            ? SizedBox(
                key: ValueKey<String>('album-track-playing-${track.songId}'),
                width: MediaQuery.textScalerOf(context).scale(28),
                child: Center(
                  child: SonusPlayingIndicator(
                    isPlaying: isNowPlaying,
                    color: profile.accent,
                  ),
                ),
              )
            : Text(
                // A Single release has the one song: track 1 of the
                // Single, whatever its place on the album.
                '${numberOverride ?? track.trackNumber}',
                textAlign: TextAlign.center,
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                ),
              ),
      ),
      title: Text(
        track.displayTitle,
        maxLines: largeText ? 3 : 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge?.copyWith(
          fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
          // Neutral by default (closure 2): only the playing song takes the
          // accent.
          color: isCurrent ? currentColour : null,
        ),
      ),
      subtitle: _subtitle(track, colors, duration: largeText ? duration : null),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!largeText)
            Text(
              duration,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
                fontFeatures: tabular,
              ),
            ),
          if (!selecting)
            PopupMenuButton<_TrackMenuAction>(
              key: ValueKey<String>('album-track-menu-${track.songId}'),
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
                  case _TrackMenuAction.goToArtist:
                    onGoToArtist();
                  case _TrackMenuAction.select:
                    onSelect();
                  case _TrackMenuAction.trackStudio:
                    unawaited(onEditTrack());
                  case _TrackMenuAction.toggleBlocked:
                    unawaited(onSetBlocked(!track.isSongBlocked));
                  case _TrackMenuAction.deletePermanently:
                    unawaited(onDeletePermanently?.call());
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
                  key: ValueKey<String>('album-track-stats-${track.songId}'),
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
                if (onDeletePermanently != null)
                  PopupMenuItem(
                    key: ValueKey<String>(
                      'album-track-delete-permanently-${track.songId}',
                    ),
                    value: _TrackMenuAction.deletePermanently,
                    child: ListTile(
                      leading: Icon(
                        Icons.delete_forever_outlined,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: const Text('Delete song permanently…'),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
        ],
      ),
      onLongPress: selecting ? onToggleSelected : onSelect,
      onTap: selecting
          ? onToggleSelected
          : isPlayable
          ? () {
              unawaited(onPlay());
            }
          : null,
    );
  }

  Widget? _subtitle(
    LibraryTrack track,
    SonusColors colors, {
    String? duration,
  }) {
    final parts = <String>[?duration];

    if (track.isBlocked) {
      parts.add('Blacklisted');
    } else if (!track.isAvailable ||
        track.filePath == null ||
        track.filePath!.trim().isEmpty) {
      parts.add('Unavailable');
    }

    final credit = songCreditSummary(
      primaryArtistName: track.artistName,
      coPrimaryArtists: track.coPrimaryArtists,
      featuredArtists: track.featuredArtists,
      guestArtists: track.guestArtists,
      omitPrimary: true,
    );
    final collapsible = compactCredits && credit.isCollapsible;
    final creditIndex = parts.length;

    if (credit.full.isNotEmpty) {
      parts.add(credit.full);
    }

    final editionTitle = track.albumEditionTitle.trim();
    final onScreen = selectedEditionTitle?.trim().toLowerCase();

    if (editionTitle.isNotEmpty &&
        editionTitle.toLowerCase() != 'standard' &&
        editionTitle.toLowerCase() != onScreen) {
      parts.add(editionTitle);
    }

    if (parts.isEmpty) {
      return null;
    }

    if (collapsible) {
      return _CollapsibleCredits(
        key: ValueKey<String>('album-track-credits-${track.songId}'),
        songId: track.songId,
        fullLine: parts.join(' \u2022 '),
        compactLine: [
          ...parts.take(creditIndex),
          credit.compact!,
          ...parts.skip(creditIndex + 1),
        ].join(' \u2022 '),
        color: colors.textSecondary,
      );
    }

    return Text(
      parts.join(' \u2022 '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: colors.textSecondary,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  String _formatDuration(int seconds) {
    final safeSeconds = seconds < 0 ? 0 : seconds;
    final minutes = safeSeconds ~/ 60;
    final remainder = safeSeconds % 60;

    return '$minutes:'
        '${remainder.toString().padLeft(2, '0')}';
  }
}

/// A track row's credit line that starts as a summary ("Ft. Ada, Ben + 3
/// others") and expands to the full line (UI redesign C2). The whole line
/// is a 48dp-high control; screen readers always hear the full credits.
class _CollapsibleCredits extends StatefulWidget {
  const _CollapsibleCredits({
    super.key,
    required this.songId,
    required this.fullLine,
    required this.compactLine,
    required this.color,
  });

  final String songId;
  final String fullLine;
  final String compactLine;
  final Color color;

  @override
  State<_CollapsibleCredits> createState() => _CollapsibleCreditsState();
}

class _CollapsibleCreditsState extends State<_CollapsibleCredits> {
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    // Covers both the device setting and the in-app Reduce motion.
    final reduceMotion = SonusTheme.of(context).motion.reduced;
    final style = TextStyle(
      color: widget.color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final text = Text(
      _expanded ? widget.fullLine : widget.compactLine,
      key: ValueKey<String>(
        _expanded
            ? 'album-track-credits-full-${widget.songId}'
            : 'album-track-credits-summary-${widget.songId}',
      ),
      maxLines: _expanded ? null : 2,
      overflow: _expanded ? null : TextOverflow.ellipsis,
      style: style,
    );

    return Semantics(
      container: true,
      button: true,
      expanded: _expanded,
      label: 'Credits: ${widget.fullLine}',
      onTap: _toggle,
      onTapHint: _expanded ? 'Show fewer credits' : 'Show all credits',
      // The visible line may be the summary; the label is always whole.
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey<String>('album-track-credits-toggle-${widget.songId}'),
        borderRadius: BorderRadius.circular(8),
        onTap: _toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                // With reduced motion the line changes at once.
                child: reduceMotion
                    ? text
                    : AnimatedSize(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topLeft,
                        child: text,
                      ),
              ),
              Icon(
                _expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20,
                color: widget.color,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _AlbumMenuAction {
  studio,
  changeArtwork,
  clearArtwork,
  deletePermanently,

  /// A Single release: its presentation (cover and date).
  editSingle,

  /// A Single release: the song's Song Stats.
  songStats,

  /// A Single release: the album it is on.
  openAlbum,
}

enum _TrackMenuAction {
  playNext,
  addToQueue,
  addToPlaylist,
  viewStats,
  goToArtist,
  select,
  trackStudio,
  toggleBlocked,
  deletePermanently,
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: SonusTheme.of(context).colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _AlbumProfileLoadError extends StatelessWidget {
  const _AlbumProfileLoadError({required this.onRetry});

  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: SonusTheme.of(context).colors.textSecondary,
            ),
            const SizedBox(height: 16),
            const Text(
              'Could not load this album.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: () {
                unawaited(onRetry());
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumNotFound extends StatelessWidget {
  const _AlbumNotFound();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.album_outlined,
              size: 48,
              color: SonusTheme.of(context).colors.textSecondary,
            ),
            const SizedBox(height: 16),
            const Text('Album not found', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

/// Disc names, where the app provides them (REF-13c); pages built without
/// them show discs by number.
AlbumEditionDiscLabelRepository? _optionalDiscLabels(BuildContext context) {
  try {
    return context.read<AlbumEditionDiscLabelRepository?>();
  } on ProviderNotFoundException {
    return null;
  }
}
