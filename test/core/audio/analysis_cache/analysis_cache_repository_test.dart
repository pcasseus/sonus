// F1-1: the analysis cache on a real (in-memory) SQLite database.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';

import 'analysis_fixtures.dart';

const _a = AudioContentIdentity.justRead('v1:5000:aaa', 'full-a');
final _at = DateTime.utc(2026, 12, 14, 9);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late SqliteAnalysisCacheRepository cache;

  setUp(() {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    cache = SqliteAnalysisCacheRepository(app);
  });

  tearDown(() => app.close());

  Future<CachedAudioAnalysis> hit(AudioContentIdentity identity) async {
    final result = await cache.lookup(identity);
    expect(result, isA<AnalysisCacheHit>());
    return (result as AnalysisCacheHit).entry;
  }

  Future<AnalysisCacheStaleReason> stale(AudioContentIdentity identity) async {
    final result = await cache.lookup(identity);
    expect(result, isA<AnalysisCacheStale>());
    return (result as AnalysisCacheStale).reason;
  }

  Future<List<Map<String, Object?>>> rows() async =>
      (await app.database).query(DatabaseTables.audioAnalysis);

  test('nothing cached is a miss', () async {
    expect(await cache.lookup(_a), isA<AnalysisCacheMiss>());
  });

  test('insert and read back a complete analysis, values intact', () async {
    expect(
      await cache.store(_a, completeAnalysis(), analysedAt: _at),
      AnalysisCacheStoreOutcome.stored,
    );
    final entry = await hit(_a);
    expect(entry.status, CachedAnalysisStatus.complete);
    expect(entry.silenceTrusted, isTrue);
    expect(entry.leadingSilenceMs, 400);
    expect(entry.trailingSilenceMs, 2539);
    expect(entry.integratedLufs, -8.25);
    expect(entry.loudnessRangeLu, 5.12);
    expect(entry.energyCurve!.values, [-120, -35.5, -12.25, -10]);
    expect(entry.loudnessCurve!.values, [
      -120,
      -20.5,
      -8.13,
      -7.75,
    ], reason: 'stored to 0.01 dB');
    expect(entry.waveform!.maximums, [0.5, 1.09375, 0]);
    expect(entry.decoderName, 'c2.sec.mp3.decoder.mpeg');
    expect(entry.analysedAt, _at);
    expect(entry.analysisVersion, AudioAnalysis.currentVersion);
  });

  test('storing again replaces the row: one row per audio', () async {
    await cache.store(_a, incompleteAnalysis(), analysedAt: _at);
    expect((await hit(_a)).status, CachedAnalysisStatus.partial);
    await cache.store(
      _a,
      completeAnalysis(),
      analysedAt: _at.add(const Duration(hours: 1)),
    );
    expect((await hit(_a)).status, CachedAnalysisStatus.complete);
    expect(await rows(), hasLength(1));
  });

  test('serialisation is deterministic: the same analysis gives the same '
      'row', () async {
    await cache.store(_a, completeAnalysis(), analysedAt: _at);
    final first = (await rows()).single;
    await cache.store(_a, completeAnalysis(), analysedAt: _at);
    final second = (await rows()).single;
    expect(second, first);
  });

  group('partial results', () {
    test(
      'keep unknown trailing silence unknown, and are not trusted',
      () async {
        await cache.store(_a, incompleteAnalysis(), analysedAt: _at);
        final row = (await rows()).single;
        expect(row['trailing_silence_ms'], isNull);
        expect(row['silence_trusted'], 0);
        expect(row['status'], 'partial');
        expect(row['missing_ms'], 185);
        final entry = await hit(_a);
        expect(entry.trailingSilenceMs, isNull);
        expect(
          entry.reliabilityFlags,
          contains(AnalysisReliabilityFlag.trailingSilenceUnknown),
        );
        expect(entry.integratedLufs, -8.25, reason: 'trustworthy values kept');
      },
    );
  });

  group('failed results', () {
    test('a content failure is stored with no measurement', () async {
      await cache.store(
        _a,
        failedAnalysis('malformed_stream'),
        analysedAt: _at,
      );
      final entry = await hit(_a);
      expect(entry.status, CachedAnalysisStatus.failed);
      expect(entry.failureCode, 'malformed_stream');
      expect(entry.integratedLufs, isNull);
      expect(entry.leadingSilenceMs, isNull);
    });

    test(
      'a missing file stores nothing and leaves an earlier result',
      () async {
        await cache.store(_a, completeAnalysis(), analysedAt: _at);
        expect(
          await cache.store(_a, failedAnalysis('not_found'), analysedAt: _at),
          AnalysisCacheStoreOutcome.notCacheable,
        );
        expect((await hit(_a)).status, CachedAnalysisStatus.complete);
      },
    );

    test('a cancelled analysis stores nothing', () async {
      expect(
        await cache.store(
          _a,
          const AudioAnalysis(status: AudioAnalysisStatus.cancelled),
          analysedAt: _at,
        ),
        AnalysisCacheStoreOutcome.notCacheable,
      );
      expect(await rows(), isEmpty);
    });
  });

  group('identity', () {
    test('identical audio (another copy, renamed or retagged: the same '
        'signature) reuses one result', () async {
      await cache.store(_a, completeAnalysis(), analysedAt: _at);
      const copyWithoutFullHash = AudioContentIdentity.justRead('v1:5000:aaa');
      expect(
        (await hit(copyWithoutFullHash)).status,
        CachedAnalysisStatus.complete,
      );
      expect(await rows(), hasLength(1));
    });

    test('changed audio has another signature: a miss, never the old '
        'result', () async {
      await cache.store(_a, completeAnalysis(), analysedAt: _at);
      expect(
        await cache.lookup(const AudioContentIdentity.justRead('v1:5000:bbb')),
        isA<AnalysisCacheMiss>(),
      );
    });

    test(
      'the same sampled signature with a different full hash is stale',
      () async {
        await cache.store(_a, completeAnalysis(), analysedAt: _at);
        expect(
          await stale(const AudioContentIdentity.justRead('v1:5000:aaa', 'x')),
          AnalysisCacheStaleReason.differentContent,
        );
      },
    );
  });

  group('versions', () {
    test(
      'a row from another algorithm version is stale, never current',
      () async {
        await cache.store(_a, completeAnalysis(), analysedAt: _at);
        final result = await cache.lookup(
          _a,
          analysisVersion: AudioAnalysis.currentVersion + 1,
        );
        expect(result, isA<AnalysisCacheStale>());
        expect(
          (result as AnalysisCacheStale).reason,
          AnalysisCacheStaleReason.otherAlgorithmVersion,
        );
      },
    );

    test('removeOtherVersions clears only other versions', () async {
      await cache.store(_a, completeAnalysis(), analysedAt: _at);
      final db = await app.database;
      await db.update(
        DatabaseTables.audioAnalysis,
        {'analysis_version': 99},
        where: 'audio_signature = ?',
        whereArgs: [_a.signature],
      );
      const b = AudioContentIdentity.justRead('v1:1:b');
      await cache.store(b, completeAnalysis(), analysedAt: _at);
      expect(await cache.removeOtherVersions(), 1);
      expect(await cache.lookup(_a), isA<AnalysisCacheMiss>());
      expect(await cache.lookup(b), isA<AnalysisCacheHit>());
    });
  });

  group('retry and deletion', () {
    const b = AudioContentIdentity.justRead('v1:1:b');
    const c = AudioContentIdentity.justRead('v1:1:c');

    setUp(() async {
      await cache.store(_a, completeAnalysis(), analysedAt: _at);
      await cache.store(b, incompleteAnalysis(), analysedAt: _at);
      await cache.store(c, failedAnalysis('unreadable'), analysedAt: _at);
    });

    test('removeRetryable for one signature clears only a partial or '
        'failed one', () async {
      expect(await cache.removeRetryable(signature: _a.signature), 0);
      expect(await cache.removeRetryable(signature: b.signature), 1);
      expect(await cache.lookup(b), isA<AnalysisCacheMiss>());
      expect(await cache.lookup(c), isA<AnalysisCacheHit>());
    });

    test('removeRetryable clears every partial and failed row, keeping '
        'complete ones', () async {
      expect(await cache.removeRetryable(), 2);
      expect(await cache.lookup(_a), isA<AnalysisCacheHit>());
      expect(await rows(), hasLength(1));
    });

    test('remove deletes one row', () async {
      expect(await cache.remove(_a.signature), isTrue);
      expect(await cache.remove(_a.signature), isFalse);
      expect(await rows(), hasLength(2));
    });
  });

  group('malformed rows are stale, never trusted', () {
    Future<void> corrupt(Map<String, Object?> values) async {
      await cache.store(_a, completeAnalysis(), analysedAt: _at);
      final db = await app.database;
      // Written behind the schema's back where its CHECKs allow it.
      await db.update(
        DatabaseTables.audioAnalysis,
        values,
        where: 'audio_signature = ?',
        whereArgs: [_a.signature],
      );
    }

    for (final (name, values) in <(String, Map<String, Object?>)>[
      (
        'a truncated energy curve',
        {
          'energy_curve': Uint8List.fromList([1]),
        },
      ),
      (
        'a waveform in the energy column',
        {
          'energy_curve': Uint8List.fromList([0x53, 0x57, 1, 0, 0, 0, 0, 0]),
        },
      ),
      ('a truncated waveform', {'waveform_peaks': Uint8List(3)}),
      ('a loudness curve that is text', {'loudness_curve': 'oops'}),
      ('an unknown reliability flag', {'reliability_flags': 'from_the_future'}),
      ('an unparseable time', {'analysed_at': 'yesterday'}),
      ('a number stored as text', {'integrated_lufs': 'loud'}),
    ]) {
      test(name, () async {
        await corrupt(values);
        expect(await stale(_a), AnalysisCacheStaleReason.unreadable);
      });
    }

    test('an unknown status (from a newer build) is unreadable', () async {
      await cache.store(_a, completeAnalysis(), analysedAt: _at);
      final db = await app.database;
      final row = Map<String, Object?>.of((await rows()).single);
      expect(
        () => CachedAnalysisRowMapper.fromRow({...row, 'status': 'perfect'}),
        throwsFormatException,
      );
      // And the database itself refuses to hold one.
      await expectLater(
        db.update(DatabaseTables.audioAnalysis, {'status': 'perfect'}),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('trusted silence on a partial row is caught on read', () {
      final row = CachedAnalysisRowMapper.toRow(
        (CachedAnalysisMapper.prepare(
                  incompleteAnalysis(),
                  identity: _a,
                  analysedAt: _at,
                )
                as Cacheable)
            .entry,
      );
      expect(
        () => CachedAnalysisRowMapper.fromRow({...row, 'silence_trusted': 1}),
        throwsFormatException,
      );
    });
  });
}
