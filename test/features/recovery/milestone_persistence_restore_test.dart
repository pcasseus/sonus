// App Update 1.5 milestone persistence, Stage 1 safeguards (owner approval
// 2026-12-09; docs/expression/design/MILESTONE_PERSISTENCE.md). Tests only.
//
// Through the app's own local backup and restore (BackupRestoreController
// over DefaultRecoveryService: back up, save off the device, pick the file,
// confirm), on a phone that is replaced by a new install:
// - every published milestone record (all three new event types), a song
//   stream milestone and an artist-dominance story come back as the same
//   rows, ids, keys and timestamps, and read word for word the same;
// - restoring twice, then recording again, duplicates and re-tells nothing;
// - the cloud archive still never offers the three new types, while every
//   other all-time Moment still uploads under all_time_moment (weekly
//   Moments never did);
// - Stage 2 (database version 52; 51 on its own branch): the backup carries the starts
//   (moment_rule_starts); a restore onto a new install adopts the earlier
//   ones by the earlier-only rule (MomentRulesActivation.reconcileStarts),
//   so restored item 29 song milestones keep their PulsePop byline. A
//   same-phone restore changes no start, and recording-only starts
//   (milestone records, dominance) stay the new install's own.
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/application/services/moment_rules_activation.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_moment_rule_start_mirror.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/milestone_record_fact.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/recovery/application/controllers/backup_restore_controller.dart';
import 'package:sonus_next/features/recovery/application/services/backup_archive_verifier.dart';
import 'package:sonus_next/features/recovery/application/services/backup_document_exporter.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_service.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_sync_gate.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_sync_hold_store.dart';
import 'package:sonus_next/features/recovery/application/services/verified_backup_publisher.dart';
import 'package:sonus_next/features/charts/application/services/moment_records_hold.dart';
import 'package:sonus_next/features/charts/application/services/moment_wording_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_moment_wording_repository.dart';
import 'package:sonus_next/features/charts/domain/moments/moment_archive_compatibility.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_story_wordings.dart';
import 'package:sonus_next/features/library/data/repositories/sqlite_library_deletion_ledger.dart';
import 'package:sonus_next/features/sync/application/services/cloud_archive_sync_service.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

import '../../support/in_memory_cloud_archive.dart';
import '../../support/locket_moments.dart';
import '../../support/recovery_fixtures.dart';
import '../../support/test_only_backup_publication.dart';
import '../charts/presentation/editorial/moment_editorial_test.dart'
    as fixtures;

/// The old phone's starts (odd instants, so a backup containing one would
/// be found by value).
const _cadenceStart = '2026-10-20T05:41:13.579Z';
const _recordsStart = '2026-10-25T11:07:31.246Z';

/// The records Locket's plays give after the records start: Standard
/// ordinals 2-10 and Deluxe 2-14, both completions, the four
/// Deluxe-exclusive stories and two speed records.
const _recordCount = 30;

/// When the new phone first runs Sonus 1.5, before its restore.
final _newInstallFirstRun = DateTime.utc(2026, 12, 12, 9, 30);

/// The "Downloads" folder standing in for the Android document provider.
class _Downloads implements BackupDocumentPlatform {
  _Downloads(this.root);

  final Directory root;

  File file(String uri) => File(path.join(root.path, uri.split('/').last));

  @override
  Future<String?> createDocument(String suggestedName) async {
    await File(path.join(root.path, suggestedName)).create(exclusive: true);
    return 'content://downloads/$suggestedName';
  }

  @override
  Future<int> writeDocument({required File source, required String uri}) async {
    await source.copy(file(uri).path);
    return file(uri).length();
  }

  @override
  Future<({String sha256, int length})?> readBackDocument(String uri) async {
    final bytes = await file(uri).readAsBytes();
    return (sha256: sha256.convert(bytes).toString(), length: bytes.length);
  }

  @override
  Future<bool> deleteDocument(String uri) async {
    await file(uri).delete();
    return true;
  }
}

class _Picker implements RecoveryFilePicker {
  File? backup;

  @override
  Future<File?> pickBackupFile() async => backup;

  @override
  Future<String?> pickMusicFolder() async => null;
}

/// SharedPreferences of one install.
class _Preferences implements SharedPreferencesAsync {
  final Map<String, String> values = {};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// One phone: its database, files and preferences.
class _Phone {
  _Phone(this.root, this.name)
    : database = fileAppDatabase(root, '$name.db'),
      support = Directory(path.join(root.path, name, 'support'));

  final Directory root;
  final String name;
  final AppDatabase database;
  final Directory support;
  final preferences = _Preferences();
  final picker = _Picker();

  Directory get recovery =>
      Directory(path.join(support.path, 'sonus', 'recovery'));

  late final store = SharedPreferencesMomentRulesActivationStore(preferences);

  SqliteChartMomentRepository get moments =>
      SqliteChartMomentRepository(database);

  SqliteMomentWordingRepository get wordings =>
      SqliteMomentWordingRepository(database);

  /// The cloud archive sync of this phone, signed in to [cloud] (Stage 2).
  CloudArchiveSyncService sync(
    InMemoryCloudArchive cloud, {
    MomentRecordsHold? hold,
  }) => CloudArchiveSyncService(
    gateway: cloud,
    store: SqliteCloudArchiveStore(
      appDatabase: database,
      changes: LibraryChangeSignal(),
    ),
    queueArtworkUpload: ({required userId, required artworkId}) async {},
    momentRecordsHold: hold,
  );

  /// The app's backup and restore, as one launch.
  Future<BackupRestoreController> launch(_Downloads downloads) async {
    await recovery.create(recursive: true);
    final controller = BackupRestoreController(
      service: DefaultRecoveryService(
        appDatabase: database,
        gate: RecoverySyncGate(
          holdStore: RecoverySyncHoldStore(directory: () async => recovery),
          requiresStartupCheck: true,
        ),
        recoveryDirectory: () async => recovery,
        artworkDirectory: () async =>
            Directory(path.join(support.path, 'sonus', 'artwork')),
        supportDirectory: () async => support,
        picker: picker,
        stopPlayback: () async {},
        relink: (_) async => throw UnimplementedError(),
        exporter: BackupDocumentExporter(platform: downloads),
        publisher: const VerifiedBackupPublisher(
          publication: TestOnlyBackupPublication(),
        ),
        storageProbe: null,
      ),
      onSyncMayResume: () {},
    );
    await controller.initialize();
    return controller;
  }

  /// The rules this install's recorded starts give, with the starts'
  /// backed-up copy wired as the app wires it (Stage 2); [mirror] false
  /// for a phone whose database is never opened.
  Future<ChartMomentRules> rules({DateTime? now, bool mirror = true}) =>
      MomentRulesActivation(
        store: store,
        milestoneCadence: store,
        milestoneRecords: store,
        dominance: store,
        wordingSnapshots: store,
        startMirror: mirror ? SqliteMomentRuleStartMirror(database) : null,
        now: now == null ? null : () => now,
      ).rules();
}

void main() {
  sqfliteFfiInit();

  late Directory root;
  late _Downloads downloads;
  late _Phone oldPhone;
  late _Phone newPhone;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_milestone_restore_');
    final folder = Directory(path.join(root.path, 'Downloads'));
    await folder.create(recursive: true);
    downloads = _Downloads(folder);
    oldPhone = _Phone(root, 'old_phone');
    newPhone = _Phone(root, 'new_phone');
    await oldPhone.database.database;
    await newPhone.database.database;
  });

  tearDown(() async {
    await oldPhone.database.close();
    await newPhone.database.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  final plays = LocketPlays.locket();

  AllTimeMomentService detector(_Phone phone) => AllTimeMomentService(
    qualifiedPlays: plays,
    library: LocketLibrary.locket(),
    moments: phone.moments,
    activationUtc: DateTime.utc(2026, 1, 1),
    now: () => locketToday,
    releaseEligibility: LocketSingles({'album-night-swim'}),
    corrections: NoChartCorrections(),
  );

  /// The old phone, as it was: its starts, its recorded Moments (the three
  /// milestone record types and song milestones by the detector, a
  /// dominance story by its detector), backed up and saved off the phone.
  Future<File> oldPhoneBackedUp() async {
    oldPhone.preferences.values.addAll({
      SharedPreferencesMomentRulesActivationStore.milestoneCadenceKey:
          _cadenceStart,
      SharedPreferencesMomentRulesActivationStore.milestoneRecordsKey:
          _recordsStart,
      SharedPreferencesMomentRulesActivationStore.dominanceKey:
          '2026-10-19T03:14:15.926Z',
    });
    await detector(
      oldPhone,
    ).record(referenceLocal: locketToday, rules: await oldPhone.rules());
    await oldPhone.moments.saveAll(locketDominance());

    final controller = await oldPhone.launch(downloads);
    await controller.createBackup();
    expect(
      controller.backupResult!.export.outcome,
      BackupExportOutcome.verified,
    );
    controller.dispose();
    return (await downloads.root.list().toList()).whereType<File>().single;
  }

  Future<void> restoreOnto(_Phone phone, File backup) async {
    phone.picker.backup = backup;
    final controller = await phone.launch(downloads);
    await controller.chooseBackupToRestore();
    expect(controller.preview!.canRestore, isTrue);
    await controller.confirmRestore(acknowledged: true);
    expect(controller.restoreResult, isNotNull);
    controller.dispose();
  }

  Future<List<Map<String, Object?>>> rows(_Phone phone) async =>
      (await phone.database.database).query(
        DatabaseTables.chartMomentEvents,
        orderBy: 'id',
      );

  /// Every story the Moments feed tells, as it reads.
  Future<
    List<(String, MomentFamily, MomentPublisher, String, String?, DateTime)>
  >
  told(_Phone phone, ChartMomentRules rules) async => [
    for (final story
        in MomentEditorialDesk(
          lookups: fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'}),
          rules: rules,
        ).compose(
          const ChartMomentFeedAggregator().aggregate(
            await phone.moments.getRecent(),
          ),
        ))
      (
        story.id,
        story.family,
        story.publisher,
        story.headline,
        story.body,
        story.occurredAt,
      ),
  ];

  group('local backup and restore onto a new phone', () {
    test('every published milestone record, song milestone and dominance '
        'story comes back as the same row: ids, keys, timestamps and every '
        'fact', () async {
      final backup = await oldPhoneBackedUp();
      final before = await rows(oldPhone);
      final types = {for (final row in before) row['event_type']};
      expect(
        types,
        containsAll([
          for (final type in MilestoneRecordFact.types) type.name,
          ChartMomentEventType.lifetimeStreamMilestone.name,
          ChartMomentEventType.artistSimultaneousThresholdSongs.name,
        ]),
      );
      expect(
        before.where(
          (row) => MilestoneRecordFact.types.any(
            (type) => type.name == row['event_type'],
          ),
        ),
        hasLength(_recordCount),
      );

      await restoreOnto(newPhone, backup);

      expect(await rows(newPhone), before);
    });

    test('every story reads word for word the same, with the same byline, '
        'id and time, under the same starts', () async {
      final backup = await oldPhoneBackedUp();
      final rules = await oldPhone.rules();
      final stories = await told(oldPhone, rules);
      expect(
        stories.where((s) => s.$2.isMilestoneRecord),
        hasLength(_recordCount),
      );
      expect(
        stories.where((s) => s.$2 == MomentFamily.songStreamMilestone),
        isNotEmpty,
      );
      expect(
        // The dominance story, told at the end of its week.
        stories.where(
          (s) => s.$6 == DateTime.utc(2026, 10, 25) && s.$4.contains('Ayo'),
        ),
        isNotEmpty,
      );

      await restoreOnto(newPhone, backup);
      newPhone.preferences.values.addAll(oldPhone.preferences.values);

      expect(await told(newPhone, await newPhone.rules()), stories);
    });

    test('restoring twice, then recording again, duplicates and re-tells '
        'nothing', () async {
      final backup = await oldPhoneBackedUp();
      final before = await rows(oldPhone);

      await restoreOnto(newPhone, backup);
      await restoreOnto(newPhone, backup);
      expect(await rows(newPhone), before);

      // The detector runs again over the same plays, with the old starts
      // and with a new install's own: every fact is already stored.
      newPhone.preferences.values.addAll(oldPhone.preferences.values);
      await detector(
        newPhone,
      ).record(referenceLocal: locketToday, rules: await newPhone.rules());
      await detector(newPhone).record(
        referenceLocal: locketToday,
        rules: await _Phone(
          root,
          'fresh',
        ).rules(now: _newInstallFirstRun, mirror: false),
      );
      expect(await rows(newPhone), before);
    });
  });

  group('cloud archive', () {
    test(
      'a restored phone still never offers the three new types; every '
      'other all-time Moment still uploads; weekly Moments never did',
      () async {
        await restoreOnto(newPhone, await oldPhoneBackedUp());
        final stored = await rows(newPhone);
        final recordKeys = {
          for (final row in stored)
            if (MilestoneRecordFact.types.any(
              (type) => type.name == row['event_type'],
            ))
              row['deduplication_key'],
        };
        expect(recordKeys, hasLength(_recordCount));

        final collected = await SqliteCloudArchiveStore(
          appDatabase: newPhone.database,
          changes: LibraryChangeSignal(),
        ).collect();
        final uploaded = {
          for (final record in collected)
            if (record.kind == CloudArchiveKind.allTimeMoment) record.key,
        };
        expect(uploaded, {
          for (final row in stored)
            if (row['scope'] == 'allTime' &&
                !recordKeys.contains(row['deduplication_key']))
              row['deduplication_key'],
        });
        expect(uploaded.intersection(recordKeys), isEmpty);
        expect(
          stored.where(
            (row) =>
                row['event_type'] ==
                    ChartMomentEventType.lifetimeStreamMilestone.name &&
                uploaded.contains(row['deduplication_key']),
          ),
          isNotEmpty,
        );
        expect(
          uploaded.where((key) => key.startsWith('moment:finalized:')),
          isEmpty,
        );
      },
    );
  });

  group('start instants (Stage 2: carried by the backup)', () {
    test('the backup carries every start of the old phone, in '
        'moment_rule_starts only', () async {
      final backup = await oldPhoneBackedUp();
      final contents = await const BackupArchiveVerifier().verifyAndExtract(
        backupFile: backup,
        targetDirectory: Directory(path.join(root.path, 'extracted')),
      );
      final tables = contents.backup.payload.tables;
      expect(
        {
          for (final row in tables[DatabaseTables.momentRuleStarts]!)
            row['name']: row['from_utc'],
        },
        {
          'milestone_cadence_1_5': _cadenceStart,
          'milestone_records_1_5': _recordsStart,
          'dominance_1_2': '2026-10-19T03:14:15.926Z',
        },
      );
      final starts = {_cadenceStart, _recordsStart, '2026-10-19T03:14:15.926Z'};
      for (final MapEntry(key: table, value: tableRows) in tables.entries) {
        if (table == DatabaseTables.momentRuleStarts) continue;
        for (final row in tableRows) {
          for (final value in row.values) {
            expect(starts, isNot(contains(value)), reason: table);
          }
        }
      }
    });

    test('a restore never touches this phone\'s starts', () async {
      final backup = await oldPhoneBackedUp();
      final kept = Map.of(oldPhone.preferences.values);
      await restoreOnto(oldPhone, backup);
      expect(oldPhone.preferences.values, kept);
    });

    test('a fresh install records new starts at its first run: nothing '
        'restored is lost or told again', () async {
      final backup = await oldPhoneBackedUp();
      final before = await rows(oldPhone);

      // The new phone's first run, before its restore.
      final fresh = await newPhone.rules(now: _newInstallFirstRun);
      expect(fresh.milestoneRecordsFromUtc, _newInstallFirstRun);
      expect(fresh.milestoneCadenceFromUtc, _newInstallFirstRun);
      expect(
        newPhone.preferences.values[SharedPreferencesMomentRulesActivationStore
            .milestoneRecordsKey],
        _newInstallFirstRun.toIso8601String(),
      );

      await restoreOnto(newPhone, backup);
      expect(await rows(newPhone), before);
      // The restore left the new phone's own starts in place.
      expect(
        (await newPhone.rules()).milestoneRecordsFromUtc,
        _newInstallFirstRun,
      );
      await detector(
        newPhone,
      ).record(referenceLocal: locketToday, rules: fresh);
      expect(await rows(newPhone), before);
    });

    test('milestone record wording does not depend on the starts: a new '
        'install tells every restored record word for word', () async {
      final backup = await oldPhoneBackedUp();
      final original = [
        for (final story in await told(oldPhone, await oldPhone.rules()))
          if (story.$2.isMilestoneRecord) story,
      ];
      expect(original, hasLength(_recordCount));

      await newPhone.rules(now: _newInstallFirstRun);
      await restoreOnto(newPhone, backup);
      expect([
        for (final story in await told(newPhone, await newPhone.rules()))
          if (story.$2.isMilestoneRecord) story,
      ], original);
    });

    test('Stage 2 closes the item 29 gap: a new install adopts the backed-up '
        'cadence start, so restored song milestones keep their PulsePop '
        'byline (MILESTONE_PERSISTENCE.md section 2)', () async {
      final backup = await oldPhoneBackedUp();
      List<MomentPublisher> bylines(
        List<(String, MomentFamily, MomentPublisher, String, String?, DateTime)>
        stories,
      ) => [
        for (final story in stories)
          if (story.$2 == MomentFamily.songStreamMilestone) story.$3,
      ];
      final original = bylines(await told(oldPhone, await oldPhone.rules()));
      expect(original, isNotEmpty);
      expect(original.toSet(), {MomentPublisher.pulsePop});

      await newPhone.rules(now: _newInstallFirstRun);
      await restoreOnto(newPhone, backup);
      final rules = await newPhone.rules();
      expect(rules.milestoneCadenceFromUtc, DateTime.parse(_cadenceStart));
      expect(
        newPhone.preferences.values[SharedPreferencesMomentRulesActivationStore
            .milestoneCadenceKey],
        _cadenceStart,
      );
      expect(bylines(await told(newPhone, rules)), original);
    });

    test('a new install tells every restored song milestone with its original '
        'byline', () async {
      final backup = await oldPhoneBackedUp();
      final original = await told(oldPhone, await oldPhone.rules());
      await newPhone.rules(now: _newInstallFirstRun);
      await restoreOnto(newPhone, backup);
      expect(await told(newPhone, await newPhone.rules()), original);
    });
  });

  group('Stage 2: the cloud archive (moment_records_v1)', () {
    const user = 'user-1';
    InMemoryCloudArchive server({bool moments = true}) => InMemoryCloudArchive()
      ..supportsDeletion = true
      ..supportsCorrections = true
      ..supportsMoments = moments;

    /// The old phone as it was, with every story it showed kept word for
    /// word (as the Moments feed keeps them when first shown).
    Future<List<MomentStory>> oldPhoneShowedEverything() async {
      await oldPhoneBackedUp();
      final stories =
          MomentEditorialDesk(
            lookups: fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'}),
            rules: await oldPhone.rules(),
          ).compose(
            const ChartMomentFeedAggregator().aggregate(
              await oldPhone.moments.getRecent(),
            ),
          );
      final wordings = oldPhone.wordings;
      await wordings.keep([
        for (final story in stories)
          if (MomentStoryWordings.keepable(story))
            MomentStoryWordings.of(story, DateTime.utc(2026, 10, 27, 11)),
      ], restoreGeneration: wordings.restoreGeneration);
      return stories;
    }

    /// Every story as the feed tells it: composed, then told with its kept
    /// words.
    Future<
      List<(String, MomentFamily, MomentPublisher, String, String?, DateTime)>
    >
    toldWithWords(_Phone phone, ChartMomentRules rules) async {
      final kept = await phone.wordings.readAll();
      return [
        for (final composed
            in MomentEditorialDesk(
              lookups: fixtures.FakeLookups(artists: {'ayo': 'Ayo Nova'}),
              rules: rules,
            ).compose(
              const ChartMomentFeedAggregator().aggregate(
                await phone.moments.getRecent(),
              ),
            ))
          if (MomentStoryWordings.told(
                composed,
                kept[MomentStoryWording.keyFor(composed.id)],
              )
              case final story)
            (
              story.id,
              story.family,
              story.publisher,
              story.headline,
              story.body,
              story.occurredAt,
            ),
      ];
    }

    Future<List<Map<String, Object?>>> wordingRows(_Phone phone) async =>
        (await phone.database.database).query(
          DatabaseTables.momentStoryWordings,
          orderBy: 'story_key',
        );

    test('the old phone sends every kind: records and weekly dominance as '
        'moment_event, only 1.0 types as all_time_moment, its starts and '
        'its words', () async {
      final stories = await oldPhoneShowedEverything();
      final cloud = server();
      final report = await oldPhone.sync(cloud).synchronize(user);
      expect(report.uploaded, greaterThan(0));

      final cloudRows = cloud.rowsFor(user).values.toList();
      List<CloudArchiveRecord> of(CloudArchiveKind kind) => [
        for (final row in cloudRows)
          if (row.kind == kind) row,
      ];
      final stored = await rows(oldPhone);
      final recordTypes = {
        for (final type in MilestoneRecordFact.types) type.name,
      };
      expect(
        {for (final r in of(CloudArchiveKind.momentEvent)) r.key},
        {
          for (final row in stored)
            if (recordTypes.contains(row['event_type']) ||
                (row['source_id'] as String? ?? '').startsWith('dominance:'))
              row['deduplication_key'],
        },
      );
      expect(
        of(
          CloudArchiveKind.momentEvent,
        ).where((r) => recordTypes.contains(r.payload['event_type'])),
        hasLength(_recordCount),
      );
      expect(
        of(
          CloudArchiveKind.momentEvent,
        ).where((r) => r.payload['scope'] == 'finalized'),
        isNotEmpty,
      );
      // Sonus 1.0 reads all_time_moment: every type there is one it knows.
      expect(of(CloudArchiveKind.allTimeMoment), isNotEmpty);
      for (final r in of(CloudArchiveKind.allTimeMoment)) {
        expect(
          MomentArchiveCompatibility.sonus10EventTypes,
          contains(r.payload['event_type']),
        );
      }
      expect(
        {
          for (final r in of(CloudArchiveKind.momentRuleStart))
            r.key: r.payload['from_utc'],
        },
        {
          'milestone_cadence_1_5': _cadenceStart,
          'milestone_records_1_5': _recordsStart,
          'dominance_1_2': '2026-10-19T03:14:15.926Z',
        },
      );
      expect(
        of(CloudArchiveKind.momentWording),
        hasLength(stories.where(MomentStoryWordings.keepable).length),
      );

      // What an older version reads (the kinds it knows) holds none of it.
      const olderKinds = {
        'playlist',
        'listening_session',
        'lyrics',
        'artwork_crop',
        'release_classification',
        'project_assignment',
        'all_time_moment',
        'library_deletion',
        'chart_correction',
      };
      final older = [
        for (final r in cloudRows)
          if (olderKinds.contains(r.kind.wireName)) r,
      ];
      expect(
        older
            .where((r) => r.kind == CloudArchiveKind.allTimeMoment)
            .every(
              (r) => MomentArchiveCompatibility.sonus10EventTypes.contains(
                r.payload['event_type'],
              ),
            ),
        isTrue,
      );
    });

    test('a new phone restored from the cloud tells every story word for '
        'word with the same ids and times, adopts the cadence start, keeps '
        'its own recording-only starts, and nothing is duplicated', () async {
      final original = await oldPhoneShowedEverything();
      final cloud = server();
      await oldPhone.sync(cloud).synchronize(user);
      final oldRows = await rows(oldPhone);

      // The new phone's first run, then sign-in and the first sync.
      await newPhone.rules(now: _newInstallFirstRun);
      final hold = MomentRecordsHold();
      final report = await newPhone.sync(cloud, hold: hold).synchronize(user);
      expect(report.downloaded, greaterThan(0));
      expect(hold.held, isFalse);

      expect(await rows(newPhone), oldRows);
      expect(await wordingRows(newPhone), await wordingRows(oldPhone));

      final rules = await newPhone.rules();
      expect(rules.milestoneCadenceFromUtc, DateTime.parse(_cadenceStart));
      expect(rules.milestoneRecordsFromUtc, _newInstallFirstRun);
      final expected = [
        for (final story in original)
          (
            story.id,
            story.family,
            story.publisher,
            story.headline,
            story.body,
            story.occurredAt,
          ),
      ];
      // With the kept words, and also from the facts and adopted starts.
      expect(await toldWithWords(newPhone, rules), expected);
      expect(await told(newPhone, rules), expected);

      // Syncing again on both phones writes and reads nothing.
      final writes = cloud.writes;
      final again = await newPhone.sync(cloud).synchronize(user);
      final oldAgain = await oldPhone.sync(cloud).synchronize(user);
      expect(cloud.writes, writes);
      expect(again.uploaded + again.downloaded, 0);
      expect(oldAgain.uploaded + oldAgain.downloaded, 0);
      // The new phone's own later starts never replaced the first copies.
      expect(
        cloud
            .rowsFor(user)['moment_rule_start:milestone_records_1_5']!
            .payload['from_utc'],
        _recordsStart,
      );

      // Recording again over the same plays adds nothing.
      await detector(
        newPhone,
      ).record(referenceLocal: locketToday, rules: rules);
      expect(await rows(newPhone), oldRows);
    });

    test('a story the new phone showed in its own words before the restore '
        'takes the first words (the first copy stands)', () async {
      final original = await oldPhoneShowedEverything();
      final cloud = server();
      await oldPhone.sync(cloud).synchronize(user);
      final first = original.firstWhere(MomentStoryWordings.keepable);

      await newPhone.rules(now: _newInstallFirstRun);
      final mine = MomentStoryWording.fromRow({
        ...MomentStoryWordings.of(first, _newInstallFirstRun).toRow(),
        'headline': 'Told differently on the new phone',
      })!;
      final wordings = newPhone.wordings;
      await wordings.keep([
        mine,
      ], restoreGeneration: wordings.restoreGeneration);

      await newPhone.sync(cloud).synchronize(user);
      final kept = await newPhone.wordings.readAll();
      expect(kept[mine.storyKey]!.headline, first.headline);
      expect(
        cloud
            .rowsFor(user)['moment_wording:${mine.storyKey}']!
            .payload['headline'],
        first.headline,
      );
    });

    test(
      'without the capability nothing new is sent or read, every sync '
      'succeeds, and once the server carries it everything arrives',
      () async {
        await oldPhoneShowedEverything();
        final cloud = server(moments: false);
        await oldPhone.sync(cloud).synchronize(user);
        await oldPhone.sync(cloud).synchronize(user);
        expect(
          cloud
              .rowsFor(user)
              .values
              .where((r) => CloudArchiveKind.momentRecords.contains(r.kind)),
          isEmpty,
        );
        await newPhone.rules(now: _newInstallFirstRun);
        await newPhone.sync(cloud).synchronize(user);
        final recordTypes = {
          for (final type in MilestoneRecordFact.types) type.name,
        };
        // As before Stage 2: the all-time Moments 1.0 can read, nothing else.
        final restored = await rows(newPhone);
        expect(restored, isNotEmpty);
        expect(
          restored.where((r) => recordTypes.contains(r['event_type'])),
          isEmpty,
        );
        expect(await wordingRows(newPhone), isEmpty);
        expect(
          (await newPhone.rules()).milestoneCadenceFromUtc,
          _newInstallFirstRun,
        );

        // The server is migrated: the next syncs bring everything.
        cloud.supportsMoments = true;
        await oldPhone.sync(cloud).synchronize(user);
        await newPhone.sync(cloud).synchronize(user);
        expect(await rows(newPhone), await rows(oldPhone));
        expect(await wordingRows(newPhone), await wordingRows(oldPhone));
      },
    );

    test('a Moment deleted on the new phone never comes back with its words, '
        'and is emptied in the cloud', () async {
      await oldPhoneShowedEverything();
      final cloud = server();
      await oldPhone.sync(cloud).synchronize(user);
      final record =
          (await rows(oldPhone)).firstWhere(
                (row) => row['event_type'] == 'editionComplete',
              )['deduplication_key']!
              as String;
      final words = (await oldPhone.wordings.readAll()).values
          .where((w) => w.eventKeys.contains(record))
          .toList();
      expect(words, isNotEmpty);

      await SqliteLibraryDeletionLedger(
        await newPhone.database.database,
      ).record(
        DeletionLedgerEntity.moment,
        [record],
        reason: DeletionLedgerReason.userDeletion,
        operationId: 'op-1',
        at: _newInstallFirstRun,
      );
      await newPhone.sync(cloud).synchronize(user);
      expect(
        (await rows(newPhone)).where((r) => r['deduplication_key'] == record),
        isEmpty,
      );
      final kept = await newPhone.wordings.readAll();
      for (final w in words) {
        expect(kept.containsKey(w.storyKey), isFalse);
        final inCloud = cloud.rowsFor(user)['moment_wording:${w.storyKey}']!;
        expect(inCloud.isDeleted, isTrue);
        expect(inCloud.payload, isEmpty);
      }
      final event = cloud.rowsFor(user)['moment_event:$record']!;
      expect(event.isDeleted, isTrue);
      expect(event.payload, isEmpty);
    });

    test('milestone records wait while the first catch-up of the stored '
        'Moments runs', () async {
      await oldPhoneShowedEverything();
      final probe = _HoldProbe();
      await oldPhone.sync(probe).synchronize(user);
      // Held throughout the new phone's first pass (as seen from the
      // gateway's catch-up reads), released after.
      final hold = MomentRecordsHold();
      probe.hold = hold;
      await newPhone.sync(probe, hold: hold).synchronize(user);
      expect(probe.seenHeld, isNotEmpty);
      expect(probe.seenHeld.every((held) => held), isTrue);
      expect(hold.held, isFalse);
      // Its next pass is not held.
      probe.seenHeld.clear();
      await newPhone.sync(probe, hold: hold).synchronize(user);
      expect(probe.seenHeld.where((held) => held), isEmpty);
    });
  });
}

/// A gateway that records whether milestone records were held at each read
/// (Stage 2 restore-order guard).
class _HoldProbe extends InMemoryCloudArchive {
  _HoldProbe() {
    supportsDeletion = true;
    supportsCorrections = true;
    supportsMoments = true;
  }

  MomentRecordsHold? hold;
  final List<bool> seenHeld = [];

  @override
  Future<List<CloudArchiveRecord>> readKind({
    required String userId,
    required CloudArchiveKind kind,
    String? afterKey,
    required int limit,
  }) {
    if (hold case final hold?) seenHeld.add(hold.held);
    return super.readKind(
      userId: userId,
      kind: kind,
      afterKey: afterKey,
      limit: limit,
    );
  }
}
