// App Update 1.7 Audio Lab, S2: where a song's waveform comes from. The
// song's best file is resolved (F1-2) and its cached analysis (F1-1) read;
// nothing is analysed, scheduled or written. Every way there can be no
// waveform has its own honest answer.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_curve_codec.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/audio_lab/application/studio_waveform_source.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_source_resolver.dart';

import '../../../support/library_seed.dart';

class _Resolver implements TrackSourceResolver {
  TrackSourceResolution answer = const ResolvedTrackSource(
    identity: AudioContentIdentity.justRead('v1:5000:abc'),
    sizeBytes: 5000,
    modifiedAt: null,
  );
  final List<TrackAnalysisRequest> requests = [];
  Object? error;

  @override
  Future<TrackSourceResolution> resolve(TrackAnalysisRequest request) async {
    requests.add(request);
    if (error case final error?) throw error;
    return answer;
  }
}

class _Cache implements AnalysisCacheRepository {
  AnalysisCacheLookup answer = const AnalysisCacheMiss();
  final List<String> lookedUp = [];

  @override
  Future<AnalysisCacheLookup> lookup(
    AudioContentIdentity identity, {
    int? analysisVersion,
  }) async {
    lookedUp.add(identity.signature);
    return answer;
  }

  // The waveform source only ever reads.
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('The waveform source must not write the cache');
}

CachedAudioAnalysis _analysis({
  CachedAnalysisStatus status = CachedAnalysisStatus.complete,
  WaveformCurve? waveform,
  int? decodedDurationMs,
}) => CachedAudioAnalysis(
  signature: 'v1:5000:abc',
  fullHash: null,
  analysisVersion: 1,
  status: status,
  analysedAt: DateTime.utc(2026, 12, 14),
  waveform: waveform,
  decodedDurationMs: decodedDurationMs,
);

WaveformCurve _curve(int buckets) => WaveformCurve(
  10000,
  Float32List.fromList(List.filled(buckets, -0.5)),
  Float32List.fromList(List.filled(buckets, 0.5)),
);

void main() {
  sqfliteFfiInit();

  late AppDatabase app;
  late _Resolver resolver;
  late _Cache cache;
  late CachedStudioWaveformSource source;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    await seedConnectedLibrary(db, key: 'one');
    resolver = _Resolver();
    cache = _Cache();
    source = CachedStudioWaveformSource(
      database: app,
      resolver: resolver,
      cache: cache,
    );
  });

  tearDown(() => app.close());

  test('a song without a file has none to show', () async {
    final waveform = await source.waveformOf('song-one');
    expect(
      (waveform as StudioWaveformUnavailable).reason,
      TrackAnalysisUnavailableReason.noFile,
    );
    expect(resolver.requests, isEmpty);
  });

  test(
    "resolves the song's available file first, then reads the cache",
    () async {
      final db = await app.database;
      await seedMediaBinding(db, key: 'one', available: false);
      await db.insert(DatabaseTables.mediaFileBindings, {
        'id': 'binding-one-b',
        'song_id': 'song-one',
        'file_path': '/device/music/one-b.mp3',
        'normalized_path': '/device/music/one-b.mp3',
        'is_available': 1,
        'created_at': '2026-12-01T00:00:00.000Z',
        'updated_at': '2026-12-01T00:00:00.000Z',
      });
      cache.answer = AnalysisCacheHit(
        _analysis(waveform: _curve(300), decodedDurationMs: 2990),
      );

      final waveform = await source.waveformOf('song-one');

      expect(resolver.requests.single.filePath, '/device/music/one-b.mp3');
      expect(resolver.requests.single.songId, 'song-one');
      expect(cache.lookedUp, ['v1:5000:abc']);
      final ready = waveform as StudioWaveformReady;
      expect(ready.partial, isFalse);
      expect(ready.peaks.durationMs, 2990);
      expect(ready.peaks.bucketCount, 300);
    },
  );

  group('with a file', () {
    setUp(() async => seedMediaBinding(await app.database, key: 'one'));

    test('without a decoded length, the buckets give the length', () async {
      cache.answer = AnalysisCacheHit(
        _analysis(status: CachedAnalysisStatus.partial, waveform: _curve(150)),
      );
      final ready = await source.waveformOf('song-one') as StudioWaveformReady;
      expect(ready.partial, isTrue);
      expect(ready.peaks.durationMs, 1500);
    });

    test('nothing cached, or a stale row, is "not analysed yet"', () async {
      expect(
        await source.waveformOf('song-one'),
        isA<StudioWaveformNotAnalysed>(),
      );
      cache.answer = const AnalysisCacheStale(
        AnalysisCacheStaleReason.otherAlgorithmVersion,
      );
      expect(
        await source.waveformOf('song-one'),
        isA<StudioWaveformNotAnalysed>(),
      );
      cache.answer = AnalysisCacheHit(_analysis());
      expect(
        await source.waveformOf('song-one'),
        isA<StudioWaveformNotAnalysed>(),
      );
    });

    test('a failed analysis says so', () async {
      cache.answer = AnalysisCacheHit(
        _analysis(status: CachedAnalysisStatus.failed),
      );
      expect(await source.waveformOf('song-one'), isA<StudioWaveformFailed>());
    });

    test(
      'a file without a trusted identity cannot have a cached waveform',
      () async {
        resolver.answer = const ResolvedTrackSource(
          identity: null,
          sizeBytes: 5000,
          modifiedAt: null,
        );
        expect(
          await source.waveformOf('song-one'),
          isA<StudioWaveformNotCacheable>(),
        );
        expect(cache.lookedUp, isEmpty);
      },
    );

    test('a file that cannot be reached gives its reason', () async {
      resolver.answer = const UnavailableTrackSource(
        TrackAnalysisUnavailableReason.permissionDenied,
      );
      final waveform =
          await source.waveformOf('song-one') as StudioWaveformUnavailable;
      expect(waveform.reason, TrackAnalysisUnavailableReason.permissionDenied);
    });

    test('an error is reported as unavailable, never thrown', () async {
      resolver.error = StateError('boom');
      final waveform =
          await source.waveformOf('song-one') as StudioWaveformUnavailable;
      expect(waveform.reason, TrackAnalysisUnavailableReason.analysisError);
    });
  });
}
