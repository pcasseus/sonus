import 'dart:developer' as developer;
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../database/app_database.dart';
import '../../database/database_tables.dart';
import '../analysis/audio_analysis_models.dart';
import 'analysis_curve_codec.dart';
import 'audio_content_identity.dart';
import 'cached_audio_analysis.dart';
import 'harmony_profile_codec.dart';

/// The result of looking an identity up in the analysis cache.
sealed class AnalysisCacheLookup {
  const AnalysisCacheLookup();
}

/// Nothing is cached for this audio.
final class AnalysisCacheMiss extends AnalysisCacheLookup {
  const AnalysisCacheMiss();
}

/// A current result: this algorithm version, this audio, readable. Its
/// status may still be partial or failed.
final class AnalysisCacheHit extends AnalysisCacheLookup {
  const AnalysisCacheHit(this.entry);

  final CachedAudioAnalysis entry;
}

/// A row exists but must not be used; analyse again. It carries no values,
/// so nothing stale can be mistaken for current.
final class AnalysisCacheStale extends AnalysisCacheLookup {
  const AnalysisCacheStale(this.reason);

  final AnalysisCacheStaleReason reason;
}

enum AnalysisCacheStaleReason {
  /// Made by another algorithm version.
  otherAlgorithmVersion,

  /// Both full hashes are known and differ: different audio behind the
  /// same sampled signature.
  differentContent,

  /// The row cannot be read (unknown status, a malformed curve, or values
  /// that break its own status). Never guessed at.
  unreadable,
}

/// Why a store did not happen.
enum AnalysisCacheStoreOutcome { stored, notCacheable }

/// App Update 1.7 Audio Lab, F1-1: the only authority for cached analysis
/// (`audio_analysis`, schema v55). Device-local and derived: never backed
/// up or synced. Writes go through [AppDatabase.transaction], so they wait
/// for a restore like every other write.
abstract interface class AnalysisCacheRepository {
  /// The current result for [identity], if there is one.
  Future<AnalysisCacheLookup> lookup(
    AudioContentIdentity identity, {
    int analysisVersion = AudioAnalysis.currentVersion,
  });

  /// Stores [analysis] for [identity], replacing any earlier row for the
  /// same audio. Cancelled results, other versions and failures that are
  /// not about the audio itself are never stored.
  Future<AnalysisCacheStoreOutcome> store(
    AudioContentIdentity identity,
    AudioAnalysis analysis, {
    required DateTime analysedAt,
  });

  /// Removes the row for [signature] (a deliberate retry or invalidation).
  /// Returns whether one was removed.
  Future<bool> remove(String signature);

  /// Removes partial and failed rows (all, or only [signature]'s), so the
  /// next lookup misses and the audio is analysed again.
  Future<int> removeRetryable({String? signature});

  /// Removes every row not made by [analysisVersion].
  Future<int> removeOtherVersions({
    int analysisVersion = AudioAnalysis.currentVersion,
  });
}

class SqliteAnalysisCacheRepository implements AnalysisCacheRepository {
  SqliteAnalysisCacheRepository(this._database);

  final AppDatabase _database;

  static const _table = DatabaseTables.audioAnalysis;

  @override
  Future<AnalysisCacheLookup> lookup(
    AudioContentIdentity identity, {
    int analysisVersion = AudioAnalysis.currentVersion,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      _table,
      where: 'audio_signature = ?',
      whereArgs: [identity.signature],
    );
    if (rows.isEmpty) return const AnalysisCacheMiss();
    final row = rows.single;
    if (row['analysis_version'] != analysisVersion) {
      return const AnalysisCacheStale(
        AnalysisCacheStaleReason.otherAlgorithmVersion,
      );
    }
    if (!identity.agreesWith(row['audio_full_hash'] as String?)) {
      return const AnalysisCacheStale(
        AnalysisCacheStaleReason.differentContent,
      );
    }
    try {
      return AnalysisCacheHit(CachedAnalysisRowMapper.fromRow(row));
    } on FormatException catch (error) {
      developer.log(
        'Unreadable analysis cache row: ${error.message}',
        name: 'sonus.analysis_cache',
      );
      return const AnalysisCacheStale(AnalysisCacheStaleReason.unreadable);
    }
  }

  @override
  Future<AnalysisCacheStoreOutcome> store(
    AudioContentIdentity identity,
    AudioAnalysis analysis, {
    required DateTime analysedAt,
  }) async {
    final prepared = CachedAnalysisMapper.prepare(
      analysis,
      identity: identity,
      analysedAt: analysedAt,
    );
    switch (prepared) {
      case NotCacheable():
        return AnalysisCacheStoreOutcome.notCacheable;
      case Cacheable(:final entry):
        final row = CachedAnalysisRowMapper.toRow(entry);
        await _database.transaction((txn) async {
          await txn.insert(
            _table,
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        });
        return AnalysisCacheStoreOutcome.stored;
    }
  }

  @override
  Future<bool> remove(String signature) => _database.transaction(
    (txn) async =>
        await txn.delete(
          _table,
          where: 'audio_signature = ?',
          whereArgs: [signature],
        ) >
        0,
  );

  @override
  Future<int> removeRetryable({String? signature}) => _database.transaction(
    (txn) => txn.delete(
      _table,
      where: signature == null
          ? "status <> 'complete'"
          : "status <> 'complete' AND audio_signature = ?",
      whereArgs: signature == null ? null : [signature],
    ),
  );

  @override
  Future<int> removeOtherVersions({
    int analysisVersion = AudioAnalysis.currentVersion,
  }) => _database.transaction(
    (txn) => txn.delete(
      _table,
      where: 'analysis_version <> ?',
      whereArgs: [analysisVersion],
    ),
  );
}

/// Rows to and from [CachedAudioAnalysis]. Reading never guesses: any
/// value that does not fit is a [FormatException].
abstract final class CachedAnalysisRowMapper {
  static Map<String, Object?> toRow(CachedAudioAnalysis entry) => {
    'audio_signature': entry.signature,
    'audio_full_hash': entry.fullHash,
    'analysis_version': entry.analysisVersion,
    'status': entry.status.name,
    'mime': entry.mime,
    'decoder_name': entry.decoderName,
    'sample_rate': entry.sampleRate,
    'channels': entry.channels,
    'analysis_sample_rate': entry.analysisSampleRate,
    'declared_duration_ms': entry.declaredDurationMs,
    'decoded_duration_ms': entry.decodedDurationMs,
    'missing_ms': entry.missingMs,
    'leading_silence_ms': entry.leadingSilenceMs,
    'trailing_silence_ms': entry.trailingSilenceMs,
    'silence_trusted': entry.silenceTrusted ? 1 : 0,
    'integrated_lufs': entry.integratedLufs,
    'loudness_range_lu': entry.loudnessRangeLu,
    'sample_peak_dbfs': entry.samplePeakDbfs,
    'true_peak_dbtp': entry.truePeakDbtp,
    'energy_curve': _levels(entry.energyCurve),
    'loudness_curve': _levels(entry.loudnessCurve),
    'waveform_peaks': entry.waveform == null
        ? null
        : AnalysisCurveCodec.encodeWaveform(
            entry.waveform!.bucketMicros,
            entry.waveform!.minimums,
            entry.waveform!.maximums,
          ),
    'tempo_bpm': entry.tempoBpm,
    'tempo_confidence': entry.tempoConfidence,
    'beat_grid': _events(entry.beats),
    'downbeat_offsets': _events(entry.downbeats),
    'phrase_boundaries': _events(entry.phraseBoundaries),
    'harmony_profile': entry.harmony == null
        ? null
        : HarmonyProfileCodec.encode(entry.harmony!),
    'limitations': entry.limitations.join(','),
    'reliability_flags': ([
      for (final flag in entry.reliabilityFlags) flag.key,
    ]..sort()).join(','),
    'diagnostics_json': entry.diagnosticsJson,
    'failure_code': entry.failureCode,
    'failure_message': entry.failureMessage,
    'analysed_at': entry.analysedAt.toUtc().toIso8601String(),
  };

  static CachedAudioAnalysis fromRow(Map<String, Object?> row) {
    final status = CachedAnalysisStatus.fromName(row['status']);
    if (status == null) {
      throw FormatException('Unknown status ${row['status']}.');
    }
    final energy = _decodeLevels(row['energy_curve']);
    final loudness = _decodeLevels(row['loudness_curve']);
    if (energy != null && energy.kind != LevelCurveKind.energyDbfs ||
        loudness != null && loudness.kind != LevelCurveKind.momentaryLufs) {
      throw const FormatException('A level curve is in the wrong column.');
    }
    final waveformBytes = row['waveform_peaks'];
    final beats = _decodeEvents(row['beat_grid'], RhythmEventKind.beats);
    final downbeats = _decodeEvents(
      row['downbeat_offsets'],
      RhythmEventKind.downbeats,
    );
    final phrases = _decodeEvents(
      row['phrase_boundaries'],
      RhythmEventKind.phraseBoundaries,
    );
    final entry = CachedAudioAnalysis(
      signature: _string(row, 'audio_signature')!,
      fullHash: _string(row, 'audio_full_hash'),
      analysisVersion: _int(row, 'analysis_version')!,
      status: status,
      analysedAt: _date(row['analysed_at']),
      mime: _string(row, 'mime'),
      decoderName: _string(row, 'decoder_name'),
      sampleRate: _int(row, 'sample_rate'),
      channels: _int(row, 'channels'),
      analysisSampleRate: _int(row, 'analysis_sample_rate'),
      declaredDurationMs: _int(row, 'declared_duration_ms'),
      decodedDurationMs: _int(row, 'decoded_duration_ms'),
      missingMs: _int(row, 'missing_ms'),
      leadingSilenceMs: _int(row, 'leading_silence_ms'),
      trailingSilenceMs: _int(row, 'trailing_silence_ms'),
      silenceTrusted: _int(row, 'silence_trusted') == 1,
      integratedLufs: _double(row, 'integrated_lufs'),
      loudnessRangeLu: _double(row, 'loudness_range_lu'),
      samplePeakDbfs: _double(row, 'sample_peak_dbfs'),
      truePeakDbtp: _double(row, 'true_peak_dbtp'),
      energyCurve: energy,
      loudnessCurve: loudness,
      waveform: waveformBytes == null
          ? null
          : AnalysisCurveCodec.decodeWaveform(_bytes(waveformBytes)),
      tempoBpm: _double(row, 'tempo_bpm'),
      tempoConfidence: _double(row, 'tempo_confidence'),
      beats: beats,
      downbeats: downbeats,
      phraseBoundaries: phrases,
      harmony: row['harmony_profile'] == null
          ? null
          : HarmonyProfileCodec.decode(_bytes(row['harmony_profile']!)),
      limitations: _list(row['limitations']),
      reliabilityFlags: _flags(row['reliability_flags']),
      diagnosticsJson: _string(row, 'diagnostics_json'),
      failureCode: _string(row, 'failure_code'),
      failureMessage: _string(row, 'failure_message'),
    );
    _checkConsistent(entry);
    return entry;
  }

  /// The schema's CHECKs, again on read: a row that slipped past them (for
  /// example written by a buggy build) is unreadable, never trusted.
  static void _checkConsistent(CachedAudioAnalysis entry) {
    final failed = entry.status == CachedAnalysisStatus.failed;
    if (failed != (entry.failureCode != null)) {
      throw const FormatException('Failure code does not match the status.');
    }
    if (entry.status == CachedAnalysisStatus.complete &&
        (entry.decodedDurationMs == null ||
            entry.leadingSilenceMs == null ||
            entry.trailingSilenceMs == null)) {
      throw const FormatException('A complete result lacks boundaries.');
    }
    if (entry.silenceTrusted &&
        (entry.status != CachedAnalysisStatus.complete ||
            entry.reliabilityFlags.isNotEmpty)) {
      throw const FormatException('Untrustworthy silence marked trusted.');
    }
    if (failed &&
        (entry.leadingSilenceMs != null ||
            entry.integratedLufs != null ||
            entry.energyCurve != null ||
            entry.waveform != null ||
            entry.tempoBpm != null ||
            entry.beats != null ||
            entry.harmony != null)) {
      throw const FormatException('A failed result holds measurements.');
    }
    final bpm = entry.tempoBpm;
    final confidence = entry.tempoConfidence;
    if (bpm != null && bpm <= 0 ||
        confidence != null && (confidence < 0 || confidence > 1)) {
      throw const FormatException('Tempo out of range.');
    }
    if ((entry.beats != null || entry.downbeats != null) && bpm == null) {
      throw const FormatException('Beats without a tempo.');
    }
    if (entry.phraseBoundaries != null && entry.downbeats == null) {
      throw const FormatException('Phrases without downbeats.');
    }
  }

  static Uint8List? _levels(LevelCurve? curve) => curve == null
      ? null
      : AnalysisCurveCodec.encodeLevels(
          curve.kind,
          curve.pointsPerSecond,
          curve.values,
        );

  static Uint8List? _events(RhythmEventList? events) =>
      events == null ? null : AnalysisCurveCodec.encodeEvents(events);

  static RhythmEventList? _decodeEvents(Object? value, RhythmEventKind kind) {
    if (value == null) return null;
    final events = AnalysisCurveCodec.decodeEvents(_bytes(value));
    if (events.kind != kind) {
      throw const FormatException(
        'A rhythm event list is in the wrong column.',
      );
    }
    return events;
  }

  static LevelCurve? _decodeLevels(Object? value) =>
      value == null ? null : AnalysisCurveCodec.decodeLevels(_bytes(value));

  static Uint8List _bytes(Object value) {
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    throw FormatException('Expected bytes, found ${value.runtimeType}.');
  }

  static String? _string(Map<String, Object?> row, String column) {
    final value = row[column];
    if (value == null || value is String) return value as String?;
    throw FormatException('$column is not text.');
  }

  static int? _int(Map<String, Object?> row, String column) {
    final value = row[column];
    if (value == null || value is int) return value as int?;
    throw FormatException('$column is not an integer.');
  }

  static double? _double(Map<String, Object?> row, String column) {
    final value = row[column];
    if (value == null) return null;
    if (value is num && value.isFinite) return value.toDouble();
    throw FormatException('$column is not a finite number.');
  }

  static DateTime _date(Object? value) {
    if (value is! String) throw const FormatException('No analysed_at.');
    return DateTime.parse(value).toUtc();
  }

  static List<String> _list(Object? value) {
    if (value is! String) throw const FormatException('Bad list column.');
    return value.isEmpty ? const [] : value.split(',');
  }

  static Set<AnalysisReliabilityFlag> _flags(Object? value) {
    final flags = <AnalysisReliabilityFlag>{};
    for (final key in _list(value)) {
      final flag = AnalysisReliabilityFlag.fromKey(key);
      // An unknown flag from a newer build can only lower trust; a row
      // carrying one is never treated as trusted.
      if (flag == null) {
        throw FormatException('Unknown reliability flag $key.');
      }
      flags.add(flag);
    }
    return flags;
  }
}
