/// Stage 2 (Moments compatibility migration): the names a Moments rule's
/// start is kept under outside this device's preferences (the
/// `moment_rule_starts` table, so local backups carry it, and the cloud
/// archive's `moment_rule_start` kind).
abstract final class MomentRuleStartNames {
  /// The SN-50 refined rules (only builds with the approval define).
  static const String rulesActivated = 'rules_activated';

  /// Refined catalog [version] (2 or later).
  static String refinedCatalog(int version) => 'refined_catalog_v$version';

  static const String devicePolish = 'device_polish';
  static const String chronicle = 'chronicle_1_1';
  static const String dominance = 'dominance_1_2';
  static const String jointControl = 'joint_control_1_2';
  static const String newReleaseDebuts = 'new_release_debuts_1_3';
  static const String milestoneCadence = 'milestone_cadence_1_5';
  static const String milestoneRecords = 'milestone_records_1_5';

  /// Starts that only decide what is recorded, never how a story reads:
  /// their stories are restored as stored rows, so another device's
  /// earlier start is kept on record but never adopted here (adopting it
  /// would record, late, what this install never told: a backfill).
  static const Set<String> recordingOnly = {
    dominance,
    jointControl,
    milestoneRecords,
  };

  /// Every name this build knows, for catalog versions up to [catalogVersion].
  static Set<String> known(int catalogVersion) => {
    rulesActivated,
    for (var version = 2; version <= catalogVersion; version++)
      refinedCatalog(version),
    devicePolish,
    chronicle,
    dominance,
    jointControl,
    newReleaseDebuts,
    milestoneCadence,
    milestoneRecords,
  };
}

/// The local, backed-up copy of this install's starts (Stage 2). The
/// device preferences stay the source of truth; this table mirrors them,
/// and is where a restored backup or the cloud archive leaves another
/// device's start for MomentRulesActivation.reconcileStarts to consider.
abstract interface class MomentRuleStartMirror {
  /// Every stored start, by name, as stored (UTC ISO-8601).
  Future<Map<String, String>> readAll();

  /// Stores [fromUtc] for [name] only while the stored value is still
  /// [expected] (null: none stored), so a restore in between is never
  /// overwritten.
  Future<void> replace(String name, String fromUtc, {String? expected});

  /// Whether this install holds a Moment that occurred at or after [from]
  /// and before [to].
  Future<bool> momentsBetween(DateTime from, DateTime to);
}

/// Where this install began keeping the words of every story it shows
/// (Stage 2), recorded once at the first run of a Stage 2 build:
/// device-local, never backed up or synced. An instant only when the
/// install held no Moment then (a fresh install): every story shown here
/// since keeps its words, so moving a start recorded at or after it
/// earlier can never re-word a story shown here. [notFresh] when it held
/// Moments (an update: they may have been shown in words never kept).
abstract interface class MomentWordingStartStore {
  /// Recorded instead of an instant by an install that already held
  /// Moments.
  static const String notFresh = 'held-moments';

  Future<String?> readWordingSnapshotsStart();

  Future<void> writeWordingSnapshotsStart(String fromUtc);
}
