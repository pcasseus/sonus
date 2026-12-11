import '../../../intelligence/application/library_intelligence_service.dart';
import '../../../intelligence/domain/listening_facts.dart';
import '../../../library/application/models/library_track.dart';
import 'living_playlist_rules.dart';

/// A song in a Living Playlist, with why it is there.
class LivingPlaylistMember {
  const LivingPlaylistMember({required this.track, required this.reasons});

  final LibraryTrack track;

  /// One short line per rule the song meets, from real data.
  final List<String> reasons;
}

class LivingPlaylistEvaluation {
  const LivingPlaylistEvaluation({
    required this.members,
    required this.qualifyingCount,
    required this.excludedCount,
  });

  static const empty = LivingPlaylistEvaluation(
    members: [],
    qualifyingCount: 0,
    excludedCount: 0,
  );

  /// In order, at most the rules' limit.
  final List<LivingPlaylistMember> members;

  /// Songs that meet the rules before the limit (exclusions left out).
  final int qualifyingCount;

  /// Songs that meet the rules but were removed by hand.
  final int excludedCount;

  bool get isEmpty => members.isEmpty;
}

/// Works out a Living Playlist from a [LibraryIntelligenceSnapshot].
///
/// Deterministic: the same snapshot, rules and exclusions always give the
/// same songs in the same order (ties end on the song id). Blacklisted
/// songs and songs without an available file never qualify: a Living
/// Playlist only holds what can be played.
abstract final class LivingPlaylistEvaluator {
  static LivingPlaylistEvaluation evaluate({
    required LivingPlaylistRules rules,
    required LibraryIntelligenceSnapshot snapshot,
    Set<String> exclusions = const {},
  }) {
    final now = snapshot.generatedAtUtc;
    final qualifying = <LivingPlaylistMember>[];
    var excluded = 0;
    for (final track in snapshot.tracks) {
      if (track.isBlocked || !track.hasAvailableFile) continue;
      if (!_matchesFilters(rules, track, snapshot)) continue;
      final reasons = <String>[];
      var meets = true;
      for (final condition in rules.conditions) {
        final reason = _check(condition, track, snapshot, now);
        if (reason == null) {
          meets = false;
          break;
        }
        reasons.add(reason);
      }
      if (!meets) continue;
      if (exclusions.contains(track.songId)) {
        excluded++;
        continue;
      }
      if (reasons.isEmpty) {
        reasons.add(_streamsLine(snapshot.factsFor(track.songId)));
      }
      qualifying.add(LivingPlaylistMember(track: track, reasons: reasons));
    }
    qualifying.sort((a, b) => _compare(rules, a.track, b.track, snapshot));
    return LivingPlaylistEvaluation(
      members: List.unmodifiable(qualifying.take(rules.limit)),
      qualifyingCount: qualifying.length,
      excludedCount: excluded,
    );
  }

  static bool _matchesFilters(
    LivingPlaylistRules rules,
    LibraryTrack track,
    LibraryIntelligenceSnapshot snapshot,
  ) {
    if (rules.albumIds.isNotEmpty && !rules.albumIds.contains(track.albumId)) {
      return false;
    }
    if (rules.artistIds.isNotEmpty &&
        !rules.artistIds.contains(track.artistId) &&
        !rules.artistIds.contains(snapshot.artistOf(track))) {
      return false;
    }
    return true;
  }

  /// The value of [field] for [track], or null when there is none (never
  /// played, never charted, artist without streams).
  static int? valueOf(
    LivingField field,
    LibraryTrack track,
    LibraryIntelligenceSnapshot snapshot, {
    int periodDays = 30,
  }) {
    final facts = snapshot.factsFor(track.songId);
    final career = snapshot.songCareers[track.songId];
    final now = snapshot.generatedAtUtc;
    return switch (field) {
      LivingField.lifetimeStreams => facts.lifetimeStreams,
      LivingField.periodStreams => facts.streamsInLast(periodDays),
      LivingField.peakPosition => career?.peakRank,
      LivingField.currentPosition => career?.currentRank,
      LivingField.weeksCharted => career?.weeksCharted ?? 0,
      LivingField.numberOneWeeks => career?.numberOneWeeks ?? 0,
      LivingField.daysSinceLastPlay => _daysSince(facts.lastQualifiedAt, now),
      LivingField.daysSinceDiscovery => _daysSince(facts.firstQualifiedAt, now),
      LivingField.artistLifetimeRank =>
        snapshot.artistLifetimeRank[snapshot.artistOf(track)],
      LivingField.artistChartingSongs =>
        snapshot.artistChartingSongs[snapshot.artistOf(track)] ?? 0,
      LivingField.comebackGapDays => facts.comebackGapDays,
    };
  }

  /// Fields where a missing value means "beyond any number": a song that
  /// never charted is below every position; a song never played was last
  /// played longer ago than any number of days.
  static bool _missingIsBeyond(LivingField field) => switch (field) {
    LivingField.peakPosition ||
    LivingField.currentPosition ||
    LivingField.daysSinceLastPlay ||
    LivingField.artistLifetimeRank => true,
    _ => false,
  };

  static String? _check(
    LivingCondition condition,
    LibraryTrack track,
    LibraryIntelligenceSnapshot snapshot,
    DateTime now,
  ) {
    final value = valueOf(
      condition.field,
      track,
      snapshot,
      periodDays: condition.periodDays,
    );
    final bool meets;
    if (value == null) {
      meets =
          _missingIsBeyond(condition.field) &&
          condition.comparator == LivingComparator.atLeast;
    } else {
      meets = switch (condition.comparator) {
        LivingComparator.atLeast => value >= condition.value,
        LivingComparator.atMost => value <= condition.value,
      };
    }
    if (!meets) return null;
    return reasonFor(condition, value);
  }

  /// The plain-language reason a song meets [condition] with [value].
  static String reasonFor(LivingCondition condition, int? value) {
    String plural(int n, String one, [String? many]) =>
        '$n ${n == 1 ? one : (many ?? '${one}s')}';
    return switch (condition.field) {
      LivingField.lifetimeStreams => plural(value!, 'lifetime stream'),
      LivingField.periodStreams =>
        '${plural(value!, 'stream')} in the last ${condition.periodDays} days',
      LivingField.peakPosition =>
        value == null ? 'Never charted' : 'Peaked at No. $value',
      LivingField.currentPosition =>
        value == null
            ? 'Not on the latest chart'
            : 'No. $value on the latest chart',
      LivingField.weeksCharted => '${plural(value!, 'week')} on the chart',
      LivingField.numberOneWeeks => '${plural(value!, 'week')} at No. 1',
      LivingField.daysSinceLastPlay =>
        value == null ? 'Never played' : 'Last played ${_ago(value)}',
      LivingField.daysSinceDiscovery => 'First played ${_ago(value!)}',
      LivingField.artistLifetimeRank =>
        value == null
            ? 'An artist you rarely play'
            : 'By your No. $value artist',
      LivingField.artistChartingSongs =>
        value == 1
            ? "The artist's only charting song"
            : value == 0
            ? "The artist hasn't charted"
            : 'One of ${plural(value!, 'charting song')} by the artist',
      LivingField.comebackGapDays => 'Back after ${plural(value!, 'day')} away',
    };
  }

  static String _ago(int days) => switch (days) {
    0 => 'today',
    1 => 'yesterday',
    _ => '$days days ago',
  };

  static String _streamsLine(SongListeningFacts facts) =>
      facts.lifetimeStreams == 1
      ? '1 lifetime stream'
      : '${facts.lifetimeStreams} lifetime streams';

  static int? _daysSince(DateTime? at, DateTime now) =>
      at == null ? null : now.difference(at).inDays.clamp(0, 1 << 20);

  static int _compare(
    LivingPlaylistRules rules,
    LibraryTrack a,
    LibraryTrack b,
    LibraryIntelligenceSnapshot snapshot,
  ) {
    final fa = snapshot.factsFor(a.songId);
    final fb = snapshot.factsFor(b.songId);
    int higher(int x, int y) => y.compareTo(x);
    int lowerNullLast(int? x, int? y) {
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    }

    int laterNullLast(DateTime? x, DateTime? y) {
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    }

    final primary = switch (rules.sort) {
      LivingSort.lifetimeStreams => higher(
        fa.lifetimeStreams,
        fb.lifetimeStreams,
      ),
      LivingSort.fewestStreams => fa.lifetimeStreams.compareTo(
        fb.lifetimeStreams,
      ),
      LivingSort.periodStreams => higher(
        fa.streamsInLast(rules.sortPeriodDays),
        fb.streamsInLast(rules.sortPeriodDays),
      ),
      LivingSort.peakPosition => lowerNullLast(
        snapshot.songCareers[a.songId]?.peakRank,
        snapshot.songCareers[b.songId]?.peakRank,
      ),
      LivingSort.currentPosition => lowerNullLast(
        snapshot.songCareers[a.songId]?.currentRank,
        snapshot.songCareers[b.songId]?.currentRank,
      ),
      LivingSort.recentlyPlayed => laterNullLast(
        fa.lastQualifiedAt,
        fb.lastQualifiedAt,
      ),
      LivingSort.leastRecentlyPlayed => -laterNullLast(
        fa.lastQualifiedAt,
        fb.lastQualifiedAt,
      ),
      LivingSort.newestDiscovery => laterNullLast(
        fa.firstQualifiedAt,
        fb.firstQualifiedAt,
      ),
      LivingSort.title => a.displayTitle.toLowerCase().compareTo(
        b.displayTitle.toLowerCase(),
      ),
    };
    if (primary != 0) return primary;
    final byStreams = higher(fa.lifetimeStreams, fb.lifetimeStreams);
    if (byStreams != 0) return byStreams;
    return a.songId.compareTo(b.songId);
  }
}
