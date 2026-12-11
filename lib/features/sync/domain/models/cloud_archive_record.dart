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
  ///
  /// CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10): sent and read as
  /// chart_correction_v2, with chart_corrections_v2 only. Sonus 1.5 reads
  /// the v1 name, so it never sees (or applies) a correction it cannot
  /// work out the Moments effects of; the server's write gate
  /// (20261210000003, proposed) refuses every new v1 record.
  chartCorrection('chart_correction_v2', mutable: false),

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
  momentWording('moment_wording', mutable: false),

  /// CHART-ADMIN PHASE 3: one durable effect of a correction on the
  /// Moments (key: its slot, `<correction>|m:<moment>` or
  /// `<correction>|k:<achievement>`). The first copy in the cloud stands
  /// on every device, so every device shows the same official Moments.
  chartCorrectionEffect('chart_correction_effect', mutable: false),

  /// CHART-ADMIN PHASE 3: the Sonus 100 standing a correction's review
  /// showed (key: the correction id). The first copy stands.
  chartAuditStanding('chart_audit_standing', mutable: false),

  /// App Update 1.6: one Living Playlist's name and rules (key: its id).
  livingPlaylist('living_playlist', mutable: true),

  /// App Update 1.6: one playlist's sleeve design (key: the playlist's id,
  /// a Living Playlist's id or a Made by Sonus collection's key).
  playlistPresentation('playlist_presentation', mutable: true),

  /// App Update 1.6: the songs left out of one Living Playlist or
  /// collection by hand, as one list (key: its playlist key).
  playlistExclusions('playlist_exclusions', mutable: true),

  /// App Update 1.6: one published Sonus Base post (key: its id). Written
  /// once; the first copy stands, so every device tells it the same way.
  editorialPost('editorial_post', mutable: false);

  /// App Update 1.6: the kinds sent and read only with intelligence_v1
  /// (migration 20261211000001). No earlier version reads them.
  static const Set<CloudArchiveKind> intelligence = {
    livingPlaylist,
    playlistPresentation,
    playlistExclusions,
    editorialPost,
  };

  /// CHART-ADMIN PHASE 3: the correction kinds, sent and read only with
  /// chart_corrections_v2.
  static const Set<CloudArchiveKind> chartCorrections = {
    chartCorrection,
    chartCorrectionEffect,
    chartAuditStanding,
  };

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
