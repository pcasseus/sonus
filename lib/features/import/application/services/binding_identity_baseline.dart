import 'dart:developer' as developer;
import 'dart:io';

import '../../../../core/database/app_database.dart';
import '../../../../core/database/database_tables.dart';
import '../../../../core/database/library_mutation_coordinator.dart';
import '../../data/mappers/media_file_binding_row_mapper.dart';
import '../../domain/entities/media_file_binding.dart';
import '../../domain/services/audio_byte_source.dart';
import '../identity/audio_identity/audio_identity_reader.dart';
import '../identity/audio_identity/file_identity_reading.dart';
import '../identity/audio_identity/tag_fingerprint_reader.dart';

/// What [BindingIdentityBaseline.record] did. Only [recorded] wrote
/// anything.
enum BindingIdentityBaselineOutcome {
  /// The file's identity, size and time are now on its binding.
  recorded,

  /// The binding already has an identity; it is never replaced here.
  alreadyKnown,

  /// No binding links the song to that file.
  bindingNotFound,

  /// The file is missing, not permitted, or could not be read to the end.
  unreadable,

  /// The file's layout is not one the audio identity rules accept (non-MP3
  /// audio today).
  unsupportedAudio,

  /// The system does not report when the file last changed, so it could
  /// never be shown unchanged later.
  noModifiedTime,

  /// The file changed while it was being read.
  fileChanged,

  /// Another song's binding holds the same audio. Which song the audio
  /// belongs to is left to the library scan's identity rules.
  sharedWithAnotherSong,

  /// The binding changed between the read and the write (another file, an
  /// identity written by a scan, or removed).
  superseded,

  /// A restore is running or ran meanwhile.
  libraryBusy,

  /// Something unexpected failed; nothing was written.
  failed,
}

/// Records the audio identity of a binding that has none: the "first
/// sight" baseline a library scan takes since version 43, for one binding
/// (Sonus 1.7 identity repair).
///
/// Bindings made by Recovery's relink, or never rescanned since version 43,
/// have no `audio_signature`, so analysis of their songs cannot be cached.
/// This reads the file at the binding's path as it is now, read-only, and
/// writes only the identity columns, exactly as the scan's first sight
/// does: the tags are not re-applied, nothing is merged, queued for review
/// or for sync, and the song, its history and its file are never touched.
///
/// Conservative by construction:
/// - it never replaces an identity: the write requires the binding to have
///   none still, and to link the same song to the same path;
/// - a file that changes while it is read, cannot be read, or has no
///   reported modification time gets nothing;
/// - audio another song's binding already holds is not recorded, so one
///   audio never gains a second owner here;
/// - during or across a restore it writes nothing.
///
/// Idempotent and resumable: once recorded, the binding is no longer a
/// candidate, and an interrupted call has written nothing.
class BindingIdentityBaseline {
  BindingIdentityBaseline({
    required this.appDatabase,
    required this.openSource,
    this.reader = const AudioIdentityReader(),
    this.tagReader = const TagFingerprintReader(),
  });

  final AppDatabase appDatabase;
  final AudioByteSourceOpener openSource;
  final AudioIdentityReader reader;
  final TagFingerprintReader tagReader;

  /// Records the identity of the file at [filePath] on [songId]'s binding
  /// to it, if that binding has none. Never throws.
  Future<BindingIdentityBaselineOutcome> record({
    required String songId,
    required String filePath,
  }) async {
    final coordinator = appDatabase.mutationCoordinator;
    if (coordinator.isRestoreRequested) {
      return BindingIdentityBaselineOutcome.libraryBusy;
    }
    final generation = coordinator.restoreGeneration;
    try {
      final binding = await _bindingOf(songId, filePath);
      if (binding == null) {
        return BindingIdentityBaselineOutcome.bindingNotFound;
      }
      if (binding.audioSignature != null) {
        return BindingIdentityBaselineOutcome.alreadyKnown;
      }

      final (reading, problem) = await _readSteadily(filePath);
      if (reading == null) return problem!;

      return await appDatabase.transaction((txn) async {
        if (coordinator.restoreGeneration != generation) {
          return BindingIdentityBaselineOutcome.libraryBusy;
        }
        final identity = reading.identity!;
        final owners = await txn.query(
          DatabaseTables.mediaFileBindings,
          columns: ['id'],
          where:
              'song_id != ? AND (audio_signature = ? OR audio_full_hash = ?)',
          whereArgs: [songId, identity.signature, identity.fullHash],
          limit: 1,
        );
        if (owners.isNotEmpty) {
          _note('the audio is already another song\'s');
          return BindingIdentityBaselineOutcome.sharedWithAnotherSong;
        }
        final written = await txn.update(
          DatabaseTables.mediaFileBindings,
          reading.identityColumns(stored: binding),
          where:
              'id = ? AND song_id = ? AND file_path = ? '
              'AND audio_signature IS NULL',
          whereArgs: [binding.id, songId, binding.filePath],
        );
        return written == 1
            ? BindingIdentityBaselineOutcome.recorded
            : BindingIdentityBaselineOutcome.superseded;
      });
    } on LibraryMutationUnavailable {
      return BindingIdentityBaselineOutcome.libraryBusy;
    } catch (error, stackTrace) {
      _log('recording a binding\'s identity', error, stackTrace);
      return BindingIdentityBaselineOutcome.failed;
    }
  }

  Future<MediaFileBinding?> _bindingOf(String songId, String filePath) async {
    final db = await appDatabase.database;
    final rows = await db.query(
      DatabaseTables.mediaFileBindings,
      where: 'song_id = ? AND file_path = ?',
      whereArgs: [songId, filePath],
      orderBy: 'id ASC',
      limit: 1,
    );
    return rows.isEmpty ? null : MediaFileBindingRowMapper.fromRow(rows.single);
  }

  /// The file's identity, read only when its size and time are the same
  /// before and after the read; otherwise why there is none.
  Future<(FileIdentityReading?, BindingIdentityBaselineOutcome?)> _readSteadily(
    String filePath,
  ) async {
    final AudioByteSource? source;
    try {
      source = await openSource(filePath);
    } on FileSystemException {
      return (null, BindingIdentityBaselineOutcome.unreadable);
    }
    if (source == null) {
      return (null, BindingIdentityBaselineOutcome.unreadable);
    }

    final FileIdentityReading reading;
    try {
      final size = await source.length();
      final modifiedAt = await source.modifiedAt();
      if (modifiedAt == null) {
        return (null, BindingIdentityBaselineOutcome.noModifiedTime);
      }
      reading = await FileIdentityReading.read(
        source,
        reader: reader,
        tagReader: tagReader,
        knownSize: size,
        knownModifiedAt: modifiedAt,
      );
    } on FileSystemException {
      return (null, BindingIdentityBaselineOutcome.unreadable);
    } finally {
      await source.close();
    }
    if (reading.identity == null) {
      return (
        null,
        reading.failure == AudioIdentityFailure.unsupportedLayout
            ? BindingIdentityBaselineOutcome.unsupportedAudio
            : BindingIdentityBaselineOutcome.unreadable,
      );
    }

    // A fresh look, as some sources remember the state they first read.
    final (int, DateTime?)? after;
    try {
      after = await _stat(filePath);
    } on FileSystemException {
      return (null, BindingIdentityBaselineOutcome.unreadable);
    }
    if (after == null) return (null, BindingIdentityBaselineOutcome.unreadable);
    final unchanged =
        after.$1 == reading.fileSizeBytes &&
        after.$2 != null &&
        after.$2!.toUtc().isAtSameMomentAs(reading.modifiedAt!.toUtc());
    return unchanged
        ? (reading, null)
        : (null, BindingIdentityBaselineOutcome.fileChanged);
  }

  Future<(int, DateTime?)?> _stat(String filePath) async {
    final source = await openSource(filePath);
    if (source == null) return null;
    try {
      return (await source.length(), await source.modifiedAt());
    } finally {
      await source.close();
    }
  }

  /// Logs the failure's type only: never a path or a title.
  static void _log(String step, Object error, StackTrace stackTrace) =>
      developer.log(
        'Binding identity baseline failed while $step (${error.runtimeType})',
        name: 'sonus.import.binding_identity',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );

  static void _note(String what) => developer.log(
    'Binding identity baseline skipped: $what.',
    name: 'sonus.import.binding_identity',
  );
}
