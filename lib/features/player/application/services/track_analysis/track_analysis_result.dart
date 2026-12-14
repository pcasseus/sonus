import 'package:flutter/foundation.dart';

import '../../../../../core/audio/analysis_cache/cached_audio_analysis.dart';

/// App Update 1.7 Audio Lab, F1-2: one recording the track analysis
/// service is asked about. Identified by the queued song and the file it
/// plays, so the same song played from another file is another request.
@immutable
class TrackAnalysisRequest {
  const TrackAnalysisRequest({required this.songId, required this.filePath});

  final String songId;

  /// A local path or `content://` URI, as playback uses it.
  final String filePath;

  /// Deduplicates jobs: one analysis per song and file at a time.
  String get key => '$songId\u0000$filePath';

  @override
  bool operator ==(Object other) =>
      other is TrackAnalysisRequest &&
      other.songId == songId &&
      other.filePath == filePath;

  @override
  int get hashCode => Object.hash(songId, filePath);

  /// Song id only: file paths are personal library data and stay out of
  /// logs.
  @override
  String toString() => 'TrackAnalysisRequest($songId)';
}

/// What came of a request.
enum TrackAnalysisOutcome {
  /// Every measurement known and trustworthy; silence boundaries confirmed.
  complete,

  /// Trustworthy measurements kept, others unknown (an incomplete decode,
  /// unknown trailing silence, suspected phase cancellation...). Silence
  /// is never confirmed.
  partial,

  /// The recording itself could not be analysed (unreadable, malformed,
  /// unsupported). No measurement.
  failed,

  /// Stopped before it finished, usually because the queue moved on.
  cancelled,

  /// Not analysed now, for a reason about the device or the moment rather
  /// than the recording (see [TrackAnalysisUnavailableReason]). Nothing
  /// was stored; a later attempt may succeed.
  unavailable,
}

/// Why a request was [TrackAnalysisOutcome.unavailable].
enum TrackAnalysisUnavailableReason {
  /// The queued track has no file.
  noFile,

  /// The file is missing or could not be opened.
  sourceMissing,

  /// Reading the file is not permitted.
  permissionDenied,

  /// The decoder was already running its maximum number of decodes.
  decoderBusy,

  /// No decoder can be reached now (another platform, or no engine
  /// channel).
  decoderUnavailable,

  /// The analysis itself went wrong (not a property of the recording).
  analysisError,
}

/// Where a result's values came from.
enum TrackAnalysisSource {
  /// The persistent analysis cache (F1-1).
  cache,

  /// Analysed now and stored in the cache.
  analysedAndStored,

  /// Analysed now and kept for this session only: the recording has no
  /// cache identity (today: non-MP3 audio, or a file changed since its
  /// library scan), or storing failed.
  analysedSessionOnly,

  /// A session-only result analysed earlier in this session.
  session,

  /// No values: cancelled or unavailable.
  none,
}

/// The result of one request. Never throws; read [outcome] first.
@immutable
class TrackAnalysisResult {
  const TrackAnalysisResult._({
    required this.request,
    required this.outcome,
    required this.source,
    this.analysis,
    this.unavailableReason,
  });

  /// A result with values, its outcome taken from [analysis].
  factory TrackAnalysisResult.measured(
    TrackAnalysisRequest request,
    CachedAudioAnalysis analysis, {
    required TrackAnalysisSource source,
  }) => TrackAnalysisResult._(
    request: request,
    outcome: switch (analysis.status) {
      CachedAnalysisStatus.complete => TrackAnalysisOutcome.complete,
      CachedAnalysisStatus.partial => TrackAnalysisOutcome.partial,
      CachedAnalysisStatus.failed => TrackAnalysisOutcome.failed,
    },
    source: source,
    analysis: analysis,
  );

  const TrackAnalysisResult.cancelled(TrackAnalysisRequest request)
    : this._(
        request: request,
        outcome: TrackAnalysisOutcome.cancelled,
        source: TrackAnalysisSource.none,
      );

  const TrackAnalysisResult.unavailable(
    TrackAnalysisRequest request,
    TrackAnalysisUnavailableReason reason,
  ) : this._(
        request: request,
        outcome: TrackAnalysisOutcome.unavailable,
        source: TrackAnalysisSource.none,
        unavailableReason: reason,
      );

  final TrackAnalysisRequest request;
  final TrackAnalysisOutcome outcome;
  final TrackAnalysisSource source;

  /// The values, with the F1-1 rules applied (status, trust, reliability
  /// flags); null when [outcome] is cancelled or unavailable.
  final CachedAudioAnalysis? analysis;

  final TrackAnalysisUnavailableReason? unavailableReason;

  /// Whether the silence boundaries may be acted on (trimmed, skipped,
  /// mixed over). Only a complete, trusted analysis confirms them; an
  /// unknown or unreliable boundary never counts as confirmed silence.
  bool get silenceConfirmed =>
      outcome == TrackAnalysisOutcome.complete &&
      analysis?.silenceTrusted == true &&
      analysis?.leadingSilenceMs != null &&
      analysis?.trailingSilenceMs != null;

  /// The confirmed leading silence, or null when it is not confirmed.
  Duration? get confirmedLeadingSilence => silenceConfirmed
      ? Duration(milliseconds: analysis!.leadingSilenceMs!)
      : null;

  /// The confirmed trailing silence, or null when it is not confirmed.
  Duration? get confirmedTrailingSilence => silenceConfirmed
      ? Duration(milliseconds: analysis!.trailingSilenceMs!)
      : null;

  /// Whether this result is final for the recording as it is now, so
  /// asking again would only repeat it until a deliberate retry or a new
  /// algorithm version.
  bool get settled => switch (outcome) {
    TrackAnalysisOutcome.complete ||
    TrackAnalysisOutcome.partial ||
    TrackAnalysisOutcome.failed => true,
    TrackAnalysisOutcome.cancelled || TrackAnalysisOutcome.unavailable => false,
  };

  @override
  String toString() =>
      'TrackAnalysisResult(${request.songId}, ${outcome.name}, '
      '${source.name}${unavailableReason == null ? '' : ', ${unavailableReason!.name}'})';
}
