// App Update 1.2 staging validation: old-client compatibility. Runs in two
// phases alternating with the App Update 1.1 client (4f7a36d) driven from
// its own worktree against the same isolated stack:
//   old-a  (1.1)   a 1.1 device seeds a library and history, syncs;
//   old-b  (this)  a 1.2 device permanently deletes a song;
//   old-c  (1.1)   the 1.1 device syncs again, keeps using its stale copy;
//                  a fresh 1.1 install connects;
//   old-d  (this)  the 1.2 device syncs; nothing came back.
// Hand-off files live outside the repository (test_runs), in
// SONUS_STAGING_HANDOFF_DIR (default: the App Update 1.2 run's folder).
// Skipped unless --dart-define=SONUS_STAGING_PHASE=old-b or old-d.
//
// App Update 1.5 (migration 20261208000001): old-b also makes Chart
// Administration corrections, one on the song it then deletes (emptied in
// the cloud) and one on a song that stays, so the old client syncs past
// correction records; old-d checks the old client left them untouched.
// Against a 1.4 client (which knows permanent deletion, so it removes the
// song itself) old-a records knowsDeletions in the hand-off.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/core/identity/entity_id.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/library/domain/deletion/permanent_deletion_impact.dart';

import 'support/staging_guard.dart';
import 'support/staging_world.dart';

const _dir = String.fromEnvironment(
  'SONUS_STAGING_HANDOFF_DIR',
  defaultValue: r'C:\Projects\Sonus\test_runs\au12\staging\oldclient',
);

Map<String, dynamic> _read(String name) =>
    jsonDecode(File(p.join(_dir, name)).readAsStringSync())
        as Map<String, dynamic>;

void main() {
  final config = stagingConfig();
  if (config == null || !const {'old-b', 'old-d'}.contains(config.phase)) {
    test(
      'old-client compatibility',
      () {},
      skip: 'runs only in the old-b / old-d staging phases',
    );
    return;
  }

  late StagingAdmin admin;
  late StagingDevice modern;
  final h = _read('handoff.json');
  final run = h['run'] as String;
  final user = h['userId'] as String;
  String id(String x) => '${run}_$x';

  ChartCorrectionService corrections() => ChartCorrectionService(
    store: SqliteChartCorrectionStore(modern.database),
    changes: LibraryChangeSignal(),
  );

  Future<void> correct(String song) => corrections().apply(
    AdjustStreamsRequest(
      id: EntityId.chartCorrection(),
      song: ChartCorrectionSong(
        songId: id(song),
        title: id(song),
        artistName: id('artist'),
      ),
      amount: 1,
    ),
  );

  /// The account's correction records in the cloud, by key.
  Future<Map<String, Object?>> cloudCorrections() async => {
    for (final row in await admin.archive(user, kind: 'chart_correction_v2'))
      row['record_key'] as String: {
        'is_deleted': row['is_deleted'],
        'server_revision': row['server_revision'],
        'payload': row['payload'],
      },
  };

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    admin = StagingAdmin(config);
    await admin.assertStagingServer();
    modern = await StagingDevice.open(
      name: 'modern',
      root: await Directory(p.join(_dir, 'devices')).create(recursive: true),
      config: config,
      email: h['email'] as String,
      password: h['password'] as String,
      userId: user,
    );
  });

  tearDownAll(() async {
    await modern.close();
    await admin.client.dispose();
  });

  if (config.phase == 'old-b') {
    test(
      'old-b: a 1.2 device deletes a song the 1.1 device uploaded',
      () async {
        await modern.syncNow();
        expect(
          await modern.count(DatabaseTables.songs, 'id = ?', [id('target')]),
          1,
        );
        // A correction of the song about to be deleted, in the cloud first.
        await correct('target');
        await modern.syncNow();
        final impact = await modern.deletion().preview(
          PermanentDeletionTarget.song(id('target')),
        );
        expect(impact.blockers, isEmpty);
        expect(impact.playbackSessionIds, hasLength(2));
        await modern.deletion().delete(impact);
        await modern.syncNow();
        expect(await modern.pendingOutbox(), 0);

        expect(
          (await admin.libraryRow('songs', id('target')))!['deleted_at'],
          isNotNull,
        );
        final record = (await admin.archive(
          user,
          kind: 'library_deletion',
        )).single;

        // A correction of a song that stays.
        await correct('keeper');
        await modern.syncNow();
        expect(await modern.pendingOutbox(), 0);
        final cloud = await cloudCorrections();
        expect(cloud, hasLength(2));
        final states = [
          for (final row in cloud.values) (row! as Map)['is_deleted'],
        ];
        expect(states, unorderedEquals([true, false]));
        for (final row in cloud.values.cast<Map<String, Object?>>()) {
          if (row['is_deleted'] == true) {
            expect(row['payload'], <String, Object?>{});
          }
        }
        File(p.join(_dir, 'phase_b.json')).writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert({
            'deletedSessions': impact.playbackSessionIds.toList(),
            'recordPayload': record['payload'],
            'recordRevision': record['server_revision'],
            'corrections': cloud,
            'keeperTotal': await corrections().effectiveTotal(id('keeper')),
          }),
        );
      },
    );
  }

  if (config.phase == 'old-d') {
    test('old-d: after the 1.1 devices, nothing came back on the 1.2 device '
        'or in the cloud', () async {
      final c = _read('phase_c.json');
      final b = _read('phase_b.json');
      await modern.syncNow();
      await modern.syncNow();
      expect(
        await modern.count(DatabaseTables.songs, 'id = ?', [id('target')]),
        0,
      );
      expect(
        await modern.count(DatabaseTables.playbackSessions, 'song_id = ?', [
          id('target'),
        ]),
        0,
      );
      expect(await modern.pendingOutbox(), 0);
      final song = (await admin.libraryRow('songs', id('target')))!;
      expect(song['deleted_at'], isNotNull);
      expect(song['title'], id('target'));
      if (h['knowsDeletions'] == true) {
        // A client that knows permanent deletion (1.2 and later) removed
        // the song itself, so it never listened to it again.
        expect(c['targetStillOnOldDevice'], 0);
        expect(c['stalePlay'], isNull);
      } else {
        // Listening the 1.1 device recorded for the deleted song
        // afterwards: removed from the cloud by the 1.2 device, emptied.
        final stale = c['stalePlay'] as String?;
        expect(stale, isNotNull);
        final row = (await admin.archive(
          user,
          kind: 'listening_session',
          key: stale,
        )).single;
        expect(row['is_deleted'], isTrue);
        expect(row['payload'], <String, Object?>{});
      }
      final live = (await admin.archive(user, kind: 'listening_session')).where(
        (r) =>
            r['is_deleted'] != true &&
            ((r['payload'] as Map)['session'] as Map)['song_id'] ==
                id('target'),
      );
      expect(live, isEmpty);

      // Chart corrections (App Update 1.5): the old client left every
      // record as it was; the one on the kept song still counts here.
      if (b['corrections'] != null) {
        expect(await cloudCorrections(), b['corrections']);
        expect(
          await modern.count(DatabaseTables.chartCorrections, 'song_id = ?', [
            id('keeper'),
          ]),
          1,
        );
        expect(
          await modern.count(DatabaseTables.chartCorrections, 'song_id = ?', [
            id('target'),
          ]),
          0,
        );
        // The old client's later plays of the kept song count; the
        // correction still takes one away.
        final keeperPlays = await modern.count(
          DatabaseTables.qualifiedPlays,
          'song_id = ?',
          [id('keeper')],
        );
        expect(keeperPlays, greaterThan(1));
        expect(
          await corrections().effectiveTotal(id('keeper')),
          keeperPlays - 1,
        );
      }
    });
  }
}
