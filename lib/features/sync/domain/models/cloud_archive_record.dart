import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Kinds of user-created and historical data kept in the cloud archive,
/// alongside the library tables.
enum CloudArchiveKind {
  playlist('playlist', mutable: true),
  listeningSession('listening_session', mutable: false),
  lyrics('lyrics', mutable: true),
  artworkCrop('artwork_crop', mutable: true),
  releaseClassification('release_classification', mutable: true),
  projectAssignment('project_assignment', mutable: true),
  allTimeMoment('all_time_moment', mutable: false),

  /// App Update 1.2: one permanent deletion or duplicate merge (ids only).
  /// Every device applies it, including one that connects later. Needs a
  /// server with the permanent_deletion_v1 capability.
  libraryDeletion('library_deletion', mutable: false),

  /// App Update 1.5 (B7 release hardening): one entry of the Chart
  /// Administration ledger (key: the correction id). Written once, never
  /// changed; an Undo is its own record. Needs a server with the
  /// chart_corrections_v1 capability (migration 20261208000001).
  chartCorrection('chart_correction', mutable: false),

  /// Stage 2 (Moments compatibility migration 20261210000001): one stored
  /// Moment Sonus 1.0 cannot read, or that no earlier version uploaded
  /// (MomentArchiveCompatibility), keyed by its deduplication key. Needs a
  /// server with the moment_records_v1 capability.
  momentEvent('moment_event', mutable: false),

  /// Stage 2: where one Moments rule started on the first device that
  /// recorded it (key: the rule's name). The first copy stands; a device
  /// adopts it only by MomentRulesActivation.reconcileStarts.
  momentRuleStart('moment_rule_start', mutable: false),

  /// Stage 2: the words one published story was first told with (key:
  /// MomentStoryWording.keyFor). The first copy stands, on every device.
  momentWording('moment_wording', mutable: false);

  /// The Stage 2 kinds, sent and read only with moment_records_v1.
  static const Set<CloudArchiveKind> momentRecords = {
    momentEvent,
    momentRuleStart,
    momentWording,
  };

  const CloudArchiveKind(this.wireName, {required this.mutable});

  /// The `kind` value stored in the cloud.
  final String wireName;

  /// Immutable records (listening history, all-time Moments) are written
  /// once and never changed; the first copy in the cloud stands.
  final bool mutable;

  static CloudArchiveKind? fromWire(String value) =>
      {for (final kind in values) kind.wireName: kind}[value];
}

/// One record of the cloud archive.
class CloudArchiveRecord {
  const CloudArchiveRecord({
    required this.kind,
    required this.key,
    required this.payload,
    required this.clientUpdatedAt,
    this.isDeleted = false,
    this.serverRevision,
    this.serverUpdatedAt,
  });

  final CloudArchiveKind kind;

  /// Permanent identity within its kind, such as a playlist or session id.
  final String key;

  /// The record's content, as plain JSON values.
  final Map<String, Object?> payload;

  /// When the content last changed on the device that wrote it.
  final DateTime clientUpdatedAt;

  /// Removed on some device. Never removes anything on another device.
  final bool isDeleted;

  final int? serverRevision;
  final DateTime? serverUpdatedAt;

  /// `kind:key`, the cloud's ordering id.
  String get recordId => '${kind.wireName}:$key';

  /// Equal for equal content, whichever device computed it.
  String get fingerprint => fingerprintOf(payload, isDeleted: isDeleted);

  static String fingerprintOf(
    Map<String, Object?> payload, {
    bool isDeleted = false,
  }) {
    final canonical = jsonEncode({
      'deleted': isDeleted,
      'payload': _canonical(payload),
    });
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  static Object? _canonical(Object? value) => switch (value) {
    final Map<String, Object?> map => {
      for (final key in map.keys.toList()..sort()) key: _canonical(map[key]),
    },
    final Map map => _canonical(Map<String, Object?>.from(map)),
    final List list => [for (final item in list) _canonical(item)],
    // JSON makes no difference between 1 and 1.0; neither may this.
    final double number when number == number.truncateToDouble() =>
      number.toInt(),
    _ => value,
  };
}

/// Where the archive pull has reached.
class CloudArchiveCursor {
  const CloudArchiveCursor({
    required this.serverUpdatedAt,
    required this.recordId,
  });

  final DateTime serverUpdatedAt;
  final String recordId;
}
