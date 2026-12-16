import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../player/application/controllers/playback_preferences_controller.dart';
import '../../../player/domain/models/audio_effects.dart';
import '../../../player/domain/models/playback_repeat_mode.dart';
import '../../../player/domain/transitions/playback_transition_settings.dart';
import '../../../player/domain/transitions/transition_plan.dart';
import '../widgets/settings/settings_section.dart';

/// Audio & Playback (App Update 1.7, D1, F4-1): the playback preferences
/// Sonus can genuinely honour today, and the built-in behaviour that is not
/// configurable. The one home of automatic playback controls: Settings and
/// the Full Player's menu both open this page.
class PlaybackSettingsPage extends StatelessWidget {
  const PlaybackSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PlaybackPreferencesController?>();

    return Scaffold(
      key: const ValueKey<String>('playback-settings-page'),
      appBar: AppBar(title: const Text('Audio & Playback')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (controller == null)
            const Card(
              key: ValueKey<String>('playback-settings-unavailable'),
              child: ListTile(
                leading: Icon(Icons.play_disabled_rounded),
                title: Text('Playback settings are not available.'),
              ),
            )
          else ...[
            _RememberModesSection(controller: controller),
            // F4-4, F4-5: only where the engine applies them (the native
            // engine); with the default engine nothing is shown.
            if (controller.supportsAudioEffects)
              _SoundSection(controller: controller),
          ],
          const SettingsSection(
            title: 'How playback works',
            children: [
              SettingsInfoTile(
                icon: Icons.headphones_rounded,
                title: 'Headphones unplugged',
                body: 'Playback pauses so music never plays out loud.',
              ),
              SettingsInfoTile(
                icon: Icons.phone_in_talk_rounded,
                title: 'Calls and other interruptions',
                body: 'Playback pauses during a call and resumes when it ends.',
              ),
              SettingsInfoTile(
                icon: Icons.block_rounded,
                title: 'Blacklisted and missing songs',
                body:
                    'Songs you blacklisted, or whose files are missing, are '
                    'left out of the queue.',
              ),
              SettingsInfoTile(
                icon: Icons.graphic_eq_rounded,
                title: 'Listening history',
                body:
                    'A play counts as a stream after 30 seconds, or half of '
                    'a shorter song (at least 5 seconds).',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SoundSection extends StatelessWidget {
  const _SoundSection({required this.controller});

  final PlaybackPreferencesController controller;

  @override
  Widget build(BuildContext context) {
    final preferences = controller.preferences;
    final enabled = controller.isLoaded;

    return SettingsSection(
      key: const ValueKey<String>('playback-sound-section'),
      title: 'Sound',
      footer:
          'Sonus never changes your files: levelling and EQ apply while '
          'songs play.',
      children: [
        _ChoiceTile<LoudnessMode>(
          keyPrefix: 'playback-loudness',
          title: 'Volume levelling',
          subtitle: _loudnessExplanation(preferences.loudnessMode),
          values: LoudnessMode.values,
          selected: preferences.loudnessMode,
          label: _loudnessLabel,
          onSelected: enabled
              ? (mode) => unawaited(controller.setLoudnessMode(mode))
              : null,
        ),
        _ChoiceTile<EqPreset>(
          keyPrefix: 'playback-eq',
          title: 'Equaliser',
          subtitle: 'A preset for every song.',
          values: EqPreset.values,
          selected: preferences.eqPreset,
          label: _eqLabel,
          onSelected: enabled
              ? (preset) => unawaited(controller.setEqPreset(preset))
              : null,
        ),
        // F4-2, F5, F4-3: only where the engine plays them (the native
        // engine); never with the default engine.
        if (controller.supportsTransitions)
          ..._transitionTiles(preferences.transitions, enabled),
      ],
    );
  }

  List<Widget> _transitionTiles(
    PlaybackTransitionSettings transitions,
    bool enabled,
  ) {
    void set(PlaybackTransitionSettings next) =>
        unawaited(controller.setTransitions(next));

    return [
      SwitchListTile(
        key: const ValueKey<String>('playback-crossfade'),
        title: const Text('Crossfade'),
        subtitle: const Text('Each song fades into the next.'),
        value: transitions.crossfadeEnabled,
        onChanged: enabled
            ? (on) => set(transitions.copyWith(crossfadeEnabled: on))
            : null,
      ),
      if (transitions.crossfadeEnabled && !transitions.fusionEnabled)
        _ChoiceTile<_CrossfadeLength>(
          keyPrefix: 'playback-crossfade-length',
          title: 'Crossfade length',
          subtitle: 'How long two songs overlap.',
          values: _CrossfadeLength.values,
          selected: _CrossfadeLength.of(transitions.crossfadeDuration),
          label: (length) => '${length.seconds} s',
          onSelected: enabled
              ? (length) => set(
                  transitions.copyWith(
                    crossfadeDuration: Duration(seconds: length.seconds),
                  ),
                )
              : null,
        ),
      SwitchListTile(
        key: const ValueKey<String>('playback-fusion'),
        title: const Text('Fusion'),
        subtitle: const Text(
          // Owner-approved wording (2026-12-15).
          'Sonus automatically chooses how each song flows into the next. It '
          'may skip confirmed silence between songs. When Fusion is on, it '
          'replaces crossfade.',
        ),
        value: transitions.fusionEnabled,
        onChanged: enabled
            ? (on) => set(transitions.copyWith(fusionEnabled: on))
            : null,
      ),
      if (transitions.fusionEnabled)
        _ChoiceTile<FusionPersonality>(
          keyPrefix: 'playback-fusion-personality',
          title: 'Fusion style',
          subtitle: _personalityExplanation(transitions.fusionPersonality),
          values: FusionPersonality.values,
          selected: transitions.fusionPersonality,
          label: _personalityLabel,
          onSelected: enabled
              ? (personality) =>
                    set(transitions.copyWith(fusionPersonality: personality))
              : null,
        ),
      SwitchListTile(
        key: const ValueKey<String>('playback-skip-silence'),
        // Owner-approved wording (2026-12-15).
        title: const Text('Skip silence at the start and end of songs'),
        subtitle: const Text(
          'Only where Sonus has fully checked the song. Albums that play '
          'continuously are never changed. Your files aren\'t modified.',
        ),
        value: transitions.skipSilence,
        onChanged: enabled
            ? (on) => set(transitions.copyWith(skipSilence: on))
            : null,
      ),
    ];
  }

  static String _personalityLabel(FusionPersonality personality) =>
      switch (personality) {
        FusionPersonality.subtle => 'Subtle',
        FusionPersonality.balanced => 'Balanced',
        FusionPersonality.bold => 'Bold',
      };

  static String _personalityExplanation(FusionPersonality personality) =>
      switch (personality) {
        FusionPersonality.subtle =>
          'Gentle transitions that preserve all audible music.',
        FusionPersonality.balanced =>
          'Smooth transitions that may leave out a few seconds at the very '
              'end of a song.',
        FusionPersonality.bold =>
          'Bolder transitions that may leave out a little more at the end of '
              'a song.',
      };

  static String _loudnessLabel(LoudnessMode mode) => switch (mode) {
    LoudnessMode.off => 'Off',
    LoudnessMode.track => 'Per song',
    LoudnessMode.album => 'Per album',
  };

  static String _loudnessExplanation(LoudnessMode mode) => switch (mode) {
    LoudnessMode.off => 'Every song plays at the level it was mastered at.',
    LoudnessMode.track =>
      'Songs play at a similar volume. Songs Sonus has not analysed yet '
          'play at their own level.',
    LoudnessMode.album =>
      'Albums play at a similar volume, and quiet and loud songs on an '
          'album keep their difference.',
  };

  static String _eqLabel(EqPreset preset) => switch (preset) {
    EqPreset.flat => 'Flat',
    EqPreset.bassBoost => 'More bass',
    EqPreset.bassReduce => 'Less bass',
    EqPreset.vocal => 'Vocals',
    EqPreset.treble => 'Brighter',
    EqPreset.warm => 'Warmer',
    EqPreset.loudness => 'Low volume',
  };
}

/// The crossfade lengths offered (F4-2).
enum _CrossfadeLength {
  three(3),
  six(6),
  nine(9),
  twelve(12);

  const _CrossfadeLength(this.seconds);

  final int seconds;

  /// The closest offered length to [duration].
  static _CrossfadeLength of(Duration duration) {
    var best = six;
    for (final length in values) {
      if ((length.seconds - duration.inSeconds).abs() <
          (best.seconds - duration.inSeconds).abs()) {
        best = length;
      }
    }
    return best;
  }
}

class _ChoiceTile<T> extends StatelessWidget {
  const _ChoiceTile({
    required this.keyPrefix,
    required this.title,
    required this.subtitle,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
  });

  final String keyPrefix;
  final String title;
  final String subtitle;
  final List<T> values;
  final T selected;
  final String Function(T value) label;
  final void Function(T value)? onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            subtitle,
            key: ValueKey<String>('$keyPrefix-explanation'),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final value in values)
                ChoiceChip(
                  key: ValueKey<String>('$keyPrefix-${(value as Enum).name}'),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  label: Text(label(value)),
                  // The check mark shows the choice without colour.
                  showCheckmark: true,
                  selected: value == selected,
                  onSelected: onSelected == null
                      ? null
                      : (_) => onSelected!(value),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RememberModesSection extends StatelessWidget {
  const _RememberModesSection({required this.controller});

  final PlaybackPreferencesController controller;

  @override
  Widget build(BuildContext context) {
    final preferences = controller.preferences;

    return SettingsSection(
      title: 'Shuffle & repeat',
      footer: preferences.rememberShuffleAndRepeat
          ? 'Saved: shuffle ${preferences.shuffleEnabled ? 'on' : 'off'}, '
                'repeat ${_repeatLabel(preferences.repeatMode)}.'
          : 'Off: every launch starts with shuffle and repeat off.',
      children: [
        SwitchListTile(
          key: const ValueKey<String>('playback-remember-shuffle-repeat'),
          // No leading icon: at large text sizes the title needs the width
          // to wrap between words, like the Accessibility switches.
          title: const Text('Remember shuffle and repeat'),
          subtitle: const Text(
            'Start each launch with the shuffle and repeat modes you used '
            'last, until you change them.',
          ),
          value: preferences.rememberShuffleAndRepeat,
          onChanged: controller.isLoaded
              ? (value) {
                  unawaited(controller.setRememberShuffleAndRepeat(value));
                }
              : null,
        ),
        if (controller.saveError != null)
          const ListTile(
            key: ValueKey<String>('playback-save-error'),
            leading: Icon(Icons.error_outline_rounded),
            title: Text(
              "Couldn't save this setting. It applies until Sonus restarts.",
            ),
          ),
      ],
    );
  }

  static String _repeatLabel(PlaybackRepeatMode mode) => switch (mode) {
    PlaybackRepeatMode.off => 'off',
    PlaybackRepeatMode.one => 'one song',
    PlaybackRepeatMode.all => 'all',
  };
}
