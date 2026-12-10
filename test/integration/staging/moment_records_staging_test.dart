// Stage 2 staging validation: Moments compatibility migration
// (cloud migration 20261210000001, capability moment_records_v1) end to
// end, against the isolated local Supabase stack sonus_cs_local (API port
// 55721). Synthetic users and records only; never staging in the cloud,
// never production. The guard (support/staging_guard.dart) refuses every
// other target, and the server must carry its stack's marker.
//
// Skipped unless a staging target is given (see
// chart_corrections_staging_test.dart for the defines). Phases:
//   (none)             with 20261210000001 applied: device A, with stories
//                      of every kind, its starts and their first words,
//                      uploads; a fresh device B restores them word for
//                      word with the same ids and times, nothing
//                      duplicated; a second sync writes nothing. With
//                      SONUS_STAGING_HANDOFF_DIR, the account and the
//                      cloud's moment records are handed to the old
//                      clients (moments_handoff.json).
//   no-moments         with 20261210000001 rolled back (after real use:
//                      the probe no longer offers moment_records_v1): a
//                      new account's device uploads nothing new (no
//                      moment_event, moment_rule_start or moment_wording),
//                      exactly as before Stage 2; ordinary sync works.
//   moments-forward    20261210000001 applied again: the same devices now
//                      send and receive every moment record, once.
//   moments-after-old  after the old clients (1.4, 1.0) synced the first
//                      account: every moment record in the cloud is as A
//                      left it, and A and B sync without change.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/charts/application/services/chart_moment_feed_aggregator.dart';
import 'package:sonus_next/features/charts/application/services/moment_rules_activation.dart';
import 'package:sonus_next/features/charts/application/services/moment_wording_store.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_moment_repository.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_moment_rule_start_mirror.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_moment_wording_repository.dart';
import 'package:sonus_next/features/charts/data/services/shared_preferences_moment_rules_activation_store.dart';
import 'package:sonus_next/features/charts/domain/moments/chart_moment_rules.dart';
import 'package:sonus_next/features/charts/domain/moments/milestone_record_fact.dart';
import 'package:sonus_next/features/charts/domain/moments/moment_archive_compatibility.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_editorial_desk.dart';
import 'package:sonus_next/features/charts/presentation/editorial/moment_story_wordings.dart';
import 'package:sonus_next/features/sync/data/gateways/supabase_cloud_archive_gateway.dart';

import '../../features/charts/presentation/editorial/moment_editorial_test.dart'
    as fixtures;
import '../../support/locket_moments.dart';
import 'support/staging_guard.dart';
import 'support/staging_world.dart';

const _password = 'staging-password-not-secret';

const _handoff = String.fromEnvironment('SONUS_STAGING_HANDOFF_DIR');

/// The old phone's starts (odd instants, found by value).
const _cadenceStart = '2026-10-20T05:41:13.579Z';
const _recordsStart = '2026-10-25T11:07:31.246Z';
const _dominanceStart = '2026-10-19T03:14:15.926Z';
const _jointStart = '2026-10-10T08:05:50.843Z';

/// When device B first runs Sonus, before it signs in.
final _bFirstRun = DateTime.utc(2026, 12, 12, 9, 30);

const _momentKinds = ['moment_event', 'moment_rule_start', 'moment_wording'];

/// The archive kinds every version before Stage 2 reads (1.5 at 3bcd44d;
/// 1.0 reads the first seven).
const _olderKinds = {
  'playlist',
  'listening_session',
  'lyrics',
  'artwork_crop',
  'release_classification',
  'project_assignment',
  'all_time_moment',
  'library_deletion',
  // What 1.5 reads. Corrections are now sent as chart_correction_v2
  // (EXPR-1.5-FINAL, owner-approved integration 2026-12-10), which no
  // older version reads; the server gate refuses new chart_correction
  // records.
  'chart_correction',
};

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

typedef _Told = (String, String, String, String, String?, String);

/// One device's Moments: its recorded starts, its rules (as the app wires
/// them, with the backed-up, synced copy of the starts) and its feed.
class _Moments {
  _Moments(this.device);

  final StagingDevice device;
  final preferences = _Preferences();

  late final _store = SharedPreferencesMomentRulesActivationStore(preferences);

  SqliteChartMomentRepository get repository =>
      SqliteChartMomentRepository(device.database);

  SqliteMomentWordingRepository get wordings =>
      SqliteMomentWordingRepository(device.database);

  Future<ChartMomentRules> rules({DateTime? now}) => MomentRulesActivation(
    store: _store,
    milestoneCadence: _store,
    milestoneRecords: _store,
    dominance: _store,
    jointControl: _store,
    wordingSnapshots: _store,
    startMirror: SqliteMomentRuleStartMirror(device.database),
    now: now == null ? null : () => now,
  ).rules();

  Future<List<MomentStory>> composed(ChartMomentRules rules) async =>
      MomentEditorialDesk(
        lookups: fixtures.FakeLookups(
          artists: {'ayo': 'Ayo Nova', 'lumen': 'Lumen'},
        ),
        rules: rules,
      ).compose(
        const ChartMomentFeedAggregator().aggregate(
          await repository.getRecent(),
        ),
      );

  /// Every story as the feed tells it: composed, then with its kept words.
  Future<List<_Told>> told(ChartMomentRules rules) async {
    final kept = await wordings.readAll();
    return [
      for (final composed in await composed(rules))
        if (MomentStoryWordings.told(
              composed,
              kept[MomentStoryWording.keyFor(composed.id)],
            )
            case final story)
          (
            story.id,
            story.family.name,
            story.publisher.name,
            story.headline,
            story.body,
            story.occurredAt.toUtc().toIso8601String(),
          ),
    ];
  }

  /// The feed shows every story once: each keepable one is kept word for
  /// word, as the Moments feed keeps them when first shown.
  Future<List<MomentStory>> show(ChartMomentRules rules) async {
    final stories = await composed(rules);
    await wordings.keep([
      for (final story in stories)
        if (MomentStoryWordings.keepable(story))
          MomentStoryWordings.of(story, DateTime.utc(2026, 10, 27, 11)),
    ], restoreGeneration: wordings.restoreGeneration);
    return stories;
  }
}

/// Device A as it was: every kind of story recorded, its starts, and the
/// words of every story it showed.
Future<List<MomentStory>> _recordEverything(_Moments a) async {
  a.preferences.values.addAll({
    SharedPreferencesMomentRulesActivationStore.milestoneCadenceKey:
        _cadenceStart,
    SharedPreferencesMomentRulesActivationStore.milestoneRecordsKey:
        _recordsStart,
    SharedPreferencesMomentRulesActivationStore.dominanceKey: _dominanceStart,
    SharedPreferencesMomentRulesActivationStore.jointControlKey: _jointStart,
  });
  final rules = await a.rules();
  await locketDetector(
    a.repository,
  ).record(referenceLocal: locketToday, rules: rules);
  await a.repository.saveAll(locketDominance());
  await a.repository.saveAll(locketJointControl());
  return a.show(rules);
}

/// The device's stored Moments, every column.
Future<List<Map<String, Object?>>> _rows(StagingDevice device) async =>
    (await device.db).query(DatabaseTables.chartMomentEvents, orderBy: 'id');

Future<List<Map<String, Object?>>> _table(
  StagingDevice device,
  String table,
  String orderBy,
) async => (await device.db).query(table, orderBy: orderBy);

/// The account's archive rows of [kinds], by record id, with every column
/// a later sync could change.
Future<Map<String, Object?>> _cloud(
  StagingAdmin admin,
  String user,
  Iterable<String> kinds,
) async {
  final state = <String, Object?>{};
  for (final kind in kinds) {
    for (final row in await admin.archive(user, kind: kind)) {
      state['${row['kind']}:${row['record_key']}'] = {
        'is_deleted': row['is_deleted'],
        'server_revision': row['server_revision'],
        'server_updated_at': row['server_updated_at'],
        'payload': row['payload'],
      };
    }
  }
  return state;
}

Future<Map<String, Object?>> _cloudAll(StagingAdmin admin, String user) async {
  final List<dynamic> rows = await admin.client
      .from('sonus_archive_records')
      .select('kind, record_key, is_deleted, server_revision, payload')
      .eq('user_id', user);
  return {
    for (final row in rows.cast<Map<String, dynamic>>())
      '${row['kind']}:${row['record_key']}': row,
  };
}

Future<bool> _capable(StagingDevice device) =>
    SupabaseCloudArchiveGateway(client: device.client).supportsMomentRecords();

void _write(String name, Map<String, Object?> json) => File(
  p.join(_handoff, name),
).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(json));

Map<String, dynamic> _read(String name) =>
    jsonDecode(File(p.join(_handoff, name)).readAsStringSync())
        as Map<String, dynamic>;

void main() {
  final config = stagingConfig();
  if (config == null) {
    test(
      'moment records staging validation',
      () {},
      skip: 'no staging target (SONUS_STAGING_URL) given',
    );
    return;
  }
  switch (config.phase) {
    case '':
      _withCapability(config);
    case 'no-moments':
      _withoutCapability(config);
    case 'moments-forward':
      _forwardAgain(config);
    case 'moments-after-old':
      _afterOldClients(config);
    default:
      test(
        'moment records staging validation',
        () {},
        skip: 'phase ${config.phase} run',
      );
  }
}

/// Opens a device of [h]'s account, its database under [root].
Future<StagingDevice> _open(
  StagingConfig config,
  Directory root,
  String name,
  Map<String, dynamic> h,
) => StagingDevice.open(
  name: name,
  root: root,
  config: config,
  email: h['email'] as String,
  password: h['password'] as String,
  userId: h['userId'] as String,
);

void _withCapability(StagingConfig config) {
  final run = 'mr${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
  late Directory root;
  late StagingAdmin admin;
  late Map<String, dynamic> h;
  late StagingDevice a;
  late StagingDevice b;
  late _Moments momentsA;
  late _Moments momentsB;
  late List<MomentStory> shown;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    root = _handoff.isEmpty
        ? await Directory.systemTemp.createTemp('sonus_staging_mr_')
        : await Directory(
            p.join(_handoff, 'devices_moments'),
          ).create(recursive: true);
    h = {'run': run, 'email': 'mr-$run@staging.invalid', 'password': _password};
    h['userId'] = await admin.createUser(h['email'] as String, _password);
    a = await _open(config, root, 'a', h);
    b = await _open(config, root, 'b', h);
    momentsA = _Moments(a);
    momentsB = _Moments(b);
  });

  tearDownAll(() async {
    await a.close();
    await b.close();
    await admin.client.dispose();
    if (_handoff.isEmpty &&
        Platform.environment['SONUS_STAGING_KEEP'] == null) {
      await root.delete(recursive: true);
    }
  });

  String user() => h['userId'] as String;

  test('MR0 the server offers moment_records_v1 (and the earlier '
      'capabilities)', () async {
    expect(await _capable(a), isTrue);
    expect(await a.sync.correctionReadiness.isReady(), isTrue);
    expect(await a.sync.deletionReadiness.isReady(), isTrue);
  });

  test('MR1 device A sends every kind: milestone records and weekly '
      'dominance and joint control as moment_event, only 1.0 types as '
      'all_time_moment, its starts, and its words', () async {
    shown = await _recordEverything(momentsA);
    final stored = await _rows(a);
    final types = {for (final row in stored) row['event_type']};
    // Every kind of story: new edition milestones and Deluxe-exclusive
    // ones (editionTrackMilestone, editionComplete), artist
    // fastest-to-threshold records, song milestones, weekly dominance and
    // joint control.
    for (final type in MilestoneRecordFact.types) {
      expect(types, contains(type.name));
    }
    expect(types, contains('lifetimeStreamMilestone'));
    expect(
      stored.where(
        (row) => (row['source_id'] as String? ?? '').startsWith('dominance:'),
      ),
      isNotEmpty,
    );
    expect(
      stored.where(
        (row) => (row['source_id'] as String? ?? '').startsWith('joint:'),
      ),
      isNotEmpty,
    );
    expect(shown.where(MomentStoryWordings.keepable), isNotEmpty);

    await a.syncNow();
    await a.syncNow();
    expect(await a.pendingOutbox(), 0);

    final events = await admin.archive(user(), kind: 'moment_event');
    final allTime = await admin.archive(user(), kind: 'all_time_moment');
    final starts = await admin.archive(user(), kind: 'moment_rule_start');
    final words = await admin.archive(user(), kind: 'moment_wording');

    final recordTypes = {
      for (final type in MilestoneRecordFact.types) type.name,
    };
    expect(
      {for (final r in events) r['record_key']},
      {
        for (final row in stored)
          if (recordTypes.contains(row['event_type']) ||
              MomentArchiveCompatibility.weeklySourcePrefixes.any(
                (prefix) =>
                    (row['source_id'] as String? ?? '').startsWith(prefix),
              ))
            row['deduplication_key'],
      },
    );
    expect(
      {for (final r in allTime) r['record_key']},
      {
        for (final row in stored)
          if (row['scope'] == 'allTime' &&
              MomentArchiveCompatibility.sonus10EventTypes.contains(
                row['event_type'],
              ))
            row['deduplication_key'],
      },
    );
    for (final r in allTime) {
      expect(
        MomentArchiveCompatibility.sonus10EventTypes,
        contains((r['payload'] as Map)['event_type']),
      );
    }
    expect(
      {for (final r in starts) r['record_key']: r['payload']},
      {
        'milestone_cadence_1_5': {
          'name': 'milestone_cadence_1_5',
          'from_utc': _cadenceStart,
        },
        'milestone_records_1_5': {
          'name': 'milestone_records_1_5',
          'from_utc': _recordsStart,
        },
        'dominance_1_2': {'name': 'dominance_1_2', 'from_utc': _dominanceStart},
        'joint_control_1_2': {
          'name': 'joint_control_1_2',
          'from_utc': _jointStart,
        },
      },
    );
    expect(words, hasLength(shown.where(MomentStoryWordings.keepable).length));
    for (final r in [...events, ...allTime, ...starts, ...words]) {
      expect(r['is_deleted'], isFalse);
    }
    // What an older version reads (the kinds it knows) holds no type it
    // does not know.
    final older = (await admin.archive(
      user(),
    )).where((r) => _olderKinds.contains(r['kind']));
    for (final r in older.where((r) => r['kind'] == 'all_time_moment')) {
      expect(
        MomentArchiveCompatibility.sonus10EventTypes,
        contains((r['payload'] as Map)['event_type']),
      );
    }
  });

  test('MR2 a fresh device B restores every story word for word with the '
      'same ids and times, adopts the cadence start, keeps its own '
      'recording-only starts, and nothing is duplicated', () async {
    // B's first run, then sign-in and its first sync.
    await momentsB.rules(now: _bFirstRun);
    await b.syncNow();
    await b.syncNow();
    expect(await b.pendingOutbox(), 0);

    expect(await _rows(b), await _rows(a));
    expect(
      await _table(b, DatabaseTables.momentStoryWordings, 'story_key'),
      await _table(a, DatabaseTables.momentStoryWordings, 'story_key'),
    );
    final rules = await momentsB.rules();
    expect(rules.milestoneCadenceFromUtc, DateTime.parse(_cadenceStart));
    expect(rules.milestoneRecordsFromUtc, _bFirstRun);
    final expected = [
      for (final story in shown)
        (
          story.id,
          story.family.name,
          story.publisher.name,
          story.headline,
          story.body,
          story.occurredAt.toUtc().toIso8601String(),
        ),
    ];
    expect(await momentsB.told(rules), expected);
    // No story is told twice; every id is unique.
    expect(expected.map((s) => s.$1).toSet(), hasLength(expected.length));
  });

  test('MR3 a second sync on both devices writes nothing, in the cloud or '
      'on either device', () async {
    final cloudBefore = await _cloudAll(admin, user());
    final aRows = await _rows(a);
    final bRows = await _rows(b);
    final bWords = await _table(
      b,
      DatabaseTables.momentStoryWordings,
      'story_key',
    );
    final bStarts = await _table(b, DatabaseTables.momentRuleStarts, 'name');
    await a.syncNow();
    await b.syncNow();
    await a.syncNow();
    expect(await _cloudAll(admin, user()), cloudBefore);
    expect(await _rows(a), aRows);
    expect(await _rows(b), bRows);
    expect(
      await _table(b, DatabaseTables.momentStoryWordings, 'story_key'),
      bWords,
    );
    expect(await _table(b, DatabaseTables.momentRuleStarts, 'name'), bStarts);
    // B's later own starts never replaced the first copies.
    final starts = {
      for (final r in await admin.archive(user(), kind: 'moment_rule_start'))
        r['record_key']: (r['payload'] as Map)['from_utc'],
    };
    expect(starts['milestone_records_1_5'], _recordsStart);
  });

  test('MR4 recording again on B over the same plays adds nothing, and its '
      'sync sends nothing', () async {
    final rows = await _rows(b);
    final cloudBefore = await _cloudAll(admin, user());
    await locketDetector(
      momentsB.repository,
    ).record(referenceLocal: locketToday, rules: await momentsB.rules());
    await momentsB.show(await momentsB.rules());
    expect(await _rows(b), rows);
    await b.syncNow();
    expect(await _cloudAll(admin, user()), cloudBefore);
  });

  test('MR5 hand-off for the old clients', () async {
    if (_handoff.isEmpty) {
      markTestSkipped('no SONUS_STAGING_HANDOFF_DIR');
      return;
    }
    _write('moments_handoff.json', {
      ...h,
      'cloudMoments': await _cloud(admin, user(), [
        ..._momentKinds,
        'all_time_moment',
      ]),
      'allTimeMomentKeys': [
        for (final r in await admin.archive(user(), kind: 'all_time_moment'))
          r['record_key'],
      ],
      'aMomentRows': (await _rows(a)).length,
      'aWordingRows': (await _table(
        a,
        DatabaseTables.momentStoryWordings,
        'story_key',
      )).length,
    });
  });
}

void _withoutCapability(StagingConfig config) {
  final run = 'nm${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
  late Directory root;
  late StagingAdmin admin;
  late Map<String, dynamic> h;
  late StagingDevice a;
  late StagingDevice b;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    if (_handoff.isEmpty) {
      throw StateError('the no-moments phase needs SONUS_STAGING_HANDOFF_DIR');
    }
    root = await Directory(
      p.join(_handoff, 'devices_nocap'),
    ).create(recursive: true);
    h = {'run': run, 'email': 'nm-$run@staging.invalid', 'password': _password};
    h['userId'] = await admin.createUser(h['email'] as String, _password);
    a = await _open(config, root, 'a', h);
    b = await _open(config, root, 'b', h);
  });

  tearDownAll(() async {
    await a.close();
    await b.close();
    await admin.client.dispose();
  });

  String user() => h['userId'] as String;
  String id(String x) => '${run}_$x';

  test('NM0 the server is really without moment_records_v1, and still '
      'offers the earlier capabilities', () async {
    expect(await _capable(a), isFalse);
    expect(await a.sync.correctionReadiness.isReady(), isTrue);
    expect(await a.sync.deletionReadiness.isReady(), isTrue);
  });

  test('NM1 a device with every kind uploads nothing new: exactly as before '
      'Stage 2; listening and the 1.0 Moments still sync', () async {
    final moments = _Moments(a);
    await _recordEverything(moments);
    await a.artist(id('nova'));
    await a.album(id('album'), id('nova'), [id('std')]);
    await a.song(
      id('song'),
      artistId: id('nova'),
      albumId: id('album'),
      home: id('std'),
    );
    await a.play(id('song'), DateTime.utc(2026, 10, 6, 12));
    await a.syncNow();
    await a.syncNow();
    expect(await a.pendingOutbox(), 0);

    for (final kind in _momentKinds) {
      expect(await admin.archive(user(), kind: kind), isEmpty, reason: kind);
    }
    final allTime = await admin.archive(user(), kind: 'all_time_moment');
    expect(allTime, isNotEmpty);
    for (final r in allTime) {
      expect(
        MomentArchiveCompatibility.sonus10EventTypes,
        contains((r['payload'] as Map)['event_type']),
      );
    }
    expect(
      await admin.archive(user(), kind: 'listening_session'),
      hasLength(1),
    );

    await b.syncNow();
    expect(await b.pendingOutbox(), 0);
    expect(await b.count(DatabaseTables.songs, 'id = ?', [id('song')]), 1);
    expect(await b.count(DatabaseTables.playbackSessions), 1);
    // B holds the 1.0 Moments only: no milestone record, no weekly story,
    // no start, no words.
    final bTypes = {for (final row in await _rows(b)) row['event_type']};
    for (final type in MilestoneRecordFact.types) {
      expect(bTypes, isNot(contains(type.name)));
    }
    expect(
      await b.count(DatabaseTables.chartMomentEvents, "scope = 'finalized'"),
      0,
    );
    expect(await b.count(DatabaseTables.momentRuleStarts), 0);
    expect(await b.count(DatabaseTables.momentStoryWordings), 0);

    _write('moments_nocap.json', {
      ...h,
      'aMomentRows': (await _rows(a)).length,
      'bMomentRowsWithout': (await _rows(b)).length,
      'aWordingRows': await a.count(DatabaseTables.momentStoryWordings),
      'aStartRows': await a.count(DatabaseTables.momentRuleStarts),
    });
  });
}

void _forwardAgain(StagingConfig config) {
  late StagingAdmin admin;
  late Map<String, dynamic> h;
  late StagingDevice a;
  late StagingDevice b;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    h = _read('moments_nocap.json');
    final root = Directory(p.join(_handoff, 'devices_nocap'));
    a = await _open(config, root, 'a', h);
    b = await _open(config, root, 'b', h);
  });

  tearDownAll(() async {
    await a.close();
    await b.close();
    await admin.client.dispose();
  });

  String user() => h['userId'] as String;

  test('MF1 with the capability back, the same devices send and receive '
      'every moment record once; a second sync writes nothing', () async {
    expect(await _capable(a), isTrue);
    await a.syncNow();
    await a.syncNow();
    expect(await a.pendingOutbox(), 0);
    expect(
      await admin.archive(user(), kind: 'moment_rule_start'),
      hasLength(h['aStartRows'] as int),
    );
    expect(
      await admin.archive(user(), kind: 'moment_wording'),
      hasLength(h['aWordingRows'] as int),
    );
    expect(await admin.archive(user(), kind: 'moment_event'), isNotEmpty);

    await b.syncNow();
    await b.syncNow();
    expect(await _rows(b), await _rows(a));
    expect(
      await _table(b, DatabaseTables.momentStoryWordings, 'story_key'),
      await _table(a, DatabaseTables.momentStoryWordings, 'story_key'),
    );
    expect(
      await b.count(DatabaseTables.momentRuleStarts),
      h['aStartRows'] as int,
    );

    final before = await _cloudAll(admin, user());
    await a.syncNow();
    await b.syncNow();
    expect(await _cloudAll(admin, user()), before);
  });
}

void _afterOldClients(StagingConfig config) {
  late StagingAdmin admin;
  late Map<String, dynamic> h;
  late StagingDevice a;
  late StagingDevice b;

  setUpAll(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    h = _read('moments_handoff.json');
    final root = Directory(p.join(_handoff, 'devices_moments'));
    a = await _open(config, root, 'a', h);
    b = await _open(config, root, 'b', h);
  });

  tearDownAll(() async {
    await a.close();
    await b.close();
    await admin.client.dispose();
  });

  String user() => h['userId'] as String;

  test('MO1 after the old clients synced, every moment record in the cloud '
      'is as A left it; A and B sync without change', () async {
    final kinds = [..._momentKinds, 'all_time_moment'];
    expect(await _cloud(admin, user(), kinds), h['cloudMoments']);
    final aRows = await _rows(a);
    final bRows = await _rows(b);
    expect(aRows, hasLength(h['aMomentRows'] as int));
    await a.syncNow();
    await b.syncNow();
    expect(await _cloud(admin, user(), kinds), h['cloudMoments']);
    expect(await _rows(a), aRows);
    expect(await _rows(b), bRows);
    expect(await _rows(b), await _rows(a));
    expect(
      await a.count(DatabaseTables.momentStoryWordings),
      h['aWordingRows'] as int,
    );
  });
}
