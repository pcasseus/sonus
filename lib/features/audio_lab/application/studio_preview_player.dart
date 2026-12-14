import 'package:flutter/foundation.dart';

import '../domain/audio_edit.dart';

/// What to audition: a range of a song with optional fades and gain.
@immutable
class StudioPreviewRequest {
  const StudioPreviewRequest({
    required this.songId,
    required this.startMs,
    this.endMs,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    this.fadeInCurve = FadeCurve.linear,
    this.fadeOutCurve = FadeCurve.linear,
    this.gainDb = 0,
  });

  final String songId;
  final int startMs;

  /// Where the preview stops; null plays to the end of the recording.
  final int? endMs;
  final int fadeInMs;
  final int fadeOutMs;
  final FadeCurve fadeInCurve;
  final FadeCurve fadeOutCurve;
  final double gainDb;

  @override
  bool operator ==(Object other) =>
      other is StudioPreviewRequest &&
      other.songId == songId &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.fadeInMs == fadeInMs &&
      other.fadeOutMs == fadeOutMs &&
      other.fadeInCurve == fadeInCurve &&
      other.fadeOutCurve == fadeOutCurve &&
      other.gainDb == gainDb;

  @override
  int get hashCode => Object.hash(
    songId,
    startMs,
    endMs,
    fadeInMs,
    fadeOutMs,
    fadeInCurve,
    fadeOutCurve,
    gainDb,
  );

  @override
  String toString() => 'StudioPreviewRequest($songId, $startMs-$endMs)';
}

/// Auditions Song Highlights and Audio Edits in Audio Lab.
///
/// **Non-counting by contract (D3 rule A8, proposed):** an implementation
/// never goes through `PlaybackCoordinator` or the listening analytics, so
/// a preview creates no session, segment or qualified play, adds no
/// listening time and changes no chart. It never interrupts what the main
/// player is doing either; it only plays the requested range.
///
/// The engine that will play previews (the native mix engine, F2/F3) is
/// built separately. Until it exists the app uses
/// [UnavailableStudioPreviewPlayer], and Audio Lab says so honestly
/// instead of using a second audio player.
abstract interface class StudioPreviewPlayer {
  /// Whether previews can play on this device now.
  bool get isAvailable;

  /// The position within the song while a preview plays, and null when it
  /// stops (a broadcast stream).
  Stream<Duration?> get positions;

  /// Plays [request]'s range, stopping any preview already playing.
  /// Throws [StateError] when not [isAvailable].
  Future<void> play(StudioPreviewRequest request);

  /// Stops the preview, if one is playing.
  Future<void> stop();

  Future<void> dispose();
}

/// The production binding until the new playback engine arrives: nothing
/// can be previewed, and nothing plays.
class UnavailableStudioPreviewPlayer implements StudioPreviewPlayer {
  const UnavailableStudioPreviewPlayer();

  /// What Audio Lab shows in place of a preview control.
  static const String explanation =
      'Previews arrive with the new playback engine.';

  @override
  bool get isAvailable => false;

  @override
  Stream<Duration?> get positions => const Stream<Duration?>.empty();

  @override
  Future<void> play(StudioPreviewRequest request) =>
      Future.error(StateError('Audio Lab previews are not available yet.'));

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
