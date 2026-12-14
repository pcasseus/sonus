// App Update 1.7 Audio Lab, F1-2: the track analysis service against a
// real (in-memory) database and cache, with a fake analyser and files.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_result.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_analysis_service.dart';
import 'package:sonus_next/features/player/application/services/track_analysis/track_source_resolver.dart';

import '../../../../../core/audio/analysis_cache/analysis_fixtures.dart';
import '../../../../../support/library_seed.dart';
import 'track_analysis_test_support.dart';

final _scanned = DateTime.utc(2026, 12, 1, 10);
final _now = DateTime.utc(2026, 12, 14, 9);

const _mp3 = TrackAnalysisRequest(
  songId: 'song-one',
  filePath: '/device/music/one.mp3',
);
const _unsigned = TrackAnalysisRequest(
  songId: 'song-two',
  filePath: '/device/music/two.mp3',
);

void main() {
  setUpAll(sqfliteFfiInit);

  late AppDatabase app;
  late FakeAnalyser analyser;
  late FakeFiles files;
  late TrackAnalysisService service;
  late SqliteAnalysisCacheRepository cache;

  TrackAnalysisService build({bool manual = false}) => TrackAnalysisService(
    analyser: analyser = FakeAnalyser(
      manual: manual,
      resultFor: (_) => completeAnalysis(),
    ),
    cache: cache,
    resolver: TrackSourceResolver(database: app, openSource: files.open),
    clock: () => _now,
  );

  /// Gives song [key]'s binding the audio identity the library scan
  /// recorded (`seedMediaBinding` leaves it unread, as for non-MP3 audio).
  Future<void> sign(String key, {String signature = 'v1:5000:aaa'}) async {
    final db = await app.database;
    await db.update(
      DatabaseTables.mediaFileBindings,
      {
        'audio_signature': signature,
        'audio_full_hash': 'full-$key',
        'signature_version': 1,
        'file_size_bytes': 5000,
        'modified_at': _scanned.toIso8601String(),
      },
      where: 'song_id = ?',
      whereArgs: ['song-$key'],
    );
  }

  Future<List<Map<String, Object?>>> rows() async =>
      (await app.database).query(DatabaseTables.audioAnalysis);

  setUp(() async {
    app = AppDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    final db = await app.database;
    for (final key in ['one', 'two']) {
      await seedConnectedLibrary(db, key: key, week: key == 'one' ? 0 : 1);
      await seedMediaBinding(db, key: key);
    }
    await sign('one');
    files = FakeFiles()
      ..files[_mp3.filePath] = FakeFile(size: 5000, modifiedAt: _scanned)
      ..files[_unsigned.filePath] = FakeFile(size: 7000, modifiedAt: _scanned);
    cache = SqliteAnalysisCacheRepository(app);
    service = build();
  });

  tearDown(() async {
    await service.dispose();
    await app.close();
  });

  group('an MP3 recording with a library identity', () {
    test('is analysed once, stored, then answered from the cache', () async {
      final first = await service.analyse(_mp3);
      expect(first.outcome, TrackAnalysisOutcome.complete);
      expect(first.source, TrackAnalysisSource.analysedAndStored);
      expect(await rows(), hasLength(1));
      expect((await rows()).single['audio_signature'], 'v1:5000:aaa');

      final again = await service.analyse(_mp3);
      expect(again.outcome, TrackAnalysisOutcome.complete);
      expect(again.source, TrackAnalysisSource.cache);
      expect(analyser.jobs, hasLength(1), reason: 'never decoded twice');
    });

    test('a complete analysis confirms its silence boundaries', () async {
      final result = await service.analyse(_mp3);
      expect(result.silenceConfirmed, isTrue);
      expect(result.confirmedLeadingSilence, const Duration(milliseconds: 400));
      expect(
        result.confirmedTrailingSilence,
        const Duration(milliseconds: 2539),
      );
    });

    test('a partial result is kept, never confirms silence, and is not '
        'decoded again until a deliberate retry', () async {
      analyser.resultFor = (_) => incompleteAnalysis();
      final partial = await service.analyse(_mp3);
      expect(partial.outcome, TrackAnalysisOutcome.partial);
      expect(partial.silenceConfirmed, isFalse);
      expect(partial.confirmedTrailingSilence, isNull);
      expect(partial.confirmedLeadingSilence, isNull);
      expect(partial.analysis!.trailingSilenceMs, isNull);

      expect((await service.analyse(_mp3)).source, TrackAnalysisSource.cache);
      expect(analyser.jobs, hasLength(1));

      analyser.resultFor = (_) => completeAnalysis();
      final retried = await service.analyse(_mp3, retry: true);
      expect(retried.outcome, TrackAnalysisOutcome.complete);
      expect(analyser.jobs, hasLength(2));
      expect((await rows()).single['status'], 'complete');
    });

    test(
      'suspected phase cancellation stays partial (F1-1 safeguard)',
      () async {
        analyser.resultFor = (_) => completeAnalysis(
          peaksValue: peaks(samplePeak: 0.9, monoPeak: 0.05),
        );
        final result = await service.analyse(_mp3);
        expect(result.outcome, TrackAnalysisOutcome.partial);
        expect(result.silenceConfirmed, isFalse);
        expect(
          result.analysis!.reliabilityFlags,
          contains(AnalysisReliabilityFlag.monoCancellationSuspected),
        );
      },
    );

    test(
      'a corrupt recording is failed, stored, and not decoded again',
      () async {
        analyser.resultFor = (_) => failedAnalysis('malformed_stream');
        final failed = await service.analyse(_mp3);
        expect(failed.outcome, TrackAnalysisOutcome.failed);
        expect(failed.analysis!.failureCode, 'malformed_stream');
        expect(failed.silenceConfirmed, isFalse);
        expect(
          (await service.analyse(_mp3)).outcome,
          TrackAnalysisOutcome.failed,
        );
        expect(analyser.jobs, hasLength(1));
      },
    );

    test(
      'a result of another algorithm version is replaced, never used',
      () async {
        await service.analyse(_mp3);
        await (await app.database).update(DatabaseTables.audioAnalysis, {
          'analysis_version': AudioAnalysis.currentVersion + 7,
          'integrated_lufs': -30.0,
        });
        final result = await service.analyse(_mp3);
        expect(result.source, TrackAnalysisSource.analysedAndStored);
        expect(result.analysis!.integratedLufs, -8.25);
        expect(
          (await rows()).single['analysis_version'],
          AudioAnalysis.currentVersion,
        );
        expect(analyser.jobs, hasLength(2));
      },
    );

    test('a row whose full hash disagrees is analysed again', () async {
      await service.analyse(_mp3);
      await (await app.database).update(DatabaseTables.audioAnalysis, {
        'audio_full_hash': 'another-recording',
      });
      expect(
        (await service.analyse(_mp3)).source,
        TrackAnalysisSource.analysedAndStored,
      );
      expect((await rows()).single['audio_full_hash'], 'full-one');
    });

    test('removeOutdatedResults clears other versions only', () async {
      await service.analyse(_mp3);
      expect(await service.removeOutdatedResults(), 0);
      await (await app.database).update(DatabaseTables.audioAnalysis, {
        'analysis_version': 99,
      });
      expect(await service.removeOutdatedResults(), 1);
      expect(await rows(), isEmpty);
    });
  });

  group('recordings without a trusted identity are analysed, not stored', () {
    test('no signature (non-MP3 today): session-only, decoded once a '
        'session', () async {
      final result = await service.analyse(_unsigned);
      expect(result.outcome, TrackAnalysisOutcome.complete);
      expect(result.source, TrackAnalysisSource.analysedSessionOnly);
      expect(result.analysis!.identified, isFalse);
      expect(await rows(), isEmpty);

      final again = await service.analyse(_unsigned);
      expect(again.source, TrackAnalysisSource.session);
      expect(analyser.jobs, hasLength(1));
    });

    test('a file changed since it was scanned is never stored under its old '
        'identity', () async {
      files.files[_mp3.filePath]!.size = 5001;
      final result = await service.analyse(_mp3);
      expect(result.source, TrackAnalysisSource.analysedSessionOnly);
      expect(await rows(), isEmpty);
    });

    test('a changed file is analysed again within the session', () async {
      await service.analyse(_unsigned);
      files.files[_unsigned.filePath]!.modifiedAt = _scanned.add(
        const Duration(minutes: 1),
      );
      expect(
        (await service.analyse(_unsigned)).source,
        TrackAnalysisSource.analysedSessionOnly,
      );
      expect(analyser.jobs, hasLength(2));
    });

    test(
      'a Samsung-style partial decode (FLAC endings) stays partial and unconfirmed',
      () async {
        analyser.resultFor = (_) => incompleteAnalysis();
        final result = await service.analyse(_unsigned);
        expect(result.outcome, TrackAnalysisOutcome.partial);
        expect(result.silenceConfirmed, isFalse);
        expect(result.analysis!.trailingSilenceMs, isNull);
      },
    );

    test('the session keeps a bounded number of results', () async {
      final small = TrackAnalysisService(
        analyser: analyser,
        cache: cache,
        resolver: TrackSourceResolver(database: app, openSource: files.open),
        sessionCapacity: 1,
      );
      const other = TrackAnalysisRequest(songId: 'x', filePath: '/x.flac');
      files.files[other.filePath] = FakeFile(size: 1, modifiedAt: _scanned);
      await small.analyse(_unsigned);
      await small.analyse(other);
      expect(
        (await small.analyse(_unsigned)).source,
        TrackAnalysisSource.analysedSessionOnly,
      );
      await small.dispose();
    });
  });

  group('unavailable: nothing is decoded or stored', () {
    test('a track without a file', () async {
      final result = await service.analyse(
        const TrackAnalysisRequest(songId: 'song-one', filePath: ' '),
      );
      expect(result.outcome, TrackAnalysisOutcome.unavailable);
      expect(result.unavailableReason, TrackAnalysisUnavailableReason.noFile);
      expect(analyser.jobs, isEmpty);
    });

    test('a missing file', () async {
      files.files.remove(_mp3.filePath);
      final result = await service.analyse(_mp3);
      expect(
        result.unavailableReason,
        TrackAnalysisUnavailableReason.sourceMissing,
      );
      expect(result.analysis, isNull);
      expect(analyser.jobs, isEmpty);
      expect(await rows(), isEmpty);
    });

    test('a file Sonus may not read', () async {
      files.forbidden.add(_mp3.filePath);
      expect(
        (await service.analyse(_mp3)).unavailableReason,
        TrackAnalysisUnavailableReason.permissionDenied,
      );
    });

    for (final (code, reason) in [
      ('not_found', TrackAnalysisUnavailableReason.sourceMissing),
      ('permission_denied', TrackAnalysisUnavailableReason.permissionDenied),
      ('busy', TrackAnalysisUnavailableReason.decoderBusy),
      ('internal', TrackAnalysisUnavailableReason.decoderUnavailable),
      ('protocol', TrackAnalysisUnavailableReason.decoderUnavailable),
      ('invalid_argument', TrackAnalysisUnavailableReason.analysisError),
      (
        AudioAnalysisFailure.analysisError,
        TrackAnalysisUnavailableReason.analysisError,
      ),
    ]) {
      test('a retry failing with $code keeps the earlier result', () async {
        analyser.resultFor = (_) => incompleteAnalysis();
        await service.analyse(_mp3);
        analyser.resultFor = (_) => failedAnalysis(code);
        final result = await service.analyse(_mp3, retry: true);
        expect(result.outcome, TrackAnalysisOutcome.unavailable);
        expect(result.unavailableReason, reason);
        expect(result.analysis, isNull);
        expect(analyser.jobs, hasLength(2));
        expect((await rows()).single['status'], 'partial');
      });
    }
  });

  group('jobs', () {
    setUp(() async {
      await service.dispose();
      service = build(manual: true);
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    Future<void> waitForJobs(int count) async {
      for (var i = 0; i < 100 && analyser.jobs.length < count; i++) {
        await settle();
      }
      expect(analyser.jobs, hasLength(count));
    }

    test('asking again while it runs joins the running job', () async {
      final first = service.analyse(_mp3);
      final second = service.analyse(_mp3);
      await waitForJobs(1);
      analyser.jobs.single.finish(completeAnalysis());
      expect(identical(await first, await second), isTrue);
      expect(analyser.jobs, hasLength(1));
    });

    test('one decode at a time', () async {
      final one = service.analyse(_mp3);
      await waitForJobs(1);
      final two = service.analyse(_unsigned);
      for (var i = 0; i < 20; i++) {
        await settle();
      }
      expect(analyser.sources, [_mp3.filePath], reason: 'the second waits');
      analyser.jobs.first.finish(completeAnalysis());
      expect((await one).outcome, TrackAnalysisOutcome.complete);
      await waitForJobs(2);
      expect(analyser.sources.last, _unsigned.filePath);
      analyser.jobs.last.finish(completeAnalysis());
      expect((await two).outcome, TrackAnalysisOutcome.complete);
    });

    test('a retry keeps a complete result and decodes nothing', () async {
      final first = service.analyse(_mp3);
      await waitForJobs(1);
      analyser.jobs.single.finish(completeAnalysis());
      await first;
      final retried = await service.analyse(_mp3, retry: true);
      expect(retried.source, TrackAnalysisSource.cache);
      expect(analyser.jobs, hasLength(1));
    });

    test(
      'cancelling a running job stops its decode and stores nothing',
      () async {
        final running = service.analyse(_mp3);
        await waitForJobs(1);
        await service.cancelAllExcept(const []);
        expect(analyser.jobs.single.cancelCalled, isTrue);
        expect((await running).outcome, TrackAnalysisOutcome.cancelled);
        expect(await rows(), isEmpty);
      },
    );

    test('a job cancelled while waiting its turn is never decoded', () async {
      final first = service.analyse(_mp3);
      await waitForJobs(1);
      final waiting = service.analyse(_unsigned);
      await service.cancelAllExcept([_mp3]);
      analyser.jobs.single.finish(completeAnalysis());
      expect((await first).outcome, TrackAnalysisOutcome.complete);
      expect((await waiting).outcome, TrackAnalysisOutcome.cancelled);
      expect(analyser.jobs, hasLength(1));
    });

    test(
      'pending lists the jobs; a disposed service analyses nothing',
      () async {
        unawaited(service.analyse(_mp3));
        expect(service.pending, [_mp3]);
        await service.dispose();
        expect(
          (await service.analyse(_unsigned)).outcome,
          TrackAnalysisOutcome.cancelled,
        );
      },
    );
  });

  test('unavailableReasonFor leaves content failures to the cache', () {
    expect(
      TrackAnalysisService.unavailableReasonFor(failedAnalysis('unreadable')),
      isNull,
    );
    expect(
      TrackAnalysisService.unavailableReasonFor(completeAnalysis()),
      isNull,
    );
  });
}
