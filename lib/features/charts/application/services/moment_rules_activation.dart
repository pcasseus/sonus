// ignore_for_file: prefer_initializing_formals

import 'dart:developer' as developer;

import '../../domain/moments/chart_moment_rules.dart';
import 'moment_rule_starts.dart';

typedef MomentRulesActivationNow = DateTime Function();

/// Where the SN-50 Moments rules activation instant is kept.
abstract interface class MomentRulesActivationStore {
  /// Null until an approved build has recorded one.
  Future<String?> read();

  Future<void> write(String activatedAtUtc);

  /// Where refined catalog [version] (2 or later) started on this install;
  /// null until a build carrying it has recorded one (SN-50 R-V).
  Future<String?> readCatalogStart(int version);

  Future<void> writeCatalogStart(int version, String fromUtc);
}

/// Where the climb wording revision's start is kept (SN-50 device polish).
abstract interface class MomentDevicePolishStore {
  /// Null until a build carrying the wording has recorded one.
  Future<String?> readDevicePolishStart();

  Future<void> writeDevicePolishStart(String fromUtc);
}

/// Where the App Update 1.1 Moments chronicle's start is kept.
abstract interface class MomentChronicleStore {
  /// Null until a build carrying the chronicle has recorded one.
  Future<String?> readChronicleStart();

  Future<void> writeChronicleStart(String fromUtc);
}

/// Where artist-dominance Moments start (App Update 1.2, REF-19).
abstract interface class MomentDominanceStore {
  /// Null until a build carrying them has recorded one.
  Future<String?> readDominanceStart();

  Future<void> writeDominanceStart(String fromUtc);
}

/// Where joint chart control Moments start (App Update 1.2, REF-19): their
/// own start, so approving them later never reaches back to weeks since
/// the artist-dominance start.
abstract interface class MomentJointControlStore {
  /// Null until a build carrying them has recorded one.
  Future<String?> readJointControlStart();

  Future<void> writeJointControlStart(String fromUtc);
}

/// Where App Update 1.3 new-release debut stories start: their own start,
/// recorded on the first run of a build whose new-release wording is
/// approved, so approving them never reaches back to earlier debuts.
abstract interface class MomentNewReleaseDebutStore {
  /// Null until a build carrying them has recorded one.
  Future<String?> readNewReleaseDebutsStart();

  Future<void> writeNewReleaseDebutsStart(String fromUtc);
}

/// Where App Update 1.5 song stream milestones (25, 50, then every 50)
/// start: their own start, recorded on the first run of a build carrying
/// them, so a total reached before it keeps the earlier cadence.
abstract interface class MomentMilestoneCadenceStore {
  /// Null until a build carrying them has recorded one.
  Future<String?> readMilestoneCadenceStart();

  Future<void> writeMilestoneCadenceStart(String fromUtc);
}

/// Where App Update 1.5 milestone records (album-edition track milestones
/// and completions, Deluxe-exclusive tracks, artist speed records) start:
/// their own start, recorded on the first run of a build whose lines are
/// approved (owner approval 2026-12-09), so nothing that happened before
/// that build is told late.
abstract interface class MomentMilestoneRecordsStore {
  /// Null until a build carrying them has recorded one.
  Future<String?> readMilestoneRecordsStart();

  Future<void> writeMilestoneRecordsStart(String fromUtc);
}

/// Decides which Moments rules this run uses (SN-50 R2).
///
/// Only a build compiled with
/// `--dart-define=SONUS_MOMENTS_REFINED_APPROVED=true` can activate the new
/// rules; installing or launching any other build never does. On its first
/// run an approved build records the activation instant once: later runs
/// read it back and never move it. The instant is durable before any rules
/// that depend on it are returned, so a run that ends before it is saved
/// publishes nothing under the new rules.
///
/// Storage that has lost the instant (reinstall, cleared or restored
/// preferences without it) gets a new one at that run's time: only later
/// Moments follow the new rules, never earlier ones. The instant is never
/// derived from listening or Moments data.
class MomentRulesActivation {
  MomentRulesActivation({
    required MomentRulesActivationStore store,
    bool approved = buildApproved,
    int catalogVersion = ChartMomentRules.currentCatalogVersion,
    MomentDevicePolishStore? devicePolish,
    MomentChronicleStore? chronicle,
    MomentDominanceStore? dominance,
    MomentJointControlStore? jointControl,
    MomentNewReleaseDebutStore? newReleaseDebuts,
    MomentMilestoneCadenceStore? milestoneCadence,
    MomentMilestoneRecordsStore? milestoneRecords,
    MomentWordingStartStore? wordingSnapshots,
    MomentRuleStartMirror? startMirror,
    MomentRulesActivationNow? now,
  }) : _store = store,
       _wordingSnapshots = wordingSnapshots,
       _startMirror = startMirror,
       _milestoneRecords = milestoneRecords,
       _newReleaseDebuts = newReleaseDebuts,
       _milestoneCadence = milestoneCadence,
       _chronicle = chronicle,
       _dominance = dominance,
       _jointControl = jointControl,
       _approved = approved,
       _catalogVersion = catalogVersion,
       _devicePolish = devicePolish,
       _now = now ?? DateTime.now;

  static const bool buildApproved = bool.fromEnvironment(
    'SONUS_MOMENTS_REFINED_APPROVED',
  );

  final MomentRulesActivationStore _store;
  final bool _approved;

  /// The newest refined catalog version this build carries.
  final int _catalogVersion;

  /// Where the climb wording starts; without it, no story changes words.
  final MomentDevicePolishStore? _devicePolish;

  /// Where the App Update 1.1 chronicle starts; without it, nothing new is
  /// recorded or told.
  final MomentChronicleStore? _chronicle;
  DateTime? _chronicleStart;

  /// Where artist-dominance Moments start; without it, none are recorded.
  final MomentDominanceStore? _dominance;

  /// The start being read or recorded, kept once known; cleared after a
  /// failure so a later call tries again.
  Future<DateTime?>? _dominanceStart;

  /// Where joint chart control Moments start; without it, none are
  /// recorded.
  final MomentJointControlStore? _jointControl;
  Future<DateTime?>? _jointControlStart;

  /// Where new-release debut stories start; without it (their wording not
  /// approved), none are told and nothing is recorded.
  final MomentNewReleaseDebutStore? _newReleaseDebuts;
  Future<DateTime?>? _newReleaseDebutsStart;

  /// Where the open-ended song milestone cadence starts; without it, the
  /// earlier milestones everywhere.
  final MomentMilestoneCadenceStore? _milestoneCadence;
  Future<DateTime?>? _milestoneCadenceStart;

  /// Where milestone records start; without it (their lines not
  /// approved), none are recorded.
  final MomentMilestoneRecordsStore? _milestoneRecords;
  Future<DateTime?>? _milestoneRecordsStart;
  final MomentRulesActivationNow _now;

  /// Stage 2: where this install began keeping every story's words.
  final MomentWordingStartStore? _wordingSnapshots;
  Future<DateTime?>? _wordingSnapshotsStart;
  bool _wordingSnapshotsResolved = false;

  /// Stage 2: the backed-up, synced copy of the starts; without it, the
  /// starts are device-local as before.
  MomentRuleStartMirror? _startMirror;

  /// Attaches the database copy of the starts (the app's one activation is
  /// created before the database is known).
  void attachStartMirror(MomentRuleStartMirror mirror) {
    _startMirror = mirror;
    // A pending first-run check of another database never holds this one
    // up.
    if (!_wordingSnapshotsResolved) _wordingSnapshotsStart = null;
  }

  Future<ChartMomentRules>? _resolved;

  /// The start once read; only a resolved instant is kept, so a read that
  /// never finishes cannot hold up later loads.
  DateTime? _devicePolishStart;

  /// The rules for this run. Shared by every caller; retried after a
  /// storage failure, which falls back to the earlier rules meanwhile.
  Future<ChartMomentRules> rules() async {
    // Stage 2: the words-kept start is recorded before any rule's start,
    // so a fresh install's starts are never earlier than it; then a start
    // restored from a backup or another device is considered.
    await wordingSnapshotsFrom();
    await reconcileStarts();
    final rules = await _rulesNow();
    await reconcileStarts(adopt: false);
    return rules;
  }

  Future<ChartMomentRules> _rulesNow() async {
    // REF-19: the dominance and joint control starts are recorded when the
    // rules first load on a run, not when a week is next finalized: that
    // could be days later, after the week running at installation ended,
    // and so leave that week out.
    await Future.wait([dominanceFrom(), jointControlFrom()]);
    final chronicleFrom = await _chronicleFrom();
    final newReleaseFrom = await newReleaseDebutsFrom();
    final cadenceFrom = await milestoneCadenceFrom();
    final recordsFrom = await milestoneRecordsFrom();
    return (await _rulesWithoutChronicle())
        .withChronicle(chronicleFrom)
        .withNewReleaseDebuts(newReleaseFrom)
        .withMilestoneCadence(cadenceFrom)
        .withMilestoneRecords(recordsFrom);
  }

  /// Where milestone records start on this install (App Update 1.5),
  /// recorded once like [dominanceFrom] on the first run of a build whose
  /// lines are approved, and never moved. Unreadable or unsaved: none are
  /// recorded this run, and a later run tries again.
  Future<DateTime?> milestoneRecordsFrom() {
    final store = _milestoneRecords;
    if (store == null) return Future.value();
    return _milestoneRecordsStart ??=
        _startOnce(
          read: store.readMilestoneRecordsStart,
          write: store.writeMilestoneRecordsStart,
          what: 'milestone records',
        ).then((start) {
          if (start == null) _milestoneRecordsStart = null;
          return start;
        });
  }

  /// Where the open-ended song milestone cadence starts on this install
  /// (App Update 1.5), recorded once like [newReleaseDebutsFrom] and never
  /// moved. Unreadable or unsaved: the earlier milestones this run, and a
  /// later run tries again.
  Future<DateTime?> milestoneCadenceFrom() {
    final store = _milestoneCadence;
    if (store == null) return Future.value();
    return _milestoneCadenceStart ??=
        _startOnce(
          read: store.readMilestoneCadenceStart,
          write: store.writeMilestoneCadenceStart,
          what: 'song milestone cadence',
        ).then((start) {
          if (start == null) _milestoneCadenceStart = null;
          return start;
        });
  }

  /// Where new-release debut stories start on this install (App Update
  /// 1.3), recorded once like [dominanceFrom] on the first run of a build
  /// whose new-release wording is approved, and never moved. Unreadable or
  /// unsaved: none this run, and a later run tries again.
  Future<DateTime?> newReleaseDebutsFrom() {
    final store = _newReleaseDebuts;
    if (store == null) return Future.value();
    return _newReleaseDebutsStart ??=
        _startOnce(
          read: store.readNewReleaseDebutsStart,
          write: store.writeNewReleaseDebutsStart,
          what: 'new-release debut',
        ).then((start) {
          if (start == null) _newReleaseDebutsStart = null;
          return start;
        });
  }

  /// The chronicle's start on this install, recorded once on the first run
  /// that carries it; everything told before it keeps its words, and no
  /// earlier event is recorded or told by it. Unreadable or unsaved: no
  /// chronicle this run, and a later run tries again.
  Future<DateTime?> _chronicleFrom() async {
    final known = _chronicleStart;
    if (known != null) return known;
    final store = _chronicle;
    if (store == null) return null;
    try {
      var stored = await store.readChronicleStart();
      if (stored == null) {
        await store.writeChronicleStart(_now().toUtc().toIso8601String());
        stored = await store.readChronicleStart();
        if (stored == null) {
          throw StateError('The Moments chronicle start was not saved.');
        }
      }
      return _chronicleStart = _instant(stored);
    } catch (error, stackTrace) {
      developer.log(
        'The Moments chronicle start could not be read or saved '
        '(${error.runtimeType}); no chronicle stories this run',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Where artist-dominance Moments start on this install (REF-19):
  /// recorded once, on the first run of a build that carries them, and
  /// never moved. Weekly charts that ended before it never get them, so
  /// nothing is backfilled. Unreadable or unsaved: none this run, and a
  /// later run tries again.
  Future<DateTime?> dominanceFrom() {
    final store = _dominance;
    if (store == null) return Future.value();
    // One read-or-write at a time: the rules and a finalization pass may ask
    // together, and must never record two different starts.
    return _dominanceStart ??=
        _startOnce(
          read: store.readDominanceStart,
          write: store.writeDominanceStart,
          what: 'artist-dominance',
        ).then((start) {
          if (start == null) _dominanceStart = null;
          return start;
        });
  }

  /// Where joint chart control Moments start on this install (REF-19),
  /// recorded once like [dominanceFrom], on the first run of a build whose
  /// joint control lines are approved.
  Future<DateTime?> jointControlFrom() {
    final store = _jointControl;
    if (store == null) return Future.value();
    return _jointControlStart ??=
        _startOnce(
          read: store.readJointControlStart,
          write: store.writeJointControlStart,
          what: 'joint chart control',
        ).then((start) {
          if (start == null) _jointControlStart = null;
          return start;
        });
  }

  /// Where this install began keeping the words of every story it shows
  /// (Stage 2), when nothing could have been shown here before: recorded
  /// once, at the first run of a Stage 2 build, and never moved.
  ///
  /// Null when there is no such instant: the install already held Moments
  /// then (an update: they may have been shown, in words never kept;
  /// recorded as [MomentWordingStartStore.notFresh]); or it cannot be
  /// known yet (no store, no database copy of the starts, or storage
  /// failed; asked again next time).
  Future<DateTime?> wordingSnapshotsFrom() {
    final store = _wordingSnapshots;
    if (store == null) return Future.value();
    return _wordingSnapshotsStart ??= _keptWordsFrom(store);
  }

  Future<DateTime?> _keptWordsFrom(MomentWordingStartStore store) async {
    try {
      var stored = await store.readWordingSnapshotsStart();
      if (stored == null) {
        final mirror = _startMirror;
        if (mirror == null) {
          _wordingSnapshotsStart = null;
          return null;
        }
        final heldMoments = await mirror.momentsBetween(
          DateTime.utc(1970),
          DateTime.utc(3000),
        );
        await store.writeWordingSnapshotsStart(
          heldMoments
              ? MomentWordingStartStore.notFresh
              : _now().toUtc().toIso8601String(),
        );
        stored = await store.readWordingSnapshotsStart();
      }
      if (stored == null) {
        _wordingSnapshotsStart = null;
        return null;
      }
      _wordingSnapshotsResolved = true;
      final at = DateTime.tryParse(stored);
      return at != null && at.isUtc ? at : null;
    } catch (error, stackTrace) {
      _wordingSnapshotsStart = null;
      developer.log(
        "Where this install began keeping every story's words could not "
        'be read or saved (${error.runtimeType}); no start moves earlier '
        'by it this run',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// The starts this build carries: name, read and write.
  List<(String, Future<String?> Function(), Future<void> Function(String))>
  _carriedStarts() => [
    if (_approved) ...[
      (MomentRuleStartNames.rulesActivated, _store.read, _store.write),
      for (var version = 2; version <= _catalogVersion; version++)
        (
          MomentRuleStartNames.refinedCatalog(version),
          () => _store.readCatalogStart(version),
          (String at) => _store.writeCatalogStart(version, at),
        ),
    ],
    if (_devicePolish case final store?)
      (
        MomentRuleStartNames.devicePolish,
        store.readDevicePolishStart,
        store.writeDevicePolishStart,
      ),
    if (_chronicle case final store?)
      (
        MomentRuleStartNames.chronicle,
        store.readChronicleStart,
        store.writeChronicleStart,
      ),
    if (_dominance case final store?)
      (
        MomentRuleStartNames.dominance,
        store.readDominanceStart,
        store.writeDominanceStart,
      ),
    if (_jointControl case final store?)
      (
        MomentRuleStartNames.jointControl,
        store.readJointControlStart,
        store.writeJointControlStart,
      ),
    if (_newReleaseDebuts case final store?)
      (
        MomentRuleStartNames.newReleaseDebuts,
        store.readNewReleaseDebutsStart,
        store.writeNewReleaseDebutsStart,
      ),
    if (_milestoneCadence case final store?)
      (
        MomentRuleStartNames.milestoneCadence,
        store.readMilestoneCadenceStart,
        store.writeMilestoneCadenceStart,
      ),
    if (_milestoneRecords case final store?)
      (
        MomentRuleStartNames.milestoneRecords,
        store.readMilestoneRecordsStart,
        store.writeMilestoneRecordsStart,
      ),
  ];

  /// Stage 2: brings this install's starts and their backed-up, synced
  /// copy ([MomentRuleStartMirror]) together. Returns how many starts were
  /// adopted.
  ///
  /// A start S found in the copy (from a restored backup or another
  /// device; the cloud's first copy) for a rule this build carries, where
  /// this install's own start is L:
  /// - no L: S is adopted (nothing was told here under the rule yet);
  /// - S at or after L: L stays (a start never moves later);
  /// - S before L: adopted only if that cannot re-word a story already
  ///   told here: this install held no Moment when it began keeping every
  ///   story's words, and L was recorded at or after that
  ///   ([wordingSnapshotsFrom]), so every story shown here keeps its words
  ///   whatever the rules say; or no Moment here occurred at or after S
  ///   and before L (none could read differently).
  /// - Starts that only decide what is recorded
  ///   ([MomentRuleStartNames.recordingOnly]) are never adopted: their
  ///   stories come back as stored rows, and an earlier start would only
  ///   record late what this install never told.
  /// Afterwards the copy holds this install's start for every rule it
  /// carries, so a backup or the next upload has it. With [adopt] false,
  /// only the copy is brought up to date.
  ///
  /// Never throws: a failure is logged, and the starts stay as they are.
  Future<int> reconcileStarts({bool adopt = true}) async {
    final mirror = _startMirror;
    if (mirror == null) return 0;
    try {
      final copy = await mirror.readAll();
      final kept = adopt ? await wordingSnapshotsFrom() : null;
      var adopted = 0;
      for (final (name, read, write) in _carriedStarts()) {
        final local = await read();
        final candidate = copy[name];
        var effective = local;
        final earlier = candidate == null ? null : DateTime.tryParse(candidate);
        if (adopt &&
            earlier != null &&
            earlier.isUtc &&
            !MomentRuleStartNames.recordingOnly.contains(name)) {
          final own = local == null ? null : DateTime.tryParse(local);
          final mayAdopt =
              local == null ||
              (own != null &&
                  own.isUtc &&
                  earlier.isBefore(own) &&
                  ((kept != null && !own.isBefore(kept)) ||
                      !await mirror.momentsBetween(earlier, own)));
          if (mayAdopt) {
            await write(candidate!);
            effective = candidate;
            adopted++;
          }
        }
        if (effective != null && effective != candidate) {
          await mirror.replace(name, effective, expected: candidate);
        }
      }
      if (adopted > 0) _forget();
      return adopted;
    } catch (error, stackTrace) {
      developer.log(
        'The Moments starts could not be compared with their backed-up '
        'copy (${error.runtimeType}); they stay as they are',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// Forgets every start read so far, so the next call reads them again.
  void _forget() {
    _resolved = null;
    _devicePolishStart = null;
    _chronicleStart = null;
    _dominanceStart = null;
    _jointControlStart = null;
    _newReleaseDebutsStart = null;
    _milestoneCadenceStart = null;
    _milestoneRecordsStart = null;
  }

  /// A start read back, or written now and read back; null (logged) when
  /// it cannot be read or saved, so none are recorded this run.
  Future<DateTime?> _startOnce({
    required Future<String?> Function() read,
    required Future<void> Function(String fromUtc) write,
    required String what,
  }) async {
    try {
      var stored = await read();
      if (stored == null) {
        await write(_now().toUtc().toIso8601String());
        stored = await read();
        if (stored == null) {
          throw StateError('The $what start was not saved.');
        }
      }
      return _instant(stored);
    } catch (error, stackTrace) {
      developer.log(
        'The $what Moments start could not be read or saved '
        '(${error.runtimeType}); none are recorded this run',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<ChartMomentRules> _rulesWithoutChronicle() async {
    final climbFrom = await _devicePolishFrom();
    if (!_approved) {
      return climbFrom == null
          ? ChartMomentRules.legacy
          : ChartMomentRules(devicePolishFromUtc: climbFrom);
    }

    final rules = await (_resolved ??= _resolve().then((rules) {
      if (rules.activatedAtUtc == null) _resolved = null;
      return rules;
    }));
    return climbFrom == null
        ? rules
        : ChartMomentRules(
            activatedAtUtc: rules.activatedAtUtc,
            catalogStarts: rules.catalogStarts,
            devicePolishFromUtc: climbFrom,
          );
  }

  /// The climb wording's start on this install, recorded once on the first
  /// run that carries it. Stories already told happened before it, so they
  /// keep their words. Unreadable or unsaved: no story changes words this
  /// run, and a later run tries again.
  Future<DateTime?> _devicePolishFrom() async {
    final known = _devicePolishStart;
    if (known != null) return known;
    final store = _devicePolish;
    if (store == null) return null;
    try {
      var stored = await store.readDevicePolishStart();
      if (stored == null) {
        await store.writeDevicePolishStart(_now().toUtc().toIso8601String());
        stored = await store.readDevicePolishStart();
        if (stored == null) {
          throw StateError('The climb wording start was not saved.');
        }
      }
      return _devicePolishStart = _instant(stored);
    } catch (error, stackTrace) {
      developer.log(
        'The Moments climb wording start could not be read or saved '
        '(${error.runtimeType}); stories keep their first wording',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<ChartMomentRules> _resolve() async {
    try {
      var stored = await _store.read();
      if (stored == null) {
        await _store.write(_now().toUtc().toIso8601String());
        stored = await _store.read();
        if (stored == null) {
          throw StateError('The activation instant was not saved.');
        }
      }
      final activated = _instant(stored);
      return ChartMomentRules(
        activatedAtUtc: activated,
        catalogStarts: await _catalogStarts(),
      );
    } catch (error, stackTrace) {
      developer.log(
        'The Moments rules activation could not be read or saved '
        '(${error.runtimeType}); Moments keep the earlier rules',
        name: 'sonus.charts',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      return ChartMomentRules.legacy;
    }
  }

  /// Where each refined catalog version after the first starts (SN-50
  /// R-V). A version this build carries but has not recorded starts now:
  /// later than every story already told, so those keep their catalog. An
  /// absent instant is never read as an earlier one.
  ///
  /// A start recorded by a newer build means stories here were told with a
  /// catalog this build lacks; rather than re-tell them, the run keeps the
  /// earlier rules.
  Future<List<RefinedCatalogStart>> _catalogStarts() async {
    if (await _store.readCatalogStart(_catalogVersion + 1) != null) {
      throw StateError(
        'A newer refined catalog was used on this install than this build '
        'carries.',
      );
    }
    final starts = <RefinedCatalogStart>[];
    for (var version = 2; version <= _catalogVersion; version++) {
      var stored = await _store.readCatalogStart(version);
      if (stored == null) {
        await _store.writeCatalogStart(
          version,
          _now().toUtc().toIso8601String(),
        );
        stored = await _store.readCatalogStart(version);
        if (stored == null) {
          throw StateError('Catalog version $version start was not saved.');
        }
      }
      starts.add(RefinedCatalogStart(version, _instant(stored)));
    }
    return starts;
  }

  /// An unreadable instant is kept, never replaced: Moments keep the
  /// earlier rules until it is repaired.
  static DateTime _instant(String stored) {
    final instant = DateTime.tryParse(stored);
    if (instant == null || !instant.isUtc) {
      throw FormatException('Unreadable activation instant', stored);
    }
    return instant;
  }
}
