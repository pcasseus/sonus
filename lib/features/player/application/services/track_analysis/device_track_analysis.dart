import 'package:saf/saf.dart';

import '../../../../../core/audio/analysis/audio_analysis_service.dart';
import '../../../../../core/audio/analysis/rhythm/beat_tracker_client.dart';
import '../../../../../core/audio/analysis_cache/analysis_cache_repository.dart';
import '../../../../../core/audio/decoding/method_channel_audio_decoder.dart';
import '../../../../../core/database/app_database.dart';
import '../../../../import/application/services/binding_identity_baseline.dart';
import '../../../../import/data/services/audio_byte_sources.dart';
import '../../../domain/transitions/playback_transition_planner.dart';
import '../transitions/analysis_transition_planner.dart';
import '../transitions/transition_facts_resolver.dart';
import 'cached_playback_loudness_source.dart';
import 'track_analysis_service.dart';
import 'track_source_resolver.dart';

/// Creates the track analysis service on [database].
typedef TrackAnalysisServiceFactory =
    TrackAnalysisService Function(AppDatabase database);

/// The device's track analysis (F1-2): the native decoder every caller
/// shares, the F1-1 cache, and the same file and `content://` access the
/// library import reads with. Android only: the decoder is native.
///
/// Its resolver alone records the first-sight identity of a played song's
/// binding that has none (Sonus 1.7 identity repair), so the analysis of
/// restored and relinked songs is cached; only the current and next songs
/// are ever asked for, never the library.
TrackAnalysisService deviceTrackAnalysisService(AppDatabase database) {
  final openSource = audioByteSourceOpener(saf: Saf());
  return TrackAnalysisService(
    analyser: AudioAnalysisService(
      MethodChannelAudioDecoder.shared,
      beatTracker: MethodChannelBeatTracker.shared,
    ),
    cache: SqliteAnalysisCacheRepository(database),
    resolver: TrackSourceResolver(
      database: database,
      openSource: openSource,
      baseline: BindingIdentityBaseline(
        appDatabase: database,
        openSource: openSource,
      ),
    ),
  );
}

/// Songs' measured loudness for loudness normalisation (F4-4), from the
/// same cache and file access as [deviceTrackAnalysisService].
CachedPlaybackLoudnessSource devicePlaybackLoudnessSource(
  AppDatabase database,
) => CachedPlaybackLoudnessSource(
  database: database,
  resolver: TrackSourceResolver(
    database: database,
    openSource: audioByteSourceOpener(saf: Saf()),
  ),
  cache: SqliteAnalysisCacheRepository(database),
);

/// Silence windows, crossfade and Fusion plans (Sonus 1.7) from the same
/// cache and file access as [deviceTrackAnalysisService]. Read-only.
PlaybackTransitionPlanner deviceTransitionPlanner(AppDatabase database) =>
    AnalysisTransitionPlanner(
      facts: TransitionFactsResolver(
        database: database,
        resolver: TrackSourceResolver(
          database: database,
          openSource: audioByteSourceOpener(saf: Saf()),
        ),
        cache: SqliteAnalysisCacheRepository(database),
      ),
    );
