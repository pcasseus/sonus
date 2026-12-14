import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import '../../../../../core/audio/analysis/analysis_parameters.dart';
import '../../../../../core/audio/analysis/audio_analysis_models.dart';
import '../../../../../core/audio/analysis/audio_analysis_service.dart';
import '../../../../../core/audio/analysis_cache/analysis_cache_repository.dart';
import '../../../../../core/audio/analysis_cache/audio_content_identity.dart';
import '../../../../../core/audio/analysis_cache/cached_audio_analysis.dart';
import '../../../../../core/audio/decoding/audio_decode_models.dart';
import 'track_analysis_result.dart';
import 'track_source_resolver.dart';

/// App Update 1.7 Audio Lab, F1-2: analysis of queued recordings, joining
/// the F0-2 analysis pipeline to the F1-1 cache.
///
/// For each request it
/// 1. checks the file is there and finds its cache identity
///    ([TrackSourceResolver]);
/// 2. answers from the cache when it holds a current, agreeing result
///    (stale ones: another algorithm version, different content, an
///    unreadable row, are never used);
/// 3. otherwise decodes and analyses the file, and stores the result when
///    the recording has an identity, or keeps it for this session when it
///    has none (non-MP3 audio today), so the same file is not decoded
///    twice in a session either way.
///
/// - **One decode at a time**, at the native decoder's background thread
///   priority, so analysis never competes with itself; other requests wait
///   their turn and can be cancelled while they wait.
/// - **One job per recording**: asking again while it runs joins it.
/// - **Partial and failed results are kept** and answered from the cache:
///   they are not decoded again until a deliberate retry ([analyse] with
///   `retry`) or a new algorithm version.
/// - **Never stored:** cancelled analyses and failures about the device or
///   the moment (a missing file, permissions, a busy or absent decoder);
///   those are [TrackAnalysisOutcome.unavailable], and an earlier good
///   result is left as it was.
///
/// Read-only towards everything else: it never starts playback, records a
/// listen, writes the library or touches the source file.
class TrackAnalysisService {
  TrackAnalysisService({
    required this._analyser,
    required this._cache,
    required this._resolver,
    this._parameters = const AnalysisParameters(),
    DateTime Function()? clock,
    this.sessionCapacity = 8,
  }) : _clock = clock ?? DateTime.now;

  final AudioAnalysisService _analyser;
  final AnalysisCacheRepository _cache;
  final TrackSourceResolver _resolver;
  final AnalysisParameters _parameters;
  final DateTime Function() _clock;

  /// How many session-only results are kept (each holds its curves, about
  /// 100 KiB for four minutes of audio).
  final int sessionCapacity;

  final Map<String, _Job> _jobs = {};
  final LinkedHashMap<String, CachedAudioAnalysis> _session = LinkedHashMap();
  Future<void> _turn = Future.value();
  bool _disposed = false;

  /// The requests being worked on or waiting their turn.
  Iterable<TrackAnalysisRequest> get pending =>
      _jobs.values.map((job) => job.request);

  /// The analysis of [request]'s recording. Joins a running job for the
  /// same recording. [retry] deliberately analyses again a recording whose
  /// result was partial or failed (a complete one is kept); its earlier
  /// result stays until a new one replaces it. Never throws.
  Future<TrackAnalysisResult> analyse(
    TrackAnalysisRequest request, {
    bool retry = false,
  }) {
    if (_disposed) return Future.value(TrackAnalysisResult.cancelled(request));
    final running = _jobs[request.key];
    if (running != null) return running.result;

    final job = _Job(request, retry: retry);
    _jobs[request.key] = job;
    job.result = _run(job).whenComplete(() {
      if (identical(_jobs[request.key], job)) _jobs.remove(request.key);
    });
    return job.result;
  }

  /// Stops [request]'s job, if any; its result completes as cancelled
  /// unless it had already finished.
  Future<void> cancel(TrackAnalysisRequest request) async {
    await _jobs[request.key]?.cancel();
  }

  /// Stops every job except those for [keep].
  Future<void> cancelAllExcept(Iterable<TrackAnalysisRequest> keep) async {
    final kept = {for (final request in keep) request.key};
    await Future.wait([
      for (final job in _jobs.values.toList())
        if (!kept.contains(job.request.key)) job.cancel(),
    ]);
  }

  /// Removes cached results of other algorithm versions (they are never
  /// used, only replaced). Returns how many were removed; 0 if it failed.
  Future<int> removeOutdatedResults() async {
    try {
      return await _cache.removeOtherVersions();
    } catch (error, stackTrace) {
      _log('removing outdated analyses', error, stackTrace);
      return 0;
    }
  }

  /// Cancels everything; later requests complete as cancelled.
  Future<void> dispose() async {
    _disposed = true;
    _session.clear();
    await Future.wait([for (final job in _jobs.values.toList()) job.cancel()]);
  }

  Future<TrackAnalysisResult> _run(_Job job) async {
    final request = job.request;
    try {
      final resolution = await _resolver.resolve(request);
      if (job.cancelled) return TrackAnalysisResult.cancelled(request);

      switch (resolution) {
        case UnavailableTrackSource(:final reason):
          return TrackAnalysisResult.unavailable(request, reason);
        case ResolvedTrackSource(:final identity):
          final sessionKey = _sessionKey(request, resolution);
          final known = await _known(job, identity, sessionKey);
          if (known != null) return known;
          return await _inTurn(() => _analyseNow(job, identity, sessionKey));
      }
    } catch (error, stackTrace) {
      _log('analysing $request', error, stackTrace);
      return TrackAnalysisResult.unavailable(
        request,
        TrackAnalysisUnavailableReason.analysisError,
      );
    }
  }

  /// A result already known for this audio: the cache's, or this
  /// session's. Null when it must be analysed.
  Future<TrackAnalysisResult?> _known(
    _Job job,
    AudioContentIdentity? identity,
    String sessionKey,
  ) async {
    final request = job.request;
    if (identity == null) {
      if (job.retry) {
        _session.remove(sessionKey);
        return null;
      }
      final kept = _session.remove(sessionKey);
      if (kept == null) return null;
      _session[sessionKey] = kept; // Most recently used last.
      return TrackAnalysisResult.measured(
        request,
        kept,
        source: TrackAnalysisSource.session,
      );
    }

    try {
      final lookup = await _cache.lookup(identity);
      // A retry passes over a partial or failed row without removing it:
      // only a new result replaces it, so a retry that cannot run (a busy
      // decoder, a missing file) loses nothing.
      if (lookup is AnalysisCacheHit &&
          !(job.retry && lookup.entry.retryable)) {
        return TrackAnalysisResult.measured(
          request,
          lookup.entry,
          source: TrackAnalysisSource.cache,
        );
      }
    } catch (error, stackTrace) {
      // Analysed anyway; the store below may fail the same way, and then
      // the result is kept for the session.
      _log('reading the cached analysis of $request', error, stackTrace);
    }
    // A miss, or a stale row that the new result replaces.
    final kept = _session[sessionKey];
    return kept == null || job.retry
        ? null
        : TrackAnalysisResult.measured(
            request,
            kept,
            source: TrackAnalysisSource.session,
          );
  }

  Future<TrackAnalysisResult> _analyseNow(
    _Job job,
    AudioContentIdentity? identity,
    String sessionKey,
  ) async {
    final request = job.request;
    if (job.cancelled || _disposed) {
      return TrackAnalysisResult.cancelled(request);
    }
    final run = _analyser.analyse(request.filePath, parameters: _parameters);
    job.decode = run;
    // A cancel that arrived while the decode was being set up.
    if (job.cancelled) unawaited(run.cancel());
    final analysis = await run.result;
    job.decode = null;
    return _conclude(job, analysis, identity, sessionKey);
  }

  Future<TrackAnalysisResult> _conclude(
    _Job job,
    AudioAnalysis analysis,
    AudioContentIdentity? identity,
    String sessionKey,
  ) async {
    final request = job.request;
    if (analysis.status == AudioAnalysisStatus.cancelled) {
      return TrackAnalysisResult.cancelled(request);
    }
    final unavailable = unavailableReasonFor(analysis);
    if (unavailable != null) {
      return TrackAnalysisResult.unavailable(request, unavailable);
    }

    final analysedAt = _clock().toUtc();
    final prepared = CachedAnalysisMapper.prepare(
      analysis,
      identity: identity,
      analysedAt: analysedAt,
    );
    final CachedAudioAnalysis entry;
    switch (prepared) {
      case NotCacheable(:final reason):
        _log('keeping the analysis of $request (${reason.name})', null, null);
        return reason == AnalysisNotCacheableReason.cancelled
            ? TrackAnalysisResult.cancelled(request)
            : TrackAnalysisResult.unavailable(
                request,
                TrackAnalysisUnavailableReason.analysisError,
              );
      case Cacheable(entry: final cacheable):
        entry = cacheable;
    }

    if (identity != null) {
      try {
        final outcome = await _cache.store(
          identity,
          analysis,
          analysedAt: analysedAt,
        );
        if (outcome == AnalysisCacheStoreOutcome.stored) {
          _session.remove(sessionKey);
          return TrackAnalysisResult.measured(
            request,
            entry,
            source: TrackAnalysisSource.analysedAndStored,
          );
        }
      } catch (error, stackTrace) {
        _log('storing the analysis of $request', error, stackTrace);
      }
    }
    _remember(sessionKey, entry);
    return TrackAnalysisResult.measured(
      request,
      entry,
      source: TrackAnalysisSource.analysedSessionOnly,
    );
  }

  /// Why a finished analysis is unavailable rather than a property of the
  /// recording, or null when it is about the recording (or succeeded).
  static TrackAnalysisUnavailableReason? unavailableReasonFor(
    AudioAnalysis analysis,
  ) {
    if (analysis.status != AudioAnalysisStatus.failed) return null;
    final code = analysis.failure?.code;
    if (CachedAnalysisMapper.contentFailureCodes.contains(code)) return null;
    if (code == AudioDecodeErrorCode.notFound.wireName) {
      return TrackAnalysisUnavailableReason.sourceMissing;
    }
    if (code == AudioDecodeErrorCode.permissionDenied.wireName) {
      return TrackAnalysisUnavailableReason.permissionDenied;
    }
    if (code == AudioDecodeErrorCode.busy.wireName) {
      return TrackAnalysisUnavailableReason.decoderBusy;
    }
    if (code == AudioDecodeErrorCode.internal.wireName ||
        code == AudioDecodeErrorCode.protocol.wireName) {
      return TrackAnalysisUnavailableReason.decoderUnavailable;
    }
    return TrackAnalysisUnavailableReason.analysisError;
  }

  void _remember(String key, CachedAudioAnalysis entry) {
    _session
      ..remove(key)
      ..[key] = entry;
    while (_session.length > sessionCapacity) {
      _session.remove(_session.keys.first);
    }
  }

  /// The file as it is now: a changed file is another session entry.
  static String _sessionKey(
    TrackAnalysisRequest request,
    ResolvedTrackSource source,
  ) =>
      '${request.filePath}\u0000${source.sizeBytes}\u0000'
      '${source.modifiedAt?.toUtc().microsecondsSinceEpoch}\u0000'
      '${AudioAnalysis.currentVersion}';

  /// Runs [task] after every earlier one: one decode at a time.
  Future<T> _inTurn<T>(Future<T> Function() task) {
    final result = _turn.then((_) => task());
    _turn = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  static void _log(String step, Object? error, StackTrace? stackTrace) =>
      developer.log(
        'Track analysis: $step.',
        name: 'sonus.track_analysis',
        error: error,
        stackTrace: stackTrace,
      );
}

class _Job {
  _Job(this.request, {required this.retry});

  final TrackAnalysisRequest request;
  final bool retry;
  late final Future<TrackAnalysisResult> result;
  AudioAnalysisJob? decode;
  bool cancelled = false;

  Future<void> cancel() async {
    cancelled = true;
    await decode?.cancel();
  }
}
