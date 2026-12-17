// Sonus 1.7 Fusion key analysis: how the harmony profiles are kept in the
// analysis cache (local schema v59 column `harmony_profile`).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/harmony/harmony_analysis.dart';
import 'package:sonus_next/core/audio/analysis_cache/analysis_cache_repository.dart';
import 'package:sonus_next/core/audio/analysis_cache/audio_content_identity.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/audio/analysis_cache/harmony_profile_codec.dart';
import 'package:sonus_next/core/database/app_database.dart';
import 'package:sonus_next/core/database/database_tables.dart';

import 'analysis_fixtures.dart';

const _identity = AudioContentIdentity.justRead('v1:100:abc', 'full');
final _at = DateTime.utc(2026, 12, 17, 9);

// C major-ish and G major-ish profiles (sum 1 not required by the codec).
const _intro = [
  0.20, 0.01, 0.08, 0.01, 0.14, 0.09, 0.01, 0.17, 0.01, 0.09, 0.01, 0.08, //
];
const _outro = [
  0.09, 0.01, 0.14, 0.01, 0.08, 0.01, 0.09, 0.20, 0.01, 0.08, 0.01, 0.17, //
];

HarmonyAnalysis _harmony({
  List<double>? intro = _intro,
  List<double>? outro = _outro,
}) => HarmonyAnalysis(
  intro: intro,
  outro: outro,
  whole: _intro,
  introConfidence: 0.8,
  outroConfidence: 0.6,
);

CachedAudioAnalysis _entry(AudioAnalysis analysis) {
  final prepared = CachedAnalysisMapper.prepare(
    analysis,
    identity: _identity,
    analysedAt: _at,
  );
  expect(prepared, isA<Cacheable>());
  return (prepared as Cacheable).entry;
}

void _expectProfile(List<double>? actual, List<double> expected) {
  final peak = expected.reduce((a, b) => a > b ? a : b);
  expect(actual, hasLength(12));
  for (var i = 0; i < 12; i++) {
    expect(actual![i], closeTo(expected[i] / peak, 1 / 255));
  }
}

void main() {
  group('codec', () {
    test(
      'round-trips both profiles (scaled to their peak) and confidences',
      () {
        final decoded = HarmonyProfileCodec.decode(
          HarmonyProfileCodec.encode(
            const CachedHarmony(
              intro: _intro,
              outro: _outro,
              introConfidence: 0.8,
              outroConfidence: 0.6,
            ),
          ),
        );
        _expectProfile(decoded.intro, _intro);
        _expectProfile(decoded.outro, _outro);
        expect(decoded.introConfidence, closeTo(0.8, 1 / 255));
        expect(decoded.outroConfidence, closeTo(0.6, 1 / 255));
      },
    );

    test('an absent side stays absent, never an all-zero profile', () {
      final decoded = HarmonyProfileCodec.decode(
        HarmonyProfileCodec.encode(
          const CachedHarmony(intro: _intro, introConfidence: 0.5),
        ),
      );
      expect(decoded.intro, isNotNull);
      expect(decoded.outro, isNull);
      expect(decoded.outroConfidence, 0);
    });

    test('the layout is fixed: 28 bytes, version then flags', () {
      final bytes = HarmonyProfileCodec.encode(
        const CachedHarmony(outro: _outro, outroConfidence: 1),
      );
      expect(bytes, hasLength(28));
      expect(bytes.sublist(0, 4), [1, 2, 0, 255]);
      expect(bytes.sublist(4, 16), everyElement(0));
    });

    test('an unknown version or flag is refused', () {
      final bytes = HarmonyProfileCodec.encode(const CachedHarmony());
      expect(
        () => HarmonyProfileCodec.decode(
          Uint8List.fromList([2, ...bytes.skip(1)]),
        ),
        throwsFormatException,
      );
      expect(
        () => HarmonyProfileCodec.decode(
          Uint8List.fromList([1, 4, ...bytes.skip(2)]),
        ),
        throwsFormatException,
      );
      expect(
        () => HarmonyProfileCodec.decode(Uint8List(27)),
        throwsFormatException,
      );
    });
  });

  group('what is kept', () {
    test('a measured harmony is kept with its confidences', () {
      final entry = _entry(completeAnalysis(harmonyValue: _harmony()));
      expect(entry.harmony!.intro, _intro);
      expect(entry.harmony!.introConfidence, 0.8);
      expect(entry.harmony!.outroConfidence, 0.6);
    });

    test('no harmony, or none measured, is unknown (NULL)', () {
      expect(_entry(completeAnalysis()).harmony, isNull);
      expect(
        _entry(
          completeAnalysis(harmonyValue: const HarmonyAnalysis.unknown()),
        ).harmony,
        isNull,
      );
    });

    test('mono cancellation drops the harmony (it used the mono stream)', () {
      final entry = _entry(
        completeAnalysis(
          harmonyValue: _harmony(),
          peaksValue: peaks(samplePeak: 0.9, monoPeak: 0.05),
        ),
      );
      expect(
        entry.reliabilityFlags,
        contains(AnalysisReliabilityFlag.monoCancellationSuspected),
      );
      expect(entry.harmony, isNull);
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

    test('harmony round-trips through SQLite', () async {
      await cache.store(
        _identity,
        completeAnalysis(harmonyValue: _harmony()),
        analysedAt: _at,
      );
      final entry = ((await cache.lookup(_identity)) as AnalysisCacheHit).entry;
      _expectProfile(entry.harmony!.intro, _intro);
      _expectProfile(entry.harmony!.outro, _outro);
      expect(entry.harmony!.introConfidence, closeTo(0.8, 1 / 255));
    });

    test('a failed row holding a harmony profile is never trusted', () async {
      await cache.store(_identity, completeAnalysis(), analysedAt: _at);
      final db = await app.database;
      await db.update(DatabaseTables.audioAnalysis, {
        'status': 'failed',
        'failure_code': 'unsupportedFormat',
        'leading_silence_ms': null,
        'trailing_silence_ms': null,
        'integrated_lufs': null,
        'loudness_range_lu': null,
        'sample_peak_dbfs': null,
        'true_peak_dbtp': null,
        'energy_curve': null,
        'loudness_curve': null,
        'waveform_peaks': null,
        'silence_trusted': 0,
        'harmony_profile': HarmonyProfileCodec.encode(
          const CachedHarmony(intro: _intro, introConfidence: 1),
        ),
      });
      expect(await cache.lookup(_identity), isNot(isA<AnalysisCacheHit>()));
    });
  });
}
