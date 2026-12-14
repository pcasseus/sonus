import 'dart:io';

import '../../domain/services/playback_engine.dart';
import 'just_audio_playback_engine.dart';
import 'native_mix/method_channel_mix_deck_platform.dart';
import 'native_mix/native_mix_audio_player.dart';

/// App Update 1.7 Audio Lab, F3: which engine plays the queue.
///
/// just_audio stays the default, and the fallback, until the native mix
/// engine has passed device validation (D4); then the default changes
/// here, in one place. A build opts in with
/// `--dart-define=SONUS_PLAYBACK_ENGINE=nativeMix` (QA builds for the
/// device backlog); release builds never pass it. Both engines run the
/// same `JustAudioPlaybackEngine` queue logic, so queue, shuffle, repeat,
/// the media session, Android Auto and listening accounting behave the
/// same on either.
enum PlaybackEngineKind { justAudio, nativeMix }

const String _requestedEngine = String.fromEnvironment('SONUS_PLAYBACK_ENGINE');

/// The engine this build uses: the requested one where it can run (the
/// native engine is Android only), else just_audio.
PlaybackEngineKind selectPlaybackEngine({
  String requested = _requestedEngine,
  bool? isAndroid,
}) {
  final android = isAndroid ?? Platform.isAndroid;
  if (requested == 'nativeMix' && android) return PlaybackEngineKind.nativeMix;
  return PlaybackEngineKind.justAudio;
}

PlaybackEngine createPlaybackEngine([PlaybackEngineKind? kind]) {
  switch (kind ?? selectPlaybackEngine()) {
    case PlaybackEngineKind.nativeMix:
      return JustAudioPlaybackEngine(
        audioPlayer: NativeMixAudioPlayer(
          platform: MethodChannelMixDeckPlatform(),
        ),
      );
    case PlaybackEngineKind.justAudio:
      return JustAudioPlaybackEngine();
  }
}
