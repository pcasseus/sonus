import '../services/stream_milestone_cadence.dart';
import 'stream_threshold_reaches.dart';

/// A song that holds its artist's fastest-to-threshold record: the first
/// song by the artist to reach the threshold, which sets the benchmark, or
/// a later song that reached it faster than every earlier one (App Update
/// 1.5 Expression, acceptance item 31; owner decision 2026-12-09).
class ArtistFastestRecord {
  const ArtistFastestRecord({
    required this.artistId,
    required this.threshold,
    required this.songId,
    required this.playId,
    required this.occurredAt,
    required this.elapsed,
    this.previousSongId,
    this.previousElapsed,
  }) : assert((previousSongId == null) == (previousElapsed == null));

  final String artistId;
  final int threshold;
  final String songId;

  /// The qualified play that reached [threshold], and that play's instant.
  final String playId;
  final DateTime occurredAt;

  /// From the song's first qualified play to [occurredAt].
  final Duration elapsed;

  /// The record it beat: the artist's fastest song to [threshold] until
  /// now, and its time. Both null when this song sets the benchmark.
  final String? previousSongId;
  final Duration? previousElapsed;

  /// The artist's first song to reach [threshold]: nothing was beaten.
  bool get setsBenchmark => previousSongId == null;

  /// The same however often history is replayed: a song holds an artist's
  /// record for a threshold at most once, whether it set the benchmark or
  /// broke it, so neither is ever told twice.
  String get deduplicationKey =>
      'alltime|artists|fastestToStreams|$artistId|$threshold|$songId';
}

/// One holder of an artist's fastest-to-threshold record, in the order
/// they held it: the first song to reach the threshold set it, every later
/// holder broke it (EXPR-1.5-ACCEPTANCE-CLOSURE item 12).
class ArtistFastestHolder {
  const ArtistFastestHolder({
    required this.artistId,
    required this.threshold,
    required this.reach,
    required this.record,
  });

  final String artistId;
  final int threshold;

  /// The play that reached [threshold], and the song's time to it.
  final StreamThresholdReach reach;

  /// The record this holder holds: a benchmark for the first holder.
  final ArtistFastestRecord record;

  /// The record this holder broke; null for the first holder, which set
  /// the benchmark.
  ArtistFastestRecord? get broke => record.setsBenchmark ? null : record;

  String get songId => reach.songId;
  Duration get elapsed => reach.elapsed;
}

/// Artist fastest-to-threshold records (App Update 1.5 Expression,
/// acceptance item 31; open-ended thresholds from
/// EXPR-1.5-ACCEPTANCE-CLOSURE item 12; owner decision 2026-12-09).
///
/// Per artist and threshold, the record is the shortest time any of the
/// artist's eligible songs took from its first qualified play to the play
/// that reached the threshold:
///
/// - Thresholds are the open-ended song cadence: 25, 50, 100, 150, 200,
///   250, then every 50 without an upper limit
///   ([StreamMilestoneCadence.isOpenEndedSongMilestone]); each threshold
///   keeps its own record, none is capped or folded into another.
/// - The artist's first song to reach a threshold sets the benchmark, and
///   that is a record of its own (owner decision 2026-12-09): it does not
///   wait for another song to break it.
/// - A later song breaks the record only in a strictly shorter time; a tie
///   never beats it.
/// - A later, faster song replaces the holder; earlier holders and the
///   records they broke stay as they were ([holders]), so a story already
///   told is never taken back or re-told.
/// - Records are counted over the whole history, so a song beats every
///   earlier song, told or not, and an artist whose benchmark was set
///   before [fromUtc] gets no new benchmark; nothing before [fromUtc] is
///   returned.
/// - Times run between real plays ([StreamThresholdReaches]): a correction
///   never creates, moves or repeats a record.
abstract final class ArtistFastestRecordDetector {
  /// Whether [total] is a record threshold; each one a song milestone of
  /// the open-ended cadence too.
  static bool isThreshold(int total) =>
      StreamMilestoneCadence.isOpenEndedSongMilestone(total);

  /// Records set or broken from [fromUtc] on (every one without it),
  /// oldest first. [reaches] come from [StreamThresholdReaches.atMilestones];
  /// with [thresholds], only those are counted. [artistOf] is the artist a
  /// song's plays count for (listening attribution); a song without one
  /// (or not eligible, such as a blocked song) counts for no artist.
  static List<ArtistFastestRecord> detect({
    required Map<String, Map<int, StreamThresholdReach>> reaches,
    required String? Function(String songId) artistOf,
    Iterable<int>? thresholds,
    DateTime? fromUtc,
  }) {
    final from = fromUtc?.toUtc();
    final records = [
      for (final holder in holders(
        reaches: reaches,
        artistOf: artistOf,
        thresholds: thresholds,
      ))
        if (from == null || !holder.record.occurredAt.isBefore(from))
          holder.record,
    ];
    records.sort((a, b) {
      final byTime = a.occurredAt.compareTo(b.occurredAt);
      return byTime != 0
          ? byTime
          : a.deduplicationKey.compareTo(b.deduplicationKey);
    });
    return records;
  }

  /// Every holder of every artist's record at every threshold, over the
  /// whole history: per artist and threshold, the song that set it, then
  /// each song that broke it, in order.
  static List<ArtistFastestHolder> holders({
    required Map<String, Map<int, StreamThresholdReach>> reaches,
    required String? Function(String songId) artistOf,
    Iterable<int>? thresholds,
  }) {
    final listed = thresholds?.toSet();
    final counted = <int>{
      for (final songReaches in reaches.values)
        for (final threshold in songReaches.keys)
          if (listed?.contains(threshold) ?? isThreshold(threshold)) threshold,
    }.toList()..sort();
    final all = <ArtistFastestHolder>[];
    for (final threshold in counted) {
      final reached = [
        for (final songReaches in reaches.values) ?songReaches[threshold],
      ]..sort(_byReach);
      final current = <String, StreamThresholdReach>{};
      for (final reach in reached) {
        final artistId = artistOf(reach.songId);
        if (artistId == null) continue;
        final holder = current[artistId];
        if (holder != null && reach.elapsed >= holder.elapsed) continue;
        current[artistId] = reach;
        all.add(
          ArtistFastestHolder(
            artistId: artistId,
            threshold: threshold,
            reach: reach,
            record: ArtistFastestRecord(
              artistId: artistId,
              threshold: threshold,
              songId: reach.songId,
              playId: reach.playId,
              occurredAt: reach.reachedAt,
              elapsed: reach.elapsed,
              previousSongId: holder?.songId,
              previousElapsed: holder?.elapsed,
            ),
          ),
        );
      }
    }
    return all;
  }

  static int _byReach(StreamThresholdReach a, StreamThresholdReach b) {
    final byTime = a.reachedAt.compareTo(b.reachedAt);
    return byTime != 0 ? byTime : a.songId.compareTo(b.songId);
  }
}
