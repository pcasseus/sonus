import '../models/audio_effects.dart';
import 'playback_loudness_source.dart';

/// App Update 1.7 Audio Lab, F4: an engine that can level loudness and
/// apply EQ. Only the native mix engine is one; with just_audio these
/// settings are not offered.
abstract interface class PlaybackAudioEffects {
  Future<void> setLoudnessMode(LoudnessMode mode);
  Future<void> setEqPreset(EqPreset preset);

  /// Where songs' measured loudness comes from, once the library is open.
  void attachLoudnessSource(PlaybackLoudnessSource source);
}
