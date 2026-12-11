import '../../../charts/domain/forecast/chart_forecast.dart';
import '../../application/library_intelligence_service.dart';
import '../calendar_days.dart';
import '../listening_facts.dart';
import '../records/records_ledger.dart';
import 'sonus_base_post.dart';

/// What Sonus Base writes from.
class SonusBaseInputs {
  const SonusBaseInputs({
    required this.nowUtc,
    required this.storiesFromUtc,
    required this.ledger,
    required this.songWeeks,
    required this.credits,
    this.ledgerBeforeLatest,
    this.songForecast,
    this.listening,
    this.listeningWeekKey,
  });

  final DateTime nowUtc;

  /// Chart weeks starting before this are history Sonus Base never tells
  /// as news (its first run's latest finalized week, so turning it on never
  /// replays the whole chart history).
  final DateTime storiesFromUtc;
  final RecordsLedger ledger;

  /// The same ledger without the latest finalized week, to tell what that
  /// week changed between artists.
  final RecordsLedger? ledgerBeforeLatest;

  /// Finalized song chart weeks, oldest first.
  final List<FinalizedChartWeek> songWeeks;
  final LedgerCredits credits;

  /// The newest published song forecast of the current week.
  final ChartForecast? songForecast;
  final LibraryIntelligenceSnapshot? listening;

  /// Identifies the current chart week for listening stories, so each is
  /// told at most once a week.
  final String? listeningWeekKey;
}

/// Sonus Base's editorial desk (Sonus App Update 1.6).
///
/// Pure and deterministic: the same inputs always give the same posts with
/// the same ids. A post's id is its deduplication key, so a story already
/// published is never published again, however often the desk runs.
abstract final class SonusBaseDesk {
  /// At most this many record stories from one chart week.
  static const int recordStoriesPerWeek = 4;

  static List<SonusBasePost> compose(SonusBaseInputs inputs) => [
    ..._recordStories(inputs),
    ..._watchStories(inputs),
    ..._weeklyStories(inputs),
    ..._forecastStories(inputs),
    ..._listeningStories(inputs),
  ];

  // Records ----------------------------------------------------------------

  static Iterable<SonusBasePost> _recordStories(SonusBaseInputs inputs) {
    final byWeek = <DateTime, List<LedgerEvent>>{};
    for (final event in inputs.ledger.chronology) {
      if (event.weekStartUtc.isBefore(inputs.storiesFromUtc)) continue;
      if (!_newsworthy(event)) continue;
      byWeek.putIfAbsent(event.weekStartUtc, () => []).add(event);
    }
    final out = <SonusBasePost>[];
    for (final MapEntry(key: week, value: events) in byWeek.entries) {
      events.sort((a, b) {
        final byKind = _kindPriority(a.kind).compareTo(_kindPriority(b.kind));
        return byKind != 0 ? byKind : a.type.index.compareTo(b.type.index);
      });
      for (final event in events.take(recordStoriesPerWeek)) {
        out.add(_recordPost(event, inputs.ledger, _closeOf(week)));
      }
    }
    return out;
  }

  static bool _newsworthy(LedgerEvent event) => switch (event.kind) {
    LedgerEventKind.established => false,
    LedgerEventKind.broken || LedgerEventKind.tied => true,
    // Extending one's own running total is news at round numbers, or for
    // counts of hits (every new No. 1 song is).
    LedgerEventKind.extended =>
      event.type.unit != 'weeks' || event.value % 5 == 0,
  };

  static int _kindPriority(LedgerEventKind kind) => switch (kind) {
    LedgerEventKind.broken => 0,
    LedgerEventKind.tied => 1,
    LedgerEventKind.extended => 2,
    LedgerEventKind.established => 3,
  };

  static SonusBasePost _recordPost(
    LedgerEvent event,
    RecordsLedger ledger,
    DateTime closedAt,
  ) {
    final type = event.type;
    final record = ledger.records[type]!;
    final value = _valueText(type, event.value);
    final subject = _holderSubject(
      type,
      event.holderId,
      event.holderName,
      record,
    );
    final reclaimed =
        event.kind == LedgerEventKind.broken &&
        record.reigns.any(
          (r) =>
              r.holderId == event.holderId &&
              r.untilUtc != null &&
              !r.untilUtc!.isAfter(event.weekStartUtc) &&
              r.fromUtc.isBefore(event.weekStartUtc),
        );
    final (kind, headline, body) = switch (event.kind) {
      LedgerEventKind.broken => (
        SonusBaseKind.historyMade,
        reclaimed
            ? '${event.holderName} reclaims the Sonus record for '
                  '${_lower(type.title)}: $value'
            : '${event.holderName} sets a new Sonus record for '
                  '${_lower(type.title)}: $value',
        event.previousHolders.isEmpty
            ? null
            : 'Passing ${_names(event.previousHolders.map((h) => h.name))}, '
                  'who held it with '
                  '${_valueText(type, event.previousValue ?? 0)}.',
      ),
      LedgerEventKind.tied => (
        SonusBaseKind.recordTied,
        '${event.holderName} ties the Sonus record for '
            '${_lower(type.title)}: $value',
        'Now shared by ${_names([for (final h in record.holders)
          if (!h.sinceUtc.isAfter(event.weekStartUtc)) h.name])}.',
      ),
      _ => (
        SonusBaseKind.recordExtended,
        '${event.holderName} extends the Sonus record for '
            '${_lower(type.title)} to $value',
        null,
      ),
    };
    return SonusBasePost(
      id: 'base:ledger:${event.key}',
      kind: kind,
      occurredAt: closedAt,
      headline: headline,
      body: body,
      chart: type.chart.name,
      subjects: [
        subject,
        for (final p in event.previousHolders.take(1))
          _holderSubject(type, p.id, p.name, record),
      ],
      facts: [
        SonusBaseFact('Record', type.title),
        SonusBaseFact('Value', value),
        SonusBaseFact('Chart week', _date(event.weekStartUtc)),
        if (event.previousValue != null)
          SonusBaseFact(
            'Previous record',
            _valueText(type, event.previousValue!),
          ),
      ],
    );
  }

  static Iterable<SonusBasePost> _watchStories(SonusBaseInputs inputs) sync* {
    final last = inputs.ledger.lastWeekUtc;
    if (last == null || last.isBefore(inputs.storiesFromUtc)) return;
    for (final watch in inputs.ledger.watch.take(3)) {
      final type = watch.type;
      final record = inputs.ledger.records[type]!;
      final challenger = watch.challenger;
      final soleHolder = watch.holders.length == 1
          ? watch.holders.single
          : null;
      final kind = watch.canExtend
          ? SonusBaseKind.recordWatch
          : soleHolder != null
          ? SonusBaseKind.recordUnderThreat
          : SonusBaseKind.recordWatch;
      final holders = _names(watch.holders.map((h) => h.name));
      final String headline;
      if (watch.canExtend && watch.holders.length > 1) {
        headline =
            '${challenger.name} could break the tie for '
            '${_lower(type.title)} (${_valueText(type, watch.record)})';
      } else if (watch.canExtend) {
        headline =
            '${challenger.name} can extend the Sonus record for '
            '${_lower(type.title)} next week';
      } else {
        final one = type.direction == RecordDirection.higher
            ? '${watch.gap} ${_singular(type.unit, watch.gap)} away from'
            : 'within ${watch.gap} of';
        headline =
            '${challenger.name} is $one $holders’s record for '
            '${_lower(type.title)}';
      }
      yield SonusBasePost(
        id:
            'base:watch:${type.name}:${challenger.id}:${challenger.value}:'
            '${watch.record}',
        kind: kind,
        occurredAt: _closeOf(last),
        headline: headline,
        body:
            'Record: ${_valueText(type, watch.record)}, held by $holders. '
            '${challenger.name}: ${_valueText(type, challenger.value)}, and '
            'still on the chart.',
        chart: type.chart.name,
        subjects: [
          _holderSubject(type, challenger.id, challenger.name, record),
          if (soleHolder != null && soleHolder.id != challenger.id)
            _holderSubject(type, soleHolder.id, soleHolder.name, record),
        ],
        facts: [
          SonusBaseFact('Record', type.title),
          SonusBaseFact('Current record', _valueText(type, watch.record)),
          SonusBaseFact(challenger.name, _valueText(type, challenger.value)),
        ],
      );
    }
  }

  // The latest finalized week ------------------------------------------------

  static Iterable<SonusBasePost> _weeklyStories(SonusBaseInputs inputs) sync* {
    final weeks = inputs.songWeeks;
    if (weeks.isEmpty) return;
    final week = weeks.last;
    if (week.weekStartUtc.isBefore(inputs.storiesFromUtc)) return;
    final weekKey = week.weekStartUtc.millisecondsSinceEpoch;
    final closedAt = _closeOf(week.weekStartUtc);
    final names = <String, String>{};
    final perArtist = <String, List<FinalizedChartEntry>>{};
    for (final entry in week.entries) {
      for (final artist in inputs.credits(entry)) {
        perArtist.putIfAbsent(artist, () => []).add(entry);
        names[artist] ??= entry.artistName ?? artist;
      }
    }
    if (week.entries.isEmpty) return;

    // By the Numbers.
    final debuts = week.entries.where((e) => !_chartedBefore(weeks, e)).length;
    final leader = _leader(perArtist);
    yield SonusBasePost(
      id: 'base:week:$weekKey:byTheNumbers',
      kind: SonusBaseKind.byTheNumbers,
      occurredAt: closedAt,
      headline:
          'By the numbers: ${week.entries.length} songs from '
          '${perArtist.length} artists on the week ending '
          '${_date(closedAt)}',
      body: [
        if (debuts > 0) '$debuts ${debuts == 1 ? 'debut' : 'debuts'}.',
        if (leader != null)
          '${names[leader.key]} leads with ${leader.value.length} '
              '${leader.value.length == 1 ? 'entry' : 'entries'}.',
        'No. 1: ${week.entries.first.title}.',
      ].join(' '),
      chart: 'songs',
      rank: 1,
      subjects: [
        SonusBaseSubject(
          kind: SonusBaseSubjectKind.song,
          id: week.entries.first.entityId,
          name: week.entries.first.title,
          artistName: week.entries.first.artistName,
          artistId: week.entries.first.artistId,
        ),
      ],
      facts: [
        SonusBaseFact('Songs on the chart', '${week.entries.length}'),
        SonusBaseFact('Artists', '${perArtist.length}'),
        SonusBaseFact('Debuts', '$debuts'),
        if (leader != null)
          SonusBaseFact(
            'Most entries',
            '${names[leader.key]} (${leader.value.length})',
          ),
      ],
    );

    // Chart Takeover: five or more songs at once, their best yet.
    if (leader != null && leader.value.length >= 5) {
      final artist = leader.key;
      final count = leader.value.length;
      final previousBest = _bestSimultaneous(
        weeks.sublist(0, weeks.length - 1),
        artist,
        inputs.credits,
      );
      if (count > previousBest) {
        yield SonusBasePost(
          id: 'base:week:$weekKey:chartTakeover:$artist',
          kind: SonusBaseKind.chartTakeover,
          occurredAt: closedAt,
          headline:
              '${names[artist]} takes over the Sonus 100 with $count songs '
              'at once',
          body: previousBest == 0
              ? 'Their first week with more than one song on the chart.'
              : 'Their previous best was $previousBest.',
          chart: 'songs',
          subjects: [_artist(artist, names[artist]!)],
          facts: [
            SonusBaseFact('Songs this week', '$count'),
            SonusBaseFact('Previous best', '$previousBest'),
            SonusBaseFact(
              'Highest',
              'No. ${leader.value.first.rank} · ${leader.value.first.title}',
            ),
          ],
        );
      }
    }

    // Artist Rivalry: the two artists with the most Top 10 songs, level or
    // one apart.
    final top10 = <String, int>{};
    for (final MapEntry(key: artist, value: entries) in perArtist.entries) {
      final n = entries.where((e) => e.rank <= 10).length;
      if (n >= 2) top10[artist] = n;
    }
    final rivals = top10.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    if (rivals.length >= 2 && rivals[0].value - rivals[1].value <= 1) {
      final a = rivals[0];
      final b = rivals[1];
      yield SonusBasePost(
        id: 'base:week:$weekKey:artistRivalry:${a.key}:${b.key}',
        kind: SonusBaseKind.artistRivalry,
        occurredAt: closedAt,
        headline: a.value == b.value
            ? '${names[a.key]} and ${names[b.key]} split the Top 10, '
                  '${a.value} songs each'
            : '${names[a.key]} edges ${names[b.key]} in the Top 10, '
                  '${a.value} songs to ${b.value}',
        chart: 'songs',
        subjects: [
          _artist(a.key, names[a.key]!),
          _artist(b.key, names[b.key]!),
        ],
        facts: [
          SonusBaseFact('${names[a.key]} in the Top 10', '${a.value}'),
          SonusBaseFact('${names[b.key]} in the Top 10', '${b.value}'),
        ],
      );
    }

    // Comeback Watch: back on the chart after eight weeks or more away.
    for (final MapEntry(key: artist, value: entries) in perArtist.entries) {
      final gap = _weeksAway(weeks, artist, inputs.credits);
      if (gap == null || gap < 8) continue;
      final best = entries.first;
      yield SonusBasePost(
        id: 'base:week:$weekKey:comebackWatch:$artist',
        kind: SonusBaseKind.comebackWatch,
        occurredAt: closedAt,
        headline:
            '${names[artist]} is back on the Sonus 100 after $gap weeks away',
        body: 'Highest this week: ${best.title} at No. ${best.rank}.',
        chart: 'songs',
        rank: best.rank,
        subjects: [_artist(artist, names[artist]!)],
        facts: [
          SonusBaseFact('Weeks away', '$gap'),
          SonusBaseFact('Songs this week', '${entries.length}'),
        ],
      );
    }

    // Career Comparison: who passed whom in lifetime charting songs.
    final before = inputs.ledgerBeforeLatest;
    if (before != null) {
      final type = LedgerRecordType.artistChartingSongs;
      final now = {
        for (final s in inputs.ledger.records[type]!.standings) s.id: s,
      };
      final then = {
        for (final s in before.records[type]!.standings) s.id: s.value,
      };
      for (final mover in now.values) {
        final was = then[mover.id] ?? 0;
        if (mover.value <= was) continue;
        for (final other in now.values) {
          if (other.id == mover.id) continue;
          final otherWas = then[other.id] ?? 0;
          if (was <= otherWas && mover.value > other.value) {
            yield SonusBasePost(
              id:
                  'base:week:$weekKey:careerComparison:${mover.id}:'
                  '${other.id}',
              kind: SonusBaseKind.careerComparison,
              occurredAt: closedAt,
              headline:
                  '${mover.name} passes ${other.name} for career Sonus 100 '
                  'entries: ${mover.value} to ${other.value}',
              chart: 'songs',
              subjects: [
                _artist(mover.id, mover.name),
                _artist(other.id, other.name),
              ],
              facts: [
                SonusBaseFact(mover.name, '${mover.value} charting songs'),
                SonusBaseFact(other.name, '${other.value} charting songs'),
              ],
            );
            break;
          }
        }
      }
    }
  }

  static MapEntry<String, List<FinalizedChartEntry>>? _leader(
    Map<String, List<FinalizedChartEntry>> perArtist,
  ) {
    MapEntry<String, List<FinalizedChartEntry>>? best;
    for (final e in perArtist.entries) {
      if (best == null ||
          e.value.length > best.value.length ||
          (e.value.length == best.value.length &&
              e.key.compareTo(best.key) < 0)) {
        best = e;
      }
    }
    return best;
  }

  static bool _chartedBefore(
    List<FinalizedChartWeek> weeks,
    FinalizedChartEntry entry,
  ) {
    for (final week in weeks.take(weeks.length - 1)) {
      if (week.entries.any((e) => e.entityId == entry.entityId)) return true;
    }
    return false;
  }

  static int _bestSimultaneous(
    List<FinalizedChartWeek> weeks,
    String artist,
    LedgerCredits credits,
  ) {
    var best = 0;
    for (final week in weeks) {
      final n = week.entries.where((e) => credits(e).contains(artist)).length;
      if (n > best) best = n;
    }
    return best;
  }

  /// Weeks since the artist last charted before the latest week, or null
  /// when they charted the week before or never before.
  static int? _weeksAway(
    List<FinalizedChartWeek> weeks,
    String artist,
    LedgerCredits credits,
  ) {
    final latest = weeks.last.weekStartUtc;
    for (final week in weeks.reversed.skip(1)) {
      if (week.entries.any((e) => credits(e).contains(artist))) {
        final gap = (latest.difference(week.weekStartUtc).inHours + 84) ~/ 168;
        return gap <= 1 ? null : gap - 1;
      }
    }
    return null;
  }

  // Forecasts (speculative) ------------------------------------------------

  static Iterable<SonusBasePost> _forecastStories(
    SonusBaseInputs inputs,
  ) sync* {
    final forecast = inputs.songForecast;
    if (forecast == null || !forecast.isReady || forecast.entries.length < 2) {
      return;
    }
    final key =
        'base:forecast:songs:${forecast.weekStartUtc.millisecondsSinceEpoch}:'
        '${forecast.edition.storageName}';
    final at = forecast.generatedAtUtc;
    final close = _date(forecast.weekEndUtc);
    final edition = forecast.edition.title;
    final first = forecast.entries[0];
    final second = forecast.entries[1];

    // No. 1 Race: the top two's ranges overlap.
    if (second.highTotal >= first.lowTotal) {
      final gap = first.projectedTotal - second.projectedTotal;
      yield SonusBasePost(
        id: '$key:numberOneRace:${first.entityId}:${second.entityId}',
        kind: SonusBaseKind.numberOneRace,
        occurredAt: at,
        speculative: true,
        headline:
            'No. 1 race: ${first.title} leads ${second.title} by '
            '$gap projected ${gap == 1 ? 'stream' : 'streams'}',
        body:
            '$edition projection for the close on $close. Both could finish '
            'on top: ${first.title} ${first.lowTotal}–${first.highTotal}, '
            '${second.title} ${second.lowTotal}–${second.highTotal} lifetime '
            'streams.',
        chart: 'songs',
        rank: 1,
        subjects: [_forecastSubject(first), _forecastSubject(second)],
        facts: _forecastFacts([first, second]),
      );
    }

    // Chart Battle: the closest overlapping pair elsewhere in the Top 10.
    ForecastEntry? upper;
    ForecastEntry? lower;
    var closest = 1 << 30;
    final top = forecast.entries.take(10).toList();
    for (var i = 1; i + 1 < top.length; i++) {
      final a = top[i];
      final b = top[i + 1];
      final gap = a.projectedTotal - b.projectedTotal;
      if (b.highTotal >= a.lowTotal && gap < closest) {
        closest = gap;
        upper = a;
        lower = b;
      }
    }
    if (upper != null && lower != null) {
      yield SonusBasePost(
        id: '$key:chartBattle:${upper.entityId}:${lower.entityId}',
        kind: SonusBaseKind.chartBattle,
        occurredAt: at,
        speculative: true,
        headline:
            'Chart battle at No. ${upper.rank}: ${upper.title} vs '
            '${lower.title}',
        body:
            '$closest projected ${closest == 1 ? 'stream' : 'streams'} '
            'between them in the $edition. Either could finish ahead.',
        chart: 'songs',
        rank: upper.rank,
        subjects: [_forecastSubject(upper), _forecastSubject(lower)],
        facts: _forecastFacts([upper, lower]),
      );
    }

    // Forecast Watch: the highest possible debut or re-entry in the Top 20.
    for (final e in forecast.entries.take(20)) {
      if (!e.isPossibleDebut && !e.isPossibleReentry) continue;
      final what = e.isPossibleDebut ? 'debut' : 're-enter';
      yield SonusBasePost(
        id: '$key:forecastWatch:${e.entityId}',
        kind: SonusBaseKind.forecastWatch,
        occurredAt: at,
        speculative: true,
        headline: '${e.title} is projected to $what at No. ${e.rank}',
        body:
            '$edition projection: anywhere from No. ${e.bestRank} to '
            'No. ${e.worstRank} at the close on $close, with '
            '${e.weekStreams} ${e.weekStreams == 1 ? 'stream' : 'streams'} '
            'so far this week.',
        chart: 'songs',
        rank: e.rank,
        subjects: [_forecastSubject(e)],
        facts: _forecastFacts([e]),
      );
      break;
    }
  }

  static SonusBaseSubject _forecastSubject(ForecastEntry e) => SonusBaseSubject(
    kind: SonusBaseSubjectKind.song,
    id: e.entityId,
    name: e.title,
    artistName: e.artistName,
    artistId: e.artistId,
  );

  static List<SonusBaseFact> _forecastFacts(List<ForecastEntry> entries) => [
    for (final e in entries) ...[
      SonusBaseFact('${e.title}: projected', 'No. ${e.rank}'),
      SonusBaseFact(
        '${e.title}: likely range',
        'No. ${e.bestRank}–${e.worstRank}',
      ),
    ],
  ];

  // Listening Intelligence -------------------------------------------------

  static Iterable<SonusBasePost> _listeningStories(
    SonusBaseInputs inputs,
  ) sync* {
    final snapshot = inputs.listening;
    final weekKey = inputs.listeningWeekKey;
    if (snapshot == null || weekKey == null) return;
    yield* ListeningIntelligence.detect(snapshot, weekKey: weekKey);
  }

  // Helpers ----------------------------------------------------------------

  static SonusBaseSubject _holderSubject(
    LedgerRecordType type,
    String id,
    String name,
    LedgerRecord record,
  ) {
    final subtitle = [
      ...record.holders.where((h) => h.id == id).map((h) => h.subtitle),
      ...record.standings.where((s) => s.id == id).map((s) => s.subtitle),
    ].whereType<String>().firstOrNull;
    return switch (type.subject) {
      RecordSubject.artist => _artist(id, name),
      RecordSubject.song => SonusBaseSubject(
        kind: SonusBaseSubjectKind.song,
        id: id,
        name: name,
        artistName: subtitle,
      ),
      RecordSubject.album => SonusBaseSubject(
        kind: SonusBaseSubjectKind.album,
        id: id,
        name: name,
        artistName: subtitle,
      ),
    };
  }

  static SonusBaseSubject _artist(String id, String name) => SonusBaseSubject(
    kind: SonusBaseSubjectKind.artist,
    id: id,
    name: name,
    artistId: id,
    artistName: name,
  );

  static DateTime _closeOf(DateTime weekStartUtc) =>
      weekStartUtc.add(const Duration(days: 7));

  static String _valueText(LedgerRecordType type, int value) => switch (type) {
    LedgerRecordType.songHighestDebut ||
    LedgerRecordType.albumHighestDebut => 'No. $value',
    LedgerRecordType.songFastestToNumberOne =>
      value == 0
          ? 'debuted at No. 1'
          : '$value ${value == 1 ? 'week' : 'weeks'}',
    _ => '$value ${_singular(type.unit, value)}',
  };

  static String _singular(String unit, int value) {
    if (value != 1) return unit;
    return switch (unit) {
      'weeks' => 'week',
      'songs' => 'song',
      'albums' => 'album',
      'places' => 'place',
      're-entries' => 're-entry',
      'No. 1s' => 'No. 1',
      _ => unit,
    };
  }

  static String _lower(String title) =>
      title.isEmpty ? title : title[0].toLowerCase() + title.substring(1);

  static String _names(Iterable<String> names) {
    final list = names.toList();
    if (list.isEmpty) return 'no one';
    if (list.length == 1) return list.single;
    return '${list.sublist(0, list.length - 1).join(', ')} and ${list.last}';
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _date(DateTime utc) {
    final local = utc.toLocal();
    return '${_months[local.month - 1]} ${local.day}, ${local.year}';
  }
}

/// Deterministic listening-trend detection (Sonus App Update 1.6). Every
/// finding states counted plays from the device's own history; nothing is
/// inferred about genre or similarity.
abstract final class ListeningIntelligence {
  /// A surge: at least [surgeMinimum] streams in the last 7 days and at
  /// least [surgeFactor] times the weekly pace of the 23 days before.
  static const int surgeMinimum = 10;
  static const double surgeFactor = 3;

  /// The share of a surging artist's 7-day streams that makes one of their
  /// albums the same story, told once (for the artist).
  static const double sameStoryShare = 0.8;

  /// A rediscovery: back after [rediscoveryGapDays] days or more, with at
  /// least [rediscoveryLifetime] lifetime streams and 3 in the last 14 days.
  static const int rediscoveryGapDays = 90;
  static const int rediscoveryLifetime = 10;

  /// A new favorite: first played in the last 30 days, at least 8 streams
  /// in that time, and among the 5 most played songs of the last 30 days.
  static const int newFavoriteStreams = 8;

  /// On repeat: one artist is at least 40% of 25 or more streams this week.
  static const double concentrationShare = 0.4;
  static const int concentrationMinimum = 25;

  static Iterable<SonusBasePost> detect(
    LibraryIntelligenceSnapshot snapshot, {
    required String weekKey,
  }) sync* {
    final now = snapshot.generatedAtUtc;
    final playable = [
      for (final t in snapshot.tracks)
        if (!t.isBlocked) t,
    ];
    final artistW7 = <String, int>{};
    final artistW30 = <String, int>{};
    final artistName = <String, String>{};
    final albumW7 = <String, int>{};
    final albumW30 = <String, int>{};
    final albumName = <String, (String, String)>{};
    final albumArtist = <String, String>{};
    for (final t in playable) {
      final f = snapshot.factsFor(t.songId);
      final artist = snapshot.artistOf(t);
      artistName[artist] ??= t.artistName;
      artistW7[artist] = (artistW7[artist] ?? 0) + f.streamsInLast(7);
      artistW30[artist] = (artistW30[artist] ?? 0) + f.streamsInLast(30);
      albumName[t.albumId] ??= (t.albumTitle, t.artistName);
      albumArtist[t.albumId] ??= artist;
      albumW7[t.albumId] = (albumW7[t.albumId] ?? 0) + f.streamsInLast(7);
      albumW30[t.albumId] = (albumW30[t.albumId] ?? 0) + f.streamsInLast(30);
    }

    bool surging(int w7, int w30) {
      if (w7 < surgeMinimum) return false;
      final priorWeekly = (w30 - w7) * 7 / 23;
      return w7 >= surgeFactor * (priorWeekly < 1 ? 1 : priorWeekly);
    }

    String id(String kind, String subject) =>
        'base:listen:$kind:$subject:$weekKey';

    // Artist surge (the strongest one).
    final artistSurge = _best(
      artistW7.entries.where((e) => surging(e.value, artistW30[e.key] ?? 0)),
    );
    if (artistSurge != null) {
      final name = artistName[artistSurge.key]!;
      final prior = (artistW30[artistSurge.key] ?? 0) - artistSurge.value;
      yield SonusBasePost(
        id: id('artistSurge', artistSurge.key),
        kind: SonusBaseKind.listeningSurge,
        occurredAt: now,
        headline:
            '$name surge: ${artistSurge.value} streams in the last 7 days',
        body: 'Against $prior in the 23 days before them.',
        subjects: [
          SonusBaseSubject(
            kind: SonusBaseSubjectKind.artist,
            id: artistSurge.key,
            name: name,
            artistId: artistSurge.key,
            artistName: name,
          ),
        ],
        facts: [
          SonusBaseFact('Last 7 days', '${artistSurge.value} streams'),
          SonusBaseFact('The 23 days before', '$prior streams'),
        ],
      );
    }

    // Album surge. Not told again when it is the artist's surge above: an
    // album with [sameStoryShare] of that artist's streams is that story.
    bool sameStory(MapEntry<String, int> album) {
      final surge = artistSurge;
      return surge != null &&
          albumArtist[album.key] == surge.key &&
          album.value >= sameStoryShare * surge.value;
    }

    final albumSurge = _best(
      albumW7.entries.where(
        (e) => surging(e.value, albumW30[e.key] ?? 0) && !sameStory(e),
      ),
    );
    if (albumSurge != null) {
      final (title, artist) = albumName[albumSurge.key]!;
      final prior = (albumW30[albumSurge.key] ?? 0) - albumSurge.value;
      yield SonusBasePost(
        id: id('albumSurge', albumSurge.key),
        kind: SonusBaseKind.listeningSurge,
        occurredAt: now,
        headline:
            '$artist’s album $title is surging: ${albumSurge.value} '
            'streams in the last 7 days',
        body: 'Against $prior in the 23 days before them.',
        subjects: [
          SonusBaseSubject(
            kind: SonusBaseSubjectKind.album,
            id: albumSurge.key,
            name: title,
            artistName: artist,
          ),
        ],
        facts: [
          SonusBaseFact('Last 7 days', '${albumSurge.value} streams'),
          SonusBaseFact('The 23 days before', '$prior streams'),
        ],
      );
    }

    // Song rediscovery (the longest gap).
    SongListeningFacts? rediscovered;
    for (final t in playable) {
      final f = snapshot.factsFor(t.songId);
      final gap = f.comebackGapDays;
      if (gap == null || gap < rediscoveryGapDays) continue;
      if (f.lifetimeStreams < rediscoveryLifetime || f.streamsInLast(14) < 3) {
        continue;
      }
      if (rediscovered == null ||
          gap > rediscovered.comebackGapDays! ||
          (gap == rediscovered.comebackGapDays! &&
              f.songId.compareTo(rediscovered.songId) < 0)) {
        rediscovered = f;
      }
    }
    if (rediscovered != null) {
      final t = snapshot.tracksById[rediscovered.songId]!;
      yield SonusBasePost(
        id: id('rediscovery', t.songId),
        kind: SonusBaseKind.rediscovery,
        occurredAt: now,
        headline:
            '${t.displayTitle} is back in rotation after '
            '${rediscovered.comebackGapDays} days',
        body:
            '${rediscovered.streamsInLast(14)} streams in the last two weeks, '
            '${rediscovered.lifetimeStreams} in all.',
        subjects: [_song(t.songId, t.displayTitle, t.artistName, t.artistId)],
        facts: [
          SonusBaseFact('Days away', '${rediscovered.comebackGapDays}'),
          SonusBaseFact('Lifetime streams', '${rediscovered.lifetimeStreams}'),
        ],
      );
    }

    // New favorite.
    final month =
        [
          for (final t in playable)
            (t, snapshot.factsFor(t.songId).streamsInLast(30)),
        ]..sort((a, b) {
          final byStreams = b.$2.compareTo(a.$2);
          return byStreams != 0
              ? byStreams
              : a.$1.songId.compareTo(b.$1.songId);
        });
    for (final (i, (t, streams)) in month.take(5).indexed) {
      final f = snapshot.factsFor(t.songId);
      final first = f.firstQualifiedAt;
      if (first == null || calendarDaysBetween(first, now) > 30) continue;
      if (streams < newFavoriteStreams) continue;
      yield SonusBasePost(
        id: id('newFavorite', t.songId),
        kind: SonusBaseKind.newFavorite,
        occurredAt: now,
        headline:
            '${t.displayTitle} is a new favorite: $streams streams since '
            'you first played it ${daysAgoPhrase(calendarDaysBetween(first, now))}',
        body: 'Your No. ${i + 1} song of the last 30 days.',
        subjects: [_song(t.songId, t.displayTitle, t.artistName, t.artistId)],
        facts: [
          SonusBaseFact('Streams', '$streams'),
          SonusBaseFact('Rank, last 30 days', 'No. ${i + 1}'),
        ],
      );
      break;
    }

    // Changing of the guard: this month's top artist is not the all-time one.
    final monthTop = _best(artistW30.entries);
    final allTimeTop = snapshot.artistLifetimeRank.entries
        .where((e) => e.value == 1)
        .firstOrNull
        ?.key;
    if (monthTop != null &&
        allTimeTop != null &&
        monthTop.key != allTimeTop &&
        monthTop.value >= 20) {
      final name = artistName[monthTop.key] ?? monthTop.key;
      final allTimeName = artistName[allTimeTop] ?? allTimeTop;
      yield SonusBasePost(
        id: id('changingOfTheGuard', monthTop.key),
        kind: SonusBaseKind.changingOfTheGuard,
        occurredAt: now,
        headline:
            '$name is your most played artist of the last 30 days, ahead of '
            'all-time No. 1 $allTimeName',
        body:
            '$name: ${monthTop.value} streams. $allTimeName: '
            '${artistW30[allTimeTop] ?? 0}.',
        subjects: [
          SonusBaseSubject(
            kind: SonusBaseSubjectKind.artist,
            id: monthTop.key,
            name: name,
            artistId: monthTop.key,
            artistName: name,
          ),
          SonusBaseSubject(
            kind: SonusBaseSubjectKind.artist,
            id: allTimeTop,
            name: allTimeName,
            artistId: allTimeTop,
            artistName: allTimeName,
          ),
        ],
        facts: [
          SonusBaseFact('$name, last 30 days', '${monthTop.value} streams'),
          SonusBaseFact(
            '$allTimeName, last 30 days',
            '${artistW30[allTimeTop] ?? 0} streams',
          ),
        ],
      );
    }

    // On repeat: one artist dominates the week.
    final weekTotal = artistW7.values.fold(0, (a, b) => a + b);
    final weekTop = _best(artistW7.entries);
    if (weekTop != null &&
        weekTotal >= concentrationMinimum &&
        weekTop.value >= weekTotal * concentrationShare) {
      final name = artistName[weekTop.key] ?? weekTop.key;
      final share = (weekTop.value * 100 / weekTotal).round();
      yield SonusBasePost(
        id: id('onRepeat', weekTop.key),
        kind: SonusBaseKind.onRepeat,
        occurredAt: now,
        headline: '$name is $share% of your listening this week',
        body: '${weekTop.value} of $weekTotal streams in the last 7 days.',
        subjects: [
          SonusBaseSubject(
            kind: SonusBaseSubjectKind.artist,
            id: weekTop.key,
            name: name,
            artistId: weekTop.key,
            artistName: name,
          ),
        ],
        facts: [
          SonusBaseFact('Share', '$share%'),
          SonusBaseFact('Streams', '${weekTop.value} of $weekTotal'),
        ],
      );
    }
  }

  static MapEntry<String, int>? _best(Iterable<MapEntry<String, int>> all) {
    MapEntry<String, int>? best;
    for (final e in all) {
      if (best == null ||
          e.value > best.value ||
          (e.value == best.value && e.key.compareTo(best.key) < 0)) {
        best = e;
      }
    }
    return best;
  }

  static SonusBaseSubject _song(
    String id,
    String title,
    String artist,
    String artistId,
  ) => SonusBaseSubject(
    kind: SonusBaseSubjectKind.song,
    id: id,
    name: title,
    artistName: artist,
    artistId: artistId,
  );
}
