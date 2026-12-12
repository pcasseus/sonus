// Chart Administration (owner-authorised 2026-12-10; 1.6 production polish
// 2026-12-12): a stream removed by a session removal in force no longer
// influences any listening statistic or the listening history, its
// listening time included. The few readers that must still see every
// session (account attachment) ask for them explicitly. Optional, so test
// doubles and older sources keep working unchanged.

import '../entities/playback_session.dart';

/// Every playback session, removed or not.
abstract interface class AllPlaybackSessions {
  Future<List<PlaybackSession>> getAllIncludingRemoved();
}
