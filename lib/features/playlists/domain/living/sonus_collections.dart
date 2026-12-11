import 'living_playlist_rules.dart';

/// Sonus App Update 1.6: the Made by Sonus collections. Each is a fixed,
/// documented rule over real listening and finalized weekly charts, worked
/// out by the same evaluator as the listener's own Living Playlists, so
/// "Make it your own" copies the rule into an editable Living Playlist.
///
/// Thresholds follow established Sonus semantics: Heavy Rotation's
/// "at least two streams" monthly rule, the chart's official 100 positions
/// and Top 40 as a hit, Moments' 60-day comeback gap.
enum SonusCollection {
  formerNumberOnes(
    key: 'sonus:former_number_ones',
    title: 'Former Number Ones',
    description: 'Every song that reached No. 1 and has since come down.',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.peakPosition,
          comparator: LivingComparator.atMost,
          value: 1,
        ),
        LivingCondition(
          field: LivingField.currentPosition,
          comparator: LivingComparator.atLeast,
          value: 2,
        ),
      ],
      sort: LivingSort.lifetimeStreams,
      limit: 100,
    ),
  ),
  forgottenFavorites(
    key: 'sonus:forgotten_favorites',
    title: 'Forgotten Favorites',
    description:
        'Songs with at least 20 lifetime streams you have not played in 60 '
        'days.',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.lifetimeStreams,
          comparator: LivingComparator.atLeast,
          value: 20,
        ),
        LivingCondition(
          field: LivingField.daysSinceLastPlay,
          comparator: LivingComparator.atLeast,
          value: 60,
        ),
      ],
      sort: LivingSort.lifetimeStreams,
    ),
  ),
  risingStars(
    key: 'sonus:rising_stars',
    title: 'Rising Stars',
    description:
        'Songs first played in the last 60 days with at least 5 streams in '
        'the last 30.',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.daysSinceDiscovery,
          comparator: LivingComparator.atMost,
          value: 60,
        ),
        LivingCondition(
          field: LivingField.periodStreams,
          comparator: LivingComparator.atLeast,
          value: 5,
          periodDays: 30,
        ),
      ],
      sort: LivingSort.periodStreams,
      sortPeriodDays: 30,
    ),
  ),
  heavyRotation(
    key: 'sonus:heavy_rotation',
    title: 'Heavy Rotation',
    description: 'Your most played songs of the last 30 days (2 or more).',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.periodStreams,
          comparator: LivingComparator.atLeast,
          value: 2,
          periodDays: 30,
        ),
      ],
      sort: LivingSort.periodStreams,
      sortPeriodDays: 30,
    ),
  ),
  recentDiscoveries(
    key: 'sonus:recent_discoveries',
    title: 'Recent Discoveries',
    description: 'Songs you first played in the last 30 days, newest first.',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.daysSinceDiscovery,
          comparator: LivingComparator.atMost,
          value: 30,
        ),
      ],
      sort: LivingSort.newestDiscovery,
    ),
  ),
  oneHitWonders(
    key: 'sonus:one_hit_wonders',
    title: 'One-Hit Wonders',
    description:
        "Top 40 hits by artists who have charted with only that one song.",
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.peakPosition,
          comparator: LivingComparator.atMost,
          value: 40,
        ),
        LivingCondition(
          field: LivingField.artistChartingSongs,
          comparator: LivingComparator.atMost,
          value: 1,
        ),
      ],
      sort: LivingSort.peakPosition,
      limit: 100,
    ),
  ),
  deepCuts(
    key: 'sonus:deep_cuts',
    title: 'Deep Cuts',
    description:
        'Songs by your 15 most played artists that never charted and have 5 '
        'streams or fewer.',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.artistLifetimeRank,
          comparator: LivingComparator.atMost,
          value: 15,
        ),
        LivingCondition(
          field: LivingField.weeksCharted,
          comparator: LivingComparator.atMost,
          value: 0,
        ),
        LivingCondition(
          field: LivingField.lifetimeStreams,
          comparator: LivingComparator.atMost,
          value: 5,
        ),
      ],
      sort: LivingSort.fewestStreams,
    ),
  ),
  comebackSeason(
    key: 'sonus:comeback_season',
    title: 'Comeback Season',
    description:
        'Songs back in the last 3 weeks after 60 days or more away, with 10 '
        'or more lifetime streams.',
    rules: LivingPlaylistRules(
      conditions: [
        LivingCondition(
          field: LivingField.comebackGapDays,
          comparator: LivingComparator.atLeast,
          value: 60,
        ),
        LivingCondition(
          field: LivingField.lifetimeStreams,
          comparator: LivingComparator.atLeast,
          value: 10,
        ),
      ],
      sort: LivingSort.periodStreams,
      sortPeriodDays: 14,
    ),
  );

  const SonusCollection({
    required this.key,
    required this.title,
    required this.description,
    required this.rules,
  });

  /// Stable: exclusions and sleeve presentations are stored under it.
  final String key;
  final String title;
  final String description;
  final LivingPlaylistRules rules;

  static SonusCollection? byKey(String key) {
    for (final c in values) {
      if (c.key == key) return c;
    }
    return null;
  }
}
