import '../../domain/living/living_playlist_rules.dart';

/// The words for Living Playlist rules (App Update 1.6).
abstract final class LivingRulesCopy {
  static String field(LivingField f) => switch (f) {
    LivingField.lifetimeStreams => 'Lifetime streams',
    LivingField.periodStreams => 'Streams in a period',
    LivingField.peakPosition => 'Peak Sonus 100 position',
    LivingField.currentPosition => 'Current Sonus 100 position',
    LivingField.weeksCharted => 'Weeks on the Sonus 100',
    LivingField.numberOneWeeks => 'Weeks at No. 1',
    LivingField.daysSinceLastPlay => 'Days since last played',
    LivingField.daysSinceDiscovery => 'Days since first played',
    LivingField.artistLifetimeRank => "Artist's rank by lifetime streams",
    LivingField.artistChartingSongs => "Artist's charting songs",
    LivingField.comebackGapDays => 'Days away before a recent return',
  };

  /// Whether a smaller value is "better" (a position or rank).
  static bool isPosition(LivingField f) =>
      f == LivingField.peakPosition ||
      f == LivingField.currentPosition ||
      f == LivingField.artistLifetimeRank;

  static String sort(LivingSort s) => switch (s) {
    LivingSort.lifetimeStreams => 'Most streamed',
    LivingSort.fewestStreams => 'Least streamed',
    LivingSort.periodStreams => 'Most streamed in a period',
    LivingSort.peakPosition => 'Highest peak',
    LivingSort.currentPosition => 'Current position',
    LivingSort.recentlyPlayed => 'Recently played',
    LivingSort.leastRecentlyPlayed => 'Longest unplayed',
    LivingSort.newestDiscovery => 'Newest discoveries',
    LivingSort.title => 'Title',
  };

  /// One rule as a sentence, for example "Peak Sonus 100 position: No. 10
  /// or higher".
  static String describe(LivingCondition c) {
    final period = c.field == LivingField.periodStreams
        ? ' (last ${c.periodDays} days)'
        : '';
    if (isPosition(c.field)) {
      final side = c.comparator == LivingComparator.atMost
          ? 'or higher'
          : 'or lower';
      return '${field(c.field)}: No. ${c.value} $side';
    }
    final word = c.comparator == LivingComparator.atLeast
        ? 'at least'
        : 'at most';
    return '${field(c.field)}$period: $word ${c.value}';
  }

  static String summary(LivingPlaylistRules rules) {
    final parts = [
      for (final c in rules.conditions) describe(c),
      if (rules.artistIds.isNotEmpty)
        'From ${rules.artistIds.length} chosen '
            '${rules.artistIds.length == 1 ? 'artist' : 'artists'}',
      if (rules.albumIds.isNotEmpty)
        'From ${rules.albumIds.length} chosen '
            '${rules.albumIds.length == 1 ? 'album' : 'albums'}',
    ];
    final scope = parts.isEmpty ? 'Every available song' : parts.join(' · ');
    return '$scope. Sorted by ${sort(rules.sort).toLowerCase()}, up to '
        '${rules.limit} songs.';
  }
}
