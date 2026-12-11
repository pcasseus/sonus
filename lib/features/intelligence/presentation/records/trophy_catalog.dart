import '../../domain/records/records_ledger.dart';

/// The Trophy Case (App Update 1.6): how each Sonus record is presented.
/// Presentation only: every value, holder and date comes from the
/// [RecordsLedger] unchanged.

/// The award objects. Each record type always gets the same form, so a
/// record's character shows before it is opened.
enum TrophyForm {
  /// Championship cup: No. 1 achievements.
  cup,

  /// Framed gold record: longevity and catalogue size.
  goldRecord,

  /// Silver microphone statuette: Top 10, 15 and 20 hits.
  statuette,

  /// Crystal prism: several entries on one chart at once.
  crystal,

  /// Medallion on a pedestal: debuts and climbs.
  medallion,

  /// Engraved bronze plaque: comebacks.
  plaque,
}

/// The collections of the case.
enum TrophyCollection {
  artists('Artists', 'Artist'),
  songs('Songs', 'Song'),
  albums('Albums', 'Album');

  const TrophyCollection(this.label, this.singular);
  final String label;

  /// For the cabinet's title: "Song Records".
  final String singular;

  bool holds(LedgerRecordType type) => switch (this) {
    TrophyCollection.artists =>
      type.category == RecordCategory.artist ||
          type.category == RecordCategory.albumArtist,
    TrophyCollection.songs => type.category == RecordCategory.song,
    TrophyCollection.albums => type.category == RecordCategory.album,
  };

  /// This collection's records, in the ledger's order.
  List<LedgerRecordType> get types => [
    for (final type in LedgerRecordType.values)
      if (holds(type)) type,
  ];
}

extension TrophyFormOf on LedgerRecordType {
  TrophyForm get form => switch (this) {
    LedgerRecordType.artistNumberOnes ||
    LedgerRecordType.artistWeeksAtNumberOne ||
    LedgerRecordType.artistNumberOneAlbums ||
    LedgerRecordType.songFastestToNumberOne ||
    LedgerRecordType.songLongestNumberOneRun ||
    LedgerRecordType.songWeeksAtNumberOne ||
    LedgerRecordType.albumWeeksAtNumberOne ||
    LedgerRecordType.albumLongestNumberOneRun => TrophyForm.cup,
    LedgerRecordType.artistChartingSongs ||
    LedgerRecordType.artistChartingAlbums ||
    LedgerRecordType.songLongestChartCareer ||
    LedgerRecordType.albumLongestChartCareer => TrophyForm.goldRecord,
    LedgerRecordType.artistTop10Hits ||
    LedgerRecordType.artistTop15Hits ||
    LedgerRecordType.artistTop20Hits => TrophyForm.statuette,
    LedgerRecordType.artistSimultaneousEntries ||
    LedgerRecordType.artistSimultaneousTop10 ||
    LedgerRecordType.artistSimultaneousTop15 ||
    LedgerRecordType.artistSimultaneousTop20 => TrophyForm.crystal,
    LedgerRecordType.songHighestDebut ||
    LedgerRecordType.songLargestClimb ||
    LedgerRecordType.albumHighestDebut ||
    LedgerRecordType.albumLargestClimb => TrophyForm.medallion,
    LedgerRecordType.songMostReentries ||
    LedgerRecordType.albumMostReentries => TrophyForm.plaque,
  };
}

const Map<String, String> _singular = {
  'songs': 'song',
  'No. 1s': 'No. 1',
  'weeks': 'week',
  'places': 'place',
  're-entries': 're-entry',
  'albums': 'album',
};

/// "5 weeks", "1 No. 1", "No. 3", "At debut".
String recordValueLabel(LedgerRecordType type, int value) => switch (type) {
  LedgerRecordType.songHighestDebut ||
  LedgerRecordType.albumHighestDebut => 'No. $value',
  LedgerRecordType.songFastestToNumberOne =>
    value == 0 ? 'At debut' : '$value ${value == 1 ? 'week' : 'weeks'}',
  _ => '$value ${value == 1 ? (_singular[type.unit] ?? type.unit) : type.unit}',
};

/// The value as the trophy shows it: "1 No. 1 each · tied" for a tie.
String trophyValueLine(LedgerRecord record) {
  final value = record.value;
  if (value == null) return 'Not set yet';
  final label = recordValueLabel(record.type, value);
  return record.isTied ? '$label each · tied' : label;
}

/// What a group of holders is called: "2 artists", "38 songs".
String holderCount(RecordSubject subject, int count) {
  final noun = switch (subject) {
    RecordSubject.artist => count == 1 ? 'artist' : 'artists',
    RecordSubject.song => count == 1 ? 'song' : 'songs',
    RecordSubject.album => count == 1 ? 'album' : 'albums',
  };
  return '$count $noun';
}

/// The most names a compact line lists before it counts them instead.
const int compactNameLimit = 2;

/// Who holds a record, compact at any number of holders: one name, two
/// names, or a count. The full list is on the record's page.
class TrophyHolderLine {
  const TrophyHolderLine({required this.primary, this.secondary});

  factory TrophyHolderLine.of(LedgerRecord record) {
    final holders = record.holders;
    if (record.value == null || holders.isEmpty) {
      return const TrophyHolderLine(primary: 'Awaiting its first holder');
    }
    if (holders.length == 1) {
      final h = holders.single;
      return TrophyHolderLine(primary: h.name, secondary: h.subtitle);
    }
    return TrophyHolderLine(
      primary: compactNames(
        holders.map((h) => h.name).toList(),
        record.type.subject,
        tied: true,
      ),
    );
  }

  /// The holder, or the tie in a few words.
  final String primary;

  /// A single song's or album's artist.
  final String? secondary;
}

/// "A", "A & B", or "38 songs tied" (or "3 artists" when [tied] is false).
String compactNames(
  List<String> names,
  RecordSubject subject, {
  bool tied = false,
}) {
  if (names.length <= compactNameLimit) return names.join(' & ');
  final count = holderCount(subject, names.length);
  return tied ? '$count tied' : count;
}

/// Where a contender stands. Every status is a possibility, never a
/// result: records change only when a week's chart closes.
enum WatchStatus {
  /// Shares the record and can take it outright.
  breakTie('Could break the tie'),

  /// Holds it alone and is still on the chart.
  extend('Could extend the record'),

  /// Close to the record without holding it.
  approach('Within reach');

  const WatchStatus(this.label);
  final String label;

  static WatchStatus of(RecordWatch watch) => watch.canExtend
      ? (watch.holders.length > 1 ? WatchStatus.breakTie : WatchStatus.extend)
      : WatchStatus.approach;
}

/// Equivalent watches shown once: the same record, status and numbers,
/// for every contender in that position.
class WatchGroup {
  WatchGroup._({
    required this.type,
    required this.status,
    required this.value,
    required this.record,
    required this.gap,
    required this.contenders,
    required this.holders,
  });

  final LedgerRecordType type;
  final WatchStatus status;

  /// Each contender's current value.
  final int value;
  final int record;
  final int gap;
  final List<LedgerStanding> contenders;
  final List<LedgerHolder> holders;

  String get key => '${type.name}|${status.name}|$value|$record';

  /// "Tate McRae & Madison Beer", "5 songs".
  String get who =>
      compactNames(contenders.map((c) => c.name).toList(), type.subject);

  /// "1 week away from tying", "Shares the record at 1 No. 1".
  String get detail => switch (status) {
    WatchStatus.breakTie =>
      'Shares the record at ${recordValueLabel(type, record)}',
    WatchStatus.extend => 'Holds it at ${recordValueLabel(type, record)}',
    WatchStatus.approach =>
      type.direction == RecordDirection.higher
          ? '${_gapLabel(type, gap)} from tying '
                '${recordValueLabel(type, record)}'
          : 'Within $gap of ${recordValueLabel(type, record)}',
  };

  static String _gapLabel(LedgerRecordType type, int gap) {
    if (type == LedgerRecordType.songHighestDebut ||
        type == LedgerRecordType.albumHighestDebut) {
      return '$gap ${gap == 1 ? 'place' : 'places'}';
    }
    return recordValueLabel(type, gap);
  }

  /// Groups [watch] (closest first, as the ledger orders it), keeping that
  /// order by each group's first member.
  static List<WatchGroup> group(Iterable<RecordWatch> watch) {
    final groups = <String, WatchGroup>{};
    for (final w in watch) {
      final status = WatchStatus.of(w);
      final key =
          '${w.type.name}|${status.name}|${w.challenger.value}|'
          '${w.record}';
      final existing = groups[key];
      if (existing == null) {
        groups[key] = WatchGroup._(
          type: w.type,
          status: status,
          value: w.challenger.value,
          record: w.record,
          gap: w.gap,
          contenders: [w.challenger],
          holders: w.holders,
        );
      } else if (!existing.contenders.any((c) => c.id == w.challenger.id)) {
        existing.contenders.add(w.challenger);
      }
    }
    return groups.values.toList();
  }
}

/// A record's history, grouped: one row per week, kind and value, with
/// every holder it names.
class RecordHistoryRow {
  const RecordHistoryRow({
    required this.kind,
    required this.weekStartUtc,
    required this.value,
    required this.holderNames,
    required this.previousHolderNames,
  });

  final LedgerEventKind kind;
  final DateTime weekStartUtc;
  final int value;
  final List<String> holderNames;
  final List<String> previousHolderNames;

  /// Newest first.
  static List<RecordHistoryRow> of(LedgerRecord record) {
    final rows = <String, RecordHistoryRow>{};
    for (final e in record.events) {
      final key =
          '${e.weekStartUtc.millisecondsSinceEpoch}|${e.kind.name}|${e.value}';
      final row = rows[key];
      if (row == null) {
        rows[key] = RecordHistoryRow(
          kind: e.kind,
          weekStartUtc: e.weekStartUtc,
          value: e.value,
          holderNames: [e.holderName],
          previousHolderNames: [for (final p in e.previousHolders) p.name],
        );
      } else {
        row.holderNames.add(e.holderName);
        for (final p in e.previousHolders) {
          if (!row.previousHolderNames.contains(p.name)) {
            row.previousHolderNames.add(p.name);
          }
        }
      }
    }
    return rows.values.toList().reversed.toList();
  }
}

String historyKindLabel(LedgerEventKind kind) => switch (kind) {
  LedgerEventKind.established => 'Set',
  LedgerEventKind.broken => 'Broken',
  LedgerEventKind.tied => 'Tied',
  LedgerEventKind.extended => 'Extended',
};

/// Standard competition ranks: equal values share a place ("1, 1, 3").
List<int> competitionRanks(List<int> values) {
  final ranks = <int>[];
  for (var i = 0; i < values.length; i++) {
    ranks.add(i > 0 && values[i] == values[i - 1] ? ranks[i - 1] : i + 1);
  }
  return ranks;
}

/// The Sonus Base story [postId] is about, when it is about one record.
/// Ledger stories are `base:ledger:<type>|…`, watch stories
/// `base:watch:<type>:…`; stored posts are never rewritten to say so.
LedgerRecordType? recordTypeOfPost(String postId) {
  final String? name;
  if (postId.startsWith('base:ledger:')) {
    name = postId.substring('base:ledger:'.length).split('|').first;
  } else if (postId.startsWith('base:watch:')) {
    name = postId.substring('base:watch:'.length).split(':').first;
  } else {
    name = null;
  }
  for (final type in LedgerRecordType.values) {
    if (type.name == name) return type;
  }
  return null;
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "Dec 6, 2026", in local time.
String recordDate(DateTime utc) {
  final local = utc.toLocal();
  return '${_months[local.month - 1]} ${local.day}, ${local.year}';
}

/// A record's title for engraving: "No. 1" never splits across lines.
String engravedTitle(LedgerRecordType type) =>
    type.title.replaceAll('No. ', 'No.\u00A0');
