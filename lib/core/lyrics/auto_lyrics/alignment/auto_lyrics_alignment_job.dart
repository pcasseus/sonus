import '../../../database/app_database.dart';
import '../../../database/database_tables.dart';
import '../../lyrics_provenance.dart';
import '../../sqlite_lyrics_provenance_store.dart';
import '../auto_lyrics_status.dart';
import '../missing_lyrics_detector.dart';
import '../sqlite_auto_lyrics_status_store.dart';
import 'asr_word_timestamps.dart';
import 'lyrics_aligner.dart';

/// What one alignment run did.
enum AutoLyricsAlignmentOutcome {
  /// No recognition engine on this device: nothing was read or recorded.
  engineUnavailable,

  /// The song does not need timing (it has usable synchronised lyrics, or
  /// no trusted plain text): nothing was recorded.
  notNeeded,

  /// The song has no available audio file: nothing was recorded.
  noAudio,

  /// Generated synchronised text was stored, with its status.
  generated,

  /// The result was gated as unreliable: nothing stored but the status.
  withheld,

  /// The engine failed: recorded as failed.
  failed,

  /// The lyrics changed while the engine ran (new text, or better
  /// synchronised lyrics arrived): nothing was stored; detection ran again.
  superseded,

  /// Asked to stop (`shouldStop`) before anything was recorded: nothing was
  /// stored and the status is unchanged, so the song can run again.
  interrupted,
}

/// Sonus 1.7 AutoLyrics, AL2: times one song's trusted plain text and
/// stores the result as `generated` synchronised text through the same
/// precedence rule as every other writer ([LyricsRows.merge]), so it never
/// replaces the listener's, an official or any imported text. The status
/// and the text are written in one transaction.
///
/// Runs only when asked; nothing here schedules work (AL4 waits for the
/// D6 amendment and the native engine). Recognition happens on the device
/// through [asr]; nothing is uploaded.
class AutoLyricsAlignmentJob {
  AutoLyricsAlignmentJob({
    required this.appDatabase,
    required this.asr,
    this.aligner = const LyricsAligner(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final AppDatabase appDatabase;
  final AsrWordTimestampProvider asr;
  final LyricsAligner aligner;
  final DateTime Function() _now;

  /// Aligns [songId]. [shouldStop] is asked before recognition starts,
  /// handed to the engine ([AsrRequest.shouldStop]) so recognition itself
  /// stops cooperatively, and asked again before anything is stored; when
  /// it answers true the run ends as [AutoLyricsAlignmentOutcome.interrupted]
  /// and records nothing.
  Future<AutoLyricsAlignmentOutcome> run(
    String songId, {
    bool Function()? shouldStop,
  }) async {
    bool stopping() => shouldStop?.call() ?? false;
    if (!asr.isAvailable) return AutoLyricsAlignmentOutcome.engineUnavailable;
    final db = await appDatabase.database;
    final lyrics = await SqliteLyricsProvenanceStore.readIn(db, songId);
    final text = MissingLyricsDetector.trustedPlainText(lyrics);
    if (MissingLyricsDetector.needFor(lyrics) != AutoLyricsNeed.timing ||
        text == null) {
      return AutoLyricsAlignmentOutcome.notNeeded;
    }
    final binding = await db.query(
      DatabaseTables.mediaFileBindings,
      columns: ['file_path', 'audio_signature'],
      where: 'song_id = ? AND is_available = 1',
      whereArgs: [songId],
      orderBy: 'updated_at DESC, id',
      limit: 1,
    );
    if (binding.isEmpty) return AutoLyricsAlignmentOutcome.noAudio;
    final signature = binding.single['audio_signature'] as String?;
    final textHash = SqliteAutoLyricsStatusStore.textHash(text);
    if (stopping()) return AutoLyricsAlignmentOutcome.interrupted;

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
      return AutoLyricsAlignmentOutcome.engineUnavailable;
    } on AsrCancelled {
      return AutoLyricsAlignmentOutcome.interrupted;
    } on AsrEngineFailure catch (failure) {
      await _record(
        songId,
        state: AutoLyricsState.failed,
        failureCode: failure.failureCode,
        signature: signature,
        textHash: textHash,
      );
      return AutoLyricsAlignmentOutcome.failed;
    } catch (error) {
      await _record(
        songId,
        state: AutoLyricsState.failed,
        failureCode: 'engineError',
        signature: signature,
        textHash: textHash,
      );
      rethrow;
    }
    if (stopping()) return AutoLyricsAlignmentOutcome.interrupted;

    final result = aligner.align(
      lyricsText: text,
      recognised: transcript.words,
    );
    return appDatabase.transaction((txn) async {
      final stamp = _now().toUtc().toIso8601String();
      final current = await SqliteLyricsProvenanceStore.readIn(txn, songId);
      final currentText = MissingLyricsDetector.trustedPlainText(current);
      if (currentText == null ||
          SqliteAutoLyricsStatusStore.textHash(currentText) != textHash ||
          MissingLyricsDetector.needFor(current) != AutoLyricsNeed.timing) {
        await SqliteAutoLyricsStatusStore.detectIn(txn, songId, current, stamp);
        return AutoLyricsAlignmentOutcome.superseded;
      }
      final lrc = result.lrc;
      if (lrc != null) {
        final merged = LyricsRows.merge(
          songId: songId,
          existing: current,
          incoming: LyricsText(
            text: lrc,
            source: LyricsSource.generated,
            updatedAt: stamp,
            confidence: result.confidence,
          ).toColumns(LyricsTextKind.synced),
          stamp: stamp,
        );
        if (merged == null ||
            merged[LyricsTextKind.synced.textColumn] != lrc ||
            merged[LyricsTextKind.synced.sourceColumn] !=
                LyricsSource.generated.name) {
          await SqliteAutoLyricsStatusStore.detectIn(
            txn,
            songId,
            current,
            stamp,
          );
          return AutoLyricsAlignmentOutcome.superseded;
        }
        await SqliteLyricsProvenanceStore.writeIn(
          txn,
          merged,
          exists: current != null,
        );
      }
      final existing = await SqliteAutoLyricsStatusStore.readIn(txn, songId);
      await SqliteAutoLyricsStatusStore.writeIn(
        txn,
        AutoLyricsStatus(
          songId: songId,
          state: lrc != null
              ? AutoLyricsState.generated
              : AutoLyricsState.withheld,
          need: AutoLyricsNeed.timing,
          method: AutoLyricsMethod.alignment,
          confidence: result.confidence,
          linesTotal: result.linesTotal,
          linesTimed: lrc != null ? result.linesTimed : 0,
          engine: transcript.engine,
          algorithmVersion: LyricsAligner.algorithmVersion,
          audioSignature: signature,
          sourceTextHash: textHash,
          attempts: (existing?.attempts ?? 0) + 1,
          detectedAt: existing?.detectedAt ?? stamp,
          processedAt: stamp,
          updatedAt: stamp,
        ),
      );
      return lrc != null
          ? AutoLyricsAlignmentOutcome.generated
          : AutoLyricsAlignmentOutcome.withheld;
    });
  }

  Future<void> _record(
    String songId, {
    required AutoLyricsState state,
    String? failureCode,
    String? signature,
    String? textHash,
  }) => appDatabase.transaction((txn) async {
    final stamp = _now().toUtc().toIso8601String();
    final existing = await SqliteAutoLyricsStatusStore.readIn(txn, songId);
    await SqliteAutoLyricsStatusStore.writeIn(
      txn,
      AutoLyricsStatus(
        songId: songId,
        state: state,
        need: AutoLyricsNeed.timing,
        method: AutoLyricsMethod.alignment,
        failureCode: failureCode,
        algorithmVersion: LyricsAligner.algorithmVersion,
        audioSignature: signature,
        sourceTextHash: textHash,
        attempts: (existing?.attempts ?? 0) + 1,
        detectedAt: existing?.detectedAt ?? stamp,
        processedAt: stamp,
        updatedAt: stamp,
      ),
    );
  });
}
