import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/design/sonus_atmosphere_colors.dart';
import '../../../../../core/design/sonus_theme.dart';
import '../../controllers/artist_profile_controller.dart';

/// The artist's playback entry points (App Update 1.5 Expression, B5): a
/// compact round Play and a Shuffle toggle beside the name, in place of the
/// full-width Play all bar and Shuffle tile (spec 9.1). Same actions, same
/// keys, 48 dp targets; both are named for screen readers.
class ArtistProfilePlaybackControls extends StatelessWidget {
  const ArtistProfilePlaybackControls({
    super.key,
    required this.controller,
    required this.atmosphere,
  });

  final ArtistProfileController controller;
  final SonusAtmosphereColors atmosphere;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final playable = controller.hasPlayableTracks;
    final shuffle = controller.isShuffleEnabled;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          key: const ValueKey<String>('artist-profile-play-all-button'),
          tooltip: 'Play all',
          constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
          style: IconButton.styleFrom(
            backgroundColor: atmosphere.accent,
            foregroundColor: atmosphere.onAccent,
            disabledBackgroundColor: colors.border,
          ),
          onPressed: playable
              ? () {
                  unawaited(controller.playAll());
                }
              : null,
          icon: const Icon(Icons.play_arrow_rounded, size: 30),
        ),
        const SizedBox(width: 8),
        IconButton(
          key: const ValueKey<String>('artist-profile-shuffle-button'),
          tooltip: shuffle ? 'Shuffle on' : 'Shuffle off',
          isSelected: shuffle,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          style: IconButton.styleFrom(foregroundColor: colors.textPrimary)
              .copyWith(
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
