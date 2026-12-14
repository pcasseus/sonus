import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../../../core/audio/analysis_cache/audio_content_identity.dart';
import '../../../../../core/database/app_database.dart';
import '../../../../../core/database/database_tables.dart';
import '../../../../import/application/identity/audio_identity/audio_identity_reader.dart';
import '../../../../import/domain/services/audio_byte_source.dart';
import 'track_analysis_result.dart';

/// How a queued recording can be analysed now.
sealed class TrackSourceResolution {
  const TrackSourceResolution();
}

/// The file is there. [identity] is its cache key, or null when it has
/// none it can be trusted with (no signature, as for non-MP3 audio today;
/// or a file changed since its library scan): then it is analysed for this
/// session only. [sizeBytes] and [modifiedAt] are its state now.
@immutable
final class ResolvedTrackSource extends TrackSourceResolution {
  const ResolvedTrackSource({
    required this.identity,
    required this.sizeBytes,
    required this.modifiedAt,
  });

  final AudioContentIdentity? identity;
  final int sizeBytes;
  final DateTime? modifiedAt;
}

/// The file cannot be analysed now.
@immutable
final class UnavailableTrackSource extends TrackSourceResolution {
  const UnavailableTrackSource(this.reason);

  final TrackAnalysisUnavailableReason reason;
}

/// Finds a queued recording's cache identity from its existing library
/// binding (F1-1 `AudioContentIdentity.fromBinding`), checked against the
/// file as it is now. Read-only: it never writes the binding, rescans or
/// computes a new fingerprint, so a changed file stays uncached until the
/// library itself rescans it.
class TrackSourceResolver {
  TrackSourceResolver({required this._database, required this._openSource});

  final AppDatabase _database;
  final AudioByteSourceOpener _openSource;

  Future<TrackSourceResolution> resolve(TrackAnalysisRequest request) async {
    if (request.filePath.trim().isEmpty) {
      return const UnavailableTrackSource(
        TrackAnalysisUnavailableReason.noFile,
      );
    }

    final (int, DateTime?) stat;
    try {
      final source = await _openSource(request.filePath);
      if (source == null) {
        return const UnavailableTrackSource(
          TrackAnalysisUnavailableReason.sourceMissing,
        );
      }
      try {
        stat = (await source.length(), await source.modifiedAt());
      } finally {
        await source.close();
      }
    } on FileSystemException catch (error) {
      return UnavailableTrackSource(_fileSystemReason(error));
    } catch (error, stackTrace) {
      _log('reading the file state of $request', error, stackTrace);
      return const UnavailableTrackSource(
        TrackAnalysisUnavailableReason.sourceMissing,
      );
    }

    return ResolvedTrackSource(
      identity: await _identity(request, stat.$1, stat.$2),
      sizeBytes: stat.$1,
      modifiedAt: stat.$2,
    );
  }

  Future<AudioContentIdentity?> _identity(
    TrackAnalysisRequest request,
    int sizeBytes,
    DateTime? modifiedAt,
  ) async {
    // A file whose time the system does not report cannot be shown to be
    // unchanged since its scan.
    if (modifiedAt == null) return null;
    try {
      final db = await _database.database;
      final rows = await db.query(
        DatabaseTables.mediaFileBindings,
        columns: [
          'file_path',
          'audio_signature',
          'audio_full_hash',
          'signature_version',
          'file_size_bytes',
          'modified_at',
        ],
        where: 'song_id = ?',
        whereArgs: [request.songId],
      );
      final binding = rows
          .where((row) => row['file_path'] == request.filePath)
          .firstOrNull;
      if (binding == null) return null;
      final recordedAt = binding['modified_at'];
      return AudioContentIdentity.fromBinding(
        audioSignature: binding['audio_signature'] as String?,
        audioFullHash: binding['audio_full_hash'] as String?,
        signatureVersion: binding['signature_version'] as int?,
        currentSignatureVersion: AudioIdentity.currentVersion,
        recordedSizeBytes: binding['file_size_bytes'] as int?,
        recordedModifiedAt: recordedAt is String
            ? DateTime.tryParse(recordedAt)
            : null,
        currentSizeBytes: sizeBytes,
        currentModifiedAt: modifiedAt,
      );
    } catch (error, stackTrace) {
      // Without a trusted identity the recording is still analysed, for
      // this session only; it is never stored under a guessed key.
      _log('reading the binding of $request', error, stackTrace);
      return null;
    }
  }

  static TrackAnalysisUnavailableReason _fileSystemReason(
    FileSystemException error,
  ) {
    final code = error.osError?.errorCode;
    // EACCES/EPERM on Android and Linux; ERROR_ACCESS_DENIED on Windows.
    return code == 13 || code == 1 || code == 5
        ? TrackAnalysisUnavailableReason.permissionDenied
        : TrackAnalysisUnavailableReason.sourceMissing;
  }

  static void _log(String step, Object error, StackTrace stackTrace) =>
      developer.log(
        'Track analysis: $step failed.',
        name: 'sonus.track_analysis',
        error: error,
        stackTrace: stackTrace,
      );
}
