import 'dart:convert';
import 'dart:io';

import 'package:sonus_next/features/sync/application/services/cloud_archive_gateway.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

/// An in-memory archive with the server's rules: rows owned per account,
/// permanent keys, insert-if-absent, compare-and-set on the revision and
/// ordered reads.
class InMemoryCloudArchive implements CloudArchiveGateway {
  final _accounts = <String, Map<String, CloudArchiveRecord>>{};
  bool available = true;
  int writes = 0;

  /// Applies the next write but loses its response.
  bool loseNextResponse = false;

  var _clock = DateTime.utc(2026, 10, 1);

  /// The rows one account owns, by `kind:key`.
  Map<String, CloudArchiveRecord> rowsFor(String userId) =>
      _accounts.putIfAbsent(userId, () => {});

  CloudArchiveWriteResult _store(
    String userId,
    CloudArchiveRecord record,
    int revision,
  ) {
    _clock = _clock.add(const Duration(seconds: 1));
    rowsFor(userId)[record.recordId] = CloudArchiveRecord(
      kind: record.kind,
      key: record.key,
      payload: Map<String, Object?>.from(
        jsonDecode(jsonEncode(record.payload)) as Map,
      ),
      clientUpdatedAt: record.clientUpdatedAt,
      isDeleted: record.isDeleted,
      serverRevision: revision,
      serverUpdatedAt: _clock,
    );
    writes++;
    if (loseNextResponse) {
      loseNextResponse = false;
      throw const SocketException('response lost');
    }
    return CloudArchiveWriteResult(CloudArchiveWriteOutcome.applied, revision);
  }

  @override
  Future<bool> isAvailable() async => available;

  /// Whether this fake server carries permanent deletion (20261108000001).
  bool supportsDeletion = false;

  @override
  Future<bool> supportsPermanentDeletion() async => supportsDeletion;

  /// Whether this fake server carries chart corrections (20261208000001).
  /// Without it, a chart_correction write is refused, as the kind check
  /// refuses it.
  bool supportsCorrections = false;

  @override
  Future<bool> supportsChartCorrections() async => supportsCorrections;

  /// Whether this fake server carries Stage 2 moment records
  /// (20261210000001). Without it, their writes are refused, as the kind
  /// check refuses them.
  bool supportsMoments = false;

  @override
  Future<bool> supportsMomentRecords() async => supportsMoments;

  /// App Update 1.6: whether this fake server carries intelligence_v1
  /// (20261211000001); without it, those writes are refused.
  bool supportsIntelligenceRecords = false;

  @override
  Future<bool> supportsIntelligence() async => supportsIntelligenceRecords;

  void _checkKind(CloudArchiveRecord record) {
    if (CloudArchiveKind.chartCorrections.contains(record.kind) &&
        !supportsCorrections) {
      throw StateError('kind check: ${record.kind.wireName}');
    }
    if (CloudArchiveKind.momentRecords.contains(record.kind) &&
        !supportsMoments) {
      throw StateError('kind check: ${record.kind.wireName}');
    }
    if (CloudArchiveKind.intelligence.contains(record.kind) &&
        !supportsIntelligenceRecords) {
      throw StateError('kind check: ${record.kind.wireName}');
    }
  }

  @override
  Future<List<CloudArchiveRecord>> readKind({
    required String userId,
    required CloudArchiveKind kind,
    String? afterKey,
    required int limit,
  }) async {
    final keys = [
      for (final r in rowsFor(userId).values)
        if (r.kind == kind &&
            (afterKey == null || r.key.compareTo(afterKey) > 0))
          r,
    ]..sort((a, b) => a.key.compareTo(b.key));
    return keys.take(limit).toList();
  }

  @override
  Future<List<CloudArchiveRecord>> readPage({
    required String userId,
    CloudArchiveCursor? after,
    required int limit,
  }) async {
    final ordered = rowsFor(userId).values.toList()
      ..sort((a, b) {
        final at = a.serverUpdatedAt!.compareTo(b.serverUpdatedAt!);
        return at != 0 ? at : a.recordId.compareTo(b.recordId);
      });
    return ordered
        .where(
          (r) =>
              after == null ||
              r.serverUpdatedAt!.isAfter(after.serverUpdatedAt) ||
              (r.serverUpdatedAt == after.serverUpdatedAt &&
                  r.recordId.compareTo(after.recordId) > 0),
        )
        .take(limit)
        .toList();
  }

  @override
  Future<List<CloudArchiveRecord>> fetch({
    required String userId,
    required CloudArchiveKind kind,
    required List<String> keys,
  }) async => [
    for (final key in keys) ?rowsFor(userId)['${kind.wireName}:$key'],
  ];

  @override
  Future<CloudArchiveWriteResult> insertIfAbsent({
    required String userId,
    required CloudArchiveRecord record,
  }) async {
    _checkKind(record);
    if (rowsFor(userId).containsKey(record.recordId)) {
      return const CloudArchiveWriteResult(CloudArchiveWriteOutcome.conflict);
    }
    return _store(userId, record, 1);
  }

  @override
  Future<CloudArchiveWriteResult> updateIfRevision({
    required String userId,
    required CloudArchiveRecord record,
    required int expectedServerRevision,
  }) async {
    _checkKind(record);
    final current = rowsFor(userId)[record.recordId];
    if (current == null || current.serverRevision != expectedServerRevision) {
      return const CloudArchiveWriteResult(CloudArchiveWriteOutcome.conflict);
    }
    // A starting point is permanent (20261210000001).
    if (record.kind == CloudArchiveKind.momentRuleStart &&
        (record.isDeleted || current.fingerprint != record.fingerprint)) {
      throw StateError('A Moments starting point is permanent.');
    }
    // The server's rules for corrections (20261208000001) and published
    // Moments (20261210000001).
    if (record.kind == CloudArchiveKind.chartCorrection ||
        record.kind == CloudArchiveKind.momentEvent ||
        record.kind == CloudArchiveKind.momentWording) {
      if (current.isDeleted && !record.isDeleted) {
        throw StateError('A deleted archive record cannot be restored.');
      }
      if (record.isDeleted && record.payload.isNotEmpty) {
        throw StateError('A deleted archive record keeps no content.');
      }
      if (!current.isDeleted &&
          !record.isDeleted &&
          current.fingerprint != record.fingerprint) {
        throw StateError('A published record cannot be changed.');
      }
    }
    return _store(userId, record, expectedServerRevision + 1);
  }
}
