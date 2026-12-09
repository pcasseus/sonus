import 'stream_threshold_reaches.dart';

/// A song that reached a stream threshold faster than any earlier song by
/// its artist (App Update 1.5 Expression, acceptance item 31).
class ArtistFastestRecord {
  const ArtistFastestRecord({
    required this.artistId,
    required this.threshold,
    required this.songId,
    required this.playId,
    required this.occurredAt,
    required this.elapsed,
    required this.previousSongId,
    required this.previousElapsed,
  });

  final String artistId;
  final int threshold;
  final String songId;

  /// The qualified play that reached [threshold], and that play's instant.
  final String playId;
  final DateTime occurredAt;

  /// From the song's first qualified play to [occurredAt].
  final Duration elapsed;

  /// The record it beat: the artist's fastest song to [threshold] until
  /// now, and its time.
  final String previousSongId;
  final Duration previousElapsed;

  /// The same however often history is replayed: a song beats an artist's
  /// record for a threshold at most once.
  String get deduplicationKey =>
      'alltime|artists|fastestToStreams|$artistId|$threshold|$songId';
}

/// Artist fastest-to-threshold records (App Update 1.5 Expression,
/// acceptance item 31).
///
/// Per artist and threshold, the record is the shortest time any of the
/// artist's songs took from its first qualified play to the play that
/// reached the threshold. A song breaks it when it reaches the threshold
/// in a strictly shorter time than every earlier song by the artist did:
///
/// - The artist's first song to reach a threshold only sets the record:
///   with nothing to beat, it is not a record story (it is already told as
///   the song's own stream milestone).
/// - A tie never beats the record.
/// - Records are counted over the whole history, so a song beats every
///   earlier song, told or not; nothing before [fromUtc] is returned.
/// - Times run between real plays ([StreamThresholdReaches]): a correction
///   never creates, moves or repeats a record.
abstract final class ArtistFastestRecordDetector {
  /// Thresholds counted for records; each one a song milestone too.
  static const List<int> thresholds = [25, 50, 100];

  /// Records broken from [fromUtc] on (every one without it), oldest
  /// first. [artistOf] is the artist a song's plays count for (listening
  /// attribution); a song without one counts for no artist.
  static List<ArtistFastestRecord> detect({
    required Map<String, Map<int, StreamThresholdReach>> reaches,
    required String? Function(String songId) artistOf,
    Iterable<int> thresholds = ArtistFastestRecordDetector.thresholds,
    DateTime? fromUtc,
  }) {
    final from = fromUtc?.toUtc();
    final records = <ArtistFastestRecord>[];
    for (final threshold in thresholds.toSet()) {
      final reached = [
        for (final songReaches in reaches.values) ?songReaches[threshold],
      ]..sort(_byReach);
      final holders = <String, StreamThresholdReach>{};
      for (final reach in reached) {
        final artistId = artistOf(reach.songId);
        if (artistId == null) continue;
        final holder = holders[artistId];
        if (holder == null) {
          holders[artistId] = reach;
          continue;
        }
        if (reach.elapsed >= holder.elapsed) continue;
        holders[artistId] = reach;
        if (from != null && reach.reachedAt.isBefore(from)) continue;
        records.add(
          ArtistFastestRecord(
            artistId: artistId,
            threshold: threshold,
            songId: reach.songId,
            playId: reach.playId,
            occurredAt: reach.reachedAt,
            elapsed: reach.elapsed,
            previousSongId: holder.songId,
            previousElapsed: holder.elapsed,
          ),
        );
      }
    }
    records.sort((a, b) {
      final byTime = a.occurredAt.compareTo(b.occurredAt);
      return byTime != 0
          ? byTime
          : a.deduplicationKey.compareTo(b.deduplicationKey);
    });
    return records;
  }

  static int _byReach(StreamThresholdReach a, StreamThresholdReach b) {
    final byTime = a.reachedAt.compareTo(b.reachedAt);
    return byTime != 0 ? byTime : a.songId.compareTo(b.songId);
  }
}
