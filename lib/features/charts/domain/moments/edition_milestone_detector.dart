import '../../../library/domain/entities/album_edition.dart';
import '../services/stream_milestone_cadence.dart';
import 'stream_threshold_reaches.dart';

/// One edition of a release (Standard, Deluxe, …) and the songs its track
/// list holds, each once (App Update 1.5 Expression, acceptance item 30).
class EditionTrackList {
  EditionTrackList({
    required this.editionId,
    required Iterable<String> songIds,
    this.releaseId,
    this.type,
  }) : songIds = Set.unmodifiable(songIds);

  final String editionId;

  /// A song on the track list twice still counts once.
  final Set<String> songIds;

  /// The release (album) the edition belongs to, and its type. With both
  /// known, a non-Standard edition of a release that also has a Standard
  /// edition gets its own exclusive-track milestones
  /// ([EditionTrackSet.exclusive]); unknown, it gets none.
  final String? releaseId;
  final AlbumEditionType? type;
}

/// Which of an edition's tracks a milestone counts.
enum EditionTrackSet {
  /// Every track on the edition.
  edition,

  /// Only the tracks a non-Standard edition (a Deluxe, …) adds to its
  /// release's Standard edition (EXPR-1.5-ACCEPTANCE-CLOSURE item 12).
  exclusive,
}

/// An edition's track reaching a stream threshold: its [ordinal]th track
/// to do so, and with [completes] the last of its [trackCount] tracks.
class EditionMilestone {
  const EditionMilestone({
    required this.editionId,
    required this.threshold,
    required this.ordinal,
    required this.trackCount,
    required this.songId,
    required this.playId,
    required this.occurredAt,
    this.trackSet = EditionTrackSet.edition,
  });

  final String editionId;
  final int threshold;

  /// The tracks counted: the whole edition, or its exclusive tracks.
  final EditionTrackSet trackSet;

  /// 1 for the first track of [trackSet] to reach [threshold].
  final int ordinal;

  /// The tracks in [trackSet].
  final int trackCount;
  final String songId;

  /// The qualified play that reached it, and that play's instant.
  final String playId;
  final DateTime occurredAt;

  /// Every track of [trackSet] has now reached [threshold]: this is its
  /// final track's milestone.
  bool get completes => ordinal == trackCount;

  /// The tracks of [trackSet] still to reach [threshold] after this one.
  int get remaining => trackCount - ordinal;

  bool get isExclusive => trackSet == EditionTrackSet.exclusive;

  /// The ordinal fact's key: the same however often history is replayed,
  /// and owned by the ordinal, so a recount that gives it to another song
  /// never tells it twice.
  String get deduplicationKey => switch (trackSet) {
    EditionTrackSet.edition =>
      'alltime|editions|trackMilestone|$editionId|$threshold|$ordinal',
    EditionTrackSet.exclusive =>
      'alltime|editions|exclusiveTrackMilestone|$editionId|$threshold|'
          '$ordinal',
  };

  /// The completion fact's key, one per edition, track set and threshold;
  /// null when this is not the set's last track.
  String? get completionKey => !completes
      ? null
      : switch (trackSet) {
          EditionTrackSet.edition =>
            'alltime|editions|editionComplete|$editionId|$threshold',
          EditionTrackSet.exclusive =>
            'alltime|editions|exclusiveComplete|$editionId|$threshold',
        };
}

/// Album-edition track milestones (App Update 1.5 Expression, acceptance
/// item 30; open-ended thresholds from EXPR-1.5-ACCEPTANCE-CLOSURE item
/// 12): for each edition separately, its first, second, … and final track
/// to reach a stream threshold, the final one completing the edition.
///
/// - Thresholds are the open-ended song cadence: 25, 50, 100, 150, 200,
///   250, then every 50 without an upper limit
///   ([StreamMilestoneCadence.isOpenEndedSongMilestone]); every one is
///   counted, none is capped or folded into another.
/// - Each edition is counted on its own: a song on the Standard and the
///   Deluxe counts once for each, never twice within one, and its streams
///   are the song's one lifetime total whichever edition they were played
///   from; the Deluxe completing never re-tells the Standard's completion.
/// - A non-Standard edition (a Deluxe, …) of a release that also has a
///   Standard edition also counts the tracks only it has, on their own
///   ([EditionTrackSet.exclusive]), with their own ordinals and completion.
/// - Ordinals count the whole history, so the first track told after the
///   start may be an edition's third; nothing before [fromUtc] is returned.
/// - A milestone happens at the real play that reached it
///   ([StreamThresholdReaches]): corrections never create, move or repeat
///   one.
/// - The final track's milestone is also the completion
///   ([EditionMilestone.completes]); the story desk tells it once, as the
///   completion.
abstract final class EditionMilestoneDetector {
  /// Whether [total] is an edition milestone: each one a song milestone of
  /// the open-ended cadence too, so an edition story always matches the
  /// song's own count.
  static bool isThreshold(int total) =>
      StreamMilestoneCadence.isOpenEndedSongMilestone(total);

  /// A track set needs at least this many tracks: a one-track set's first
  /// track is its completion, which tells nothing new.
  static const int minimumTracks = 2;

  /// Milestones from [fromUtc] on (every one without it), oldest first.
  /// [reaches] come from [StreamThresholdReaches.atMilestones]; with
  /// [thresholds], only those are counted.
  static List<EditionMilestone> detect({
    required Iterable<EditionTrackList> editions,
    required Map<String, Map<int, StreamThresholdReach>> reaches,
    Iterable<int>? thresholds,
    DateTime? fromUtc,
  }) {
    final from = fromUtc?.toUtc();
    final listed = thresholds?.toSet();
    final all = editions.toList(growable: false);
    final standardSongs = <String, Set<String>>{};
    for (final edition in all) {
      final release = edition.releaseId;
      if (release == null || edition.type != AlbumEditionType.standard) {
        continue;
      }
      standardSongs.putIfAbsent(release, () => {}).addAll(edition.songIds);
    }

    final milestones = <EditionMilestone>[];
    void count(
      EditionTrackList edition,
      Set<String> songIds,
      EditionTrackSet trackSet,
    ) {
      final trackCount = songIds.length;
      if (trackCount < minimumTracks) return;
      final counted = <int>{
        for (final songId in songIds)
          for (final threshold in reaches[songId]?.keys ?? const <int>[])
            if (listed?.contains(threshold) ?? isThreshold(threshold))
              threshold,
      };
      for (final threshold in counted) {
        final reached = [
          for (final songId in songIds) ?reaches[songId]?[threshold],
        ]..sort(_byReach);
        for (var index = 0; index < reached.length; index++) {
          final reach = reached[index];
          if (from != null && reach.reachedAt.isBefore(from)) continue;
          milestones.add(
            EditionMilestone(
              editionId: edition.editionId,
              threshold: threshold,
              trackSet: trackSet,
              ordinal: index + 1,
              trackCount: trackCount,
              songId: reach.songId,
              playId: reach.playId,
              occurredAt: reach.reachedAt,
            ),
          );
        }
      }
    }

    for (final edition in all) {
      count(edition, edition.songIds, EditionTrackSet.edition);
      final type = edition.type;
      final standard = standardSongs[edition.releaseId];
      if (type == null || type == AlbumEditionType.standard) continue;
      if (standard == null) continue;
      final exclusive = edition.songIds.difference(standard);
      // Sharing no track with the Standard, the exclusive tracks are the
      // whole edition: counting them again would only repeat it.
      if (exclusive.length == edition.songIds.length) continue;
      count(edition, exclusive, EditionTrackSet.exclusive);
    }

    milestones.sort((a, b) {
      final byTime = a.occurredAt.compareTo(b.occurredAt);
      return byTime != 0
          ? byTime
          : a.deduplicationKey.compareTo(b.deduplicationKey);
    });
    return milestones;
  }

  static int _byReach(StreamThresholdReach a, StreamThresholdReach b) {
    final byTime = a.reachedAt.compareTo(b.reachedAt);
    return byTime != 0 ? byTime : a.songId.compareTo(b.songId);
  }
}
