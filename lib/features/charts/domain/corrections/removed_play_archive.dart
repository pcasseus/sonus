import '../../../analytics/domain/entities/qualified_play.dart';

/// 1.6 production polish (owner-approved 2026-12-12): the plays of session
/// removals, as they were heard, after their sessions were permanently
/// deleted.
///
/// The Moments guard replays history as it stood before each removal, so
/// it reads every removed play back. Once a removed stream is deleted its
/// play row is gone; this rebuilds it from what the removal kept: the
/// correction ledger's audit row (play, song, heard when) and the purge's
/// own record of the ids the play was counted under (session, artist,
/// release, edition). Removals purged before that record existed fall back
/// to the song's current ids, and only when the song is still stored.
///
/// Nothing is invented: a play that cannot be rebuilt is reported, never
/// guessed, so the guard can hold back the stories it can no longer judge.
abstract interface class RemovedPlayArchive {
  /// The removed plays among [playIds] that can be rebuilt.
  Future<RemovedPlayReadBack> readBack(Set<String> playIds);
}

class RemovedPlayReadBack {
  const RemovedPlayReadBack({required this.plays, this.unresolvedBeforeUtc});

  static const none = RemovedPlayReadBack(plays: []);

  /// The rebuilt plays. Their durations are zero: the replay never reads
  /// them, and they are never counted anywhere.
  final List<QualifiedPlay> plays;

  /// When some plays could not be rebuilt: the latest time one of their
  /// removals was made. History before it can no longer be replayed as
  /// it was, so no story from before it may be told.
  final DateTime? unresolvedBeforeUtc;
}
