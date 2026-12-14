import '../models/audio_effects.dart';

/// App Update 1.7 Audio Lab, F4-4: songs' measured loudness, for loudness
/// normalisation. Read-only; a song that is not measured yet plays at its
/// own level.
abstract interface class PlaybackLoudnessSource {
  /// The song's own measurement, or null.
  Future<MeasuredLoudness?> trackLoudness(String songId);

  /// The measurements of every song on the song's album edition (the song
  /// included), as far as they are measured.
  Future<List<MeasuredLoudness>> albumLoudness(String songId);
}
