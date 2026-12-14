import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../../core/audio/analysis_cache/analysis_cache_repository.dart';
import '../../../core/audio/analysis_cache/cached_audio_analysis.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/database_tables.dart';
import '../../player/application/services/track_analysis/track_analysis_result.dart';
import '../../player/application/services/track_analysis/track_source_resolver.dart';

/// A song's waveform: min/max peaks per bucket, from the F1-1 analysis
/// cache (`audio_analysis.waveform_peaks`, 10 ms buckets, samples in
/// −2.0…+2.0).
@immutable
class StudioPeaks {
  const StudioPeaks({
    required this.bucketMicros,
    required this.minimums,
    required this.maximums,
    required this.durationMs,
  }) : assert(minimums.length == maximums.length),
       assert(bucketMicros > 0);

  final int bucketMicros;
  final Float32List minimums;
  final Float32List maximums;

  /// The analysed length: the decoded duration when known, otherwise the
  /// buckets' span.
  final int durationMs;

  int get bucketCount => minimums.length;

  /// The lowest and highest sample between [fromMs] and [toMs], or null
  /// when no bucket lies there. Values are clamped to −1…+1 for drawing.
  (double, double)? range(double fromMs, double toMs) {
    if (bucketCount == 0) return null;
    final first = (fromMs * 1000 / bucketMicros).floor().clamp(
      0,
      bucketCount - 1,
    );
    final last = ((toMs * 1000 / bucketMicros).ceil() - 1).clamp(
      first,
      bucketCount - 1,
    );
    var low = minimums[first];
    var high = maximums[first];
    for (var i = first + 1; i <= last; i++) {
      if (minimums[i] < low) low = minimums[i];
      if (maximums[i] > high) high = maximums[i];
    }
    return (low.clamp(-1.0, 1.0), high.clamp(-1.0, 1.0));
  }
}

/// What Audio Lab can show for a song's waveform.
sealed class StudioWaveform {
  const StudioWaveform();
}

/// The cached waveform. [partial] when the analysis did not cover all of
/// the audio (it then describes only the decoded part).
final class StudioWaveformReady extends StudioWaveform {
  const StudioWaveformReady(this.peaks, {required this.partial});

  final StudioPeaks peaks;
  final bool partial;
}

/// The recording can be cached but has not been analysed yet (or its
/// analysis is from another version or other audio, so it is not used).
final class StudioWaveformNotAnalysed extends StudioWaveform {
  const StudioWaveformNotAnalysed();
}

/// The recording has no identity the cache can trust: not an MP3 (only
/// MP3 files have one today), or the file changed since the library last
/// scanned it.
final class StudioWaveformNotCacheable extends StudioWaveform {
  const StudioWaveformNotCacheable();
}

/// The analysis ran but could not read the audio.
final class StudioWaveformFailed extends StudioWaveform {
  const StudioWaveformFailed();
}

/// The song's file cannot be reached now.
final class StudioWaveformUnavailable extends StudioWaveform {
  const StudioWaveformUnavailable(this.reason);

  final TrackAnalysisUnavailableReason reason;
}

/// Finds a song's cached waveform. Read-only: it never analyses, schedules
/// analysis, plays or writes anything.
abstract interface class StudioWaveformSource {
  Future<StudioWaveform> waveformOf(String songId);
}

/// [StudioWaveformSource] over the F1-1 cache, finding the song's file
/// identity with the F1-2 [TrackSourceResolver] (the file as it is now,
/// checked against its library binding).
class CachedStudioWaveformSource implements StudioWaveformSource {
  CachedStudioWaveformSource({
    required this._database,
    required this._resolver,
    required this._cache,
  });

  final AppDatabase _database;
  final TrackSourceResolver _resolver;
  final AnalysisCacheRepository _cache;

  @override
  Future<StudioWaveform> waveformOf(String songId) async {
    try {
      final db = await _database.database;
      final bindings = await db.query(
        DatabaseTables.mediaFileBindings,
        columns: ['file_path'],
        where: 'song_id = ?',
        whereArgs: [songId],
        orderBy: 'is_available DESC, last_seen_at DESC, updated_at DESC, id',
        limit: 1,
      );
      if (bindings.isEmpty) {
        return const StudioWaveformUnavailable(
          TrackAnalysisUnavailableReason.noFile,
        );
      }
      final request = TrackAnalysisRequest(
        songId: songId,
        filePath: bindings.single['file_path']! as String,
      );
      final source = await _resolver.resolve(request);
      final identity = switch (source) {
        UnavailableTrackSource(:final reason) => throw _Unavailable(reason),
        ResolvedTrackSource(:final identity) => identity,
      };
      if (identity == null) return const StudioWaveformNotCacheable();
      return switch (await _cache.lookup(identity)) {
        AnalysisCacheHit(:final entry) => _fromEntry(entry),
        AnalysisCacheMiss() ||
        AnalysisCacheStale() => const StudioWaveformNotAnalysed(),
      };
    } on _Unavailable catch (unavailable) {
      return StudioWaveformUnavailable(unavailable.reason);
    } catch (error, stackTrace) {
      developer.log(
        'Audio Lab: reading the waveform of $songId failed.',
        name: 'sonus.audio_lab',
        error: error,
        stackTrace: stackTrace,
      );
      return const StudioWaveformUnavailable(
        TrackAnalysisUnavailableReason.analysisError,
      );
    }
  }

  static StudioWaveform _fromEntry(CachedAudioAnalysis entry) {
    if (entry.status == CachedAnalysisStatus.failed) {
      return const StudioWaveformFailed();
    }
    final waveform = entry.waveform;
    if (waveform == null || waveform.minimums.isEmpty) {
      return const StudioWaveformNotAnalysed();
    }
    final span = waveform.minimums.length * waveform.bucketMicros ~/ 1000;
    return StudioWaveformReady(
      StudioPeaks(
        bucketMicros: waveform.bucketMicros,
        minimums: waveform.minimums,
        maximums: waveform.maximums,
        durationMs: entry.decodedDurationMs ?? span,
      ),
      partial: entry.status == CachedAnalysisStatus.partial,
    );
  }
}

class _Unavailable implements Exception {
  const _Unavailable(this.reason);

  final TrackAnalysisUnavailableReason reason;
}
