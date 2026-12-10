// App Update 1.5 staging validation: Chart Administration corrections
// (cloud migration 20261208000001) end to end, against the isolated local
// Supabase stack sonus_cs_local (API port 55721). Synthetic users and
// records only; never staging in the cloud, never production.
//
// Skipped unless a staging target is given:
//   flutter test test/integration/staging --concurrency=1 \
//     --dart-define=SONUS_STAGING_URL=http://127.0.0.1:55721 \
//     --dart-define=SONUS_STAGING_ANON_KEY=<local demo anon key> \
//     --dart-define=SONUS_STAGING_SERVICE_KEY=<local demo service key>
// The stack must carry the whole chain 20261208000001 -> 20261210000001 ->
// 20261210000002 -> 20261210000003 (EXPR-1.5-FINAL, owner-approved
// integration 2026-12-10): the app sends and reads corrections as
// chart_correction_v2 and is ready only when the probe announces
// chart_corrections_v2.
// And, against the same stack with the chain rolled back,
//     --dart-define=SONUS_STAGING_PHASE=no-corrections
// The guard (support/staging_guard.dart) refuses every other target, and
// the server must carry its stack's marker.
//
// Two devices of one account, A and B, run the app's real sync stack
// (SyncComposition) over HTTP and the app's own Chart Administration
// service. The scenarios run in order and share one world.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/design/sonus_theme_factory.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/core/identity/entity_id.dart';
import 'package:sonus_next/features/account/application/controllers/account_controller.dart';
import 'package:sonus_next/features/account/domain/entities/account_user.dart';
import 'package:sonus_next/features/account/domain/repositories/account_repository.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/charts/presentation/pages/chart_administration_page.dart';
import 'package:sonus_next/features/library/domain/deletion/permanent_deletion_impact.dart';
import 'package:sonus_next/features/sync/application/services/cloud_correction_readiness.dart';

import 'support/staging_guard.dart';
import 'support/staging_world.dart';

const _password = 'staging-password-not-secret';

/// The cloud tables that hold an account's records.
const _cloudTables = [
  'artists',
  'albums',
  'album_editions',
  'songs',
  'artwork_assets',
  'sonus_archive_records',
];

ChartCorrectionService _corrections(StagingDevice device) =>
    ChartCorrectionService(
      store: SqliteChartCorrectionStore(device.database),
      changes: LibraryChangeSignal(),
    );

/// The qualified play id of a session [StagingDevice.play] recorded.
String _playOf(String sessionId) =>
    'play_${sessionId.substring('session_'.length)}';

/// Every row of [user] in the cloud, as text, to prove a sync wrote
/// nothing.
Future<String> _cloudState(StagingAdmin admin, String user) async {
  final state = <String, Object?>{};
  for (final table in _cloudTables) {
    final List<dynamic> rows = await admin.client
        .from(table)
        .select()
        .eq('user_id', user)
        .order(table == 'sonus_archive_records' ? 'record_id' : 'id');
    state[table] = rows;
  }
  return jsonEncode(state);
}

Future<List<Map<String, dynamic>>> _cloudCorrections(
  StagingAdmin admin,
  String user,
) => admin.archive(user, kind: 'chart_correction_v2');

/// A small library on [device]: one artist, one album, two songs.
Future<void> _seedLibrary(
  StagingDevice device,
  String Function(String) id,
) async {
  await device.artist(id('nova'));
  await device.album(id('album'), id('nova'), [id('std')]);
  await device.song(
    id('opening'),
    artistId: id('nova'),
    albumId: id('album'),
    home: id('std'),
  );
  await device.song(
    id('second'),
    artistId: id('nova'),
    albumId: id('album'),
    home: id('std'),
    track: 2,
  );
}

/// The device's signed-in account, as the page reads it.
class _SignedIn implements AccountRepository {
  _SignedIn(String userId)
    : currentUser = AccountUser(id: userId, email: 'staging@staging.invalid');

  @override
  AccountUser? currentUser;

  @override
  Stream<AccountUser?> watchAuthState() => const Stream.empty();

  @override
  Future<AccountUser?> signInWithGoogle() async => currentUser;

  @override
  Future<void> signOut() async => currentUser = null;
}

/// The widget test binding (the page checks below) answers every request
/// with 400; the staging server is reached for real. The guard has already
/// confined every request to the isolated local stack.
void _realNetwork() => HttpOverrides.global = null;

Finder _key(String key) => find.byKey(ValueKey<String>(key));

/// Settings → Advanced → Chart Administration on [device], signed in, with
/// the readiness its sync stack asks the staging server for (the probe is
/// answered before the page is pumped, so no request is made under the
/// test clock).
Future<void> _pumpAdministration(
  WidgetTester tester,
  StagingDevice device,
) async {
  Future<void> settle() async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  await tester.runAsync(device.sync.correctionReadiness.isReady);
  await tester.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final account = AccountController(repository: _SignedIn(device.userId))
    ..initialize();
  addTearDown(account.dispose);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AccountController?>.value(value: account),
        Provider<CloudCorrectionReadiness?>.value(
          value: device.sync.correctionReadiness,
        ),
      ],
      child: MaterialApp(
        theme: SonusThemeFactory.build(const SonusAppearanceSpec()),
        home: ChartAdministrationPage(service: _corrections(device)),
      ),
    ),
  );
  await settle();
}

void main() {
  final config = stagingConfig();
  if (config == null) {
    test(
      'chart corrections staging validation',
      () {},
      skip: 'no staging target (SONUS_STAGING_URL) given',
    );
    return;
  }
  if (config.phase == 'no-corrections') {
    _withoutCorrections(config);
    return;
  }
  if (config.phase.isNotEmpty) {
    test(
      'chart corrections staging validation',
      () {},
      skip: 'phase ${config.phase} run',
    );
    return;
  }

  // Unique per run, so a run never meets an earlier run's records.
  final run = 'cc${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
  String id(String x) => '${run}_$x';

  late Directory root;
  late StagingAdmin admin;
  late String user;
  late StagingDevice a;
  late StagingDevice b;
  final sessions = <String>[];

  ChartCorrectionSong song(String key) => ChartCorrectionSong(
    songId: id(key),
    title: id(key),
    artistName: id('nova'),
  );

  Future<int> total(StagingDevice device, String key) =>
      _corrections(device).effectiveTotal(id(key));

  setUpAll(() async {
    _realNetwork();
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    root = await Directory.systemTemp.createTemp('sonus_staging_cc_');
    user = await admin.createUser('cc-$run@staging.invalid', _password);
    Future<StagingDevice> open(String name) => StagingDevice.open(
      name: name,
      root: root,
      config: config,
      email: 'cc-$run@staging.invalid',
      password: _password,
      userId: user,
    );
    a = await open('a');
    b = await open('b');
  });

  tearDownAll(() async {
    await a.close();
    await b.close();
    await admin.client.dispose();
    if (Platform.environment['SONUS_STAGING_KEEP'] == null) {
      await root.delete(recursive: true);
    } else {
      stdout.writeln('Staging device databases kept in ${root.path}');
    }
  });

  test('CC0 the server carries chart corrections; both devices allow '
      'Chart Administration', () async {
    expect(await a.sync.correctionReadiness.isReady(), isTrue);
    expect(await b.sync.correctionReadiness.isReady(), isTrue);
    expect(await a.sync.deletionReadiness.isReady(), isTrue);
  });

  test('CC1 seed: a library and its listening on A reach B', () async {
    await _seedLibrary(a, id);
    for (var i = 0; i < 6; i++) {
      sessions.add(await a.play(id('opening'), DateTime.utc(2026, 11, 2 + i)));
    }
    for (var i = 0; i < 3; i++) {
      await a.play(id('second'), DateTime.utc(2026, 11, 2 + i, 18));
    }
    await a.syncNow();
    await b.syncNow();
    expect(await a.pendingOutbox(), 0);
    expect(await total(a, 'opening'), 6);
    expect(await total(b, 'opening'), 6);
    expect(await total(b, 'second'), 3);
    expect(await _cloudCorrections(admin, user), isEmpty);
  });

  late String adjustId;
  test('CC2 a correction made on A arrives on B with the same id', () async {
    adjustId = EntityId.chartCorrection();
    await _corrections(a).apply(
      AdjustStreamsRequest(id: adjustId, song: song('opening'), amount: 2),
    );
    expect(await total(a, 'opening'), 4);
    await a.syncNow();

    final cloud = await _cloudCorrections(admin, user);
    expect(cloud.map((r) => r['record_key']), [adjustId]);
    final record = cloud.single;
    expect(record['is_deleted'], isFalse);
    final correction = (record['payload'] as Map)['correction'] as Map;
    expect(correction['id'], adjustId);
    expect(correction['song_id'], id('opening'));
    expect(correction['kind'], 'adjust');
    expect(correction['count_delta'], -2);

    await b.syncNow();
    final history = await _corrections(b).history(songId: id('opening'));
    expect(history.map((c) => c.id), [adjustId]);
    expect(await total(b, 'opening'), 4);
    expect(await b.count(DatabaseTables.chartCorrections), 1);
  });

  late String removalId;
  late String undoId;
  test('CC3 a session removal replicates; its Undo replicates as its own '
      'record and the removal record is never rewritten', () async {
    removalId = EntityId.chartCorrection();
    final removed = {_playOf(sessions[0]), _playOf(sessions[1])};
    await _corrections(a).apply(
      RemoveSessionsRequest(
        id: removalId,
        song: song('opening'),
        playIds: removed,
      ),
    );
    await a.syncNow();
    await b.syncNow();
    expect(await total(b, 'opening'), 2);
    expect(
      await b.count(DatabaseTables.chartCorrectionPlays, 'correction_id = ?', [
        removalId,
      ]),
      2,
    );
    final before = (await admin.archive(
      user,
      kind: 'chart_correction_v2',
      key: removalId,
    )).single;
    expect(((before['payload'] as Map)['plays'] as List), hasLength(2));

    // A undoes the removal.
    undoId = EntityId.chartCorrection();
    await _corrections(
      a,
    ).apply(UndoCorrectionRequest(id: undoId, correctionId: removalId));
    expect(await total(a, 'opening'), 4);
    await a.syncNow();

    final cloud = await _cloudCorrections(admin, user);
    expect(cloud.map((r) => r['record_key']).toSet(), {
      adjustId,
      removalId,
      undoId,
    });
    expect(cloud.where((r) => r['is_deleted'] == true), isEmpty);
    final undo = cloud.singleWhere((r) => r['record_key'] == undoId);
    final undoRow = (undo['payload'] as Map)['correction'] as Map;
    expect(undoRow['kind'], 'undo');
    expect(undoRow['reverses_id'], removalId);
    final after = cloud.singleWhere((r) => r['record_key'] == removalId);
    expect(after['server_revision'], before['server_revision']);
    expect(after['payload'], before['payload']);

    await b.syncNow();
    expect(await total(b, 'opening'), 4);
    final onB = await _corrections(b).history(songId: id('opening'));
    expect(onB.map((c) => c.id).toSet(), {adjustId, removalId, undoId});
    expect(onB.singleWhere((c) => c.id == removalId).reversedById, undoId);
  });

  test('CC4 an Undo made on B reaches A the same way', () async {
    final undo = EntityId.chartCorrection();
    await _corrections(
      b,
    ).apply(UndoCorrectionRequest(id: undo, correctionId: adjustId));
    await b.syncNow();
    await a.syncNow();
    expect(await total(a, 'opening'), 6);
    expect(await total(b, 'opening'), 6);
    expect(
      (await _corrections(
        a,
      ).history(songId: id('opening'))).singleWhere((c) => c.id == undo).kind,
      (await _corrections(
        b,
      ).history(songId: id('opening'))).singleWhere((c) => c.id == undo).kind,
    );
    expect(await _cloudCorrections(admin, user), hasLength(4));
  });

  test('CC5 a second sync writes nothing', () async {
    // A correction on the other song, kept through the deletion below.
    await _corrections(a).apply(
      AdjustStreamsRequest(
        id: EntityId.chartCorrection(),
        song: song('second'),
        amount: 1,
      ),
    );
    await a.syncNow();
    await b.syncNow();
    expect(await total(b, 'second'), 2);

    final before = await _cloudState(admin, user);
    await a.syncNow();
    await b.syncNow();
    await a.syncNow();
    expect(await _cloudState(admin, user), before);
    expect(await a.pendingOutbox(), 0);
    expect(await b.pendingOutbox(), 0);
    expect(await a.count(DatabaseTables.chartCorrections), 5);
    expect(await b.count(DatabaseTables.chartCorrections), 5);
  });

  test('CC6 deleting the song on A empties its corrections in the cloud; '
      'B follows; the other song keeps its correction', () async {
    final impact = await a.deletion().preview(
      PermanentDeletionTarget.song(id('opening')),
    );
    expect(impact.blockers, isEmpty);
    await a.deletion().delete(impact);
    expect(
      await a.count(DatabaseTables.chartCorrections, 'song_id = ?', [
        id('opening'),
      ]),
      0,
    );
    await a.syncNow();
    expect(await a.pendingOutbox(), 0);

    expect(
      (await admin.libraryRow('songs', id('opening')))!['deleted_at'],
      isNotNull,
    );
    final cloud = await _cloudCorrections(admin, user);
    expect(cloud, hasLength(5));
    for (final row in cloud) {
      final payload = row['payload'] as Map;
      if (row['is_deleted'] == true) {
        expect(payload, isEmpty, reason: '${row['record_key']}');
      } else {
        expect(
          (payload['correction'] as Map)['song_id'],
          id('second'),
          reason: '${row['record_key']}',
        );
      }
    }
    expect(cloud.where((r) => r['is_deleted'] == true), hasLength(4));

    await b.syncNow();
    expect(await b.count(DatabaseTables.songs, 'id = ?', [id('opening')]), 0);
    expect(
      await b.count(DatabaseTables.chartCorrections, 'song_id = ?', [
        id('opening'),
      ]),
      0,
    );
    expect(await b.count(DatabaseTables.chartCorrectionPlays), 0);
    expect(await total(b, 'second'), 2);
    expect(await total(a, 'second'), 2);

    // And syncing again still writes nothing.
    final settled = await _cloudState(admin, user);
    await a.syncNow();
    await b.syncNow();
    expect(await _cloudState(admin, user), settled);
  });

  testWidgets('CC7 Chart Administration on a signed-in device: changes are '
      'allowed and said to reach the other devices', (tester) async {
    await _pumpAdministration(tester, a);
    expect(_key('chart-admin-device-notice'), findsOneWidget);
    expect(_key('chart-admin-sync-unavailable'), findsNothing);
  });
}

/// Against the same stack with the chain rolled back (its probe no
/// longer returns chart_corrections_v2): a signed-in device pauses Chart
/// Administration (the page asks this readiness) and sends nothing, and
/// every sync still succeeds.
void _withoutCorrections(StagingConfig config) {
  final run = 'nc${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
  String id(String x) => '${run}_$x';

  late Directory root;
  late StagingAdmin admin;
  late String user;
  late StagingDevice a;
  late StagingDevice b;

  setUpAll(() async {
    _realNetwork();
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    root = await Directory.systemTemp.createTemp('sonus_staging_ncc_');
    user = await admin.createUser('ncc-$run@staging.invalid', _password);
    Future<StagingDevice> open(String name) => StagingDevice.open(
      name: name,
      root: root,
      config: config,
      email: 'ncc-$run@staging.invalid',
      password: _password,
      userId: user,
    );
    a = await open('a');
    b = await open('b');
  });

  tearDownAll(() async {
    await a.close();
    await b.close();
    await admin.client.dispose();
    await root.delete(recursive: true);
  });

  test('NC1 the server is really without chart corrections; permanent '
      'deletion is still there', () async {
    expect(await a.sync.correctionReadiness.isReady(), isFalse);
    expect(await a.sync.deletionReadiness.isReady(), isTrue);
  });

  test('NC2 a correction held on the device is not sent; every sync '
      'succeeds; the other device sees none', () async {
    await _seedLibrary(a, id);
    for (var i = 0; i < 4; i++) {
      await a.play(id('opening'), DateTime.utc(2026, 11, 2 + i));
    }
    await a.syncNow();
    await b.syncNow();
    expect(
      await _corrections(b).effectiveTotal(id('opening')),
      4,
      reason: 'ordinary sync still works',
    );

    // As made before sign-in (or by a device that skipped the pause).
    final held = EntityId.chartCorrection();
    await _corrections(a).apply(
      AdjustStreamsRequest(
        id: held,
        song: ChartCorrectionSong(
          songId: id('opening'),
          title: id('opening'),
          artistName: id('nova'),
        ),
        amount: 1,
      ),
    );
    await a.syncNow();
    await a.syncNow();
    expect(await a.pendingOutbox(), 0);
    expect(await _cloudCorrections(admin, user), isEmpty);
    expect(await a.count(DatabaseTables.chartCorrections), 1);
    expect(await _corrections(a).effectiveTotal(id('opening')), 3);

    await b.syncNow();
    expect(await b.count(DatabaseTables.chartCorrections), 0);
    expect(await _corrections(b).effectiveTotal(id('opening')), 4);
    // Still paused on both devices.
    expect(await a.sync.correctionReadiness.isReady(), isFalse);
    expect(await b.sync.correctionReadiness.isReady(), isFalse);
  });

  testWidgets('NC3 Chart Administration on the signed-in device is paused; '
      'totals and history stay readable', (tester) async {
    await _pumpAdministration(tester, a);
    expect(_key('chart-admin-sync-unavailable'), findsOneWidget);
    expect(_key('chart-admin-device-notice'), findsNothing);
    final song = _key('chart-admin-song-${id('opening')}');
    await tester.ensureVisible(song);
    await tester.tap(song);
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.descendant(of: _key('chart-admin-total'), matching: find.text('3')),
      findsOneWidget,
    );
    await tester.enterText(_key('chart-admin-amount'), '1');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(_key('chart-admin-review')).onPressed,
      isNull,
    );
    expect(
      await tester.runAsync(
        () => _corrections(a).effectiveTotal(id('opening')),
      ),
      3,
    );
  });
}
