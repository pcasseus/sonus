/// Sonus 1.7 D3: how a listening session ended, precisely. The legacy
/// `end_reason` keeps its fixed set (a handoff is written as `completed`
/// for older readers); the kind lives in the device-local ending record.
///
/// Stored names are permanent.
enum PlaybackEndingKind {
  /// The song's own audio played to its effective end.
  naturalCompletion,

  /// Fusion moved on at the crossover point (not a skip, not a completion).
  fusionHandoff,

  /// A conventional crossfade moved on at the crossover point.
  crossfadeHandoff,

  /// Next, Previous to another entry, choosing another entry, or removing
  /// the playing entry.
  userSkip,

  /// An Audio Edit reached its chosen end (D3 R-8).
  editEnd,

  stopped,
  interrupted,
  failed;

  static PlaybackEndingKind? fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }

  bool get isHandoff => this == fusionHandoff || this == crossfadeHandoff;
}

/// One row of `playback_session_endings` (decision document §1.5).
/// Written once, when the session ends; never rewritten. Device-local:
/// never backed up or synced in 1.7.
class PlaybackSessionEnding {
  const PlaybackSessionEnding({
    required this.playbackSessionId,
    required this.kind,
    required this.creditedDuration,
    required this.audibleDuration,
    this.transitionKind,
    this.crossoverAt,
    this.incomingAudibleBeforeCredit,
    this.outgoingAudibleAfterCredit,
    this.effectiveEnd,
    this.outgoingReachedEffectiveEnd,
    this.droppedContent = Duration.zero,
    this.trimmedLeading = Duration.zero,
    this.trimmedTrailing = Duration.zero,
    this.audioEditId,
    this.deckFrames,
  });

  final String playbackSessionId;
  final PlaybackEndingKind kind;

  /// The transition that ended the session (`TransitionKind` names), null
  /// when none did.
  final String? transitionKind;

  /// When the crossover point C was passed (UTC), for a handoff.
  final DateTime? crossoverAt;

  /// Credited time: the session's listened time (never more).
  final Duration creditedDuration;

  /// Audible time: credited time plus audio heard but not credited during
  /// an overlap (diagnostics only; never counted anywhere).
  final Duration audibleDuration;

  final Duration? incomingAudibleBeforeCredit;
  final Duration? outgoingAudibleAfterCredit;

  /// The window's effective end, when the window ends before the file.
  final Duration? effectiveEnd;

  /// For a handoff: whether the outgoing song's faded tail was planned to
  /// play on to its effective end.
  final bool? outgoingReachedEffectiveEnd;

  /// Non-silent outgoing audio a transition omitted (D3 R-6, §7.2).
  final Duration droppedContent;
  final Duration trimmedLeading;
  final Duration trimmedTrailing;
  final String? audioEditId;

  /// Audio frames the engine played for the session, when it reports them.
  final int? deckFrames;

  @override
  bool operator ==(Object other) =>
      other is PlaybackSessionEnding &&
      other.playbackSessionId == playbackSessionId &&
      other.kind == kind &&
      other.transitionKind == transitionKind &&
      other.crossoverAt == crossoverAt &&
      other.creditedDuration == creditedDuration &&
      other.audibleDuration == audibleDuration &&
      other.incomingAudibleBeforeCredit == incomingAudibleBeforeCredit &&
      other.outgoingAudibleAfterCredit == outgoingAudibleAfterCredit &&
      other.effectiveEnd == effectiveEnd &&
      other.outgoingReachedEffectiveEnd == outgoingReachedEffectiveEnd &&
      other.droppedContent == droppedContent &&
      other.trimmedLeading == trimmedLeading &&
      other.trimmedTrailing == trimmedTrailing &&
      other.audioEditId == audioEditId &&
      other.deckFrames == deckFrames;

  @override
  int get hashCode => Object.hash(
    playbackSessionId,
    kind,
    transitionKind,
    crossoverAt,
    creditedDuration,
    audibleDuration,
    incomingAudibleBeforeCredit,
    outgoingAudibleAfterCredit,
    effectiveEnd,
    outgoingReachedEffectiveEnd,
    droppedContent,
    trimmedLeading,
    trimmedTrailing,
    audioEditId,
    deckFrames,
  );

  @override
  String toString() =>
      'PlaybackSessionEnding($playbackSessionId, ${kind.name}, '
      'credited ${creditedDuration.inMilliseconds} ms)';
}
