// ignore_for_file: prefer_initializing_formals

import '../../../analytics/domain/entities/playback_session.dart';
import '../../../analytics/domain/models/listening_history_cursor.dart';
import '../../../analytics/domain/repositories/playback_session_repository.dart';
import '../../../library/application/repositories/library_query_repository.dart';
import '../../../player/application/controllers/playback_coordinator.dart';
import '../models/continue_listening.dart';
import '../models/continue_listening_dismissals.dart';

/// The thresholds of decision D10, in one place.
abstract final class ContinueListeningRules {
  /// A resume position must be at least this far into the track...
  static const Duration minimumPosition = Duration(seconds: 15);

  /// ...and leave at least this much of it.
  static const Duration minimumRemaining = Duration(seconds: 15);

  /// Only sessions started within this many calendar days count.
  static const int windowDays = 14;

  /// Most items shown.
  static const int maximumItems = 6;

  /// Sessions read per history page.
  static const int pageSize = 100;

  /// End reasons that leave a song genuinely unfinished. A session with no
  /// end reason is still open (paused, or never closed) and counts too.
  static const Set<PlaybackSessionEndReason> resumableEndReasons = {
    PlaybackSessionEndReason.stopped,
    PlaybackSessionEndReason.interrupted,
    PlaybackSessionEndReason.replaced,
  };

  /// End reasons that keep a song out of Continue Listening entirely.
  static const Set<PlaybackSessionEndReason> excludedEndReasons = {
    PlaybackSessionEndReason.skipped,
    PlaybackSessionEndReason.failed,
  };
}

/// Continue Listening (decision D10): songs only, from real playback
/// history. Read only.
///
/// - Sessions started in the last 14 calendar days, newest first. The most
///   recent session of each song decides that song.
/// - A song whose latest session was skipped or failed, or that is no
///   longer playable (missing, blocked, unavailable), is left out.
/// - Resumable: the latest session was stopped, interrupted, replaced or
///   is still open, and stopped at least 15 s in with at least 15 s left.
/// - Otherwise (it completed, or stopped too near either end) the song is
///   a from-start fallback.
/// - [excludeSongId] (the song already loaded in the player) is left out.
/// - A song whose latest session the listener took out of the section
///   ([ContinueListeningDismissals]) is left out until it is played again;
///   older sessions never stand in for it.
/// - Resumable songs come first, then fallbacks; six at most.
///
/// Resuming is the caller's job, with existing calls only: load paused,
/// seek to [ContinueListeningItem.resumePosition], play.
class ContinueListeningService {
  const ContinueListeningService({
    required PlaybackSessionRepository playbackSessions,
    required LibraryQueryRepository library,
  }) : _playbackSessions = playbackSessions,
       _library = library;

  final PlaybackSessionRepository _playbackSessions;
  final LibraryQueryRepository _library;

  Future<ContinueListeningSnapshot> load({
    required DateTime referenceLocal,
    String? excludeSongId,
    ContinueListeningDismissals? dismissals,
  }) async {
    final hidden = dismissals ?? ContinueListeningDismissals.none;
    final windowStartUtc = DateTime(
      referenceLocal.year,
      referenceLocal.month,
      referenceLocal.day - ContinueListeningRules.windowDays,
      referenceLocal.hour,
      referenceLocal.minute,
      referenceLocal.second,
      referenceLocal.millisecond,
      referenceLocal.microsecond,
    ).toUtc();
    final referenceUtc = referenceLocal.toUtc();

    final decided = <String>{};
    final resumable = <ContinueListeningItem>[];
    final fromStart = <ContinueListeningItem>[];

    ListeningHistoryCursor? cursor;
    scan:
    while (true) {
      final page = await _playbackSessions.getHistoryPage(
        startedAtOrAfter: windowStartUtc,
        startedBefore: referenceUtc,
        before: cursor,
        limit: ContinueListeningRules.pageSize,
      );

      for (final session in page) {
        if (!decided.add(session.songId)) continue;
        if (hidden.hides(session.songId, session.startedAt)) continue;
        // Only the first [maximumItems] from-start songs can ever be shown,
        // so once there are that many, a song that could only start from
        // the beginning is decided without reading its track.
        if (fromStart.length >= ContinueListeningRules.maximumItems &&
            !_couldResume(session)) {
          continue;
        }
        final item = await _decide(session, excludeSongId: excludeSongId);
        if (item == null) continue;
        if (item.isResumable) {
          resumable.add(item);
          if (resumable.length >= ContinueListeningRules.maximumItems) {
            break scan;
          }
        } else {
          fromStart.add(item);
        }
      }

      if (page.length < ContinueListeningRules.pageSize) break;
      final last = page.last;
      cursor = ListeningHistoryCursor(
        startedAt: last.startedAt,
        sessionId: last.id,
      );
    }

    return ContinueListeningSnapshot(
      items: List.unmodifiable([
        ...resumable,
        ...fromStart.take(
          ContinueListeningRules.maximumItems - resumable.length,
        ),
      ]),
      windowStartUtc: windowStartUtc,
    );
  }

  Future<ContinueListeningItem?> _decide(
    PlaybackSession session, {
    required String? excludeSongId,
  }) async {
    if (session.songId == excludeSongId) return null;

    final reason = session.endReason;
    if (ContinueListeningRules.excludedEndReasons.contains(reason)) {
      return null;
    }

    final track = await _library.getTrackById(session.songId);
    if (track == null || !PlaybackCoordinator.isPlayable(track)) return null;

    final resumable = _couldResume(session);

    return ContinueListeningItem(
      track: track,
      kind: resumable
          ? ContinueListeningKind.resume
          : ContinueListeningKind.fromStart,
      sessionId: session.id,
      lastPlayedAt: session.startedAt.toUtc(),
      trackDuration: session.trackDuration,
      resumePosition: resumable ? session.finalPosition : null,
      endReason: reason,
    );
  }

  /// Whether [session] leaves its song resumable (D10), from the session
  /// alone: unfinished, at least 15 s in and at least 15 s left. A song
  /// that is resumable this way is still left out when it is not playable.
  static bool _couldResume(PlaybackSession session) {
    final reason = session.endReason;
    final unfinished =
        reason == null ||
        ContinueListeningRules.resumableEndReasons.contains(reason);
    final position = session.finalPosition;
    final remaining = session.trackDuration - position;
    return unfinished &&
        session.trackDuration > Duration.zero &&
        position >= ContinueListeningRules.minimumPosition &&
        remaining >= ContinueListeningRules.minimumRemaining;
  }
}
