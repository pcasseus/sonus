// App Update 1.7 Audio Lab: the transition facts come read-only from the
// F1-1 cache (verified against the file as it is now) and the library.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_curve_codec.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_source_resolver.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_analysis_mapper.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_facts_resolver.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';

import '../../../../../support/library_seed.dart';
import '../track_analysis/track_analysis_test_support.dart';

final _scanned = DateTime.utc(2026, 12, 1, 10);
const _stamp = '2026-12-01T00:00:00.000Z';

/// Answers lookups from [entries] by signature; records nothing else.
class _FakeCache implements AnalysisCacheRepository {
  final Map<String, CachedAudioAnalysis> entries = {};
  int writes = 0;

  @override
  Future<AnalysisCacheLookup> lookup(
    AudioContentIdentity identity, {
    int analysisVersion = AudioAnalysis.currentVersion,
  }) async {
    final entry = entries[identity.signature];
    return entry == null ? const AnalysisCacheMiss() : AnalysisCacheHit(entry);
  }

  @override
  Future<AnalysisCacheStoreOutcome> store(
    AudioContentIdentity identity,
    AudioAnalysis analysis, {
    required DateTime analysedAt,
  }) async {
    writes++;
    return AnalysisCacheStoreOutcome.notCacheable;
  }

  @override
  Future<bool> remove(String signature) async {
    writes++;
    return false;
  }

  @override
  Future<int> removeRetryable({String? signature}) async {
    writes++;
    return 0;
  }

  @override
  Future<int> removeOtherVersions({
    int analysisVersion = AudioAnalysis.currentVersion,
  }) async {
    writes++;
    return 0;
  }
}

/// A complete, trusted analysis of a 180 s recording with the given edge
/// silences (ms).
CachedAudioAnalysis _entry(
  String signature, {
  int leadingMs = 500,
  int trailingMs = 2000,
  CachedAnalysisStatus status = CachedAnalysisStatus.complete,
}) {
  const totalMs = 180000;
  final points = List<double>.generate(totalMs ~/ 100, (i) {
    final ms = i * 100;
    return ms < leadingMs || ms >= totalMs - trailingMs ? -120.0 : -12.0;
  });
  return CachedAudioAnalysis(
    signature: signature,
    fullHash: null,
    analysisVersion: AudioAnalysis.currentVersion,
    status: status,
    analysedAt: _scanned,
    declaredDurationMs: totalMs,
    decodedDurationMs: totalMs,
    leadingSilenceMs: leadingMs,
    trailingSilenceMs: trailingMs,
    silenceTrusted: status == CachedAnalysisStatus.complete,
    integratedLufs: -14,
    truePeakDbtp: -1,
    energyCurve: LevelCurve(
      LevelCurveKind.energyDbfs,
      10,
      Float64List.fromList(points),
    ),
  );
}

Future<void> _seedAlbum(
  Database db, {
  required String key,
  required String albumTitle,
  required List<String> songs,
  List<String> characteristics = const [],
  List<int>? sortPositions,
}) async {
  await db.insert(DatabaseTables.albums, {
    'id': 'album-$key',
    'artist_id': 'artist',
    'title': albumTitle,
    'canonical_title': albumTitle.toLowerCase(),
    'created_at': _stamp,
    'updated_at': _stamp,
  });
  await db.insert(DatabaseTables.albumEditions, {
    'id': 'edition-$key',
    'album_id': 'album-$key',
    'title': 'Standard',
    'type': 'standard',
    'is_primary': 1,
    'created_at': _stamp,
    'updated_at': _stamp,
  });
  for (var i = 0; i < songs.length; i++) {
    final id = songs[i];
    await db.insert(DatabaseTables.songs, {
      'id': id,
      'artist_id': 'artist',
      'album_id': 'album-$key',
      'album_edition_id': 'edition-$key',
      'title': 'Title $id',
      'canonical_title': 'title $id',
      'track_number': i + 1,
      'duration_seconds': 181,
      'version_characteristics': '["${characteristics.join('","')}"]'
          .replaceAll('[""]', '[]'),
      'created_at': _stamp,
      'updated_at': _stamp,
    });
    await db.insert(DatabaseTables.albumEditionTracks, {
      'album_edition_id': 'edition-$key',
      'song_id': id,
      'track_number': i + 1,
      'sort_position': sortPositions?[i] ?? i,
      'created_at': _stamp,
      'updated_at': _stamp,
    });
    await db.insert(DatabaseTables.mediaFileBindings, {
      'id': 'binding-$id',
      'song_id': id,
      'file_path': '/music/$id.mp3',
      'normalized_path': '/music/$id.mp3',
      'is_available': 1,
      'audio_signature': 'sig-$id',
      'signature_version': 1,
      'file_size_bytes': 5000,
      'modified_at': _scanned.toIso8601String(),
      'created_at': _stamp,
      'updated_at': _stamp,
    });
  }
}

TransitionTrackRef _ref(String id, {Duration? duration}) => TransitionTrackRef(
  songId: id,
  filePath: '/music/$id.mp3',
  duration: duration,
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late FakeFiles files;
  late _FakeCache cache;
  late TransitionFactsResolver resolver;

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    await db.insert(DatabaseTables.artists, {
      'id': 'artist',
      'name': 'Artist',
      'canonical_name': 'artist',
      'created_at': _stamp,
      'updated_at': _stamp,
    });
    await _seedAlbum(
      db,
      key: 'a',
      albumTitle: 'Album',
      songs: ['s1', 's2', 's3'],
    );
    await _seedAlbum(db, key: 'l', albumTitle: 'Live at Leeds', songs: ['l1']);
    await _seedAlbum(
      db,
      key: 'c',
      albumTitle: 'Other',
      songs: ['c1'],
      characteristics: ['live'],
    );
    files = FakeFiles();
    for (final id in ['s1', 's2', 's3', 'l1', 'c1']) {
      files.files['/music/$id.mp3'] = FakeFile(
        size: 5000,
        modifiedAt: _scanned,
      );
    }
    cache = _FakeCache();
    for (final id in ['s1', 's2', 's3', 'l1', 'c1']) {
      cache.entries['sig-$id'] = _entry('sig-$id');
    }
    resolver = TransitionFactsResolver(
      database: app,
      resolver: TrackSourceResolver(database: app, openSource: files.open),
      cache: cache,
    );
  });

  tearDown(() => app.close());

  test('a pair in album order, with verified cached analysis', () async {
    final pair = (await resolver.resolvePair(_ref('s1'), _ref('s2')))!;
    expect(pair.consecutiveInAlbum, isTrue);
    expect(pair.sameEntry, isFalse);
    final current = pair.current;
    expect(current.songId, 's1');
    expect(current.albumEditionId, 'edition-a');
    expect(current.duration, const Duration(minutes: 3));
    expect(current.live, isFalse);
    expect(current.albumContinuity, AlbumContinuity.notContinuous);
    final analysis = current.analysis!;
    expect(analysis.complete, isTrue);
    expect(analysis.silenceTrusted, isTrue);
    expect(analysis.identityVerified, isTrue);
    expect(analysis.leadingSilence, const Duration(milliseconds: 500));
    expect(analysis.trailingSilence, const Duration(seconds: 2));
    expect(analysis.leadingDigital, isTrue);
    expect(analysis.energyDbfs, hasLength(1800));
  });

  test('out of album order is not consecutive', () async {
    final pair = (await resolver.resolvePair(_ref('s1'), _ref('s3')))!;
    expect(pair.consecutiveInAlbum, isFalse);
    final across = (await resolver.resolvePair(_ref('s3'), _ref('l1')))!;
    expect(across.consecutiveInAlbum, isFalse);
  });

  test('one sounding boundary makes the whole album continuous', () async {
    cache.entries['sig-s2'] = _entry('sig-s2', trailingMs: 0);
    cache.entries['sig-s3'] = _entry('sig-s3', leadingMs: 0);
    final s1 = (await resolver.resolveTrack(_ref('s1')))!;
    expect(s1.albumContinuity, AlbumContinuity.continuous);
  });

  test(
    'an unanalysed track leaves the album unknown, asked again later',
    () async {
      cache.entries.remove('sig-s3');
      expect(
        (await resolver.resolveTrack(_ref('s1')))!.albumContinuity,
        AlbumContinuity.unknown,
      );
      cache.entries['sig-s3'] = _entry('sig-s3');
      expect(
        (await resolver.resolveTrack(_ref('s1')))!.albumContinuity,
        AlbumContinuity.notContinuous,
      );
    },
  );

  group('album order is the order the album page plays', () {
    // Device QA 2026-12-16: an import stores `sort_position` in file
    // discovery order (alphabetical there), with inferred authority; the
    // album plays by disc and track number. Tracks d1, d2, d3 are numbered
    // 1, 2, 3 but discovered as d2, d3, d1.
    setUp(() async {
      await _seedAlbum(
        await app.database,
        key: 'd',
        albumTitle: 'Discovered',
        songs: ['d1', 'd2', 'd3'],
        sortPositions: [2, 0, 1],
      );
      for (final id in ['d1', 'd2', 'd3']) {
        files.files['/music/$id.mp3'] = FakeFile(
          size: 5000,
          modifiedAt: _scanned,
        );
        cache.entries['sig-$id'] = _entry('sig-$id');
      }
    });

    test('tracks numbered in sequence are consecutive', () async {
      final pair = (await resolver.resolvePair(_ref('d1'), _ref('d2')))!;
      expect(pair.consecutiveInAlbum, isTrue);
      final discovered = (await resolver.resolvePair(_ref('d3'), _ref('d1')))!;
      expect(discovered.consecutiveInAlbum, isFalse);
    });

    test('a sounding boundary in track order makes it continuous', () async {
      // d1 runs into d2 by track number; in discovery order they are
      // never neighbours, which would wrongly leave the album trimmable.
      cache.entries['sig-d1'] = _entry('sig-d1', trailingMs: 0);
      cache.entries['sig-d2'] = _entry('sig-d2', leadingMs: 0);
      final d3 = (await resolver.resolveTrack(_ref('d3')))!;
      expect(d3.albumContinuity, AlbumContinuity.continuous);
    });

    test('a hand-ordered edition keeps its own order', () async {
      final db = await app.database;
      await db.update(
        DatabaseTables.albumEditionTracks,
        {'ordering_authority': 'manual'},
        where: 'album_edition_id = ?',
        whereArgs: ['edition-d'],
      );
      final pair = (await resolver.resolvePair(_ref('d3'), _ref('d1')))!;
      expect(pair.consecutiveInAlbum, isTrue);
    });
  });

  test('live from the album title or the live characteristic', () async {
    expect((await resolver.resolveTrack(_ref('l1')))!.live, isTrue);
    expect((await resolver.resolveTrack(_ref('c1')))!.live, isTrue);
  });

  test('a file changed since its scan is not looked up in the cache', () async {
    files.files['/music/s1.mp3'] = FakeFile(size: 5001, modifiedAt: _scanned);
    expect((await resolver.resolveTrack(_ref('s1')))!.analysis, isNull);
  });

  test(
    'a session-only result is used, unverified, when the cache has none',
    () async {
      cache.entries.remove('sig-s1');
      const request = TrackAnalysisRequest(
        songId: 's1',
        filePath: '/music/s1.mp3',
      );
      final session = TrackAnalysisResult.measured(
        request,
        _entry(''),
        source: TrackAnalysisSource.analysedSessionOnly,
      );
      final facts = (await resolver.resolveTrack(
        TransitionTrackRef(
          songId: 's1',
          filePath: '/music/s1.mp3',
          sessionAnalysis: session,
        ),
      ))!;
      expect(facts.analysis, isNotNull);
      expect(facts.analysis!.identityVerified, isFalse);
    },
  );

  test(
    'durations: the engine first, then declared, then the library',
    () async {
      expect(
        (await resolver.resolveTrack(
          _ref('s1', duration: const Duration(milliseconds: 180123)),
        ))!.duration,
        const Duration(milliseconds: 180123),
      );
      cache.entries.remove('sig-s1');
      expect(
        (await resolver.resolveTrack(_ref('s1')))!.duration,
        const Duration(seconds: 181),
      );
    },
  );

  test('a song not in the library gives nothing', () async {
    expect(await resolver.resolvePair(_ref('nope'), _ref('s1')), isNull);
  });

  test('Repeat One resolves one recording as both sides', () async {
    final pair = (await resolver.resolvePair(
      _ref('s1'),
      _ref('s1'),
      sameEntry: true,
    ))!;
    expect(pair.sameEntry, isTrue);
    expect(pair.consecutiveInAlbum, isFalse);
    expect(pair.next.songId, 's1');
  });

  test('read-only: the database and the cache are unchanged', () async {
    final db = await app.database;
    final before = await snapshotDatabase(db);
    await resolver.resolvePair(_ref('s1'), _ref('s2'));
    await resolver.resolvePair(_ref('s3'), _ref('l1'));
    expect(await snapshotDatabase(db), before);
    expect(cache.writes, 0);
  });

  group('vocals from synced lyrics (F6-6)', () {
    const lrc =
        '[00:10.00]First sung line\n'
        '[00:14.00]Second sung line\n'
        '[00:20.00]\n'
        '[00:40.00]Back after the break\n';

    Future<void> lyrics(
      String songId, {
      String? synced = lrc,
      String? source,
      double? confidence,
      int? offsetMs,
    }) async {
      final db = await app.database;
      await db.insert(DatabaseTables.trackLyrics, {
        'song_id': songId,
        'plain_text': 'words',
        'synced_text': synced,
        'created_at': _stamp,
        'updated_at': _stamp,
        'synced_source': source,
        'synced_user_edited_at': source == 'user' ? _stamp : null,
        'synced_confidence': confidence,
        'offset_ms': offsetMs,
      });
    }

    Future<TrackVocalFacts?> vocalsOf(String songId) async =>
        (await resolver.resolveTrack(_ref(songId)))!.analysis!.vocals;

    test('a sung line counts until the next line, or a blank line', () async {
      await lyrics('s1', source: 'provider');
      final vocals = (await vocalsOf('s1'))!;
      expect(vocals.confidence, 0.8);
      expect(vocals.at(const Duration(seconds: 9)), 0);
      expect(vocals.at(const Duration(seconds: 12)), 0.9);
      expect(vocals.at(const Duration(seconds: 19)), 0.9);
      expect(vocals.at(const Duration(seconds: 30)), 0, reason: 'the break');
      expect(vocals.at(const Duration(seconds: 45)), 0.9);
      expect(vocals.at(const Duration(seconds: 49)), 0, reason: 'line cap');
    });

    test('the listener\'s timing correction is applied', () async {
      await lyrics('s1', source: 'embedded', offsetMs: 2000);
      final vocals = (await vocalsOf('s1'))!;
      expect(vocals.at(const Duration(milliseconds: 8500)), 0.9);
      expect(vocals.at(const Duration(milliseconds: 7500)), 0);
    });

    test(
      'older lyrics with no recorded source are trusted a little less',
      () async {
        await lyrics('s1');
        expect((await vocalsOf('s1'))!.confidence, 0.7);
      },
    );

    test('an AutoLyrics draft never reaches the vocal guard', () async {
      await lyrics('s1', source: 'generated', confidence: 0.95);
      final vocals = (await vocalsOf('s1'))!;
      expect(vocals.confidence, 0.5);
      expect(
        vocals.confidence,
        lessThan(
          const FusionIntelligence.experimental().minimumVocalConfidence,
        ),
      );
    });

    test('no synced lyrics is unknown, never "no vocals"', () async {
      expect(await vocalsOf('s1'), isNull);
      await lyrics('s2', synced: null, source: null);
      expect(await vocalsOf('s2'), isNull);
      await lyrics('s3', synced: '[00:05.00]\n[00:30.00]\n', source: 'user');
      expect(await vocalsOf('s3'), isNull, reason: 'no sung line');
    });

    test('unreadable lyrics fall back to unknown, keeping the rest', () async {
      await lyrics('s1', synced: 'no timestamps at all', source: 'sidecarLrc');
      final facts = (await resolver.resolveTrack(_ref('s1')))!;
      expect(facts.analysis!.vocals, isNull);
      expect(facts.analysis!.complete, isTrue);
    });
  });

  group('digital silence from the energy curve', () {
    test('only whole points at the floor are digital', () {
      final curve = [-120.0, -120.0, -80.0, -12.0];
      expect(
        TransitionAnalysisMapper.digitalOver(
          curve,
          Duration.zero,
          const Duration(milliseconds: 200),
        ),
        isTrue,
      );
      expect(
        TransitionAnalysisMapper.digitalOver(
          curve,
          Duration.zero,
          const Duration(milliseconds: 300),
        ),
        isFalse,
      );
      expect(
        TransitionAnalysisMapper.digitalOver(
          curve,
          const Duration(milliseconds: 20),
          const Duration(milliseconds: 90),
        ),
        isNull,
      );
    });

    test('a failed analysis has no facts', () {
      expect(
        TransitionAnalysisMapper.factsOf(
          CachedAudioAnalysis(
            signature: 'x',
            fullHash: null,
            analysisVersion: AudioAnalysis.currentVersion,
            status: CachedAnalysisStatus.failed,
            analysedAt: _scanned,
          ),
          identityVerified: true,
        ),
        isNull,
      );
    });
  });
}
