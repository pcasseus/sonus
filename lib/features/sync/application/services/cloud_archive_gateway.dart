import '../../domain/models/cloud_archive_record.dart';

/// Result of a write that only applies when the cloud is as expected.
enum CloudArchiveWriteOutcome {
  /// Written; [CloudArchiveWriteResult.serverRevision] is the new revision.
  applied,

  /// Not written: the record already exists, or changed since it was read.
  conflict,
}

class CloudArchiveWriteResult {
  const CloudArchiveWriteResult(this.outcome, [this.serverRevision]);

  final CloudArchiveWriteOutcome outcome;
  final int? serverRevision;
}

/// The cloud side of the archive. Every write is keyed by a permanent
/// identity and is either insert-if-absent or compare-and-set, so a retry
/// after a lost response can never duplicate or overwrite.
abstract interface class CloudArchiveGateway {
  /// False when the server does not have the archive yet. The app then
  /// skips the archive and behaves as before.
  Future<bool> isAvailable();

  /// True when the server carries permanent deletion (migration
  /// 20261108000001: the library_deletion kind, final tombstones, empty
  /// deleted history). Until then deletions are neither sent nor allowed
  /// on a linked device.
  Future<bool> supportsPermanentDeletion();

  /// True when the server carries chart corrections (migration
  /// 20261208000001: the chart_correction kind, permanent once written).
  /// Until then corrections are never sent, and Chart Administration makes
  /// no changes on a signed-in device.
  Future<bool> supportsChartCorrections();

  /// True when the server carries Stage 2 moment records (migration
  /// 20261210000001: the moment_event, moment_rule_start and moment_wording
  /// kinds). Until then none of them is sent or read, exactly as before.
  Future<bool> supportsMomentRecords();

  /// App Update 1.6: whether the server carries Living Playlists, sleeve
  /// designs, exclusions and Sonus Base posts (intelligence_v1).
  Future<bool> supportsIntelligence();

  /// Every record of one kind, by key after [afterKey]. For a device that
  /// learned the kind after its pull cursor had already passed such
  /// records (an app update).
  Future<List<CloudArchiveRecord>> readKind({
    required String userId,
    required CloudArchiveKind kind,
    String? afterKey,
    required int limit,
  });

  /// Records changed after [after], oldest first.
  Future<List<CloudArchiveRecord>> readPage({
    required String userId,
    CloudArchiveCursor? after,
    required int limit,
  });

  /// The current cloud copies of [keys] of one kind.
  Future<List<CloudArchiveRecord>> fetch({
    required String userId,
    required CloudArchiveKind kind,
    required List<String> keys,
  });

  Future<CloudArchiveWriteResult> insertIfAbsent({
    required String userId,
    required CloudArchiveRecord record,
  });

  Future<CloudArchiveWriteResult> updateIfRevision({
    required String userId,
    required CloudArchiveRecord record,
    required int expectedServerRevision,
  });
}
