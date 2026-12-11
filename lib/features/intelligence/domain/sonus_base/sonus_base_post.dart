import 'dart:convert';

/// Sonus App Update 1.6: Sonus Base, the Moments account for statistics,
/// records, chart battles and forecasts (`@sonusbase`).
///
/// Sonus Daily reports the official news and PulsePop reacts to it; Sonus
/// Base does the maths. Every number it states comes from finalized charts,
/// published forecasts or counted listening, and every prediction is
/// labelled as one.
enum SonusBaseKind {
  chartBattle('Chart Battle'),
  numberOneRace('No. 1 Race'),
  artistRivalry('Artist Rivalry'),
  recordWatch('Record Watch'),
  recordUnderThreat('Record Under Threat'),
  historyMade('History Made'),
  recordTied('Record Tied'),
  recordExtended('Record Extended'),
  careerComparison('Career Comparison'),
  chartTakeover('Chart Takeover'),
  comebackWatch('Comeback Watch'),
  forecastWatch('Forecast Watch'),
  byTheNumbers('By the Numbers'),
  // Listening Intelligence: what Sonus noticed in your listening.
  listeningSurge('Listening Surge'),
  rediscovery('Rediscovery'),
  newFavorite('New Favorite'),
  changingOfTheGuard('Changing of the Guard'),
  onRepeat('On Repeat');

  const SonusBaseKind(this.label);

  final String label;

  /// Stored name; never renamed.
  String get storageName => name;

  static SonusBaseKind? fromStorage(Object? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }

  /// Predictions, never confirmations.
  bool get alwaysSpeculative => switch (this) {
    SonusBaseKind.chartBattle ||
    SonusBaseKind.numberOneRace ||
    SonusBaseKind.forecastWatch => true,
    _ => false,
  };

  /// Stories from finalized chart history (records and weekly analysis).
  bool get isHistorical => switch (this) {
    SonusBaseKind.historyMade ||
    SonusBaseKind.recordTied ||
    SonusBaseKind.recordExtended ||
    SonusBaseKind.recordWatch ||
    SonusBaseKind.recordUnderThreat ||
    SonusBaseKind.careerComparison ||
    SonusBaseKind.chartTakeover ||
    SonusBaseKind.artistRivalry ||
    SonusBaseKind.comebackWatch ||
    SonusBaseKind.byTheNumbers => true,
    _ => false,
  };

  bool get isListeningIntelligence => switch (this) {
    SonusBaseKind.listeningSurge ||
    SonusBaseKind.rediscovery ||
    SonusBaseKind.newFavorite ||
    SonusBaseKind.changingOfTheGuard ||
    SonusBaseKind.onRepeat => true,
    _ => false,
  };
}

enum SonusBaseSubjectKind { song, album, artist, chart }

/// Who or what a story is about, as it was named when published.
class SonusBaseSubject {
  const SonusBaseSubject({
    required this.kind,
    required this.id,
    required this.name,
    this.artistName,
    this.artistId,
  });

  final SonusBaseSubjectKind kind;
  final String id;
  final String name;
  final String? artistName;
  final String? artistId;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'id': id,
    'name': name,
    'artistName': ?artistName,
    'artistId': ?artistId,
  };

  static SonusBaseSubject? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = SonusBaseSubjectKind.values
        .where((k) => k.name == json['kind'])
        .firstOrNull;
    final id = json['id'];
    final name = json['name'];
    if (kind == null || id is! String || name is! String) return null;
    return SonusBaseSubject(
      kind: kind,
      id: id,
      name: name,
      artistName: json['artistName'] as String?,
      artistId: json['artistId'] as String?,
    );
  }
}

/// One supporting number, shown as "label: value" on the story page.
class SonusBaseFact {
  const SonusBaseFact(this.label, this.value);

  final String label;
  final String value;

  Map<String, Object?> toJson() => {'label': label, 'value': value};
}

/// A published Sonus Base Moment. Immutable once stored: its words and
/// numbers are the ones it was published with.
class SonusBasePost {
  const SonusBasePost({
    required this.id,
    required this.kind,
    required this.occurredAt,
    required this.headline,
    required this.subjects,
    this.body,
    this.chart,
    this.speculative = false,
    this.facts = const [],
    this.rank,
  });

  static const String publisher = 'sonusBase';

  /// The deduplication key: the same event always gets the same id.
  final String id;
  final SonusBaseKind kind;
  final DateTime occurredAt;
  final String headline;
  final String? body;

  /// `songs`, `albums`, or null for listening stories.
  final String? chart;
  final bool speculative;

  /// The main subject first; a rival or previous holder second.
  final List<SonusBaseSubject> subjects;
  final List<SonusBaseFact> facts;

  /// A chart position the story is about, if any.
  final int? rank;

  /// The card's small line naming the source.
  String get kicker => speculative
      ? 'SONUS 100 FORECAST'
      : kind.isListeningIntelligence
      ? 'YOUR LISTENING'
      : chart == 'albums'
      ? 'SONUS ALBUM CHART'
      : 'SONUS 100';

  String get status => speculative ? 'PROJECTION' : kind.label.toUpperCase();

  Map<String, Object?> toRow(DateTime createdAt) => {
    'post_id': id,
    'publisher': publisher,
    'kind': kind.storageName,
    'chart_type': chart,
    'occurred_at_utc': occurredAt.toUtc().toIso8601String(),
    'speculative': speculative ? 1 : 0,
    'headline': headline,
    'body': body,
    'kicker': kicker,
    'status': status,
    'subject_json': jsonEncode([for (final s in subjects) s.toJson()]),
    'facts_json': jsonEncode({
      'rank': ?rank,
      'facts': [for (final f in facts) f.toJson()],
    }),
    'created_at_utc': createdAt.toUtc().toIso8601String(),
  };

  /// Reads a stored post; null for one from a newer version this build
  /// does not know (it stays stored and is shown by the build that does).
  static SonusBasePost? fromRow(Map<String, Object?> row) {
    final kind = SonusBaseKind.fromStorage(row['kind']);
    if (kind == null) return null;
    final Object? subjects;
    final Object? facts;
    try {
      subjects = jsonDecode(row['subject_json']! as String);
      facts = jsonDecode(row['facts_json']! as String);
    } on FormatException {
      return null;
    }
    final factMap = facts is Map ? facts : const {};
    final factList = factMap['facts'];
    final rank = factMap['rank'];
    return SonusBasePost(
      id: row['post_id']! as String,
      kind: kind,
      occurredAt: DateTime.parse(row['occurred_at_utc']! as String).toUtc(),
      headline: row['headline']! as String,
      body: row['body'] as String?,
      chart: row['chart_type'] as String?,
      speculative: row['speculative'] == 1,
      subjects: [
        if (subjects is List)
          for (final s in subjects) ?SonusBaseSubject.fromJson(s),
      ],
      facts: [
        if (factList is List)
          for (final f in factList)
            if (f is Map && f['label'] is String && f['value'] is String)
              SonusBaseFact(f['label'] as String, f['value'] as String),
      ],
      rank: rank is num ? rank.toInt() : null,
    );
  }
}
