// Sonus 1.7 identity repair: a played song whose binding has no audio
// identity (a restored library relinked through Recovery) gets one from its
// file, so its analysis is stored and reused; every other resolver stays
// read-only.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/import/application/services/binding_identity_baseline.dart';
import 'package:sonus_next/features/import/domain/services/audio_byte_source.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_service.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_source_resolver.dart';

import '../../../../../core/audio/analysis_cache/analysis_fixtures.dart';
import '../../../../../support/library_seed.dart';
import '../../../../../support/synthetic_mp3.dart';
import 'track_analysis_test_support.dart';

final _modified = DateTime.utc(2026, 12, 11, 12, 10, 27);
const _restored = TrackAnalysisRequest(
  songId: 'song-one',
  filePath: '/device/music/one.mp3',
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late Map<String, Uint8List> disk;
  late Map<String, DateTime> changedAt;
  final services = <TrackAnalysisService>[];

  Future<AudioByteSource?> open(String path) async {
    final bytes = disk[path];
    return bytes == null
        ? null
        : (MemoryAudioByteSource(bytes)
            ..lastModified = changedAt[path] ?? _modified);
  }

  TrackSourceResolver readOnlyResolver() =>
      TrackSourceResolver(database: app, openSource: open);

  TrackAnalysisService analysis({
    required FakeAnalyser analyser,
    bool repairs = true,
  }) {
    final service = TrackAnalysisService(
      analyser: analyser,
      cache: SqliteAnalysisCacheRepository(app),
      resolver: TrackSourceResolver(
        database: app,
        openSource: open,
        baseline: repairs
            ? BindingIdentityBaseline(appDatabase: app, openSource: open)
            : null,
      ),
      clock: () => DateTime.utc(2026, 12, 16),
    );
    services.add(service);
    return service;
  }

  FakeAnalyser analyser() => FakeAnalyser(resultFor: (_) => completeAnalysis());

  Future<Map<String, Object?>> binding(String key) async =>
      (await (await app.database).query(
        DatabaseTables.mediaFileBindings,
        where: 'id = ?',
        whereArgs: ['binding-$key'],
      )).single;

  Future<List<Map<String, Object?>>> analyses() async =>
      (await app.database).query(DatabaseTables.audioAnalysis);

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    await seedConnectedLibrary(db, key: 'one');
    await seedConnectedLibrary(db, key: 'two', week: 1);
    await seedMediaBinding(db, key: 'one');
    await seedMediaBinding(db, key: 'two');
    changedAt = {};
    disk = {
      _restored.filePath: syntheticMp3(syntheticAudio(seed: 1)),
      '/device/music/two.mp3': syntheticMp3(syntheticAudio(seed: 2)),
    };
  });

  tearDown(() async {
    for (final service in services) {
      await service.dispose();
    }
    services.clear();
    await app.close();
  });

  test('a restored song\'s analysis is stored, then reused from the cache '
      'after a restart', () async {
    final first = await analysis(analyser: analyser()).analyse(_restored);
    expect(first.outcome, TrackAnalysisOutcome.complete);
    expect(first.source, TrackAnalysisSource.analysedAndStored);

    final signature = (await binding('one'))['audio_signature'];
    expect(signature, isNotNull);
    expect((await analyses()).single['audio_signature'], signature);

    // A new service has no session memory: only the cache can answer.
    final later = analyser();
    final again = await analysis(analyser: later).analyse(_restored);
    expect(again.source, TrackAnalysisSource.cache);
    expect(later.jobs, isEmpty, reason: 'never decoded again');
  });

  test(
    'without the repair the same song stays session-only (the defect)',
    () async {
      final result = await analysis(
        analyser: analyser(),
        repairs: false,
      ).analyse(_restored);
      expect(result.source, TrackAnalysisSource.analysedSessionOnly);
      expect(await analyses(), isEmpty);
      expect((await binding('one'))['audio_signature'], isNull);
    },
  );

  test('the planner\'s and levelling\'s read-only resolvers never write, '
      'and see the identity once it is recorded', () async {
    final before = await binding('one');
    final early = await readOnlyResolver().resolve(_restored);
    expect((early as ResolvedTrackSource).identity, isNull);
    expect(await binding('one'), before);

    await analysis(analyser: analyser()).analyse(_restored);

    final later = await readOnlyResolver().resolve(_restored);
    expect((later as ResolvedTrackSource).identity, isNotNull);
    expect(
      later.identity!.signature,
      (await binding('one'))['audio_signature'],
    );
  });

  test('only the played song is repaired; history, charts and songs are '
      'unchanged', () async {
    final db = await app.database;
    final before = await snapshotDatabase(db);

    await analysis(analyser: analyser()).analyse(_restored);

    final after = await snapshotDatabase(db);
    for (final table in before.keys) {
      if (table == DatabaseTables.mediaFileBindings ||
          table == DatabaseTables.audioAnalysis) {
        continue;
      }
      expect(after[table], before[table], reason: table);
    }
    expect((await binding('two'))['audio_signature'], isNull);
  });

  test('a missing file is unavailable and nothing is written', () async {
    disk.remove(_restored.filePath);
    final db = await app.database;
    final before = await snapshotDatabase(db);

    final result = await analysis(analyser: analyser()).analyse(_restored);
    expect(result.outcome, TrackAnalysisOutcome.unavailable);
    expect(await snapshotDatabase(db), before);
  });

  test('a file changed since its identity was recorded is analysed for the '
      'session only and its identity is kept', () async {
    await analysis(analyser: analyser()).analyse(_restored);
    final recorded = await binding('one');

    disk[_restored.filePath] = syntheticMp3(syntheticAudio(frames: 401));
    changedAt[_restored.filePath] = _modified.add(const Duration(hours: 1));
    final result = await analysis(analyser: analyser()).analyse(_restored);
    expect(result.source, TrackAnalysisSource.analysedSessionOnly);
    expect(await binding('one'), recorded);
    expect(await analyses(), hasLength(1));
  });

  test('audio another song already holds stays session-only', () async {
    // Song two's file is byte-identical audio and was recorded first.
    disk['/device/music/two.mp3'] = disk[_restored.filePath]!;
    final two = await analysis(analyser: analyser()).analyse(
      const TrackAnalysisRequest(
        songId: 'song-two',
        filePath: '/device/music/two.mp3',
      ),
    );
    expect(two.source, TrackAnalysisSource.analysedAndStored);

    final one = await analysis(analyser: analyser()).analyse(_restored);
    expect(one.source, TrackAnalysisSource.analysedSessionOnly);
    expect((await binding('one'))['audio_signature'], isNull);
  });
}
