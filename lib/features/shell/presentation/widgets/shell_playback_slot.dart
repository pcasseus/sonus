import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/playback/sonus_mini_player.dart';
import '../../../../core/design/widgets/sonus_artwork_frame.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../../../player/domain/models/playback_state.dart';
import '../../../player/domain/models/playback_track.dart';
import '../../../player/presentation/controllers/playback_state_controller.dart';
import '../../../player/presentation/pages/now_playing_page.dart';
import '../../../player/presentation/pages/playback_queue_page.dart';
import '../../../player/presentation/widgets/playback_error_notice.dart';
import 'playback_host.dart';

/// The playback host's bar: the Sonus mini-player, fed by the playback
/// state and driving the coordinator.
class ShellPlaybackSlot extends StatelessWidget {
  const ShellPlaybackSlot({super.key, this.child, this.embedded = false});

  final Widget? child;

  /// Drawn as the top row of the floating dock (B4), whose surface gives
  /// it its margins, corners and depth.
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    if (child != null) {
      return Material(
        key: const ValueKey<String>('shell-playback-slot'),
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(top: false, child: child!),
      );
    }

    final stateController = context.watch<PlaybackStateController>();
    final state = stateController.state;
    final track = state.queue.currentTrack;

    // The host lays the bar out below the routes, so its margins show the
    // page background rather than the bare window.
    return Material(
      key: const ValueKey<String>('shell-playback-slot'),
      color: embedded
          ? Colors.transparent
          : SonusTheme.pageBackgroundOf(context),
      child: track == null
          ? const SafeArea(
              top: false,
              child: SizedBox.shrink(
                key: ValueKey<String>('mini-player-empty'),
              ),
            )
          : _MiniPlayer(
              state: state,
              track: track,
              coordinator: context.read<PlaybackCoordinator>(),
              embedded: embedded,
            ),
    );
  }
}

/// The root navigator when the bar is in the playback host (outside any
/// route), otherwise the nearest one.
NavigatorState _navigator(BuildContext context) =>
    PlaybackHost.navigatorOf(context) ?? Navigator.of(context);

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({
    required this.state,
    required this.track,
    required this.coordinator,
    required this.embedded,
  });

  final PlaybackState state;
  final PlaybackTrack track;
  final PlaybackCoordinator coordinator;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final path = track.artworkPath?.trim();
    final hasArtwork = path != null && path.isNotEmpty;

    return Semantics(
      container: true,
      label: 'Now playing ${track.displayTitle} by ${track.displayArtist}',
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'End session'): () {
          unawaited(coordinator.stop());
        },
      },
      child: SonusMiniPlayer(
        keyPrefix: 'mini-player',
        embedded: embedded,
        title: track.displayTitle,
        artist: track.displayArtist,
        artworkPath: hasArtwork ? path : null,
        artwork: hasArtwork
            ? null
            : const SonusArtworkFrame(
                key: ValueKey<String>('mini-player-artwork'),
                size: 48,
                child: SonusArtworkPlaceholder(
                  key: ValueKey<String>('mini-player-artwork-fallback'),
                ),
              ),
        status: state.hasError
            ? const PlaybackErrorNotice(
                key: ValueKey<String>('mini-player-error'),
                message: PlaybackErrorNotice.shortMessage,
                compact: true,
              )
            : null,
        isPlaying: state.isPlaying,
        isLoading: state.status == PlaybackStatus.loading,
        // No line while the length is unknown.
        progress: state.duration > Duration.zero ? state.progress : null,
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
        onOpenQueue: () {
          _navigator(context).push(
            MaterialPageRoute<void>(builder: (_) => const PlaybackQueuePage()),
          );
        },
        onOpen: () => openNowPlaying(context),
        onLongPress: () {
          unawaited(_showSessionMenu(context, coordinator));
        },
        onSwipeUp: () => openNowPlaying(context),
        // A sideways swipe closes the player only while paused, so music
        // that is playing can never be stopped by accident.
        onDismiss: state.isPlaying || state.status == PlaybackStatus.loading
            ? null
            : () {
                unawaited(coordinator.dismissPausedSession());
              },
      ),
    );
  }
}

/// The mini-player's long-press menu. End session stops playback and the
/// system player but keeps the queue and position, so Play resumes where
/// the listener left off (SN-50 D-Q15). Unlike the paused swipe, it never
/// clears the queue.
Future<void> _showSessionMenu(
  BuildContext context,
  PlaybackCoordinator coordinator,
) {
  return showModalBottomSheet<void>(
    context: _navigator(context).context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ListTile(
        key: const ValueKey<String>('mini-player-end-session'),
        leading: const Icon(Icons.stop_circle_outlined),
        title: const Text('End session'),
        subtitle: const Text('Stops playback and keeps your queue'),
        onTap: () {
          Navigator.of(sheetContext).pop();
          unawaited(coordinator.stop());
        },
      ),
    ),
  );
}

/// Opens Now Playing from the mini-player (tap or swipe up).
///
/// There is only ever one: a second tap, or a tap and a swipe together,
/// while it is opening or open does nothing. Now Playing rises from the
/// bar while the bar folds away underneath (see PlaybackHost), so there is
/// no second player surface and the page behind never jumps. With reduced
/// motion it simply appears.
void openNowPlaying(BuildContext context) {
  final routes = PlaybackHost.routesOf(context);

  if (routes != null && routes.hasNowPlaying) {
    return;
  }

  final tokens = SonusTheme.of(context);
  final reducedMotion =
      tokens.motion.reduced || MediaQuery.disableAnimationsOf(context);
  const duration = Duration(milliseconds: 320);

  _navigator(context).push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: NowPlayingPage.routeName),
      transitionDuration: reducedMotion ? Duration.zero : duration,
      reverseTransitionDuration: reducedMotion ? Duration.zero : duration,
      pageBuilder: (context, animation, secondaryAnimation) {
        return const NowPlayingPage();
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );

        // Rises from where the bar is; the fade only covers the first
        // part, so the page is opaque well before it settles and no band
        // of the page behind shows through.
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.35),
            end: Offset.zero,
          ).animate(curved),
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: const Interval(0, 0.45, curve: Curves.easeOut),
            ),
            child: child,
          ),
        );
      },
    ),
  );
}
