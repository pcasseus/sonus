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
//   other all-time Moment still uploads (weekly Moments never did);
// - the start instants are device-local: no backup carries them, a restore
//   never touches them, and a new install records new ones. Milestone
//   record wording does not depend on them; the item 29 song milestone
//   byline does (known gap, MILESTONE_PERSISTENCE.md section 2).
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/analytics/domain/entities/qualified_play.dart';
import 'package:sonus_next/features/analytics/domain/repositories/qualified_play_repository.dart';
import 'package:sonus_next/features/charts/application/services/all_time_moment_service.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/application/services/moment_rules_activation.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_entry.dart';
import 'package:sonus_next/features/charts/domain/entities/chart_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction.dart';
import 'package:sonus_next/features/charts/domain/models/chart_entity_snapshot.dart';
import 'package:sonus_next/features/charts/domain/models/chart_movement.dart';
import 'package:sonus_next/features/charts/domain/models/chart_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_history_evidence.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_artist_dominance.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_event_type.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_scope.dart';
import 'package:sonus_next/features/charts/domain/moments/milestone_record_fact.dart';
import 'package:sonus_next/features/charts/domain/services/release_chart_eligibility.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_family.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_publisher.dart';
import 'package:sonus_next/features/library/application/models/library_album.dart';
import 'package:sonus_next/features/library/application/models/library_album_edition.dart';
import 'package:sonus_next/features/library/application/models/library_artist.dart';
import 'package:sonus_next/features/library/application/models/library_release_edition.dart';
import 'package:sonus_next/features/library/application/models/library_track.dart';
import 'package:sonus_next/features/library/application/models/library_track_order.dart';
import 'package:sonus_next/features/library/application/models/song_edition_membership.dart';
import 'package:sonus_next/features/library/application/repositories/library_query_repository.dart';
import 'package:sonus_next/features/library/domain/entities/album_edition.dart';
import 'package:sonus_next/features/recovery/application/controllers/backup_restore_controller.dart';
import 'package:sonus_next/features/recovery/application/services/backup_archive_verifier.dart';
import 'package:sonus_next/features/recovery/application/services/backup_document_exporter.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_service.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_sync_gate.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_sync_hold_store.dart';
import 'package:sonus_next/features/recovery/application/services/verified_backup_publisher.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

import '../../support/recovery_fixtures.dart';
import '../../support/test_only_backup_publication.dart';
import '../charts/presentation/editorial/moment_editorial_test.dart'
    as fixtures;

/// Tuesday 2026-10-27, mid-morning: the stories were recorded then.
final _today = DateTime(2026, 10, 27, 10);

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

const _standard = [
  'Silver Thread',
  'Keep It Close',
  'Small Hours',
  'Photograph in Gold',
  'Paper Boats',
  'Glass House',
  'Low Light',
  'Harbour Lights',
  'Northbound',
  'Quiet Engine',
  'The Long Way Home',
];
const _deluxeOnly = [
  'Clasp (Acoustic)',
  'Open Locket',
  'Late Bloom',
  'Silver Thread (Live at the Harbour Hall)',
];

String _id(String title) =>
    'song-${title.toLowerCase().replaceAll(RegExp('[^a-z]+'), '-')}';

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

  /// The rules this install's recorded starts give.
  Future<ChartMomentRules> rules({DateTime? now}) => MomentRulesActivation(
    store: store,
    milestoneCadence: store,
    milestoneRecords: store,
    dominance: store,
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

  final plays = _Plays.locket();

  AllTimeMomentService detector(_Phone phone) => AllTimeMomentService(
    qualifiedPlays: plays,
    library: _Library.locket(),
    moments: phone.moments,
    activationUtc: DateTime.utc(2026, 1, 1),
    now: () => _today,
    releaseEligibility: _Singles({'album-night-swim'}),
    corrections: _NoCorrections(),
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
    ).record(referenceLocal: _today, rules: await oldPhone.rules());
    await oldPhone.moments.saveAll(_dominance());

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
      ).record(referenceLocal: _today, rules: await newPhone.rules());
      await detector(newPhone).record(
        referenceLocal: _today,
        rules: await _Phone(root, 'fresh').rules(now: _newInstallFirstRun),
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

  group('start instants are device-local', () {
    test('no backup carries a start instant', () async {
      final backup = await oldPhoneBackedUp();
      final contents = await const BackupArchiveVerifier().verifyAndExtract(
        backupFile: backup,
        targetDirectory: Directory(path.join(root.path, 'extracted')),
      );
      final starts = oldPhone.preferences.values.values.toSet();
      expect(starts, hasLength(3));
      for (final MapEntry(key: table, value: tableRows)
          in contents.backup.payload.tables.entries) {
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
      await detector(newPhone).record(referenceLocal: _today, rules: fresh);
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

    test('known gap: an item 29 song milestone byline follows the device-'
        'local cadence start, so a new install tells restored ones as from '
        'before it (MILESTONE_PERSISTENCE.md section 2)', () async {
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
      final restored = bylines(await told(newPhone, await newPhone.rules()));
      expect(restored, hasLength(original.length));
      expect(restored, isNot(original));
    });

    test(
      'a new install tells every restored song milestone with its original '
      'byline',
      () async {
        final backup = await oldPhoneBackedUp();
        final original = await told(oldPhone, await oldPhone.rules());
        await newPhone.rules(now: _newInstallFirstRun);
        await restoreOnto(newPhone, backup);
        expect(await told(newPhone, await newPhone.rules()), original);
      },
      skip:
          'Known pre-existing gap, not fixed in 1.5 (owner decision '
          '2026-12-09, Stage 2): start instants are device-local and not in '
          'backups, so a new install re-words restored item 29 song '
          'milestones. See MILESTONE_PERSISTENCE.md section 2.',
    );
  });
}

/// A dominance story as the weekly finalization records it: Ayo Nova holds
/// the Top 3 of the week ending 2026-10-25.
List<ChartMomentEvent> _dominance() {
  final weekStart = DateTime.utc(2026, 10, 18);
  ChartEntry entry(int rank) => ChartEntry(
    entity: ChartEntitySnapshot(
      entityId: rank <= 3 ? _id(_standard[rank - 1]) : 'other-$rank',
      title: rank <= 3 ? _standard[rank - 1] : 'Other $rank',
      artistId: rank <= 3 ? 'ayo' : 'other-$rank',
      artistName: rank <= 3 ? 'Ayo Nova' : 'Other $rank',
      albumTitle: rank <= 3 ? 'Locket' : null,
    ),
    rank: rank,
    qualifiedStreamCount: 300 - rank,
    lastQualifiedAt: weekStart,
    peakRank: rank,
    peakAchievedAt: weekStart,
    weeksOnChart: 1,
    movement: ChartMovement.newEntry,
  );
  final week = ChartSnapshot(
    id: 'week-2026-10-18',
    chartType: ChartType.songs,
    weekStartUtc: weekStart,
    weekEndUtc: weekStart.add(const Duration(days: 7)),
    finalizedAt: weekStart.add(const Duration(days: 7)),
    provenance: ChartSnapshotProvenance.original,
    entries: [for (var rank = 1; rank <= 200; rank++) entry(rank)],
  );
  final events = const ChartMomentArtistDominanceDetector().detect(
    snapshot: week,
    history: const [],
    createdAt: DateTime.utc(2026, 10, 25, 1),
    evidence: ChartHistoryEvidence(
      currentWeekOriginal: true,
      historyOriginUtc: DateTime.utc(2026, 1, 1),
    ),
  );
  expect(events, isNotEmpty);
  expect(events.map((e) => e.scope).toSet(), {ChartMomentScope.finalized});
  return events;
}

class _NoCorrections implements ChartCorrectionReader {
  @override
  Future<List<ChartCountCorrection>> countCorrections() async => const [];
}

class _Singles implements ReleaseChartEligibility {
  _Singles(this.ids);

  final Set<String> ids;

  @override
  Future<Set<String>> excludedAlbumIds() async => ids;
}

/// Locket's history at 25 streams: "Silver Thread" before the records
/// start, then the rest of the Standard, the Deluxe extras and the Single
/// "Night Swim" (the same plays as all_time_moment_service_milestone_records_test).
class _Plays implements QualifiedPlayRepository {
  _Plays();

  factory _Plays.locket() {
    final plays = _Plays();
    const minute = Duration(minutes: 1);
    DateTime play(String title, DateTime from, int count, Duration gap) {
      for (var i = 0; i < count; i++) {
        plays.add(_id(title), from.add(gap * i));
      }
      return from.add(gap * count);
    }

    play('Silver Thread', DateTime(2026, 10, 20, 9), 25, minute);
    var at = DateTime(2026, 10, 25, 13);
    at = play('Keep It Close', at, 25, minute * 2);
    at = play('Open Locket', at, 25, const Duration(seconds: 30));
    for (final title in _standard.skip(2)) {
      at = play(title, at, 25, minute * 2);
    }
    for (final title in [
      'Late Bloom',
      'Clasp (Acoustic)',
      'Silver Thread (Live at the Harbour Hall)',
    ]) {
      at = play(title, at, 25, minute * 2);
    }
    play('Night Swim', at, 25, const Duration(seconds: 15));
    return plays;
  }

  final List<QualifiedPlay> all = [];

  void add(String songId, DateTime atLocal) {
    final id = 'play-${all.length + 1}';
    all.add(
      QualifiedPlay(
        id: id,
        playbackSessionId: 'session-$id',
        songId: songId,
        artistId: 'ayo',
        albumId: songId == 'song-night-swim'
            ? 'album-night-swim'
            : 'album-locket',
        albumEditionId: 'edition',
        qualifiedAt: atLocal.toUtc(),
        listenedDuration: const Duration(minutes: 2),
        trackDuration: const Duration(minutes: 3),
        createdAt: atLocal.toUtc(),
      ),
    );
  }

  @override
  Future<List<QualifiedPlay>> getAll({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  }) async => List.of(all);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// "Locket" by Ayo Nova (Standard 11, Deluxe 15) and the Single "Night
/// Swim".
class _Library
    implements
        LibraryQueryRepository,
        ReleaseEditionQueryRepository,
        SongEditionMembershipQueryRepository {
  _Library.locket() {
    album('album-locket', 'Locket');
    edition('locket-standard', 'album-locket', 'Standard', [
      for (final title in _standard) _id(title),
    ], AlbumEditionType.standard);
    edition('locket-deluxe', 'album-locket', 'Deluxe', [
      for (final title in [..._standard, ..._deluxeOnly]) _id(title),
    ], AlbumEditionType.deluxe);
    for (final title in [..._standard, ..._deluxeOnly]) {
      track(_id(title), title, 'album-locket', 'Locket');
    }
    album('album-night-swim', 'Night Swim');
    edition('night-swim-single', 'album-night-swim', 'Night Swim', [
      'song-night-swim',
    ], AlbumEditionType.standard);
    track('song-night-swim', 'Night Swim', 'album-night-swim', 'Night Swim');
  }

  final List<LibraryTrack> tracks = [];
  final List<LibraryAlbum> albums = [];
  final List<LibraryReleaseEdition> editions = [];
  final List<SongEditionMembership> memberships = [];

  void album(String id, String title) => albums.add(
    LibraryAlbum(
      albumId: id,
      title: title,
      artistId: 'ayo',
      artistName: 'Ayo Nova',
      trackCount: 0,
      dateAdded: DateTime.utc(2026, 9, 1),
    ),
  );

  void edition(
    String id,
    String albumId,
    String title,
    List<String> songIds,
    AlbumEditionType type,
  ) {
    editions.add(
      LibraryReleaseEdition(
        edition: LibraryAlbumEdition(
          editionId: id,
          albumId: albumId,
          title: title,
          type: type,
          isPrimary: type == AlbumEditionType.standard,
          dateAdded: DateTime.utc(2026, 9, 1),
        ),
        trackCount: songIds.length,
      ),
    );
    memberships.addAll([
      for (final songId in songIds)
        SongEditionMembership(songId: songId, editionId: id),
    ]);
  }

  void track(String songId, String title, String albumId, String albumTitle) =>
      tracks.add(
        LibraryTrack(
          songId: songId,
          title: title,
          artistId: 'ayo',
          artistName: 'Ayo Nova',
          albumId: albumId,
          albumTitle: albumTitle,
          albumEditionId: 'edition-$songId',
          albumEditionTitle: albumTitle,
          albumEditionType: AlbumEditionType.standard,
          trackNumber: 1,
          durationSeconds: 180,
          isSingle: albumId == 'album-night-swim',
          featuredArtists: const [],
          dateAdded: DateTime.utc(2026, 9, 1),
          isAvailable: true,
        ),
      );

  @override
  Future<List<LibraryTrack>> getTracks({
    LibraryTrackOrder order = LibraryTrackOrder.title,
  }) async => tracks;

  @override
  Future<List<LibraryAlbum>> getAlbums() async => albums;

  @override
  Future<List<LibraryArtist>> getArtists() async => [
    LibraryArtist(
      artistId: 'ayo',
      name: 'Ayo Nova',
      albumCount: 2,
      songCount: 16,
      dateAdded: DateTime.utc(2026, 9, 1),
    ),
  ];

  @override
  Future<List<LibraryReleaseEdition>> getReleaseEditions() async => editions;

  @override
  Future<List<SongEditionMembership>> getSongEditionMemberships() async =>
      memberships;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
