// F6: how the rhythm analysis is kept in the analysis cache (the reserved
// v55 columns tempo_bpm, tempo_confidence, beat_grid, downbeat_offsets and
// phrase_boundaries; no schema change).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_curve_codec.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';

import 'analysis_fixtures.dart';

const _identity = AudioContentIdentity.justRead('v1:100:abc', 'full');
final _at = DateTime.utc(2026, 12, 14, 9);

CachedAudioAnalysis _entry(AudioAnalysis analysis) {
  final prepared = CachedAnalysisMapper.prepare(
    analysis,
    identity: _identity,
    analysedAt: _at,
  );
  expect(prepared, isA<Cacheable>());
  return (prepared as Cacheable).entry;
}

RhythmEventList _list({
  RhythmEventKind kind = RhythmEventKind.beats,
  List<int> times = const [0, 500, 1000],
}) => RhythmEventList(
  kind: kind,
  confidence: 0.5,
  timesMs: Int32List.fromList(times),
  strengths: Uint8List.fromList([for (final _ in times) 255]),
  tags: Uint8List(times.length),
);

void main() {
  group('event codec', () {
    test('round-trips times, strengths, tags and confidence', () {
      final events = RhythmEventList(
        kind: RhythmEventKind.phraseBoundaries,
        confidence: 0.731,
        timesMs: Int32List.fromList([16300, 32300, 48300]),
        strengths: Uint8List.fromList([255, 128, 0]),
        tags: Uint8List.fromList([0, 8, 8]),
      );
      final decoded = AnalysisCurveCodec.decodeEvents(
        AnalysisCurveCodec.encodeEvents(events),
      );
      expect(decoded.kind, RhythmEventKind.phraseBoundaries);
      expect(decoded.confidence, closeTo(0.731, 1 / 65535));
      expect(decoded.timesMs, [16300, 32300, 48300]);
      expect(decoded.strengths, [255, 128, 0]);
      expect(decoded.tags, [0, 8, 8]);
    });

    test('the encoding is fixed: header then 6 bytes per event', () {
      final bytes = AnalysisCurveCodec.encodeEvents(
        RhythmEventList(
          kind: RhythmEventKind.downbeats,
          confidence: 1,
          beatsPerBar: 4,
          timesMs: Int32List.fromList([258]),
          strengths: Uint8List.fromList([7]),
          tags: Uint8List.fromList([0]),
        ),
      );
      expect(bytes, [
        0x53, 0x45, 1, 2, 0xFF, 0xFF, 4, 0, 1, 0, 0, 0, //
        0x02, 0x01, 0, 0, 7, 0,
      ]);
    });

    test('decreasing times are refused on encode and decode', () {
      expect(
        () => AnalysisCurveCodec.encodeEvents(_list(times: [500, 400])),
        throwsArgumentError,
      );
      final bytes = AnalysisCurveCodec.encodeEvents(_list(times: [400, 500]));
      // Swap the two times in place.
      bytes.setRange(12, 16, [0xF4, 0x01, 0, 0]);
      bytes.setRange(18, 22, [0x90, 0x01, 0, 0]);
      expect(
        () => AnalysisCurveCodec.decodeEvents(bytes),
        throwsFormatException,
      );
    });

    final good = AnalysisCurveCodec.encodeEvents(_list());
    final malformed = <String, Uint8List>{
      'wrong magic': Uint8List.fromList(good)..[1] = 0x4C,
      'unknown format': Uint8List.fromList(good)..[2] = 2,
      'unknown kind': Uint8List.fromList(good)..[3] = 9,
      'reserved byte set': Uint8List.fromList(good)..[7] = 1,
      'truncated': Uint8List.sublistView(good, 0, good.length - 1),
      'too short for a header': Uint8List.fromList([0x53, 0x45, 1]),
    };
    for (final MapEntry(key: name, value: bytes) in malformed.entries) {
      test('malformed: $name', () {
        expect(
          () => AnalysisCurveCodec.decodeEvents(bytes),
          throwsFormatException,
        );
      });
    }
  });

  group('mapper', () {
    test('a complete analysis keeps tempo, beats, downbeats and phrases', () {
      final entry = _entry(completeAnalysis(rhythmValue: rhythm()));
      expect(entry.tempoBpm, 120.04);
      expect(entry.tempoConfidence, 0.93);
      final beats = entry.beats!;
      expect(beats.kind, RhythmEventKind.beats);
      expect(beats.confidence, 0.81);
      // Rounded to the nearest millisecond; never below zero.
      expect(beats.timesMs, [0, 500, 1000, 1500, 2000, 2500, 3000, 3500]);
      expect(beats.strengths, [255, 255, 128, 255, 255, 64, 255, 255]);
      final downbeats = entry.downbeats!;
      expect(downbeats.beatsPerBar, 4);
      expect(downbeats.timesMs, [0, 2000]);
      expect(entry.phraseBoundaries!.timesMs, [2000]);
      expect(entry.phraseBoundaries!.confidence, 0.77);
    });

    test('no rhythm leaves every rhythm column unknown', () {
      final entry = _entry(completeAnalysis());
      expect(entry.tempoBpm, isNull);
      expect(entry.tempoConfidence, isNull);
      expect(entry.beats, isNull);
      expect(entry.downbeats, isNull);
      expect(entry.phraseBoundaries, isNull);
    });

    test('a decode with skipped audio keeps the tempo but no times', () {
      final entry = _entry(
        completeAnalysis(
          status: AudioAnalysisStatus.incomplete,
          rhythmValue: rhythm(),
          limitations: const {AnalysisLimitation.timestampGaps},
        ),
      );
      expect(entry.status, CachedAnalysisStatus.partial);
      expect(entry.tempoBpm, 120.04);
      expect(entry.beats, isNull);
      expect(entry.downbeats, isNull);
      expect(entry.phraseBoundaries, isNull);
    });

    test('a missing tail (Samsung FLAC) keeps the beats before it', () {
      final entry = _entry(
        completeAnalysis(
          status: AudioAnalysisStatus.incomplete,
          rhythmValue: rhythm(),
          limitations: const {
            AnalysisLimitation.decodedShorterThanDeclared,
            AnalysisLimitation.trailingSilenceUnknown,
          },
        ),
      );
      expect(entry.status, CachedAnalysisStatus.partial);
      expect(entry.beats!.length, 8);
    });

    test(
      'mono cancellation drops all rhythm (onsets used the mono stream)',
      () {
        final entry = _entry(
          completeAnalysis(
            rhythmValue: rhythm(),
            peaksValue: peaks(samplePeak: 0.9, monoPeak: 0.05),
          ),
        );
        expect(
          entry.reliabilityFlags,
          contains(AnalysisReliabilityFlag.monoCancellationSuspected),
        );
        expect(entry.tempoBpm, isNull);
        expect(entry.beats, isNull);
      },
    );

    test('phrases are stored empty, not unknown, when downbeats exist', () {
      final r = rhythm();
      final entry = _entry(
        completeAnalysis(
          rhythmValue: RhythmAnalysis(
            tempo: r.tempo,
            beats: r.beats,
            downbeats: r.downbeats,
            phrasesUnknown: RhythmUnknownReason.ambiguous,
          ),
        ),
      );
      expect(entry.downbeats, isNotNull);
      expect(entry.phraseBoundaries!.length, 0);
    });
  });

  group('repository', () {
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

    test('rhythm round-trips through SQLite', () async {
      await cache.store(
        _identity,
        completeAnalysis(rhythmValue: rhythm()),
        analysedAt: _at,
      );
      final lookup = await cache.lookup(_identity);
      final entry = (lookup as AnalysisCacheHit).entry;
      expect(entry.tempoBpm, 120.04);
      expect(entry.tempoConfidence, 0.93);
      expect(entry.beats!.timesMs, [
        0,
        500,
        1000,
        1500,
        2000,
        2500,
        3000,
        3500,
      ]);
      expect(entry.downbeats!.timesMs, [0, 2000]);
      expect(entry.phraseBoundaries!.tags, [0]);
    });

    Future<AnalysisCacheLookup> withColumn(String column, Object? value) async {
      await cache.store(
        _identity,
        completeAnalysis(rhythmValue: rhythm()),
        analysedAt: _at,
      );
      final db = await app.database;
      await db.update(DatabaseTables.audioAnalysis, {column: value});
      return cache.lookup(_identity);
    }

    final unreadable = <String, Object?>{
      'beat_grid': AnalysisCurveCodec.encodeEvents(
        _list(kind: RhythmEventKind.downbeats),
      ),
      'downbeat_offsets': Uint8List.fromList([1, 2, 3]),
    };
    for (final MapEntry(key: column, value: value) in unreadable.entries) {
      test('a malformed $column is stale, never trusted', () async {
        final lookup = await withColumn(column, value);
        expect(lookup, isA<AnalysisCacheStale>());
        expect(
          (lookup as AnalysisCacheStale).reason,
          AnalysisCacheStaleReason.unreadable,
        );
      });
    }

    test('phrases without downbeats are unreadable', () async {
      final lookup = await withColumn('downbeat_offsets', null);
      expect(
        (lookup as AnalysisCacheStale).reason,
        AnalysisCacheStaleReason.unreadable,
      );
    });

    test('beats without a tempo are unreadable', () async {
      final lookup = await withColumn('tempo_bpm', null);
      expect(
        (lookup as AnalysisCacheStale).reason,
        AnalysisCacheStaleReason.unreadable,
      );
    });

    test('a cached row from another algorithm version is stale', () async {
      await cache.store(
        _identity,
        completeAnalysis(rhythmValue: rhythm()),
        analysedAt: _at,
      );
      final db = await app.database;
      await db.update(DatabaseTables.audioAnalysis, {
        'analysis_version': AudioAnalysis.currentVersion + 1,
      });
      final lookup = await cache.lookup(_identity);
      expect(
        (lookup as AnalysisCacheStale).reason,
        AnalysisCacheStaleReason.otherAlgorithmVersion,
      );
      // Version 4 (2 to 4) only where the rhythm analysis is activated; every
      // other build keeps version 1 and its existing cache.
      expect(AudioAnalysis.currentVersion, rhythmAnalysisActivated ? 4 : 1);
    });
  });
}
