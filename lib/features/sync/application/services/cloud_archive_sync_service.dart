import 'dart:developer' as developer;

import 'package:uuid/uuid.dart';

import '../../../charts/application/services/moment_records_hold.dart';
import '../../domain/models/cloud_archive_record.dart';
import '../../domain/models/lyrics_archive_sync_gate.dart';
import 'cloud_archive_gateway.dart';
import 'sync_cancellation.dart';

enum CloudArchiveApplyOutcome {
  applied,

  /// Something the record refers to (a song, album, artist or artwork) is
  /// not on this device yet; it is applied on a later sync.
  missingDependencies,

  /// App Update 1.2: history (a listening session or an all-time Moment) of
  /// something the user permanently deleted, such as a play recorded by an
  /// older version of Sonus after the deletion. Not applied here, and
  /// removed from the cloud.
  deletedHere,
}

/// What this device last agreed with the cloud about one record.
class CloudArchiveState {
  const CloudArchiveState({
    required this.fingerprint,
    required this.serverRevision,
    this.pendingApply = false,
    this.cloudDeleted = false,
  });

  /// Fingerprint of the content both sides held when they last agreed.
  final String fingerprint;
  final int serverRevision;

  /// A newer cloud copy is waiting for local dependencies.
  final bool pendingApply;

  /// The record was removed on another device; it stays here, and is only
  /// sent again if it is changed here.
  final bool cloudDeleted;
}

abstract interface class CloudArchiveLocalStore {
  Future<List<CloudArchiveRecord>> collect();

  /// Whether a history record (a listening session or an all-time Moment)
  /// is missing because the user permanently deleted it here. A chart
  /// correction is judged by its song, from the cloud copy's [payload].
  Future<bool> deletedHere(
    CloudArchiveKind kind,
    String key, {
    Map<String, Object?>? payload,
  });

  /// Whether every cloud record of [kind] was read once on this device
  /// (see [CloudArchiveSyncService] on kinds added by an app update).
  Future<bool> caughtUp(String userId, CloudArchiveKind kind);

  Future<void> saveCaughtUp(String userId, CloudArchiveKind kind);

  /// Stage 2: forgets that [kind] was read once, so it is read again (a
  /// pass on a server without the kind's capability may let the pull
  /// cursor pass records of it).
  Future<void> forgetCaughtUp(String userId, CloudArchiveKind kind);

  Future<CloudArchiveApplyOutcome> apply(CloudArchiveRecord record);

  Future<void> duplicatePlaylist({
    required Map<String, Object?> payload,
    required String newId,
    required String newName,
  });

  Future<bool> artworkInCloud(String userId, String artworkId);

  Future<Map<String, CloudArchiveState>> states(String userId);

  Future<void> saveState(
    String userId,
    CloudArchiveKind kind,
    String key,
    CloudArchiveState state,
  );

  Future<CloudArchiveCursor?> cursor(String userId);

  Future<void> saveCursor(String userId, CloudArchiveCursor cursor);
}

/// Counts from one archive pass, for logs and tests.
class CloudArchiveSyncReport {
  int uploaded = 0;
  int downloaded = 0;
  int waitingForDependencies = 0;
  int conflictsKeptBoth = 0;
  int conflictsNewerWon = 0;

  /// History of something permanently deleted, removed from the cloud.
  int deletedHistoryRemoved = 0;
  bool skippedUnavailable = false;
}

typedef QueueLibraryUpload =
    Future<void> Function({required String userId, required String artworkId});

/// Keeps user-created and historical records in the cloud archive.
///
/// Push, retry what was waiting, then pull, every sync. Changes are found by comparing each
/// record's content with what this device last agreed with the cloud, so
/// no edit path can be missed. Writes are insert-if-absent or
/// compare-and-set on the server revision; a lost response is recognised
/// on retry and adopted.
///
/// Conflicts:
/// - listening sessions and all-time Moments are immutable: the first copy
///   stands and nothing is overwritten;
/// - a playlist changed on two devices is kept twice (this device's copy
///   is saved as "`name` (this device)"), so no song or order is lost;
/// - crops and organization: the most recent edit wins;
/// - lyrics: not uploaded while [LyricsArchiveSyncGate.uploadsEnabled] is
///   off; cloud copies are merged text by text, never replacing the
///   listener's edit or a better source (the store's rule).
/// Removals are recorded in the cloud, keeping the content, and never
/// remove anything on another device.
///
/// A backup restore does not change what this device last agreed with the
/// cloud, so after a restore the restored content is treated as this
/// device's current content; sync stays held for review until then.
///
/// Chart corrections (App Update 1.5, B7 release hardening) are sent only
/// to a server with the chart_corrections_v1 capability. They are
/// permanent once in the cloud: only an Undo (its own record) takes one
/// back. A correction missing here that the cloud still has (a restored
/// backup from before it) is brought back, unless its song was permanently
/// deleted here, when the cloud copy is emptied instead. A device updated
/// from a version that did not know corrections reads every one once,
/// since its pull cursor may already have passed them.
///
/// Stage 2 moment records (moment_event, moment_rule_start, moment_wording)
/// are sent and read only on a server with the moment_records_v1
/// capability; without it, this service behaves exactly as before Stage 2
/// for them (none sent, none applied), and they are read once again when
/// the capability is next present. Every one is history: the first copy
/// stands. A starting point or a story's words found already in the cloud
/// is applied here (the store keeps the earliest starting point for the
/// Moments rules to consider, and the cloud's words). While the first
/// catch-up of moment_event has not finished, milestone records wait
/// ([MomentRecordsHold]).
class CloudArchiveSyncService {
  CloudArchiveSyncService({
    required this._gateway,
    required this._store,
    required this._queueArtworkUpload,
    String Function()? newId,
    DateTime Function()? now,
    this.pageSize = 200,
    this.uploadLyrics = LyricsArchiveSyncGate.uploadsEnabled,
    this._momentRecordsHold,
  }) : _newId = newId ?? const Uuid().v4,
       _now = now ?? DateTime.now;

  final CloudArchiveGateway _gateway;
  final CloudArchiveLocalStore _store;
  final QueueLibraryUpload _queueArtworkUpload;
  final String Function() _newId;
  final DateTime Function() _now;
  final int pageSize;

  /// App Update 1.3: off by default ([LyricsArchiveSyncGate]). While off,
  /// no lyrics record is uploaded and no lyrics removal is recorded, so an
  /// older build can never receive (and strip) provenance. Lyrics records
  /// from the cloud are still applied under the store's guarded merge.
  final bool uploadLyrics;

  /// Whether this pass's server keeps history tombstones final and empty.
  bool _deletionSupported = false;

  /// Whether this pass's server takes chart corrections.
  bool _correctionsSupported = false;

  /// Whether this pass's server carries Stage 2 moment records.
  bool _momentsSupported = false;

  /// App Update 1.6: whether this pass's server carries intelligence_v1.
  bool _intelligenceSupported = false;

  final MomentRecordsHold? _momentRecordsHold;

  /// Whether [kind] may be sent or applied on this pass.
  bool _kindSupported(CloudArchiveKind kind) =>
      (!CloudArchiveKind.momentRecords.contains(kind) || _momentsSupported) &&
      (!CloudArchiveKind.chartCorrections.contains(kind) ||
          _correctionsSupported) &&
      (!CloudArchiveKind.intelligence.contains(kind) ||
          _intelligenceSupported);

  /// CHART-ADMIN PHASE 3: the kinds whose first cloud copy every device
  /// adopts in place of its own (another device may have worked out the
  /// same slot differently).
  static const _adopted = {
    CloudArchiveKind.momentRuleStart,
    CloudArchiveKind.momentWording,
    CloudArchiveKind.chartCorrectionEffect,
    CloudArchiveKind.chartAuditStanding,
  };

  Future<CloudArchiveSyncReport> synchronize(String userId) async {
    final report = CloudArchiveSyncReport();

    if (!await _gateway.isAvailable()) {
      report.skippedUnavailable = true;
      developer.log(
        'Cloud archive not available on this server; skipped.',
        name: 'sonus.sync.archive',
      );
      return report;
    }

    final deletionSupported = await _gateway.supportsPermanentDeletion();
    _deletionSupported = deletionSupported;
    _correctionsSupported = await _gateway.supportsChartCorrections();
    _momentsSupported = await _gateway.supportsMomentRecords();
    _intelligenceSupported = await _gateway.supportsIntelligence();
    if (!_intelligenceSupported) {
      // App Update 1.6: read them all again once the server carries them.
      for (final kind in CloudArchiveKind.intelligence) {
        if (await _store.caughtUp(userId, kind)) {
          await _store.forgetCaughtUp(userId, kind);
        }
      }
    }
    if (!_momentsSupported) {
      // Read them all again once the server carries them.
      for (final kind in CloudArchiveKind.momentRecords) {
        if (await _store.caughtUp(userId, kind)) {
          await _store.forgetCaughtUp(userId, kind);
        }
      }
    }
    final hold =
        _momentsSupported &&
        !await _store.caughtUp(userId, CloudArchiveKind.momentEvent);
    if (hold) _momentRecordsHold?.hold();
    try {
      await _push(userId, report, deletionSupported: deletionSupported);
      // Records left waiting by an earlier pass; the pull handles the rest.
      await _retryPending(userId, report);
      await _pull(userId, report);
      await _catchUp(userId, report);
    } finally {
      if (hold) _momentRecordsHold?.release();
    }
    return report;
  }

  Future<void> _push(
    String userId,
    CloudArchiveSyncReport report, {
    required bool deletionSupported,
  }) async {
    final states = await _store.states(userId);
    final local = await _store.collect();
    final seen = <String>{};
    // CHART-ADMIN PHASE 3: records agreed with the cloud during this pass.
    final agreedNow = <String>{};
    // Once this device adopts another device's effect, its later effects
    // for that achievement are worked out again: none is sent this pass.
    var effectsAdopted = false;
    final adopt = <CloudArchiveKind, List<String>>{};

    for (final record in local) {
      SyncCancellation.checkpoint();
      seen.add(record.recordId);
      // A server without permanent deletion would refuse the kind.
      if (record.kind == CloudArchiveKind.libraryDeletion &&
          !deletionSupported) {
        continue;
      }
      // A server without chart corrections would refuse the kind.
      if (record.kind == CloudArchiveKind.chartCorrection &&
          !_correctionsSupported) {
        continue;
      }
      if (record.kind == CloudArchiveKind.lyrics && !uploadLyrics) continue;
      // A server without moment records would refuse the kinds.
      if (!_kindSupported(record.kind)) continue;
      final state = states[record.recordId];
      if (state != null && state.pendingApply) continue;
      if (state != null && state.fingerprint == record.fingerprint) continue;
      if (state != null && !record.kind.mutable) {
        // CHART-ADMIN PHASE 3: an effect or standing worked out again here
        // (a restored backup without them) after the cloud agreed one: the
        // cloud's copy is put back, never this device's.
        if (record.kind == CloudArchiveKind.chartCorrectionEffect ||
            record.kind == CloudArchiveKind.chartAuditStanding) {
          (adopt[record.kind] ??= []).add(record.key);
        }
        continue;
      }
      if (record.kind == CloudArchiveKind.chartCorrectionEffect &&
          (effectsAdopted || !_effectReady(record, local, states, agreedNow))) {
        continue;
      }
      if (record.kind == CloudArchiveKind.chartAuditStanding &&
          !_agreedCorrection(record.key, states, agreedNow)) {
        continue;
      }

      if (!await _dependenciesInCloud(userId, record)) continue;

      final result = state == null
          ? await _gateway.insertIfAbsent(userId: userId, record: record)
          : await _gateway.updateIfRevision(
              userId: userId,
              record: record,
              expectedServerRevision: state.serverRevision,
            );

      if (result.outcome == CloudArchiveWriteOutcome.applied) {
        await _agree(userId, record, result.serverRevision!);
        agreedNow.add(record.recordId);
        report.uploaded++;
      } else {
        final adopted = await _resolve(userId, record, report);
        if (adopted != null) agreedNow.add(record.recordId);
        if (adopted == true &&
            record.kind == CloudArchiveKind.chartCorrectionEffect) {
          effectsAdopted = true;
        }
      }
    }
    for (final MapEntry(key: kind, value: keys) in adopt.entries) {
      for (final cloud in await _gateway.fetch(
        userId: userId,
        kind: kind,
        keys: keys,
      )) {
        SyncCancellation.checkpoint();
        await _download(userId, cloud, report);
      }
    }

    // Removed here since the last sync: marked removed in the cloud, which
    // keeps the content so it can still be recovered.
    final missing = <CloudArchiveKind, List<String>>{};
    for (final MapEntry(key: recordId, value: state) in states.entries) {
      SyncCancellation.checkpoint();
      if (seen.contains(recordId) || state.pendingApply || state.cloudDeleted) {
        continue;
      }
      final separator = recordId.indexOf(':');
      final kind = CloudArchiveKind.fromWire(recordId.substring(0, separator));
      if (kind == null || kind == CloudArchiveKind.libraryDeletion) continue;
      if (kind == CloudArchiveKind.lyrics && !uploadLyrics) continue;
      // A starting point is never removed from the cloud.
      if (!_kindSupported(kind) || kind == CloudArchiveKind.momentRuleStart) {
        continue;
      }
      final key = recordId.substring(separator + 1);
      // A correction, a Stage 2 Moment or a story's words missing here is
      // never removed from the cloud by its absence: it is applied again
      // (a restored backup from before it), or, when what it is about was
      // permanently deleted here, emptied in the cloud (by _download).
      if (CloudArchiveKind.chartCorrections.contains(kind)) {
        if (_correctionsSupported) (missing[kind] ??= []).add(key);
        continue;
      }
      if (kind == CloudArchiveKind.momentEvent ||
          kind == CloudArchiveKind.momentWording) {
        (missing[kind] ??= []).add(key);
        continue;
      }
      // History (listening, Moments) leaves the cloud only when the user
      // permanently deleted it here, and only on a server that keeps such
      // tombstones final and empty (App Update 1.2).
      final permanentlyDeleted =
          !kind.mutable &&
          deletionSupported &&
          await _store.deletedHere(kind, key);
      if (!kind.mutable && !permanentlyDeleted) continue;

      final cloud = (await _gateway.fetch(
        userId: userId,
        kind: kind,
        keys: [key],
      )).singleOrNull;
      // Changed elsewhere since: the pull below brings that version here.
      if (cloud == null || cloud.serverRevision != state.serverRevision) {
        continue;
      }

      final removal = CloudArchiveRecord(
        kind: kind,
        key: key,
        payload: permanentlyDeleted ? const {} : cloud.payload,
        isDeleted: true,
        clientUpdatedAt: _now().toUtc(),
      );
      final result = await _gateway.updateIfRevision(
        userId: userId,
        record: removal,
        expectedServerRevision: state.serverRevision,
      );
      if (result.outcome == CloudArchiveWriteOutcome.applied) {
        await _store.saveState(
          userId,
          kind,
          key,
          CloudArchiveState(
            fingerprint: state.fingerprint,
            serverRevision: result.serverRevision!,
            cloudDeleted: true,
          ),
        );
      }
    }

    for (final MapEntry(key: kind, value: keys) in missing.entries) {
      for (var start = 0; start < keys.length; start += pageSize) {
        final end = start + pageSize > keys.length
            ? keys.length
            : start + pageSize;
        for (final cloud in await _gateway.fetch(
          userId: userId,
          kind: kind,
          keys: keys.sublist(start, end),
        )) {
          SyncCancellation.checkpoint();
          await _download(userId, cloud, report);
        }
      }
    }
  }

  /// Reads every cloud record of each kind once on this device, by key,
  /// with the same rules as the pull. Two reasons (App Update 1.5, B7
  /// release hardening):
  /// - a device updated from a version that did not know a kind (chart
  ///   corrections) has a pull cursor that may already be past its records;
  /// - before 1.5 the pull read pages newest first, so a pull of more than
  ///   one page left older records behind.
  Future<void> _catchUp(String userId, CloudArchiveSyncReport report) async {
    Map<String, CloudArchiveRecord>? local;
    for (final kind in CloudArchiveKind.values) {
      if (!_kindSupported(kind)) continue;
      if (await _store.caughtUp(userId, kind)) continue;
      local ??= {
        for (final record in await _store.collect()) record.recordId: record,
      };
      String? after;
      while (true) {
        SyncCancellation.checkpoint();
        final page = await _gateway.readKind(
          userId: userId,
          kind: kind,
          afterKey: after,
          limit: pageSize,
        );
        if (page.isEmpty) break;
        final states = await _store.states(userId);
        for (final cloud in page) {
          SyncCancellation.checkpoint();
          after = cloud.key;
          final state = states[cloud.recordId];
          final here = local[cloud.recordId];
          // Already known here (agreed, or waiting for what it needs, which
          // _retryPending handles).
          final agreed =
              state != null && state.fingerprint == cloud.fingerprint;
          // Changed here and not yet sent: the push owns it, as in _pull.
          final changedHere =
              state != null &&
              here != null &&
              here.fingerprint != state.fingerprint;
          if (agreed || changedHere) continue;
          if (here != null && here.fingerprint == cloud.fingerprint) {
            await _agree(userId, cloud, cloud.serverRevision!);
          } else {
            await _download(userId, cloud, report);
          }
        }
        if (page.length < pageSize) break;
      }
      await _store.saveCaughtUp(userId, kind);
    }
  }

  /// A crop needs its images in the cloud first, or another device could
  /// not show it. Missing images are queued with the library upload.
  Future<bool> _dependenciesInCloud(
    String userId,
    CloudArchiveRecord record,
  ) async {
    if (record.kind != CloudArchiveKind.artworkCrop) return true;
    var ready = true;
    for (final column in ['source_artwork_id', 'output_artwork_id']) {
      final id = record.payload[column];
      if (id is! String) return false;
      if (!await _store.artworkInCloud(userId, id)) {
        await _queueArtworkUpload(userId: userId, artworkId: id);
        ready = false;
      }
    }
    return ready;
  }

  /// CHART-ADMIN PHASE 3: the ledger order every device shares (when a
  /// correction was made, then its id), from an effect's payload.
  static (String, String) _causeOrder(CloudArchiveRecord effect) => (
    '${effect.payload['cause_created_at_utc']}',
    '${effect.payload['cause_id']}',
  );

  static bool _before((String, String) a, (String, String) b) {
    final at = a.$1.compareTo(b.$1);
    return at < 0 || (at == 0 && a.$2.compareTo(b.$2) < 0);
  }

  bool _agreedCorrection(
    String correctionId,
    Map<String, CloudArchiveState> states,
    Set<String> agreedNow,
  ) {
    final id = '${CloudArchiveKind.chartCorrection.wireName}:$correctionId';
    final state = states[id];
    return agreedNow.contains(id) || (state != null && !state.pendingApply);
  }

  /// CHART-ADMIN PHASE 3: an effect is sent only once its correction is in
  /// the cloud, and after every earlier effect (ledger order) on the same
  /// achievement: the cloud never holds an effect another device could not
  /// place.
  bool _effectReady(
    CloudArchiveRecord effect,
    List<CloudArchiveRecord> local,
    Map<String, CloudArchiveState> states,
    Set<String> agreedNow,
  ) {
    final cause = effect.payload['cause_id'];
    if (cause is! String || !_agreedCorrection(cause, states, agreedNow)) {
      return false;
    }
    final key = effect.payload['achievement_key'];
    final order = _causeOrder(effect);
    for (final other in local) {
      if (other.kind != CloudArchiveKind.chartCorrectionEffect ||
          other.payload['achievement_key'] != key ||
          !_before(_causeOrder(other), order)) {
        continue;
      }
      final state = states[other.recordId];
      final agreed =
          agreedNow.contains(other.recordId) ||
          (state != null && !state.pendingApply);
      if (!agreed) return false;
    }
    return true;
  }

  /// The write was refused: the cloud already has a different copy.
  /// Returns whether this device took the cloud's copy (true), kept the
  /// same content (false), or nothing was settled (null).
  Future<bool?> _resolve(
    String userId,
    CloudArchiveRecord local,
    CloudArchiveSyncReport report,
  ) async {
    final cloud = (await _gateway.fetch(
      userId: userId,
      kind: local.kind,
      keys: [local.key],
    )).singleOrNull;
    if (cloud == null) return null; // Retried next sync.

    if (cloud.fingerprint == local.fingerprint) {
      // The same content, such as our own write whose response was lost.
      await _agree(userId, cloud, cloud.serverRevision!);
      return false;
    }

    if (_adopted.contains(local.kind)) {
      // Stage 2: the first copy stands on every device. Another device's
      // starting point is kept here for the Moments rules to consider; a
      // story's first words replace this device's. CHART-ADMIN PHASE 3:
      // so do a correction's effects and its standing.
      await _download(userId, cloud, report);
      return true;
    }

    if (!local.kind.mutable) {
      // Immutable: the first copy stands; nothing here is changed.
      await _agree(userId, cloud, cloud.serverRevision!);
      return false;
    }

    if (cloud.isDeleted ||
        (local.kind != CloudArchiveKind.playlist &&
            local.clientUpdatedAt.isAfter(cloud.clientUpdatedAt))) {
      // Edited here after the cloud copy (or brought back after a removal
      // elsewhere): this device's edit wins.
      final retry = await _gateway.updateIfRevision(
        userId: userId,
        record: local,
        expectedServerRevision: cloud.serverRevision!,
      );
      if (retry.outcome == CloudArchiveWriteOutcome.applied) {
        await _agree(userId, local, retry.serverRevision!);
        report.uploaded++;
        report.conflictsNewerWon++;
      }
      return false;
    }

    if (local.kind == CloudArchiveKind.playlist) {
      final name = local.payload['name'];
      await _store.duplicatePlaylist(
        payload: local.payload,
        newId: _newId(),
        newName: '${name is String ? name : 'Playlist'} (this device)',
      );
      report.conflictsKeptBoth++;
    } else {
      report.conflictsNewerWon++;
    }
    await _download(userId, cloud, report);
    return true;
  }

  Future<void> _pull(String userId, CloudArchiveSyncReport report) async {
    var cursor = await _store.cursor(userId);

    while (true) {
      SyncCancellation.checkpoint();
      final page = await _gateway.readPage(
        userId: userId,
        after: cursor,
        limit: pageSize,
      );
      if (page.isEmpty) return;

      final states = await _store.states(userId);
      final local = {
        for (final record in await _store.collect()) record.recordId: record,
      };

      for (final cloud in page) {
        SyncCancellation.checkpoint();
        if (!_kindSupported(cloud.kind)) {
          // Not read on this server (Stage 2 kinds without their
          // capability); read once again when it is present.
          cursor = CloudArchiveCursor(
            serverUpdatedAt: cloud.serverUpdatedAt!,
            recordId: cloud.recordId,
          );
          continue;
        }
        final state = states[cloud.recordId];
        final here = local[cloud.recordId];

        final alreadyAgreed =
            state != null &&
            !state.pendingApply &&
            state.fingerprint == cloud.fingerprint;
        final changedHere =
            state != null &&
            here != null &&
            here.fingerprint != state.fingerprint;

        if (!alreadyAgreed && !changedHere) {
          if (here != null && here.fingerprint == cloud.fingerprint) {
            await _agree(userId, cloud, cloud.serverRevision!);
          } else {
            await _download(userId, cloud, report);
          }
        }

        cursor = CloudArchiveCursor(
          serverUpdatedAt: cloud.serverUpdatedAt!,
          recordId: cloud.recordId,
        );
      }

      await _store.saveCursor(userId, cursor!);
      if (page.length < pageSize) return;
    }
  }

  Future<void> _retryPending(
    String userId,
    CloudArchiveSyncReport report,
  ) async {
    final pending = <CloudArchiveKind, List<String>>{};
    for (final MapEntry(key: recordId, value: state) in (await _store.states(
      userId,
    )).entries) {
      if (!state.pendingApply) continue;
      final separator = recordId.indexOf(':');
      final kind = CloudArchiveKind.fromWire(recordId.substring(0, separator));
      if (kind == null || !_kindSupported(kind)) continue;
      pending
          .putIfAbsent(kind, () => [])
          .add(recordId.substring(separator + 1));
    }

    for (final MapEntry(key: kind, value: keys) in pending.entries) {
      for (var start = 0; start < keys.length; start += pageSize) {
        final batch = keys.sublist(
          start,
          start + pageSize > keys.length ? keys.length : start + pageSize,
        );
        for (final cloud in await _gateway.fetch(
          userId: userId,
          kind: kind,
          keys: batch,
        )) {
          SyncCancellation.checkpoint();
          await _download(userId, cloud, report);
        }
      }
    }
  }

  /// Applies a cloud copy here. A removal never removes anything here.
  /// A live copy of history the user permanently deleted (for example a
  /// play an older version of Sonus recorded afterwards): it is removed from
  /// the cloud, emptied, so no device can receive it. On a server without
  /// permanent deletion it is only left unapplied here.
  Future<void> _removeDeletedHistory(
    String userId,
    CloudArchiveRecord cloud,
    CloudArchiveSyncReport report,
  ) async {
    var serverRevision = cloud.serverRevision!;
    var removed = false;
    if (_deletionSupported) {
      final result = await _gateway.updateIfRevision(
        userId: userId,
        record: CloudArchiveRecord(
          kind: cloud.kind,
          key: cloud.key,
          payload: const {},
          isDeleted: true,
          clientUpdatedAt: _now().toUtc(),
        ),
        expectedServerRevision: serverRevision,
      );
      if (result.outcome == CloudArchiveWriteOutcome.applied) {
        serverRevision = result.serverRevision!;
        removed = true;
        report.deletedHistoryRemoved++;
      }
    }
    await _store.saveState(
      userId,
      cloud.kind,
      cloud.key,
      CloudArchiveState(
        fingerprint: cloud.fingerprint,
        serverRevision: serverRevision,
        cloudDeleted: removed,
      ),
    );
  }

  Future<void> _download(
    String userId,
    CloudArchiveRecord cloud,
    CloudArchiveSyncReport report,
  ) async {
    if (cloud.isDeleted) {
      final here = (await _store.collect())
          .where((r) => r.recordId == cloud.recordId)
          .firstOrNull;
      await _store.saveState(
        userId,
        cloud.kind,
        cloud.key,
        CloudArchiveState(
          // Kept here as it is, and only sent again if it changes.
          fingerprint: here?.fingerprint ?? cloud.fingerprint,
          serverRevision: cloud.serverRevision!,
          cloudDeleted: true,
        ),
      );
      return;
    }

    final outcome = await _store.apply(cloud);
    if (outcome == CloudArchiveApplyOutcome.deletedHere) {
      await _removeDeletedHistory(userId, cloud, report);
      return;
    }
    final waiting = outcome == CloudArchiveApplyOutcome.missingDependencies;
    await _store.saveState(
      userId,
      cloud.kind,
      cloud.key,
      CloudArchiveState(
        fingerprint: cloud.fingerprint,
        serverRevision: cloud.serverRevision!,
        pendingApply: waiting,
      ),
    );
    if (waiting) {
      report.waitingForDependencies++;
    } else {
      report.downloaded++;
    }
  }

  Future<void> _agree(
    String userId,
    CloudArchiveRecord record,
    int serverRevision,
  ) => _store.saveState(
    userId,
    record.kind,
    record.key,
    CloudArchiveState(
      fingerprint: record.fingerprint,
      serverRevision: serverRevision,
    ),
  );
}
