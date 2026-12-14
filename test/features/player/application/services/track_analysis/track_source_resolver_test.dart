// App Update 1.7 Audio Lab, F1-2: a queued recording's cache identity
// comes only from its own, unchanged library binding.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_source_resolver.dart';

import '../../../../../support/library_seed.dart';
import 'track_analysis_test_support.dart';

final _scanned = DateTime.utc(2026, 12, 1, 10);
const _request = TrackAnalysisRequest(
  songId: 'song-one',
  filePath: '/device/music/one.mp3',
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late FakeFiles files;
  late TrackSourceResolver resolver;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    await seedConnectedLibrary(db, key: 'one');
    await seedMediaBinding(db, key: 'one');
    await db.update(DatabaseTables.mediaFileBindings, {
      'audio_signature': 'v1:5000:aaa',
      'audio_full_hash': 'full',
      'signature_version': 1,
      'file_size_bytes': 5000,
      'modified_at': _scanned.toIso8601String(),
    });
    files = FakeFiles()
      ..files[_request.filePath] = FakeFile(size: 5000, modifiedAt: _scanned);
    resolver = TrackSourceResolver(database: app, openSource: files.open);
  });

  tearDown(() => app.close());

  Future<ResolvedTrackSource> resolved(TrackAnalysisRequest request) async {
    final result = await resolver.resolve(request);
    expect(result, isA<ResolvedTrackSource>());
    return result as ResolvedTrackSource;
  }

  test('an unchanged file has its binding identity and state', () async {
    final source = await resolved(_request);
    expect(source.identity!.signature, 'v1:5000:aaa');
    expect(source.identity!.fullHash, 'full');
    expect(source.sizeBytes, 5000);
  });

  test('another song, or the same song from another file, has none', () async {
    files.files['/elsewhere/one.mp3'] = FakeFile(
      size: 5000,
      modifiedAt: _scanned,
    );
    expect(
      (await resolved(
        const TrackAnalysisRequest(
          songId: 'song-one',
          filePath: '/elsewhere/one.mp3',
        ),
      )).identity,
      isNull,
    );
    expect(
      (await resolved(
        TrackAnalysisRequest(songId: 'song-two', filePath: _request.filePath),
      )).identity,
      isNull,
    );
  });

  test('a file whose time is unknown cannot be shown unchanged', () async {
    files.files[_request.filePath]!.modifiedAt = null;
    expect((await resolved(_request)).identity, isNull);
  });

  test('bindings read under other signature rules give no identity', () async {
    await (await app.database).update(DatabaseTables.mediaFileBindings, {
      'signature_version': 2,
    });
    expect((await resolved(_request)).identity, isNull);
  });

  test('the resolver never writes the binding', () async {
    files.files[_request.filePath]!.size = 9;
    final db = await app.database;
    final before = await db.query(DatabaseTables.mediaFileBindings);
    await resolver.resolve(_request);
    expect(await db.query(DatabaseTables.mediaFileBindings), before);
  });

  test('missing and forbidden files are unavailable', () async {
    files.files.clear();
    expect(
      ((await resolver.resolve(_request)) as UnavailableTrackSource).reason,
      TrackAnalysisUnavailableReason.sourceMissing,
    );
    files.forbidden.add(_request.filePath);
    expect(
      ((await resolver.resolve(_request)) as UnavailableTrackSource).reason,
      TrackAnalysisUnavailableReason.permissionDenied,
    );
  });
}
