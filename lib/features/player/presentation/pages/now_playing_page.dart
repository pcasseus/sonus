import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/profile/sonus_immersive_profile.dart';
import '../../../../core/design/widgets/playback/sonus_now_playing_view.dart';
import '../../../../core/design/widgets/playback/sonus_playback_controls.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../settings/presentation/pages/playback_settings_page.dart';
import '../../application/controllers/playback_coordinator.dart';
import '../../domain/models/playback_repeat_mode.dart';
import '../../domain/models/playback_state.dart';
import '../../domain/models/playback_track.dart';
import '../controllers/lyrics_controller.dart';
import '../controllers/playback_state_controller.dart';
import 'lyrics_page.dart';
import 'playback_queue_page.dart';
import '../widgets/now_playing_artwork_tones.dart';
import '../widgets/playback_error_notice.dart';

class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key});

  /// Route name the playback host uses to hide the mini-player here.
  static const routeName = '/now-playing';

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PlaybackStateController>().state;
    final coordinator = context.read<PlaybackCoordinator>();
    final track = state.queue.currentTrack;

    final ground = SonusTheme.of(context).colors.background;
    final close = IconButton(
      key: const ValueKey<String>('now-playing-close'),
      tooltip: 'Close',
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(Icons.keyboard_arrow_down_rounded),
    );

    final page = Scaffold(
      key: const ValueKey<String>('now-playing-page'),
      // Opaque: this route draws no theme backdrop (B3 S3), and the
      // artwork atmosphere covers it whenever a song is loaded.
      backgroundColor: SonusTheme.pageBackgroundOf(context),
      // The artwork atmosphere runs behind a transparent app bar.
      extendBodyBehindAppBar: track != null,
      appBar: AppBar(
        // Always clear over the atmosphere (SN-45: no solid slab). Content
        // scrolled up fades out before it reaches Close and the menu, so
        // they never sit on the artwork (SonusNowPlayingView). B6: no
        // title (the screen is the song); the controls sit on small scrims
        // so they read over any cover. The route is still named "Now
        // Playing" for screen readers.
        backgroundColor: track == null ? null : Colors.transparent,
        surfaceTintColor: Colors.transparent,
        // The status bar sits over the artwork (under a light scrim), so
        // its icons are light whatever the theme.
        systemOverlayStyle: _hasArtwork(track)
            ? SystemUiOverlayStyle.light
            : null,
        scrolledUnderElevation: 0,
        leading: track == null
            ? close
            : SonusProfileNavScrim(background: ground, child: close),
        title: track == null ? const Text('Now Playing') : null,
        centerTitle: true,
        actions: [
          if (track != null)
            SonusProfileNavScrim(
              background: ground,
              child: _NowPlayingMenu(coordinator: coordinator),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: track == null
          ? const SonusStateView(
              key: ValueKey<String>('now-playing-empty'),
              icon: Icons.music_note_rounded,
              title: 'Nothing is playing',
              message: 'Play a song to see it here.',
            )
          : _NowPlayingContent(
              state: state,
              track: track,
              coordinator: coordinator,
            ),
    );

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Now Playing',
      child: NowPlayingCollapse(child: page),
    );
  }
}

bool _hasArtwork(PlaybackTrack? track) {
  final path = track?.artworkPath?.trim();
  return path != null && path.isNotEmpty;
}

/// Swipe down to collapse Now Playing into the mini-player (App Update 1.5
/// Expression, B6; spec 12.5). The player follows the finger down and
/// either closes (far or fast enough) or springs back. Where the page
/// scrolls (large text, short screens) the pull starts once the content is
/// at its top, so scrolling is never taken over.
///
/// Only vertical drags take part: seeking (horizontal) and taps keep
/// working, and nothing here touches playback. Drags that begin in the
/// system's bottom gesture area are left to the system. Close stays the
/// accessible way out. With reduced motion the release closes or returns
/// at once.
class NowPlayingCollapse extends StatefulWidget {
  const NowPlayingCollapse({super.key, required this.child});

  final Widget child;

  /// How far (dp) or how fast (dp/s) a release must be to close.
  static const double closeDistance = 140;
  static const double closeVelocity = 900;

  @override
  State<NowPlayingCollapse> createState() => _NowPlayingCollapseState();
}

class _NowPlayingCollapseState extends State<NowPlayingCollapse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _offset = AnimationController.unbounded(
    vsync: this,
  );
  double _height = 800;
  bool _ignored = false;
  bool _closing = false;

  bool get _reduced =>
      SonusTheme.of(context).motion.reduced ||
      MediaQuery.disableAnimationsOf(context);

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _start(Offset globalPosition) {
    final gestureArea = MediaQuery.systemGestureInsetsOf(context).bottom;
    _ignored =
        gestureArea > 0 &&
        globalPosition.dy > MediaQuery.sizeOf(context).height - gestureArea;
    _offset.stop();
  }

  void _move(double delta) {
    if (_ignored || _closing) return;
    _offset.value = math.max(0, _offset.value + delta);
  }

  Future<void> _release(double velocity) async {
    if (_ignored || _closing) {
      _ignored = false;
      return;
    }
    final close =
        _offset.value >= NowPlayingCollapse.closeDistance ||
        (velocity >= NowPlayingCollapse.closeVelocity && _offset.value > 0);
    if (close) {
      _closing = true;
      if (!_reduced) {
        await _offset.animateTo(
          _height,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInCubic,
        );
      }
      if (mounted) await Navigator.of(context).maybePop();
      return;
    }
    if (_reduced) {
      _offset.value = 0;
    } else {
      await _offset.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification) {
      final start = notification.dragDetails?.globalPosition;
      if (start != null) _start(start);
    } else if (notification is OverscrollNotification &&
        notification.dragDetails != null &&
        notification.overscroll < 0) {
      // Pulled down past the top: the player follows.
      _move(-notification.overscroll);
    } else if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        _offset.value > 0 &&
        (notification.scrollDelta ?? 0) > 0) {
      // Pushed back up while pulled down: the player returns first.
      _move(-(notification.scrollDelta ?? 0));
    } else if (notification is ScrollEndNotification && _offset.value > 0) {
      unawaited(_release(notification.dragDetails?.primaryVelocity ?? 0));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight.isFinite) _height = constraints.maxHeight;
        return NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: GestureDetector(
            key: const ValueKey<String>('now-playing-collapse'),
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: (details) => _start(details.globalPosition),
            onVerticalDragUpdate: (details) => _move(details.delta.dy),
            onVerticalDragEnd: (details) =>
                unawaited(_release(details.primaryVelocity ?? 0)),
            onVerticalDragCancel: () => unawaited(_release(0)),
            child: AnimatedBuilder(
              animation: _offset,
              builder: (context, child) {
                final offset = _offset.value;
                if (offset <= 0) return child!;
                // A sheet being let go of: it moves with the finger and
                // its top corners round as it leaves.
                final radius = math.min(28.0, offset / 4);
                return Transform.translate(
                  offset: Offset(0, offset),
                  child: ClipRRect(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(radius),
                    ),
                    child: child,
                  ),
                );
              },
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

/// Maps the SN-44 playback state onto the Sonus Now Playing layout. The
/// progress bar keeps SN-44's seek contract: while a finger drags, the bar
/// and elapsed time follow it locally, and playback seeks once, when the
/// drag or tap ends.
class _NowPlayingContent extends StatelessWidget {
  const _NowPlayingContent({
    required this.state,
    required this.track,
    required this.coordinator,
  });

  final PlaybackState state;
  final PlaybackTrack track;
  final PlaybackCoordinator coordinator;

  @override
  Widget build(BuildContext context) {
    final knownDuration = state.duration > Duration.zero
        ? state.duration
        : null;
    // Lyrics shows for a song that has them (LyricsState.hasLyrics), when
    // reading them failed (so the Lyrics screen can offer a retry), and,
    // where lyrics can be saved, for every song: its empty state offers
    // Import from file and Add lyrics (App Update 1.7, L3). Without a
    // lyrics controller nothing is known, and Lyrics stays.
    final lyrics = context.watch<LyricsController?>()?.state;
    final showLyrics =
        lyrics == null ||
        lyrics.hasLyrics ||
        lyrics.hasError ||
        LyricsPage.canSaveLyrics(context);

    return _ArtworkTones(
      path: track.artworkPath,
      builder: (context, tones, previous) => SonusNowPlayingView(
        keyPrefix: 'now-playing',
        artworkTones: tones,
        placementHint: previous,
        title: track.displayTitle,
        artist: track.displayArtist,
        album: track.displayAlbum,
        artworkPath: track.artworkPath,
        position: state.position,
        duration: knownDuration,
        isPlaying: state.isPlaying,
        isLoading: state.status == PlaybackStatus.loading,
        shuffleEnabled: state.shuffleEnabled,
        repeat: _repeatDisplay(state.repeatMode),
        notice: state.hasError ? const _PlaybackError() : null,
        onSeek: (position) {
          unawaited(coordinator.seek(position));
        },
        onPlayPause: () {
          unawaited(coordinator.togglePlayPause());
        },
        onPrevious: state.canSkipPrevious
            ? () {
                unawaited(coordinator.skipPrevious());
              }
            : null,
        onNext: state.canSkipNext
            ? () {
                unawaited(coordinator.skipNext());
              }
            : null,
        onToggleShuffle: () {
          unawaited(coordinator.setShuffleEnabled(!state.shuffleEnabled));
        },
        onCycleRepeat: () {
          unawaited(coordinator.setRepeatMode(state.repeatMode.next));
        },
        onOpenQueue: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PlaybackQueuePage()),
          );
        },
        showLyrics: showLyrics,
        onOpenLyrics: () {
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const LyricsPage()));
        },
      ),
    );
  }

  static SonusRepeatDisplay _repeatDisplay(PlaybackRepeatMode mode) =>
      switch (mode) {
        PlaybackRepeatMode.off => SonusRepeatDisplay.off,
        PlaybackRepeatMode.all => SonusRepeatDisplay.all,
        PlaybackRepeatMode.one => SonusRepeatDisplay.one,
      };
}

/// Reads the cover's shape and brightness for the stage
/// ([NowPlayingArtworkToneSampler]), once per cover, and builds with them
/// (null until read, or for no cover) and, while they are unknown, the
/// tones of the cover shown before it (its placement is kept for a cover
/// of the same shape). Usually they are already known: the player reads
/// covers ahead ([NowPlayingArtworkPrefetcher]).
class _ArtworkTones extends StatefulWidget {
  const _ArtworkTones({required this.path, required this.builder});

  final String? path;
  final Widget Function(
    BuildContext context,
    SonusNowPlayingArtworkTones? tones,
    SonusNowPlayingArtworkTones? previous,
  )
  builder;

  @override
  State<_ArtworkTones> createState() => _ArtworkTonesState();
}

class _ArtworkTonesState extends State<_ArtworkTones> {
  String? _path;
  SonusNowPlayingArtworkTones? _tones;
  SonusNowPlayingArtworkTones? _previous;

  NowPlayingArtworkToneSampler get _sampler =>
      NowPlayingArtworkToneSampler.shared;

  void _read() {
    final path = widget.path?.trim();
    if (path == _path) return;
    _path = path;
    _previous = _tones ?? _previous ?? _sampler.lastShown;
    if (path == null || path.isEmpty) {
      _tones = null;
      return;
    }
    if (_sampler.hasResult(path)) {
      _tones = _sampler.cached(path);
      return;
    }
    // Until read, the stage assumes the brightest cover (safe for text).
    _tones = null;
    unawaited(
      _sampler.tonesFor(path).then((tones) {
        if (!mounted || _path != path) return;
        setState(() => _tones = tones);
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_ArtworkTones oldWidget) {
    super.didUpdateWidget(oldWidget);
    _read();
  }

  @override
  Widget build(BuildContext context) {
    final tones = _tones;
    if (tones != null) _sampler.lastShown = tones;
    return widget.builder(context, tones, tones == null ? _previous : null);
  }
}

enum _NowPlayingAction { audioAndPlayback, endSession }

/// Now Playing's overflow menu. End session stops playback and closes the
/// system player (notification, lock screen, car) but keeps the queue and
/// position, so Play resumes where the listener left off (SN-50 D-Q15).
class _NowPlayingMenu extends StatelessWidget {
  const _NowPlayingMenu({required this.coordinator});

  final PlaybackCoordinator coordinator;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_NowPlayingAction>(
      key: const ValueKey<String>('now-playing-more'),
      tooltip: 'More options',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (action) {
        switch (action) {
          // App Update 1.7 (D1, F4-1): the same Settings page, not a
          // separate Full Player settings system; Back returns here.
          case _NowPlayingAction.audioAndPlayback:
            unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlaybackSettingsPage(),
                ),
              ),
            );
          case _NowPlayingAction.endSession:
            unawaited(coordinator.stop());
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem<_NowPlayingAction>(
          key: ValueKey<String>('now-playing-audio-playback'),
          value: _NowPlayingAction.audioAndPlayback,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.tune_rounded),
            title: Text('Audio & Playback'),
          ),
        ),
        PopupMenuItem<_NowPlayingAction>(
          key: ValueKey<String>('now-playing-end-session'),
          value: _NowPlayingAction.endSession,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.stop_circle_outlined),
            title: Text('End session'),
          ),
        ),
      ],
    );
  }
}

class _PlaybackError extends StatelessWidget {
  const _PlaybackError();

  // The engine's error text is technical and can contain file paths, so the
  // listener sees plain wording instead.
  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);

    return Container(
      key: const ValueKey<String>('now-playing-error'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.colors.raisedSurface,
        borderRadius: BorderRadius.circular(tokens.metrics.cardRadius),
        border: Border.all(color: tokens.colors.divider),
      ),
      child: const Center(
        child: PlaybackErrorNotice(message: PlaybackErrorNotice.fullMessage),
      ),
    );
  }
}
