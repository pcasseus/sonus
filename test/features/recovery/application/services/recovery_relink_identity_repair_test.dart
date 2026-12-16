// Sonus 1.7 identity repair, end to end on real files: a restored library
// relinked through Recovery has bindings without an audio identity; the
// first time a song is analysed its identity is recorded, so its analysis
// is stored and reused. A repeated relink keeps it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/import/application/services/binding_identity_baseline.dart';
import 'package:sonus_next/features/import/application/services/metadata_resolver.dart';
import 'package:sonus_next/features/import/data/services/audio_byte_sources.dart';
import 'package:sonus_next/features/import/domain/models/audio_metadata.dart';
import 'package:sonus_next/features/import/domain/models/import_candidate.dart';
import 'package:sonus_next/features/import/domain/services/audio_metadata_reader.dart';
import 'package:sonus_next/features/import/domain/services/import_candidate_discovery.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_service.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_source_resolver.dart';
import 'package:sonus_next/features/recovery/application/services/recovery_audio_service.dart';

import '../../../../core/audio/analysis_cache/analysis_fixtures.dart';
import '../../../../support/recovery_fixtures.dart';
import '../../../../support/synthetic_mp3.dart';
import '../../../player/application/services/track_analysis/track_analysis_test_support.dart';

class _Tags implements AudioMetadataReader {
  @override
  Future<AudioMetadata> read(ImportCandidate candidate) async => AudioMetadata(
    title: 'Song',
    artistName: 'Artist ${path.basename(path.dirname(candidate.filePath))}',
    albumTitle: 'Album ${path.basename(path.dirname(candidate.filePath))}',
    durationSeconds: 200,
    trackNumber: 1,
    discNumber: 1,
    isSingle: false,
    featuredArtists: const [],
  );
}

class _Folder implements ImportCandidateDiscovery {
  _Folder(this.files);

  final List<String> files;

  @override
  Future<ImportCandidate> discoverFile(
    String filePath, {
    DateTime? discoveredAt,
  }) async => _candidate(filePath, discoveredAt);

  @override
  Future<List<ImportCandidate>> discoverFolder(
    String rootPath, {
    DateTime? discoveredAt,
  }) async => [for (final file in files) _candidate(file, discoveredAt)];

  ImportCandidate _candidate(String filePath, DateTime? at) => ImportCandidate(
    filePath: filePath,
    normalizedPath: filePath.replaceAll('\\', '/').toLowerCase(),
    discoveredAt: at ?? DateTime.utc(2026, 12, 11),
    structure: ImportCandidateStructure.artistAlbum,
  );
}

void main() {
  sqfliteFfiInit();

  late Directory root;
  late AppDatabase app;
  late List<String> files;
  final services = <TrackAnalysisService>[];

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sonus_identity_repair_');
    app = fileAppDatabase(root, 'restored.db');
    final db = await app.database;
    // A restored library: songs with history and charts, no bindings.
    await seedConnectedLibrary(db, key: 'a');
    await seedConnectedLibrary(db, key: 'b', week: 1);
    files = [];
    for (final (key, seed) in [('a', 1), ('b', 2)]) {
      final file = File(path.join(root.path, 'music', key, '01 Song.mp3'));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(syntheticMp3(syntheticAudio(seed: seed)));
      files.add(file.path);
    }
  });

  tearDown(() async {
    for (final service in services) {
      await service.dispose();
    }
    services.clear();
    await app.close();
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> relink() => RecoveryAudioRelinkService(
    appDatabase: app,
    candidateDiscovery: _Folder(files),
    metadataResolver: MetadataResolver(
      primaryReader: _Tags(),
      fallbackReader: _Tags(),
    ),
  ).relinkFolder(path.join(root.path, 'music'));

  TrackAnalysisService analysis(FakeAnalyser analyser) {
    final openSource = audioByteSourceOpener();
    final service = TrackAnalysisService(
      analyser: analyser,
      cache: SqliteAnalysisCacheRepository(app),
      resolver: TrackSourceResolver(
        database: app,
        openSource: openSource,
        baseline: BindingIdentityBaseline(
          appDatabase: app,
          openSource: openSource,
        ),
      ),
    );
    services.add(service);
    return service;
  }

  FakeAnalyser analyser() => FakeAnalyser(resultFor: (_) => completeAnalysis());

  Future<Map<String, Object?>> bindingOf(String key) async =>
      (await (await app.database).query(
        DatabaseTables.mediaFileBindings,
        where: 'song_id = ?',
        whereArgs: ['song-$key'],
      )).single;

  test('a relinked song gets its identity when first analysed, and its '
      'analysis is reused', () async {
    await relink();
    // The relink alone records no identity (the diagnosed gap).
    expect((await bindingOf('a'))['audio_signature'], isNull);
    expect((await bindingOf('a'))['file_size_bytes'], isNull);

    final db = await app.database;
    final before = await snapshotDatabase(db);
    final request = TrackAnalysisRequest(songId: 'song-a', filePath: files[0]);

    final first = await analysis(analyser()).analyse(request);
    expect(first.source, TrackAnalysisSource.analysedAndStored);
    final binding = await bindingOf('a');
    expect(binding['audio_signature'], isNotNull);
    expect(binding['audio_full_hash'], isNotNull);
    expect(binding['file_size_bytes'], await File(files[0]).length());
    expect(binding['modified_at'], isNotNull);
    expect((await bindingOf('b'))['audio_signature'], isNull);

    final later = analyser();
    expect(
      (await analysis(later).analyse(request)).source,
      TrackAnalysisSource.cache,
    );
    expect(later.jobs, isEmpty);

    // Songs, history, charts, lyrics, reviews and sync are untouched.
    final after = await snapshotDatabase(db);
    for (final table in before.keys) {
      if (table == DatabaseTables.mediaFileBindings ||
          table == DatabaseTables.audioAnalysis) {
        continue;
      }
      expect(after[table], before[table], reason: table);
    }

    // Relinking again keeps the recorded identity, and the cache answers.
    await relink();
    expect(
      (await bindingOf('a'))['audio_signature'],
      binding['audio_signature'],
    );
    expect(
      (await analysis(analyser()).analyse(request)).source,
      TrackAnalysisSource.cache,
    );
  });

  test('a relinked file that has since disappeared gets nothing', () async {
    await relink();
    await File(files[1]).delete();
    final result = await analysis(
      analyser(),
    ).analyse(TrackAnalysisRequest(songId: 'song-b', filePath: files[1]));
    expect(result.outcome, TrackAnalysisOutcome.unavailable);
    expect((await bindingOf('b'))['audio_signature'], isNull);
  });
}
