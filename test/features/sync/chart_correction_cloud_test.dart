// App Update 1.5 (B7 release hardening): Chart Administration corrections
// reach every device of the account through the cloud archive, once each,
// whatever the order, retries or interruptions; never through a server
// that cannot hold them. Disposable databases and an in-memory cloud only.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/core/events/library_change_signal.dart';
import 'package:sonus_next/features/charts/application/services/chart_correction_service.dart';
import 'package:sonus_next/features/charts/data/repositories/sqlite_chart_correction_store.dart';
import 'package:sonus_next/features/charts/domain/models/chart_correction_request.dart';
import 'package:sonus_next/features/library/application/services/permanent_deletion_service.dart';
import 'package:sonus_next/features/library/domain/deletion/permanent_deletion_impact.dart';
import 'package:sonus_next/features/sync/application/services/cloud_archive_sync_service.dart';
import 'package:sonus_next/features/sync/data/services/sqlite_cloud_archive_store.dart';
import 'package:sonus_next/features/sync/domain/models/cloud_archive_record.dart';

import '../../support/in_memory_cloud_archive.dart';

const _user = 'user_1';
final _stamp = DateTime.utc(2026, 11, 1, 12).toIso8601String();
const _opening = ChartCorrectionSong(
  songId: 'opening',
  title: 'opening',
  artistName: 'nova',
);

class _Device {
  _Device(this.name, this.dir, this.cloud);

  final String name;
  final Directory dir;
  final InMemoryCloudArchive cloud;
  DateTime now = DateTime.utc(2026, 12, 1, 12);
  late final AppDatabase database = AppDatabase(
    databaseFactory: databaseFactoryFfi,
    databasePath: p.join(dir.path, '$name.db'),
  );

  Future<Database> get db => database.database;

  SqliteCloudArchiveStore get store => SqliteCloudArchiveStore(
    appDatabase: database,
    changes: LibraryChangeSignal(),
  );

  CloudArchiveSyncService archive([InMemoryCloudArchive? gateway]) =>
      CloudArchiveSyncService(
        gateway: gateway ?? cloud,
        store: store,
        queueArtworkUpload: ({required userId, required artworkId}) async {},
      );

  Future<CloudArchiveSyncReport> sync() => archive().synchronize(_user);

  ChartCorrectionService get corrections => ChartCorrectionService(
    store: SqliteChartCorrectionStore(database, nowUtc: () => now),
    changes: LibraryChangeSignal(),
  );

  Future<int> total([String song = 'opening']) =>
      corrections.effectiveTotal(song);

  Future<void> correct(ChartCorrectionRequest request) async {
    await corrections.apply(request);
    now = now.add(const Duration(minutes: 5));
  }

  Future<int> count(String table) async =>
      (await (await db).rawQuery(
            'SELECT COUNT(*) AS n FROM $table',
          )).single['n']!
          as int;

  Future<void> seedLibrary() async {
    final d = await db;
    await d.insert(DatabaseTables.artists, {
      'id': 'nova',
      'name': 'nova',
      'canonical_name': 'nova',
      'created_at': _stamp,
      'updated_at': _stamp,
    });
    await d.insert(DatabaseTables.albums, {
      'id': 'nova_album',
      'artist_id': 'nova',
      'title': 'nova_album',
      'canonical_title': 'nova_album',
      'created_at': _stamp,
      'updated_at': _stamp,
    });
    await d.insert(DatabaseTables.albumEditions, {
      'id': 'nova_album_std',
      'album_id': 'nova_album',
      'title': 'nova_album',
      'type': 'standard',
      'is_primary': 1,
      'created_at': _stamp,
      'updated_at': _stamp,
    });
    for (final (index, song) in ['opening', 'second'].indexed) {
      await d.insert(DatabaseTables.songs, {
        'id': song,
        'artist_id': 'nova',
        'album_id': 'nova_album',
        'album_edition_id': 'nova_album_std',
        'title': song,
        'canonical_title': song,
        'track_number': index + 1,
        'duration_seconds': 200,
        'created_at': _stamp,
        'updated_at': _stamp,
      });
    }
  }

  /// A qualified play heard at [at] on this device.
  Future<void> play(String id, DateTime at, [String song = 'opening']) async {
    final d = await db;
    final stamp = at.toUtc().toIso8601String();
    await d.insert(DatabaseTables.playbackSessions, {
      'id': 'session_$id',
      'song_id': song,
      'artist_id': 'nova',
      'album_id': 'nova_album',
      'album_edition_id': 'nova_album_std',
      'song_title': song,
      'artist_name': 'nova',
      'album_title': 'nova_album',
      'album_edition_title': 'nova_album',
      'started_at': stamp,
      'ended_at': stamp,
      'listened_duration_ms': 200000,
      'track_duration_ms': 200000,
      'created_at': stamp,
      'updated_at': stamp,
    });
    await d.insert(DatabaseTables.qualifiedPlays, {
      'id': 'play_$id',
      'playback_session_id': 'session_$id',
      'song_id': song,
      'artist_id': 'nova',
      'album_id': 'nova_album',
      'album_edition_id': 'nova_album_std',
      'qualified_at': stamp,
      'listened_duration_ms': 200000,
      'track_duration_ms': 200000,
      'created_at': stamp,
    });
  }

  Future<void> close() => database.close();
}

void main() {
  sqfliteFfiInit();

  late Directory dir;
  late InMemoryCloudArchive cloud;
  late _Device a;
  late _Device b;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sonus_correction_cloud_');
    cloud = InMemoryCloudArchive()
      ..supportsDeletion = true
      ..supportsCorrections = true;
    a = _Device('a', dir, cloud);
    b = _Device('b', dir, cloud);
    for (final device in [a, b]) {
      await device.seedLibrary();
    }
    // Ten plays of "opening" heard on A in November, shared with B.
    for (var i = 0; i < 10; i++) {
      await a.play('a$i', DateTime.utc(2026, 11, 2 + i, 12));
    }
    await a.sync();
    await b.sync();
  });

  tearDown(() async {
    await a.close();
    await b.close();
    await dir.delete(recursive: true);
  });

  Iterable<CloudArchiveRecord> corrections() => cloud
      .rowsFor(_user)
      .values
      .where((r) => r.kind == CloudArchiveKind.chartCorrection);

  test('a correction reaches the other device once, with its id; syncing '
      'again writes nothing', () async {
    expect(await b.total(), 10);
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 3),
    );
    await a.sync();
    expect(corrections().map((r) => r.key), ['c1']);

    await b.sync();
    expect(await b.total(), 7);
    expect((await b.corrections.history()).single.id, 'c1');

    final writes = cloud.writes;
    await a.sync();
    await b.sync();
    expect(cloud.writes, writes, reason: 'nothing to send again');
    expect(await b.count(DatabaseTables.chartCorrections), 1);
  });

  test('session removal replicates; it cannot be undone on either device, and '
      'new plays count', () async {
    await a.correct(
      RemoveSessionsRequest(
        id: 'r1',
        song: _opening,
        playIds: {'play_a0', 'play_a1'},
      ),
    );
    await a.sync();
    await b.sync();
    expect(await b.total(), 8);
    expect(await b.count(DatabaseTables.chartCorrectionPlays), 2);

    // B hears two more.
    await b.play('b1', DateTime.utc(2026, 12, 2));
    await b.play('b2', DateTime.utc(2026, 12, 2, 1));
    await b.sync();
    await a.sync();
    expect(await a.total(), 10);
    // 1.6 production polish (owner-approved 2026-12-12): a removal is
    // permanent; its undo is refused everywhere and nothing changes.
    for (final device in [a, b]) {
      await expectLater(
        device.correct(
          const UndoCorrectionRequest(id: 'u1', correctionId: 'r1'),
        ),
        throwsA(
          isA<ChartCorrectionRejected>().having(
            (r) => r.problem,
            'problem',
            ChartCorrectionProblem.removalIsPermanent,
          ),
        ),
      );
    }
    await a.sync();
    await b.sync();
    expect(await a.total(), 10);
    expect(await b.total(), 10);
    expect(await a.count(DatabaseTables.chartCorrections), 1);
  });

  test(
    'an Undo that arrives before what it reverses waits, then applies',
    () async {
      await a.correct(
        const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 4),
      );
      await a.correct(
        const UndoCorrectionRequest(id: 'u1', correctionId: 'c1'),
      );
      await a.sync();
      final undo = corrections().singleWhere((r) => r.key == 'u1');
      final original = corrections().singleWhere((r) => r.key == 'c1');

      expect(
        await b.store.apply(undo),
        CloudArchiveApplyOutcome.missingDependencies,
      );
      expect(await b.count(DatabaseTables.chartCorrections), 0);
      expect(await b.store.apply(original), CloudArchiveApplyOutcome.applied);
      expect(await b.store.apply(undo), CloudArchiveApplyOutcome.applied);
      expect(await b.total(), 10);
      // Delivered again: nothing changes.
      expect(await b.store.apply(undo), CloudArchiveApplyOutcome.applied);
      expect(await b.count(DatabaseTables.chartCorrections), 2);
    },
  );

  test('two devices undo the same correction at once: one outcome, no '
      'failed sync', () async {
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 4),
    );
    await a.sync();
    await b.sync();
    await a.correct(const UndoCorrectionRequest(id: 'ua', correctionId: 'c1'));
    await b.correct(const UndoCorrectionRequest(id: 'ub', correctionId: 'c1'));
    await a.sync();
    await b.sync();
    await a.sync();
    expect(corrections().map((r) => r.key).toSet(), {'c1', 'ua', 'ub'});
    expect(await a.total(), 10);
    expect(await b.total(), 10);
    expect(await a.count(DatabaseTables.chartCorrections), 2);
    expect(await b.count(DatabaseTables.chartCorrections), 2);
  });

  test('a lost response is retried without a duplicate', () async {
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 2),
    );
    cloud.loseNextResponse = true;
    await expectLater(a.sync(), throwsA(isA<SocketException>()));
    await a.sync();
    expect(corrections().map((r) => r.key), ['c1']);
    await b.sync();
    expect(await b.total(), 8);
  });

  test('reset on one device; a play heard earlier offline on the other '
      'stays inside it on both', () async {
    // B is offline and hears one on Nov 20.
    await b.play('b_offline', DateTime.utc(2026, 11, 20));
    a.now = DateTime.utc(2026, 12, 1, 12);
    await a.correct(const ResetSongRequest(id: 'z1', song: _opening));
    await a.sync();
    expect(await a.total(), 0);

    // B reconnects: sends its play, receives the reset.
    await b.sync();
    await a.sync();
    expect(await b.total(), 0);
    expect(await a.total(), 0);

    // Heard after the reset, anywhere: counts on both.
    await b.play('b_new', DateTime.utc(2026, 12, 3));
    await b.sync();
    await a.sync();
    expect(await a.total(), 1);
    expect(await b.total(), 1);
  });

  test('a server without chart corrections receives none and the sync '
      'still succeeds; they are sent once it can', () async {
    cloud.supportsCorrections = false;
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 1),
    );
    final report = await a.sync();
    expect(report.skippedUnavailable, isFalse);
    expect(corrections(), isEmpty);

    cloud.supportsCorrections = true;
    await a.sync();
    await b.sync();
    expect(await b.total(), 9);
  });

  test('a restored backup from before a correction gets it back; only Undo '
      'takes one back', () async {
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 2),
    );
    await a.sync();
    // As a restore of an earlier backup leaves the ledger.
    await (await a.db).delete(DatabaseTables.chartCorrections);
    expect(await a.total(), 10);

    await a.sync();
    expect(await a.total(), 8);
    expect(corrections().single.isDeleted, isFalse);
  });

  test('a device updated from a version without corrections reads them '
      'all once, though its cursor has passed them', () async {
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 2),
    );
    await a.sync();
    // B's pull cursor is already past c1 (an older version skipped it).
    await b.play('b1', DateTime.utc(2026, 12, 2));
    await b.sync();
    final latest = cloud
        .rowsFor(_user)
        .values
        .reduce(
          (x, y) => x.serverUpdatedAt!.isAfter(y.serverUpdatedAt!) ? x : y,
        );
    await b.store.saveCursor(
      _user,
      CloudArchiveCursor(
        serverUpdatedAt: latest.serverUpdatedAt!,
        recordId: latest.recordId,
      ),
    );
    final stateDb = await b.db;
    await stateDb.delete(
      DatabaseTables.cloudArchiveState,
      where: 'kind = ?',
      whereArgs: ['chart_correction'],
    );
    await stateDb.delete(DatabaseTables.chartCorrections);
    await stateDb.delete(
      DatabaseTables.syncState,
      where: 'entity_type LIKE ?',
      whereArgs: ['archive_catch_up:%'],
    );

    await b.sync();
    expect(await b.total(), 9);
    expect(
      await b.store.caughtUp(_user, CloudArchiveKind.chartCorrection),
      isTrue,
    );
  });

  test('listening an earlier pull left behind (pages read newest first '
      'before 1.5) is recovered once', () async {
    // As the old pull left B: four sessions never downloaded, its cursor
    // already past them.
    final d = await b.db;
    for (final id in ['a0', 'a1', 'a2', 'a3']) {
      await d.delete(
        DatabaseTables.qualifiedPlays,
        where: 'id = ?',
        whereArgs: ['play_$id'],
      );
      await d.delete(
        DatabaseTables.playbackSessions,
        where: 'id = ?',
        whereArgs: ['session_$id'],
      );
      await d.delete(
        DatabaseTables.cloudArchiveState,
        where: 'record_key = ?',
        whereArgs: ['session_$id'],
      );
    }
    await d.delete(
      DatabaseTables.syncState,
      where: 'entity_type LIKE ?',
      whereArgs: ['archive_catch_up:%'],
    );
    expect(await b.total(), 6);

    final report = await b.sync();
    expect(await b.total(), 10);
    expect(report.downloaded, 4);
    expect(cloud.rowsFor(_user).values.where((r) => r.isDeleted), isEmpty);

    final again = await b.sync();
    expect(again.downloaded, 0, reason: 'once');
  });

  test('a song permanently deleted: its corrections leave the cloud emptied, '
      'and never come back to a device', () async {
    await a.correct(
      const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 2),
    );
    await a.sync();
    await b.sync();

    final deletion = PermanentDeletionService(
      appDatabase: a.database,
      userId: _user,
      isCloudLinked: (_) async => true,
      cloudDeletionReady: cloud.supportsPermanentDeletion,
      changes: LibraryChangeSignal(),
    );
    await deletion.delete(
      await deletion.preview(const PermanentDeletionTarget.song('opening')),
    );
    expect(await a.count(DatabaseTables.chartCorrections), 0);
    await a.sync();
    final c1 = corrections().single;
    expect(c1.isDeleted, isTrue);
    expect(c1.payload, isEmpty);

    await b.sync();
    expect(await b.count(DatabaseTables.chartCorrections), 0);
    await a.sync();
    expect(await a.count(DatabaseTables.chartCorrections), 0);
  });

  test('content this version cannot read waits; nothing is written', () async {
    final record = CloudArchiveRecord(
      kind: CloudArchiveKind.chartCorrection,
      key: 'future',
      payload: {
        'correction': {
          'id': 'future',
          'song_id': 'opening',
          'kind': 'rescale',
          'count_delta': 0,
          'created_at_utc': _stamp,
        },
        'plays': const [],
      },
      clientUpdatedAt: DateTime.utc(2026, 12, 1),
    );
    expect(
      await b.store.apply(record),
      CloudArchiveApplyOutcome.missingDependencies,
    );
    // A row the ledger's own checks refuse (an adjustment adding streams).
    final adding = CloudArchiveRecord(
      kind: CloudArchiveKind.chartCorrection,
      key: 'adds',
      payload: {
        'correction': {
          'id': 'adds',
          'song_id': 'opening',
          'kind': 'adjust',
          'count_delta': 5,
          'play_count': 0,
          'previous_total': 10,
          'resulting_total': 15,
          'song_title': 'opening',
          'artist_name': 'nova',
          'created_at_utc': _stamp,
        },
        'plays': const [],
      },
      clientUpdatedAt: DateTime.utc(2026, 12, 1),
    );
    expect(
      await b.store.apply(adding),
      CloudArchiveApplyOutcome.missingDependencies,
    );
    expect(await b.count(DatabaseTables.chartCorrections), 0);
    expect(await b.total(), 10);
  });

  group('CHART-ADMIN PHASE 2 (local schema v53, proposed): arrival', () {
    Future<Map<String, Object?>> row(_Device device, String id) async =>
        (await (await device.db).query(
          DatabaseTables.chartCorrections,
          where: 'id = ?',
          whereArgs: [id],
        )).single;

    test('a correction made here arrived when it was made; the upload is '
        'exactly what 1.5 sends (no arrival column)', () async {
      await a.correct(
        const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 3),
      );
      expect((await row(a, 'c1'))['received_at_utc'], isNull);
      await a.sync();
      final sent = corrections().single.payload['correction']! as Map;
      expect(sent.containsKey('received_at_utc'), isFalse);
      expect(sent['id'], 'c1');
    });

    test(
      'a synced correction records when it reached this device; an '
      'arrival in the payload is ignored; never before it was made',
      () async {
        await a.correct(
          const AdjustStreamsRequest(id: 'c1', song: _opening, amount: 3),
        );
        await a.sync();
        final record = corrections().single;
        final made = DateTime.parse(
          (record.payload['correction']! as Map)['created_at_utc']! as String,
        );

        final later = made.add(const Duration(days: 2));
        final tampered = CloudArchiveRecord(
          kind: record.kind,
          key: record.key,
          payload: {
            ...record.payload,
            'correction': {
              ...(record.payload['correction']! as Map),
              'received_at_utc': '2020-01-01T00:00:00.000Z',
            },
          },
          clientUpdatedAt: record.clientUpdatedAt,
        );
        final arriving = SqliteCloudArchiveStore(
          appDatabase: b.database,
          changes: LibraryChangeSignal(),
          now: () => later,
        );
        expect(
          await arriving.apply(tampered),
          CloudArchiveApplyOutcome.applied,
        );
        expect(
          DateTime.parse((await row(b, 'c1'))['received_at_utc']! as String),
          later,
        );

        // A device whose clock is behind the correction's own instant: the
        // arrival is the instant it was made, never earlier.
        await a.correct(
          const AdjustStreamsRequest(id: 'c2', song: _opening, amount: 1),
        );
        await a.sync();
        final second = corrections().firstWhere((r) => r.key == 'c2');
        final behind = SqliteCloudArchiveStore(
          appDatabase: b.database,
          changes: LibraryChangeSignal(),
          now: () => DateTime.utc(2026, 1, 1),
        );
        expect(await behind.apply(second), CloudArchiveApplyOutcome.applied);
        expect(
          (await row(b, 'c2'))['received_at_utc'],
          (await row(a, 'c2'))['created_at_utc'],
        );

        // Uploaded again from B: unchanged in the cloud (it refuses changes).
        final writes = cloud.writes;
        await b.sync();
        expect(cloud.writes, writes);
      },
    );
  });
}
