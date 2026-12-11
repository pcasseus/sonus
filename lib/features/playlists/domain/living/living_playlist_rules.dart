import 'dart:convert';

/// Sonus App Update 1.6: what a Living Playlist's songs are chosen by.
///
/// Rules are plain data (stored as versioned JSON), worked out against
/// listening facts every time; membership itself is never stored.
enum LivingField {
  /// Counted qualified plays, adjustments applied.
  lifetimeStreams,

  /// Counted qualified plays in the last [LivingCondition.periodDays].
  periodStreams,

  /// Best position ever on the finalized weekly chart (lower is better).
  peakPosition,

  /// Position on the latest finalized week (lower is better).
  currentPosition,

  /// Weeks in the official positions of the finalized weekly chart.
  weeksCharted,

  /// Weeks at No. 1 on the finalized weekly chart.
  numberOneWeeks,

  /// Days since the latest qualified play.
  daysSinceLastPlay,

  /// Days since the first qualified play.
  daysSinceDiscovery,

  /// The song's artist's place among the listener's artists by lifetime
  /// streams (1 = most).
  artistLifetimeRank,

  /// How many of the artist's songs have charted.
  artistChartingSongs,

  /// Days away before the song came back in the last three weeks.
  comebackGapDays,
}

enum LivingComparator { atLeast, atMost }

enum LivingSort {
  lifetimeStreams,
  fewestStreams,
  periodStreams,
  peakPosition,
  currentPosition,
  recentlyPlayed,
  leastRecentlyPlayed,
  newestDiscovery,
  title,
}

/// The periods a period count can use, in days.
const List<int> livingPeriodDays = [7, 14, 30, 90, 365];

class LivingCondition {
  const LivingCondition({
    required this.field,
    required this.comparator,
    required this.value,
    this.periodDays = 30,
  });

  final LivingField field;
  final LivingComparator comparator;
  final int value;

  /// Only for [LivingField.periodStreams]; one of [livingPeriodDays].
  final int periodDays;

  LivingCondition copyWith({
    LivingField? field,
    LivingComparator? comparator,
    int? value,
    int? periodDays,
  }) => LivingCondition(
    field: field ?? this.field,
    comparator: comparator ?? this.comparator,
    value: value ?? this.value,
    periodDays: periodDays ?? this.periodDays,
  );

  Map<String, Object?> toJson() => {
    'field': field.name,
    'comparator': comparator.name,
    'value': value,
    if (field == LivingField.periodStreams) 'periodDays': periodDays,
  };

  static LivingCondition? fromJson(Object? json) {
    if (json is! Map) return null;
    final field = _byName(LivingField.values, json['field']);
    final comparator = _byName(LivingComparator.values, json['comparator']);
    final value = json['value'];
    if (field == null || comparator == null || value is! num) return null;
    final period = json['periodDays'];
    return LivingCondition(
      field: field,
      comparator: comparator,
      value: value.toInt().clamp(0, 1000000),
      periodDays: period is num && livingPeriodDays.contains(period.toInt())
          ? period.toInt()
          : 30,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LivingCondition &&
      other.field == field &&
      other.comparator == comparator &&
      other.value == value &&
      other.periodDays == periodDays;

  @override
  int get hashCode => Object.hash(field, comparator, value, periodDays);
}

class LivingPlaylistRules {
  const LivingPlaylistRules({
    this.conditions = const [],
    this.artistIds = const {},
    this.albumIds = const {},
    this.sort = LivingSort.lifetimeStreams,
    this.sortPeriodDays = 30,
    this.limit = defaultLimit,
  });

  static const int jsonVersion = 1;
  static const int defaultLimit = 50;
  static const int maxLimit = 500;

  final List<LivingCondition> conditions;

  /// When not empty, only songs whose artist (as listening counts it, or
  /// as credited on the song) is one of these.
  final Set<String> artistIds;

  /// When not empty, only songs from these albums.
  final Set<String> albumIds;
  final LivingSort sort;

  /// For [LivingSort.periodStreams].
  final int sortPeriodDays;
  final int limit;

  LivingPlaylistRules copyWith({
    List<LivingCondition>? conditions,
    Set<String>? artistIds,
    Set<String>? albumIds,
    LivingSort? sort,
    int? sortPeriodDays,
    int? limit,
  }) => LivingPlaylistRules(
    conditions: conditions ?? this.conditions,
    artistIds: artistIds ?? this.artistIds,
    albumIds: albumIds ?? this.albumIds,
    sort: sort ?? this.sort,
    sortPeriodDays: sortPeriodDays ?? this.sortPeriodDays,
    limit: limit ?? this.limit,
  );

  Map<String, Object?> toJson() => {
    'version': jsonVersion,
    'conditions': [for (final c in conditions) c.toJson()],
    'artistIds': (artistIds.toList()..sort()),
    'albumIds': (albumIds.toList()..sort()),
    'sort': sort.name,
    if (sort == LivingSort.periodStreams) 'sortPeriodDays': sortPeriodDays,
    'limit': limit,
  };

  String encode() => jsonEncode(toJson());

  /// Reads stored rules. Unknown conditions (from a newer version) are left
  /// out rather than failing the whole playlist.
  static LivingPlaylistRules decode(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return const LivingPlaylistRules();
    }
    if (json is! Map) return const LivingPlaylistRules();
    final conditions = json['conditions'];
    final period = json['sortPeriodDays'];
    final limit = json['limit'];
    return LivingPlaylistRules(
      conditions: [
        if (conditions is List)
          for (final c in conditions) ?LivingCondition.fromJson(c),
      ],
      artistIds: _strings(json['artistIds']),
      albumIds: _strings(json['albumIds']),
      sort:
          _byName(LivingSort.values, json['sort']) ??
          LivingSort.lifetimeStreams,
      sortPeriodDays: period is num && livingPeriodDays.contains(period.toInt())
          ? period.toInt()
          : 30,
      limit: limit is num ? limit.toInt().clamp(1, maxLimit) : defaultLimit,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LivingPlaylistRules && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;

  static Set<String> _strings(Object? value) => {
    if (value is List)
      for (final v in value)
        if (v is String && v.trim().isNotEmpty) v,
  };
}

T? _byName<T extends Enum>(List<T> values, Object? name) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}
