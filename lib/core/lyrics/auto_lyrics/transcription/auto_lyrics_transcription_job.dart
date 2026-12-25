import '../../../database/app_database.dart';
import '../../../database/database_tables.dart';
import '../../lyrics_provenance.dart';
import '../../sqlite_lyrics_provenance_store.dart';
import '../alignment/asr_word_timestamps.dart';
import '../auto_lyrics_status.dart';
import '../missing_lyrics_detector.dart';
import '../sqlite_auto_lyrics_status_store.dart';
import 'transcribed_lyrics_text.dart';
import 'transcription_gate.dart';

/// What one transcription run did.
enum AutoLyricsTranscriptionOutcome {
  /// No recognition engine (or no verified model) on this device: nothing
  /// was read or recorded.
  engineUnavailable,

  /// The song has lyrics (or the listener cleared them): nothing recorded.
  notNeeded,

  /// The song has no available audio file: nothing was recorded.
  noAudio,

  /// Draft text and timing were stored (tier 1, experimental).
  generated,

  /// The transcription was gated as unreliable: only the status is stored.
  withheld,

  /// No singing was recognised: only the status is stored.
  instrumental,

  /// The engine could not recognise this recording: recorded as failed.
  failed,

  /// Lyrics arrived while the engine ran: nothing was stored; detection
  /// ran again.
  superseded,

  /// Asked to stop: nothing was stored and the status is unchanged.
  interrupted,
}

/// Sonus 1.7 AutoLyrics, AL3: transcribes one song that has no lyrics text
/// at all, on the device, and stores what passes [TranscriptionGate] as
/// **experimental draft lyrics** (tier 1; owner decision O4: draft-quality
/// development only, never presented as correct, not a release standard).
///
/// - Only for songs whose need is [AutoLyricsNeed.transcription]; text from
///   the listener, a file or a provider is never touched, and the result
///   goes through the same precedence rule as every writer
///   ([LyricsRows.merge]), where generated text ranks lowest.
/// - Stored as `generated` (device-local, O5) with the song's confidence,
///   the synced text marked `[sonus-transcribed:v1]`
///   ([TranscribedLyricsText]), and a status naming the method
///   (transcription), the engine and model, and the gate version.
/// - Interrupted or cancelled runs store nothing; a failed run stores only
///   its status. Nothing partial is ever stored as complete.
///
/// Runs only when asked (the work queue); nothing here schedules work, and
/// nothing enables it in the app until the owner approves AL5.
class AutoLyricsTranscriptionJob {
  AutoLyricsTranscriptionJob({
    required this.appDatabase,
    required this.asr,
    this.gate = const TranscriptionGate(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final AppDatabase appDatabase;
  final AsrWordTimestampProvider asr;
  final TranscriptionGate gate;
  final DateTime Function() _now;

  Future<AutoLyricsTranscriptionOutcome> run(
    String songId, {
    bool Function()? shouldStop,
  }) async {
    bool stopping() => shouldStop?.call() ?? false;
    if (!asr.isAvailable) {
      return AutoLyricsTranscriptionOutcome.engineUnavailable;
    }
    final db = await appDatabase.database;
    final lyrics = await SqliteLyricsProvenanceStore.readIn(db, songId);
    if (MissingLyricsDetector.needFor(lyrics) != AutoLyricsNeed.transcription) {
      return AutoLyricsTranscriptionOutcome.notNeeded;
    }
    final binding = await db.query(
      DatabaseTables.mediaFileBindings,
      columns: ['file_path', 'audio_signature'],
      where: 'song_id = ? AND is_available = 1',
      whereArgs: [songId],
      orderBy: 'updated_at DESC, id',
      limit: 1,
    );
    if (binding.isEmpty) return AutoLyricsTranscriptionOutcome.noAudio;
    final signature = binding.single['audio_signature'] as String?;
    if (stopping()) return AutoLyricsTranscriptionOutcome.interrupted;

    final AsrTranscript transcript;
    try {
      transcript = await asr.transcribe(
        AsrRequest(
          songId: songId,
          audioPath: binding.single['file_path']! as String,
          audioSignature: signature,
          shouldStop: stopping,
        ),
      );
    } on AsrEngineUnavailable {
      return AutoLyricsTranscriptionOutcome.engineUnavailable;
    } on AsrCancelled {
      return AutoLyricsTranscriptionOutcome.interrupted;
    } on AsrEngineFailure catch (failure) {
      await _recordFailed(songId, failure.failureCode, signature);
      return AutoLyricsTranscriptionOutcome.failed;
    } catch (error) {
      await _recordFailed(songId, 'engineError', signature);
      rethrow;
    }
    if (stopping()) return AutoLyricsTranscriptionOutcome.interrupted;

    final result = gate.evaluate(transcript);
    return appDatabase.transaction((txn) async {
      final stamp = _now().toUtc().toIso8601String();
      final current = await SqliteLyricsProvenanceStore.readIn(txn, songId);
      if (MissingLyricsDetector.needFor(current) !=
          AutoLyricsNeed.transcription) {
        await SqliteAutoLyricsStatusStore.detectIn(txn, songId, current, stamp);
        return AutoLyricsTranscriptionOutcome.superseded;
      }
      final generated = result.decision == TranscriptionDecision.generated;
      if (generated) {
        final plain = TranscribedLyricsText.plain(result.lines);
        final synced = TranscribedLyricsText.synced(result.lines);
        LyricsText text(String value) => LyricsText(
          text: value,
          source: LyricsSource.generated,
          updatedAt: stamp,
          confidence: result.confidence,
        );
        final merged = LyricsRows.merge(
          songId: songId,
          existing: current,
          incoming: {
            ...text(plain).toColumns(LyricsTextKind.plain),
            ...text(synced).toColumns(LyricsTextKind.synced),
          },
          stamp: stamp,
        );
        bool stored(LyricsTextKind kind, String value) =>
            merged != null &&
            merged[kind.textColumn] == value &&
            merged[kind.sourceColumn] == LyricsSource.generated.name;
        if (!stored(LyricsTextKind.plain, plain) ||
            !stored(LyricsTextKind.synced, synced)) {
          await SqliteAutoLyricsStatusStore.detectIn(
            txn,
            songId,
            current,
            stamp,
          );
          return AutoLyricsTranscriptionOutcome.superseded;
        }
        await SqliteLyricsProvenanceStore.writeIn(
          txn,
          merged!,
          exists: current != null,
        );
      }
      final existing = await SqliteAutoLyricsStatusStore.readIn(txn, songId);
      await SqliteAutoLyricsStatusStore.writeIn(
        txn,
        AutoLyricsStatus(
          songId: songId,
          state: switch (result.decision) {
            TranscriptionDecision.generated => AutoLyricsState.generated,
            TranscriptionDecision.withheld => AutoLyricsState.withheld,
            TranscriptionDecision.instrumental =>
              AutoLyricsState.skippedInstrumental,
          },
          need: AutoLyricsNeed.transcription,
          method: AutoLyricsMethod.transcription,
          confidence: result.confidence,
          linesTotal: result.linesTotal,
          linesTimed: generated ? result.lines.length : 0,
          engine: transcript.engine,
          algorithmVersion: TranscriptionGate.algorithmVersion,
          audioSignature: signature,
          attempts: (existing?.attempts ?? 0) + 1,
          detectedAt: existing?.detectedAt ?? stamp,
          processedAt: stamp,
          updatedAt: stamp,
        ),
      );
      return switch (result.decision) {
        TranscriptionDecision.generated =>
          AutoLyricsTranscriptionOutcome.generated,
        TranscriptionDecision.withheld =>
          AutoLyricsTranscriptionOutcome.withheld,
        TranscriptionDecision.instrumental =>
          AutoLyricsTranscriptionOutcome.instrumental,
      };
    });
  }

  Future<void> _recordFailed(
    String songId,
    String failureCode,
    String? signature,
  ) => appDatabase.transaction((txn) async {
    final stamp = _now().toUtc().toIso8601String();
    final existing = await SqliteAutoLyricsStatusStore.readIn(txn, songId);
    await SqliteAutoLyricsStatusStore.writeIn(
      txn,
      AutoLyricsStatus(
        songId: songId,
        state: AutoLyricsState.failed,
        need: AutoLyricsNeed.transcription,
        method: AutoLyricsMethod.transcription,
        failureCode: failureCode,
        algorithmVersion: TranscriptionGate.algorithmVersion,
        audioSignature: signature,
        attempts: (existing?.attempts ?? 0) + 1,
        detectedAt: existing?.detectedAt ?? stamp,
        processedAt: stamp,
        updatedAt: stamp,
      ),
    );
  });
}
