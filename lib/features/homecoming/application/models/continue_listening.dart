import 'package:flutter/foundation.dart';

import '../../../analytics/domain/entities/playback_session.dart';
import '../../../library/application/models/library_track.dart';

/// How a Continue Listening item starts playback.
enum ContinueListeningKind {
  /// From the genuine position where the last session of the song stopped.
  resume,

  /// A recent song with no valid resume position: plays from the start.
  /// Shown only as a clearly distinguished fallback after every
  /// resumable song.
  fromStart,
}

@immutable
class ContinueListeningItem {
  const ContinueListeningItem({
    required this.track,
    required this.kind,
    required this.sessionId,
    required this.lastPlayedAt,
    required this.trackDuration,
    this.resumePosition,
    this.endReason,
  });

  final LibraryTrack track;
  final ContinueListeningKind kind;

  /// The playback session that decided this item (the song's latest).
  final String sessionId;

  /// When that session started (UTC).
  final DateTime lastPlayedAt;

  /// The session's track length.
  final Duration trackDuration;

  /// Where that session stopped. Set only for [ContinueListeningKind.resume].
  final Duration? resumePosition;

  /// Null while the session is still open (paused, or never closed).
  final PlaybackSessionEndReason? endReason;

  bool get isResumable => kind == ContinueListeningKind.resume;
}

@immutable
class ContinueListeningSnapshot {
  const ContinueListeningSnapshot({
    required this.items,
    required this.windowStartUtc,
  });

  /// Resumable songs first (newest first), then from-start fallbacks
  /// (newest first); at most six in all.
  final List<ContinueListeningItem> items;

  /// The oldest session start considered.
  final DateTime windowStartUtc;

  bool get isEmpty => items.isEmpty;

  Iterable<ContinueListeningItem> get resumable =>
      items.where((item) => item.isResumable);

  Iterable<ContinueListeningItem> get fromStart =>
      items.where((item) => !item.isResumable);
}
