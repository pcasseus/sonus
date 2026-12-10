import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../charts/application/services/moment_chart_journey_service.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/presentation/controllers/charts_controller.dart';
import '../../../charts/presentation/editorial/moment_editorial_desk.dart';
import '../../../charts/presentation/editorial/moment_visuals.dart';
import '../../../charts/presentation/models/charts_presentation_mode.dart';
import '../../../charts/presentation/pages/moment_story_page.dart';
import '../../../import/presentation/pages/imports_page.dart';
import '../../../library/application/models/library_track.dart';
import '../../../library/application/models/song_display_title.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../library/presentation/pages/album_profile_page.dart';
import '../../../library/presentation/pages/artist_profile_page.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../playlists/presentation/widgets/add_to_playlist_sheet.dart';
import '../../../shell/application/controllers/app_shell_controller.dart';
import '../../../shell/domain/models/app_destination.dart';
import '../../../song_stats/presentation/song_stats_navigation.dart';
import '../../application/models/continue_listening.dart';
import '../../application/models/home_headline.dart';
import '../../application/models/magazine_cover.dart';

/// Where a cover opens (Phase 3 cover navigation), or null when it opens
/// nothing: the Welcome cover, and an artist no longer in the library (it
/// has no profile).
sealed class CoverDestination {
  const CoverDestination();

  static CoverDestination? of(MagazineCover cover) => switch (cover) {
    RankedMagazineCover(:final template, :final subject) => switch (template) {
      MagazineCoverTemplate.artist =>
        subject.isHistorical || subject.artistId == null
            ? null
            : ArtistDestination(subject.artistId!, subject.title),
      MagazineCoverTemplate.song => SongDestination(
        subject.entityId,
        subject.title,
      ),
      MagazineCoverTemplate.album => AlbumDestination(
        subject.entityId,
        subject.title,
      ),
    },
    LibraryMagazineCover(:final newestRelease?) => AlbumDestination(
      newestRelease.entityId,
      newestRelease.title,
    ),
    LibraryMagazineCover() || WelcomeMagazineCover() => null,
  };

  /// Spoken hint for the cover's open action.
  String get hint;
}

final class ArtistDestination extends CoverDestination {
  const ArtistDestination(this.artistId, this.name);
  final String artistId;
  final String name;
  @override
  String get hint => 'Opens $name';
}

final class SongDestination extends CoverDestination {
  const SongDestination(this.songId, this.title);
  final String songId;
  final String title;
  @override
  String get hint => 'Opens the stats for $title';
}

final class AlbumDestination extends CoverDestination {
  const AlbumDestination(this.albumId, this.title, {this.editionId});
  final String albumId;
  final String title;
  final String? editionId;
  @override
  String get hint => 'Opens $title';
}

/// Everything Home opens or plays. The default implementation uses only
/// existing app contracts: the artist and album profiles, Song Stats, the
/// Moments story page, the Imports page and [PlaybackCoordinator]. Tests
/// replace it to record what Home asked for.
class HomecomingActions {
  const HomecomingActions();

  /// The Continue Listening entry's own action in [showTrackActions].
  static const String removeFromContinueListeningLabel =
      'Remove from Continue Listening';

  // ------------------------------------------------------------ navigation

  void open(BuildContext context, CoverDestination destination) {
    switch (destination) {
      case ArtistDestination(:final artistId, :final name):
        openArtist(context, artistId: artistId, name: name);
      case SongDestination(:final songId, :final title):
        openSong(context, songId: songId, title: title);
      case AlbumDestination(:final albumId, :final title, :final editionId):
        openAlbum(
          context,
          albumId: albumId,
          title: title,
          editionId: editionId,
        );
    }
  }

  void openArtist(
    BuildContext context, {
    required String artistId,
    String? name,
  }) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ArtistProfilePage(artistId: artistId, initialArtistName: name),
        ),
      ),
    );
  }

  void openAlbum(
    BuildContext context, {
    required String albumId,
    String? title,
    String? editionId,
  }) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AlbumProfilePage(
            albumId: albumId,
            initialAlbumTitle: title,
            initialEditionId: editionId,
          ),
        ),
      ),
    );
  }

  /// A song's detail page is its Song Stats page, as everywhere else.
  void openSong(BuildContext context, {required String songId, String? title}) {
    unawaited(openSongStats(context, songId: songId, initialTitle: title));
  }

  /// Opens the Imports page, as the app bar's Import button does.
  void importMusic(BuildContext context) {
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ImportsPage())),
    );
  }

  /// Opens a headline's story exactly as the Hot 100 Moments feed does: the
  /// recorded story, its chart journey and its related music. The story is
  /// the shared one; nothing is composed or recorded here.
  void openStory(BuildContext context, HomeHeadline headline) {
    final story = headline.story;
    final item = story.item;
    final controller = _chartsOf(context);
    final track = controller?.trackForMoment(item);
    final album = controller?.albumForMoment(item);
    final artist = controller?.artistForMoment(item);
    final release = controller?.relatedReleaseForMoment(item);
    final suggestions = controller != null && track != null && !track.isBlocked
        ? controller.relatedSongsForMoment(item)
        : const <LibraryTrack>[];
    final related = <MomentRelatedLink>[
      for (final song in suggestions)
        MomentRelatedLink(
          kind: 'Song',
          id: song.songId,
          title: song.displayTitle,
          subtitle: 'Song • ${song.artistName}',
          artist: song.artistName,
          context: MomentRelatedLink.songContext(
            sameAlbum: song.albumId == track!.albumId,
            albumTitle: album?.displayTitle,
          ),
          image: MomentImage(
            kind: MomentImageKind.cover,
            entityId: song.songId,
            path: controller!.momentLookups.currentSongCover(song.songId),
          ),
          onOpen: () =>
              openSong(context, songId: song.songId, title: song.displayTitle),
        ),
      if (controller != null && album != null && release != null)
        MomentRelatedLink(
          kind: story.facts.releaseLabel,
          title: release.title,
          subtitle: '${story.facts.releaseLabel} • ${album.artistName}',
          artist: album.artistName,
          context: MomentRelatedLink.releaseContext(
            story.facts.releaseLabel,
            songStory: item.chartType == ChartType.songs,
          ),
          image: MomentImage(
            kind: MomentImageKind.cover,
            entityId: album.albumId,
            path: release.cover,
          ),
          onOpen: () => unawaited(_openRelease(context, controller, story)),
        ),
      if (controller != null && artist != null)
        MomentRelatedLink(
          kind: 'Artist',
          title: artist.name,
          subtitle: 'Artist',
          context: 'Artist',
          image: MomentImage(
            kind: MomentImageKind.portrait,
            entityId: artist.artistId,
            path: controller.artistPortraitPathForMoment(item),
          ),
          onOpen: () =>
              openArtist(context, artistId: artist.artistId, name: artist.name),
        ),
    ];
    unawaited(
      openMomentStory(
        context,
        story: story,
        now: DateTime.now(),
        journey: _journeyOf(context),
        related: related,
        versionBadge: track == null
            ? null
            : songVersionQualifier(
                title: item.entity.title,
                versionLabel: track.versionLabel,
                characteristics: track.versionCharacteristics,
              ),
      ),
    );
  }

  Future<void> _openRelease(
    BuildContext context,
    ChartsController controller,
    MomentStory story,
  ) async {
    final target = await controller.releaseTargetForMoment(story.item);
    if (target == null || !context.mounted) return;
    if (target.editionRemoved) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'The edition from this story was removed; showing the main '
            'edition.',
          ),
        ),
      );
    }
    openAlbum(
      context,
      albumId: target.album.albumId,
      title: target.album.displayTitle,
      editionId: target.editionId,
    );
  }

  // ------------------------------------------- the full chart (D-4)

  static AppShellController? _shellOf(BuildContext context) {
    try {
      return context.read<AppShellController?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// Whether a shell can show the Hot 100 tab (in the app; not in a page
  /// shown on its own).
  bool canOpenFullHot100(BuildContext context) =>
      _shellOf(context)?.canNavigate ?? false;

  /// View Full Hot 100: the existing Hot 100 tab, through the shell's own
  /// tab navigation, on the Songs chart (Charts, not Moments; the Top 100
  /// board). With [weekStartUtc] (the Bulletin's finalized week, App Update
  /// 1.4 final release) it opens that very week, as the Hot 100 page's own
  /// week arrows would, labelled with its dates and Final; only when that
  /// week is not a navigable chart view does it open the current Career
  /// standings instead. No chart data changes.
  void openFullHot100(BuildContext context, {DateTime? weekStartUtc}) {
    final shell = _shellOf(context);
    if (shell == null) return;
    final charts = _chartsOf(context);
    if (charts != null) {
      charts.selectPresentationMode(ChartsPresentationMode.charts);
      unawaited(showHot100Week(charts, weekStartUtc));
    }
    shell.requestDestination(AppDestination.hot100);
  }

  /// Puts [charts] on the Songs chart's finalized week starting
  /// [weekStartUtc] (or Career standings without one, or when that week
  /// cannot be shown). Waits for a load in progress before giving up on the
  /// week. Returns whether the week is shown.
  @visibleForTesting
  static Future<bool> showHot100Week(
    ChartsController charts,
    DateTime? weekStartUtc, {
    Duration patience = const Duration(seconds: 8),
  }) async {
    await charts.selectChartType(ChartType.songs);
    var shown =
        weekStartUtc != null && charts.selectHistoricalWeek(weekStartUtc);
    if (!shown && weekStartUtc != null && charts.isLoading) {
      await _settled(charts, patience);
      shown = charts.selectHistoricalWeek(weekStartUtc);
    }
    if (!shown) charts.showAllTime();
    // On a finalized week the board only notifies; on Career standings it
    // reloads the Top 100, as before.
    await charts.selectBoard(ChartBoard.top100);
    return shown;
  }

  static Future<void> _settled(ChartsController charts, Duration patience) {
    if (!charts.isLoading) return Future<void>.value();
    final done = Completer<void>();
    void check() {
      if (!charts.isLoading && !done.isCompleted) done.complete();
    }

    charts.addListener(check);
    return done.future
        .timeout(patience, onTimeout: () {})
        .whenComplete(() => charts.removeListener(check));
  }

  static ChartsController? _chartsOf(BuildContext context) {
    try {
      return context.read<ChartsController?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  static MomentJourneyLoader? _journeyOf(BuildContext context) {
    try {
      return context.read<MomentJourneyLoader?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  // -------------------------------------------------------------- playback

  PlaybackCoordinator? playbackOf(BuildContext context) {
    try {
      return context.read<PlaybackCoordinator?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// Whether Home can play anything here.
  bool canPlay(BuildContext context) => playbackOf(context) != null;

  /// D10: a resumable song continues from where its last session stopped
  /// (load paused, seek, play: the queue-restore sequence); a from-start
  /// song plays from the beginning. A resumed play is a new session and
  /// qualifies by the existing rules.
  Future<void> resume(BuildContext context, ContinueListeningItem item) async {
    final playback = playbackOf(context);
    if (playback == null || !PlaybackCoordinator.isPlayable(item.track)) {
      return;
    }
    final position = item.resumePosition;
    if (!item.isResumable || position == null) {
      await playback.playTrack(item.track);
      return;
    }
    await playback.playTracks([item.track], autoPlay: false);
    await playback.seek(position);
    await playback.play();
  }

  /// Plays [track] with [list] as its queue, as a chart or album does.
  Future<void> playInContext(
    BuildContext context,
    LibraryTrack track,
    List<LibraryTrack> list,
  ) async {
    final playback = playbackOf(context);
    if (playback == null || !PlaybackCoordinator.isPlayable(track)) return;
    await playback.playInContext(track, list);
  }

  /// The Library cover's Shuffle library: shuffle on, then every playable
  /// song from a random start, as the Tracks page's Shuffle and Play all
  /// do. Returns false (nothing changes) when nothing can be played.
  Future<bool> shuffleLibrary(BuildContext context) async {
    final playback = playbackOf(context);
    final library = _libraryOf(context);
    if (playback == null || library == null) return false;
    final playable = (await library.getTracks())
        .where(PlaybackCoordinator.isPlayable)
        .toList(growable: false);
    if (playable.isEmpty) return false;
    await playback.setShuffleEnabled(true);
    await playback.playTracks(
      playable,
      startIndex: math.Random().nextInt(playable.length),
    );
    return true;
  }

  static LibraryQueryRepository? _libraryOf(BuildContext context) {
    try {
      return context.read<LibraryQueryRepository?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// The song's actions, as the original Home offers them: play, play
  /// next, add to queue or a playlist, stats, album and artist.
  ///
  /// Continue Listening alone passes [onRemoveFromContinueListening], which
  /// adds "Remove from Continue Listening" first, under the song's name; it
  /// is called after the sheet closes.
  Future<void> showTrackActions(
    BuildContext context,
    LibraryTrack track,
    List<LibraryTrack> list, {
    VoidCallback? onRemoveFromContinueListening,
  }) async {
    if (track.isBlocked || !track.isAvailable) return;
    final playback = playbackOf(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        void then(VoidCallback action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  title: Text(
                    track.displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${track.creditLine} · ${track.albumDisplayTitle}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Divider(height: 1),
                // The section's own action first, where it is seen without
                // scrolling the sheet.
                if (onRemoveFromContinueListening != null) ...[
                  ListTile(
                    key: const ValueKey<String>(
                      'homecoming-track-remove-continue',
                    ),
                    leading: const Icon(Icons.remove_circle_outline_rounded),
                    title: const Text(removeFromContinueListeningLabel),
                    onTap: () => then(onRemoveFromContinueListening),
                  ),
                  const Divider(height: 1),
                ],
                ListTile(
                  key: const ValueKey<String>('homecoming-track-play'),
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: const Text('Play'),
                  enabled: playback != null,
                  onTap: () => then(
                    () => unawaited(playInContext(context, track, list)),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.playlist_play_rounded),
                  title: const Text('Play next'),
                  enabled: playback != null,
                  onTap: () => then(() => unawaited(playback!.playNext(track))),
                ),
                ListTile(
                  leading: const Icon(Icons.queue_music_rounded),
                  title: const Text('Add to queue'),
                  enabled: playback != null,
                  onTap: () =>
                      then(() => unawaited(playback!.addToQueue(track))),
                ),
                ListTile(
                  leading: const Icon(Icons.playlist_add_rounded),
                  title: const Text('Add to playlist'),
                  onTap: () => then(
                    () => unawaited(showAddToPlaylistFlow(context, track)),
                  ),
                ),
                ListTile(
                  key: ValueKey<String>(
                    'homecoming-track-stats-${track.songId}',
                  ),
                  leading: const Icon(Icons.insights_rounded),
                  title: const Text('View Stats'),
                  onTap: () => then(
                    () => openSong(
                      context,
                      songId: track.songId,
                      title: track.displayTitle,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.album_outlined),
                  title: const Text('Go to album'),
                  onTap: () => then(
                    () => openAlbum(
                      context,
                      albumId: track.albumId,
                      title: track.albumDisplayTitle,
                      editionId: track.albumEditionId,
                    ),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text('Go to artist'),
                  onTap: () => then(
                    () => openArtist(
                      context,
                      artistId: track.artistId,
                      name: track.artistName,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
