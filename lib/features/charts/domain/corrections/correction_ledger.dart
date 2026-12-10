// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): the correction ledger
// as this device knows it, with WHEN each entry arrived here.
//
// A correction has two instants:
// - created: when it was made, on whichever device made it;
// - received: when this device first had it (the same instant for a
//   correction made here; later for one that arrived by sync).
// What this device could have observed at an instant depends on the
// corrections it had received by then. Pure: no I/O.

import '../models/chart_correction.dart';

/// One ledger entry, with both of its instants.
class CorrectionLedgerEntry {
  CorrectionLedgerEntry({
    required this.id,
    required this.kind,
    required this.songId,
    required DateTime createdAtUtc,
    DateTime? receivedAtUtc,
    this.reversesId,
    this.countDelta = 0,
    Iterable<String> removedPlayIds = const [],
    this.songTitle,
    this.artistName,
    this.previousTotal,
    this.resultingTotal,
    this.reason,
  }) : createdAtUtc = createdAtUtc.toUtc(),
       receivedAtUtc = (receivedAtUtc ?? createdAtUtc).toUtc(),
       removedPlayIds = Set.unmodifiable(removedPlayIds);

  final String id;
  final ChartCorrectionKind kind;
  final String songId;
  final DateTime createdAtUtc;

  /// When this device first had the entry: [createdAtUtc] when it was made
  /// here (or when the arrival instant is not recorded).
  final DateTime receivedAtUtc;

  /// For an undo: the entry it reverses.
  final String? reversesId;
  final int countDelta;

  /// For a session removal: the qualified plays it excludes.
  final Set<String> removedPlayIds;

  final String? songTitle;
  final String? artistName;
  final int? previousTotal;
  final int? resultingTotal;
  final String? reason;

  /// Arrived after it was made (by sync, or recorded late).
  bool get arrivedLater => receivedAtUtc.isAfter(createdAtUtc);
}

/// Ledger entries in the order this device received them.
class CorrectionLedger {
  CorrectionLedger(Iterable<CorrectionLedgerEntry> entries)
    : entries = List.unmodifiable(
        [...entries]..sort((a, b) {
          final byArrival = a.receivedAtUtc.compareTo(b.receivedAtUtc);
          if (byArrival != 0) return byArrival;
          final byCreation = a.createdAtUtc.compareTo(b.createdAtUtc);
          return byCreation != 0 ? byCreation : a.id.compareTo(b.id);
        }),
      );

  static final CorrectionLedger empty = CorrectionLedger(const []);

  /// Oldest arrival first.
  final List<CorrectionLedgerEntry> entries;

  bool get isEmpty => entries.isEmpty;

  CorrectionLedgerEntry? byId(String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// The ledger as it stood once its first [count] entries had arrived.
  CorrectionLedger prefix(int count) =>
      CorrectionLedger(entries.take(count.clamp(0, entries.length)));

  /// How many entries had arrived at or before [instantUtc].
  int arrivedBy(DateTime instantUtc) {
    var count = 0;
    for (final entry in entries) {
      if (entry.receivedAtUtc.isAfter(instantUtc)) break;
      count++;
    }
    return count;
  }

  /// The ledger this device had at [instantUtc].
  CorrectionLedger asKnownAt(DateTime instantUtc) =>
      prefix(arrivedBy(instantUtc.toUtc()));

  /// The latest arrival, or null when empty.
  DateTime? get latestArrivalUtc =>
      entries.isEmpty ? null : entries.last.receivedAtUtc;

  /// Entries in force: not reversed by an undo in this ledger.
  Set<String> get inForceIds {
    final reversed = {
      for (final entry in entries)
        if (entry.reversesId != null) entry.reversesId!,
    };
    return {
      for (final entry in entries)
        if (entry.kind != ChartCorrectionKind.undo &&
            !reversed.contains(entry.id))
          entry.id,
    };
  }

  /// The plays the session removals in force exclude.
  Set<String> get removedPlayIds {
    final inForce = inForceIds;
    return {
      for (final entry in entries)
        if (entry.kind == ChartCorrectionKind.removeSessions &&
            inForce.contains(entry.id))
          ...entry.removedPlayIds,
    };
  }
}
