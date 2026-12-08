/// Chart Administration (App Update 1.5 Expression, B7): an entry in the
/// append-only correction ledger. Listening events are never changed by a
/// correction; totals apply the ledger when they are read.
enum ChartCorrectionKind {
  /// Removes a number of streams from a song's lifetime total, at the
  /// instant of the correction. Which plays they were is not known, so no
  /// week or month changes.
  adjust('adjust'),

  /// Excludes specific qualified plays (accidental listening sessions) from
  /// every statistic. The sessions stay in listening history and sync.
  removeSessions('removeSessions'),

  /// Brings a song's lifetime total to zero at the instant of the
  /// correction; plays after it count normally.
  reset('reset'),

  /// Reverses one earlier correction, at most once. The reversed
  /// correction stops applying: an adjustment or reset no longer removes
  /// its streams, so plays made since are kept; a removal's plays count
  /// again.
  undo('undo');

  const ChartCorrectionKind(this.wireName);

  final String wireName;

  static ChartCorrectionKind fromWire(String value) => values.firstWhere(
    (kind) => kind.wireName == value,
    orElse: () => throw FormatException('Unknown correction kind: $value'),
  );
}

/// One ledger entry.
class ChartCorrection {
  const ChartCorrection({
    required this.id,
    required this.songId,
    required this.kind,
    required this.countDelta,
    required this.playCount,
    required this.previousTotal,
    required this.resultingTotal,
    required this.songTitle,
    required this.artistName,
    required this.createdAtUtc,
    this.reversesId,
    this.reason,
    this.reversedById,
    this.playIds = const [],
  });

  final String id;
  final String songId;
  final ChartCorrectionKind kind;

  /// For an adjustment or reset, the change to the lifetime total applied
  /// at [createdAtUtc] (negative). Zero for a session removal (its plays
  /// are excluded instead). For an undo, how much the total changed when
  /// it was made (informational: the undo works by ending the original).
  final int countDelta;

  /// Plays a session removal excluded (or its undo restored).
  final int playCount;

  /// The lifetime total just before and just after.
  final int previousTotal;
  final int resultingTotal;

  final String songTitle;
  final String artistName;
  final DateTime createdAtUtc;

  /// For an undo: the correction it reverses.
  final String? reversesId;
  final String? reason;

  /// The undo that reversed this correction, if any.
  final String? reversedById;

  /// For a session removal: the excluded plays.
  final List<String> playIds;

  bool get isUndone => reversedById != null;
  bool get isUndo => kind == ChartCorrectionKind.undo;
}

/// A correction that changes a lifetime total at an instant, as the
/// lifetime chart applies it.
class ChartCountCorrection {
  const ChartCountCorrection({
    required this.id,
    required this.songId,
    required this.atUtc,
    required this.countDelta,
  });

  final String id;
  final String songId;
  final DateTime atUtc;
  final int countDelta;
}

/// What the lifetime chart reads from the ledger.
abstract interface class ChartCorrectionReader {
  /// Every adjustment and reset in force (not undone), oldest first.
  /// Session removals are applied where plays are read instead.
  Future<List<ChartCountCorrection>> countCorrections();
}
