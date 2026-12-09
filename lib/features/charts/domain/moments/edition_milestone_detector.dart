import 'stream_threshold_reaches.dart';

/// One edition of a release (Standard, Deluxe, …) and the songs its track
/// list holds, each once (App Update 1.5 Expression, acceptance item 30).
class EditionTrackList {
  EditionTrackList({required this.editionId, required Iterable<String> songIds})
    : songIds = Set.unmodifiable(songIds);

  final String editionId;

  /// A song on the track list twice still counts once.
  final Set<String> songIds;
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
  });

  final String editionId;
  final int threshold;

  /// 1 for the edition's first track to reach [threshold].
  final int ordinal;
  final int trackCount;
  final String songId;

  /// The qualified play that reached it, and that play's instant.
  final String playId;
  final DateTime occurredAt;

  /// Every track of the edition has now reached [threshold].
  bool get completes => ordinal == trackCount;

  /// The ordinal fact's key: the same however often history is replayed,
  /// and owned by the ordinal, so a recount that gives it to another song
  /// never tells it twice.
  String get deduplicationKey =>
      'alltime|editions|trackMilestone|$editionId|$threshold|$ordinal';

  /// The completion fact's key, one per edition and threshold; null when
  /// this is not the edition's last track.
  String? get completionKey => completes
      ? 'alltime|editions|editionComplete|$editionId|$threshold'
      : null;
}

/// Album-edition track milestones (App Update 1.5 Expression, acceptance
/// item 30): for each edition separately, its first, second, … and final
/// track to reach a stream threshold, the final one completing the edition.
///
/// - Each edition is counted on its own: a song on the Standard and the
///   Deluxe counts once for each, never twice within one; the Deluxe
///   completing never re-tells the Standard's completion.
/// - Ordinals count the whole history, so the first track told after the
///   start may be an edition's third; nothing before [fromUtc] is returned.
/// - A milestone happens at the real play that reached it
///   ([StreamThresholdReaches]): corrections never create, move or repeat
///   one.
/// - The final track's milestone is also the completion
///   ([EditionMilestone.completes]); the story desk tells it once, as the
///   completion.
abstract final class EditionMilestoneDetector {
  /// Thresholds counted for edition milestones: sized for a personal
  /// library, and each one a song milestone too (both cadences).
  static const List<int> thresholds = [25, 50, 100];

  /// An edition needs at least this many tracks: a one-track edition's
  /// first track is its completion, which tells nothing new.
  static const int minimumTracks = 2;

  /// Milestones from [fromUtc] on (every one without it), oldest first.
  static List<EditionMilestone> detect({
    required Iterable<EditionTrackList> editions,
    required Map<String, Map<int, StreamThresholdReach>> reaches,
    Iterable<int> thresholds = EditionMilestoneDetector.thresholds,
    DateTime? fromUtc,
  }) {
    final from = fromUtc?.toUtc();
    final milestones = <EditionMilestone>[];
    for (final edition in editions) {
      final trackCount = edition.songIds.length;
      if (trackCount < minimumTracks) continue;
      for (final threshold in thresholds.toSet()) {
        final reached = [
          for (final songId in edition.songIds) ?reaches[songId]?[threshold],
        ]..sort(_byReach);
        for (var index = 0; index < reached.length; index++) {
          final reach = reached[index];
          if (from != null && reach.reachedAt.isBefore(from)) continue;
          milestones.add(
            EditionMilestone(
              editionId: edition.editionId,
              threshold: threshold,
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
