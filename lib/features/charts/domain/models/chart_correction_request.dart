import 'chart_correction.dart';

/// A Chart Administration request (App Update 1.5 Expression, B7). [id] is
/// generated once per confirmation, so submitting it again (a double tap,
/// a retry after an error) changes nothing.
sealed class ChartCorrectionRequest {
  const ChartCorrectionRequest({required this.id, this.reason});

  final String id;

  /// Optional note kept with the correction.
  final String? reason;

  ChartCorrectionKind get kind;
}

/// The song a correction is made on, as it is shown (kept with the ledger
/// entry, so its history reads well even if the song is renamed).
class ChartCorrectionSong {
  const ChartCorrectionSong({
    required this.songId,
    required this.title,
    required this.artistName,
  });

  final String songId;
  final String title;
  final String artistName;
}

/// Removes [amount] streams from the song's lifetime total.
final class AdjustStreamsRequest extends ChartCorrectionRequest {
  const AdjustStreamsRequest({
    required super.id,
    required this.song,
    required this.amount,
    super.reason,
  });

  final ChartCorrectionSong song;
  final int amount;

  @override
  ChartCorrectionKind get kind => ChartCorrectionKind.adjust;
}

/// Excludes the chosen qualified plays from every stream count.
final class RemoveSessionsRequest extends ChartCorrectionRequest {
  RemoveSessionsRequest({
    required super.id,
    required this.song,
    required Iterable<String> playIds,
    super.reason,
  }) : playIds = Set.unmodifiable(playIds);

  final ChartCorrectionSong song;
  final Set<String> playIds;

  @override
  ChartCorrectionKind get kind => ChartCorrectionKind.removeSessions;
}

/// Brings the song's lifetime total to zero now.
final class ResetSongRequest extends ChartCorrectionRequest {
  const ResetSongRequest({required super.id, required this.song, super.reason});

  final ChartCorrectionSong song;

  @override
  ChartCorrectionKind get kind => ChartCorrectionKind.reset;
}

/// Undoes [correctionId].
final class UndoCorrectionRequest extends ChartCorrectionRequest {
  const UndoCorrectionRequest({
    required super.id,
    required this.correctionId,
    super.reason,
  });

  final String correctionId;

  @override
  ChartCorrectionKind get kind => ChartCorrectionKind.undo;
}

/// Why a request cannot be made.
enum ChartCorrectionProblem {
  /// An adjustment of less than one stream.
  amountTooSmall,

  /// An adjustment of more streams than the song has.
  amountAboveTotal,

  /// A reset of a song already on zero.
  nothingToReset,

  /// A removal without a session.
  noSessionsChosen,

  /// A chosen session is not one of the song's counted plays.
  sessionNotCounted,

  /// The correction to undo does not exist.
  correctionNotFound,

  /// The correction was already undone.
  alreadyUndone,

  /// An undo cannot itself be undone.
  cannotUndoUndo,

  /// A session removal is permanent: its streams are deleted (1.6
  /// production polish, owner-approved 2026-12-12).
  removalIsPermanent,

  /// The request id belongs to a different correction.
  idInUse,
}

class ChartCorrectionRejected implements Exception {
  const ChartCorrectionRejected(this.problem);

  final ChartCorrectionProblem problem;

  /// Plain words for the interface.
  String get message => switch (problem) {
    ChartCorrectionProblem.amountTooSmall => 'Remove at least 1 stream.',
    ChartCorrectionProblem.amountAboveTotal =>
      'That is more streams than this song has.',
    ChartCorrectionProblem.nothingToReset => 'This song is already on zero.',
    ChartCorrectionProblem.noSessionsChosen => 'Choose at least one session.',
    ChartCorrectionProblem.sessionNotCounted =>
      'A chosen session no longer counts for this song.',
    ChartCorrectionProblem.correctionNotFound =>
      'This correction could not be found.',
    ChartCorrectionProblem.alreadyUndone =>
      'This correction was already undone.',
    ChartCorrectionProblem.cannotUndoUndo => 'An undo cannot be undone.',
    ChartCorrectionProblem.removalIsPermanent =>
      'A removal is permanent: its streams are deleted and cannot be '
          'brought back.',
    ChartCorrectionProblem.idInUse =>
      'This request was already used for another correction.',
  };

  @override
  String toString() => 'ChartCorrectionRejected(${problem.name})';
}

/// What a request would do, before it is confirmed.
class ChartCorrectionPreview {
  const ChartCorrectionPreview({
    required this.songId,
    required this.kind,
    required this.previousTotal,
    required this.resultingTotal,
    this.playCount = 0,
  });

  final String songId;
  final ChartCorrectionKind kind;
  final int previousTotal;
  final int resultingTotal;

  /// Sessions a removal (or its undo) changes.
  final int playCount;
}

/// A made (or already made) correction.
class ChartCorrectionOutcome {
  const ChartCorrectionOutcome({
    required this.correction,
    required this.alreadyMade,
  });

  final ChartCorrection correction;

  /// The request id had been used for this very correction: nothing new
  /// was written.
  final bool alreadyMade;
}

/// One of a song's qualified plays, as Chart Administration lists them.
class ChartCorrectionPlay {
  const ChartCorrectionPlay({
    required this.playId,
    required this.playbackSessionId,
    required this.qualifiedAtUtc,
    required this.counted,
  });

  final String playId;
  final String playbackSessionId;
  final DateTime qualifiedAtUtc;

  /// False when an active session removal excludes it.
  final bool counted;
}

/// A song Chart Administration can correct.
class ChartAdministrationSong {
  const ChartAdministrationSong({
    required this.songId,
    required this.title,
    required this.artistName,
    required this.total,
    this.corrected = false,
  });

  final String songId;
  final String title;
  final String artistName;

  /// Lifetime streams, as the Sonus 100 counts them.
  final int total;

  /// Whether an adjustment or reset in force changes [total].
  final bool corrected;

  ChartCorrectionSong get asCorrectionSong =>
      ChartCorrectionSong(songId: songId, title: title, artistName: artistName);
}
