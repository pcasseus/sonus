/// Sonus 1.7 AutoLyrics, AL1: the per-song status (`auto_lyrics_status`,
/// database version 57). Device-local; see `AutoLyricsSchema`.
library;

/// The owner's quality tiers (2026-12-14). Every AutoLyrics status and
/// report names one. Draft output is never described as accurate.
enum AutoLyricsQualityTier {
  /// Tier 1: the current model's own transcription. A draft, gated, never
  /// presented as correct.
  experimentalTranscription(1),

  /// Tier 2: timing that works, for existing trusted text (AL2) or for
  /// draft text.
  functionalSynchronisation(2),

  /// Tier 3: accurate synchronised lyrics for imported music with nothing
  /// found, typed or timed by hand. The final requirement. **Not met**:
  /// nothing in Sonus produces it, and it cannot be stored.
  productionQuality(3);

  const AutoLyricsQualityTier(this.level);

  final int level;

  /// Whether Sonus can claim this tier today. Only a validated method
  /// could change this; none exists (O3, O4).
  bool get isMet => this != productionQuality;

  static AutoLyricsQualityTier? fromLevel(Object? value) => switch (value) {
    1 => experimentalTranscription,
    2 => functionalSynchronisation,
    _ => null,
  };
}

/// What missing-lyrics detection found (`need`).
enum AutoLyricsNeed {
  /// Trusted plain text exists; only its line timing is missing (AL2).
  timing,

  /// No trusted text at all (AL3).
  transcription;

  static AutoLyricsNeed? fromStored(Object? value) =>
      values.where((v) => v.name == value).firstOrNull;
}

/// How a result was made (`method`).
enum AutoLyricsMethod {
  /// AL2: trusted text, generated line timing. Tier 2.
  alignment(AutoLyricsQualityTier.functionalSynchronisation),

  /// AL3: generated text and timing. Tier 1.
  transcription(AutoLyricsQualityTier.experimentalTranscription);

  const AutoLyricsMethod(this.tier);

  final AutoLyricsQualityTier tier;

  static AutoLyricsMethod? fromStored(Object? value) =>
      values.where((v) => v.name == value).firstOrNull;
}

/// Where a song stands (`state`).
enum AutoLyricsState {
  /// Missing usable synchronised lyrics was detected; AutoLyrics has not
  /// run.
  none,

  /// Queued.
  pending,

  /// Generated text was stored (with a confidence).
  generated,

  /// It ran, but the result was gated as unreliable; nothing was stored.
  withheld,

  /// It could not run or finish ([AutoLyricsStatus.failureCode]).
  failed,

  /// It ran and found no singing; no text was stored.
  skippedInstrumental;

  /// Whether AutoLyrics has finished with this song (an outcome, not a
  /// wait). Outcomes are never retried automatically.
  bool get isOutcome => this != none && this != pending;

  static AutoLyricsState? fromStored(Object? value) =>
      values.where((v) => v.name == value).firstOrNull;
}

/// One `auto_lyrics_status` row.
class AutoLyricsStatus {
  const AutoLyricsStatus({
    required this.songId,
    required this.state,
    required this.need,
    required this.detectedAt,
    required this.updatedAt,
    this.method,
    this.confidence,
    this.linesTotal,
    this.linesTimed,
    this.engine,
    this.algorithmVersion,
    this.audioSignature,
    this.sourceTextHash,
    this.failureCode,
    this.attempts = 0,
    this.processedAt,
  });

  /// Null for a row this version cannot read (an unknown state or need).
  static AutoLyricsStatus? fromRow(Map<String, Object?> row) {
    final state = AutoLyricsState.fromStored(row['state']);
    final need = AutoLyricsNeed.fromStored(row['need']);
    final songId = row['song_id'];
    final detected = row['detected_at'];
    final updated = row['updated_at'];
    if (state == null ||
        need == null ||
        songId is! String ||
        detected is! String ||
        updated is! String) {
      return null;
    }
    final confidence = row['confidence'];
    return AutoLyricsStatus(
      songId: songId,
      state: state,
      need: need,
      method: AutoLyricsMethod.fromStored(row['method']),
      confidence: confidence is num ? confidence.toDouble() : null,
      linesTotal: row['lines_total'] as int?,
      linesTimed: row['lines_timed'] as int?,
      engine: row['engine'] as String?,
      algorithmVersion: row['algorithm_version'] as int?,
      audioSignature: row['audio_signature'] as String?,
      sourceTextHash: row['source_text_hash'] as String?,
      failureCode: row['failure_code'] as String?,
      attempts: row['attempts'] as int? ?? 0,
      detectedAt: detected,
      processedAt: row['processed_at'] as String?,
      updatedAt: updated,
    );
  }

  final String songId;
  final AutoLyricsState state;
  final AutoLyricsNeed need;
  final AutoLyricsMethod? method;

  /// The per-song gating score, 0 to 1. Not a validated accuracy measure.
  final double? confidence;
  final int? linesTotal;
  final int? linesTimed;
  final String? engine;
  final int? algorithmVersion;
  final String? audioSignature;
  final String? sourceTextHash;
  final String? failureCode;
  final int attempts;
  final String detectedAt;
  final String? processedAt;
  final String updatedAt;

  /// `failure_code` of a run that used up its time budget
  /// (`AutoLyricsWorkBudget.perSong`).
  static const String timeLimitFailureCode = 'timeLimit';

  /// The last run used up its time budget. This is **not** a transcription
  /// failure: nothing was judged wrong with the song or its lyrics, and
  /// nothing was stored. It is kept apart from real failures by its reason
  /// (the `state` CHECK has no separate value; adding one needs a
  /// migration). It is never retried automatically; the listener may ask
  /// again ([canRetryOnRequest]).
  bool get isTimedOut =>
      state == AutoLyricsState.failed && failureCode == timeLimitFailureCode;

  /// Whether a listener's explicit "try again" may queue this song again
  /// (`SqliteAutoLyricsStatusStore.requestRetry`). Only a failed run,
  /// including a time limit or a cancel, qualifies; a stored result, an
  /// unreliable result that was withheld and an instrumental song do not.
  bool get canRetryOnRequest => state == AutoLyricsState.failed;

  /// The quality tier of the stored result; null when nothing was made.
  AutoLyricsQualityTier? get qualityTier =>
      state == AutoLyricsState.generated ? method?.tier : null;

  Map<String, Object?> toRow() => {
    'song_id': songId,
    'state': state.name,
    'need': need.name,
    'method': method?.name,
    // Only a stored result has a tier.
    'quality_tier': qualityTier?.level,
    'confidence': confidence,
    'lines_total': linesTotal,
    'lines_timed': linesTimed,
    'engine': engine,
    'algorithm_version': algorithmVersion,
    'audio_signature': audioSignature,
    'source_text_hash': sourceTextHash,
    'failure_code': failureCode,
    'attempts': attempts,
    'detected_at': detectedAt,
    'processed_at': processedAt,
    'updated_at': updatedAt,
  };
}
