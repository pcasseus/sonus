/// App Update 1.7 Audio Lab: the shared contract between transition
/// planning (S-A6 silence windows, F4-2 crossfade, F5 Fusion) and the
/// native engine that executes a plan.
///
/// Owner decisions 2026-12-15 (docs/sonus-1.7/SONUS_1_7_DECISIONS_D3_A6_AL5.md
/// §7) govern every value here:
/// - Exactly one song is credited at any moment; credit and the "current"
///   song flip together at the crossover point C.
/// - An automatic handoff is never a skip, and never by itself a qualified
///   stream.
/// - Fusion may omit at most a small amount of non-silent audio
///   ([TransitionPlan.droppedContent]): Subtle none, Balanced min(5 s, 2 %),
///   Bold min(10 s, 5 %). A ceiling, never a target.
/// - Files are never modified: windows and plans only choose what is played.
///
/// All positions are in the original file's time, so lyrics, Highlights and
/// edits stay aligned.
library;

/// The part of a recording that is played (S-A6). With silence handling off,
/// ineligible, or not yet analysed, the window is the whole file
/// ([PlaybackWindow.full]).
class PlaybackWindow {
  const PlaybackWindow({
    required this.start,
    required this.end,
    this.fadeIn = Duration.zero,
    this.fadeOut = Duration.zero,
    this.reason = PlaybackWindowReason.fullFile,
  });

  /// The whole file: no trimming.
  const PlaybackWindow.full({Duration? duration})
    : start = Duration.zero,
      end = duration,
      fadeIn = Duration.zero,
      fadeOut = Duration.zero,
      reason = PlaybackWindowReason.fullFile;

  /// Where playback starts (0 unless leading silence is trimmed).
  final Duration start;

  /// The effective end; null means the file's own end. Natural completion
  /// and the 2 s near-end rule are judged against it.
  final Duration? end;

  /// Ramps at the new edges (5 ms in, 20 ms out when the trimmed region was
  /// not digital silence; zero otherwise).
  final Duration fadeIn;
  final Duration fadeOut;

  final PlaybackWindowReason reason;

  Duration get trimmedLeading => start;

  bool get isFullFile => start == Duration.zero && end == null;

  @override
  bool operator ==(Object other) =>
      other is PlaybackWindow &&
      other.start == start &&
      other.end == end &&
      other.fadeIn == fadeIn &&
      other.fadeOut == fadeOut &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(start, end, fadeIn, fadeOut, reason);

  @override
  String toString() =>
      'PlaybackWindow(${start.inMilliseconds}..${end?.inMilliseconds}, $reason)';
}

/// Why a window is what it is (diagnostics and tests).
enum PlaybackWindowReason {
  /// Silence handling off, or nothing to trim.
  fullFile,

  /// Trimmed under S-A6.
  trimmed,

  /// Analysis missing, incomplete, stale or untrusted.
  notEligible,

  /// A protected recording (continuous or live album, short track, Audio
  /// Edit, "Keep silence").
  protected,
}

/// What kind of transition is played between two songs.
///
/// Stored names are permanent (ending records, diagnostics).
enum TransitionKind {
  /// No overlap and no fade; the next song follows the window's end.
  gapless,

  /// A clean cut after trusted silence; no overlap.
  cut,

  /// A short equal-power overlap.
  fade,

  /// A longer energy-matched overlap.
  blend,
}

/// Who chose the transition, which decides the ending kind recorded for the
/// outgoing song (`fusionHandoff` or `crossfadeHandoff`).
enum TransitionOrigin { crossfade, fusion }

/// Gain curve keys; the names match the native mixer's permanent keys.
enum TransitionCurve { linear, equalPower, exponential }

/// A fully specified transition from the current song (outgoing) to the
/// next (incoming). Frozen once its overlap starts (D3 R-14).
///
/// Timeline, in each file's own time:
/// - the outgoing song starts fading out at [outgoingFadeStart] and is
///   silent from [outgoingExit];
/// - the incoming song starts at [incomingEntry], at the same instant as
///   [outgoingFadeStart] for an overlap;
/// - the crossover C is [crossoverOffset] after the overlap starts; at C
///   the incoming song becomes current and starts being credited.
/// For [TransitionKind.gapless] and [TransitionKind.cut] there is no
/// overlap: [overlap] is zero and C is the outgoing exit.
class TransitionPlan {
  const TransitionPlan({
    required this.kind,
    required this.origin,
    required this.outgoingFadeStart,
    required this.outgoingExit,
    required this.incomingEntry,
    required this.crossoverOffset,
    this.outCurve = TransitionCurve.equalPower,
    this.inCurve = TransitionCurve.equalPower,
    this.droppedContent = Duration.zero,
    this.trimmedTrailing = Duration.zero,
    this.trimmedLeading = Duration.zero,
    this.planVersion = 1,
  });

  final TransitionKind kind;
  final TransitionOrigin origin;

  /// Outgoing-file time where its fade starts (= the overlap start).
  final Duration outgoingFadeStart;

  /// Outgoing-file time where it becomes silent and is released.
  final Duration outgoingExit;

  /// Incoming-file time where it starts playing.
  final Duration incomingEntry;

  /// Offset of C from the overlap start (0 for gapless and cut).
  final Duration crossoverOffset;

  final TransitionCurve outCurve;
  final TransitionCurve inCurve;

  /// Non-silent outgoing audio intentionally not played (D3 R-6, §7.2).
  final Duration droppedContent;

  /// Trusted silence not played at the outgoing end and incoming start.
  final Duration trimmedTrailing;
  final Duration trimmedLeading;

  /// Bumped when planning rules change (diagnostics only).
  final int planVersion;

  /// Both songs audible together.
  Duration get overlap => outgoingExit - outgoingFadeStart;

  bool get overlaps => overlap > Duration.zero;

  /// Outgoing-file time of C.
  Duration get crossoverInOutgoing => outgoingFadeStart + crossoverOffset;

  /// Incoming-file time of C.
  Duration get crossoverInIncoming => incomingEntry + crossoverOffset;

  @override
  bool operator ==(Object other) =>
      other is TransitionPlan &&
      other.kind == kind &&
      other.origin == origin &&
      other.outgoingFadeStart == outgoingFadeStart &&
      other.outgoingExit == outgoingExit &&
      other.incomingEntry == incomingEntry &&
      other.crossoverOffset == crossoverOffset &&
      other.outCurve == outCurve &&
      other.inCurve == inCurve &&
      other.droppedContent == droppedContent &&
      other.trimmedTrailing == trimmedTrailing &&
      other.trimmedLeading == trimmedLeading &&
      other.planVersion == planVersion;

  @override
  int get hashCode => Object.hash(
    kind,
    origin,
    outgoingFadeStart,
    outgoingExit,
    incomingEntry,
    crossoverOffset,
    outCurve,
    inCurve,
    droppedContent,
    trimmedTrailing,
    trimmedLeading,
    planVersion,
  );

  @override
  String toString() =>
      'TransitionPlan(${kind.name}/${origin.name}, '
      'out ${outgoingFadeStart.inMilliseconds}..${outgoingExit.inMilliseconds}, '
      'in @${incomingEntry.inMilliseconds}, C +${crossoverOffset.inMilliseconds}, '
      'dropped ${droppedContent.inMilliseconds})';
}

/// How Fusion behaves (owner wording "personality").
enum FusionPersonality { subtle, balanced, bold }

/// The owner-approved ceiling on non-silent audio an automatic Fusion
/// transition may omit from the outgoing song (decision §7.2). Returns
/// zero for Subtle and for an unknown duration.
Duration fusionDropCeiling(FusionPersonality personality, Duration? duration) {
  if (duration == null || duration <= Duration.zero) return Duration.zero;
  final ms = duration.inMilliseconds;
  return switch (personality) {
    FusionPersonality.subtle => Duration.zero,
    FusionPersonality.balanced => Duration(
      milliseconds: _min(5000, (ms * 0.02).floor()),
    ),
    FusionPersonality.bold => Duration(
      milliseconds: _min(10000, (ms * 0.05).floor()),
    ),
  };
}

int _min(int a, int b) => a < b ? a : b;
