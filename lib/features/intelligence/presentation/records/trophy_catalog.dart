import 'dart:math' as math;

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

/// "A", "A · B", or "38 songs tied" (or "3 artists" when [tied] is false).
String compactNames(
  List<String> names,
  RecordSubject subject, {
  bool tied = false,
}) {
  if (names.length <= compactNameLimit) return names.join(' · ');
  final count = holderCount(subject, names.length);
  return tied ? '$count tied' : count;
}

/// Where a contender stands, in words the ledger can back. None is a
/// prediction: records change only when a week's chart closes, and the
/// ledger's watch has no forecast in it, so nothing here says "likely".
enum WatchStatus {
  /// Shares the record and is still charting.
  tied('Tied for the record'),

  /// Holds it alone with a run still going.
  extending('Still extending'),

  /// One short of tying it.
  oneAway('One away from tying'),

  /// Further off, but close.
  withinReach('Within reach');

  const WatchStatus(this.label);
  final String label;

  static WatchStatus of(RecordWatch watch) {
    if (watch.canExtend) {
      return watch.holders.length > 1
          ? WatchStatus.tied
          : WatchStatus.extending;
    }
    return watch.gap == 1 ? WatchStatus.oneAway : WatchStatus.withinReach;
  }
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

  /// "Madison Beer · Tate McRae", "3 artists in contention".
  String get who {
    if (contenders.length <= compactNameLimit) {
      return contenders.map((c) => c.name).join(' · ');
    }
    final count = holderCount(type.subject, contenders.length);
    return status == WatchStatus.tied ? '$count tied' : '$count in contention';
  }

  /// A lone song's or album's artist.
  String? get byline =>
      contenders.length == 1 ? contenders.single.subtitle : null;

  /// "1 No. 1 each", "9 of 10 songs", "5 weeks and counting".
  String get standing => switch (status) {
    WatchStatus.tied => '${recordValueLabel(type, record)} each',
    WatchStatus.extending => '${recordValueLabel(type, record)} and counting',
    WatchStatus.oneAway || WatchStatus.withinReach =>
      type.direction == RecordDirection.higher
          ? '$value of ${recordValueLabel(type, record)}'
          : 'Within $gap of ${recordValueLabel(type, record)}',
  };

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

/// What a record's plaque says: the category, who holds it (named up to
/// two, then counted) and the value.
class PlaqueText {
  const PlaqueText({
    required this.category,
    required this.holders,
    required this.value,
    this.byline,
  });

  factory PlaqueText.of(LedgerRecord record) {
    final category = engravedTitle(record.type);
    final value = record.value;
    final holders = record.holders;
    if (value == null || holders.isEmpty) {
      return PlaqueText(
        category: category,
        holders: 'Awaiting its first holder',
        value: 'Not set yet',
      );
    }
    final label = recordValueLabel(record.type, value);
    if (holders.length == 1) {
      return PlaqueText(
        category: category,
        holders: holders.single.name,
        byline: holders.single.subtitle,
        value: label,
      );
    }
    if (holders.length <= compactNameLimit) {
      return PlaqueText(
        category: category,
        holders: holders.map((h) => h.name).join(' · '),
        value: '$label each — tied',
      );
    }
    return PlaqueText(
      category: category,
      holders: '${holderCount(record.type.subject, holders.length)} tied',
      value: '$label each',
    );
  }

  final String category;
  final String holders;

  /// A lone song's or album's artist.
  final String? byline;
  final String value;
}

/// A record shared by more than one holder: its awards stand together on
/// a full-width platform.
bool isShared(LedgerRecord record) =>
    record.value != null && record.holders.length > 1;

/// How many of a shared record's holders stand on its platform: up to
/// three, two where the platform is very narrow. The rest are a tap away.
int awardsShown(int holders, double platformWidth) =>
    math.min(holders, platformWidth >= 300 ? 3 : 2);

/// One shelf: up to [columns] sole-holder records side by side, or one
/// shared record across the whole shelf.
class ShelfRow {
  const ShelfRow(this.records, {this.shared = false});

  final List<LedgerRecord> records;
  final bool shared;
}

/// Lays records out on shelves in ledger order. A shared record takes a
/// shelf of its own; a sole-holder record waiting for a partner moves on to
/// share the next free shelf rather than stand beside an empty slot.
List<ShelfRow> arrangeShelves(List<LedgerRecord> records, int columns) {
  final rows = <ShelfRow>[];
  var pending = <LedgerRecord>[];
  for (final record in records) {
    if (isShared(record)) {
      rows.add(ShelfRow([record], shared: true));
      continue;
    }
    pending.add(record);
    if (pending.length == columns) {
      rows.add(ShelfRow(pending));
      pending = [];
    }
  }
  if (pending.isNotEmpty) rows.add(ShelfRow(pending));
  return rows;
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
