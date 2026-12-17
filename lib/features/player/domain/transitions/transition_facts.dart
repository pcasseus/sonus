/// App Update 1.7 Audio Lab: the plain inputs of transition planning
/// (S-A6 silence windows, F4-2 crossfade, F5 Fusion).
///
/// Everything here is data: the application layer
/// (`TransitionFactsResolver`) reads it from the analysis cache and the
/// library, and tests build it by hand. Null always means unknown, and
/// unknown is never treated as silence, continuity or trust.
library;

import 'package:flutter/foundation.dart';

import 'musical_facts.dart';

export 'musical_facts.dart';

/// What the analysis of one recording says, reduced to what planning
/// needs. Built from a cached F1-1 row (or a session-only F1-2 result).
@immutable
class TrackAnalysisFacts {
  const TrackAnalysisFacts({
    required this.complete,
    required this.silenceTrusted,
    this.currentVersion = true,
    this.identityVerified = true,
    this.declaredDuration,
    this.decodedDuration,
    this.leadingSilence,
    this.trailingSilence,
    this.leadingDigital,
    this.trailingDigital,
    this.hasReliabilityFlags = false,
    this.integratedLufs,
    this.truePeakDbtp,
    this.energyDbfs,
    this.rhythm,
    this.harmony,
    this.vocals,
  });

  /// These facts with [vocals] in place of the current vocal facts (the
  /// vocal curve comes from synced lyrics, not from the analysis cache).
  TrackAnalysisFacts withVocals(TrackVocalFacts? vocals) => TrackAnalysisFacts(
    complete: complete,
    silenceTrusted: silenceTrusted,
    currentVersion: currentVersion,
    identityVerified: identityVerified,
    declaredDuration: declaredDuration,
    decodedDuration: decodedDuration,
    leadingSilence: leadingSilence,
    trailingSilence: trailingSilence,
    leadingDigital: leadingDigital,
    trailingDigital: trailingDigital,
    hasReliabilityFlags: hasReliabilityFlags,
    integratedLufs: integratedLufs,
    truePeakDbtp: truePeakDbtp,
    energyDbfs: energyDbfs,
    rhythm: rhythm,
    harmony: harmony,
    vocals: vocals,
  );

  /// The analysis finished with every measurement known (F1-1 `complete`).
  final bool complete;

  /// The silence boundaries may be acted on (F1-1 `silence_trusted`).
  final bool silenceTrusted;

  /// Made by the current analysis algorithm (and signature) version.
  final bool currentVersion;

  /// The result belongs to these exact bytes: it came from the cache under
  /// an identity whose file is unchanged since its scan (size and time, and
  /// the full hash when known). False for a session-only result.
  final bool identityVerified;

  final Duration? declaredDuration;
  final Duration? decodedDuration;

  /// Silence before the first sound and after the last sound.
  final Duration? leadingSilence;
  final Duration? trailingSilence;

  /// Whether each silence is digital (zeros). Null when unknown; an
  /// unknown silence gets the edge ramp.
  final bool? leadingDigital;
  final bool? trailingDigital;

  /// Any F1-1 reliability flag (mono cancellation, incomplete decode,
  /// unknown trailing silence, unavailable levels, unverified duration).
  final bool hasReliabilityFlags;

  final double? integratedLufs;
  final double? truePeakDbtp;

  /// F0-2 short-term energy, dBFS, 10 points per second (100 ms each), on
  /// the decoded timeline.
  final List<double>? energyDbfs;

  /// F6 musical facts (DP9). Read by Fusion only when its experimental
  /// intelligence is enabled; null is unknown.
  final TrackRhythmFacts? rhythm;
  final TrackHarmonyFacts? harmony;
  final TrackVocalFacts? vocals;

  /// Where the first sound starts, when the leading silence is known.
  Duration? get firstSound => leadingSilence;

  /// Where the last sound ends, when the trailing silence and the decoded
  /// length are known.
  Duration? get lastSound {
    final decoded = decodedDuration;
    final trailing = trailingSilence;
    if (decoded == null || trailing == null) return null;
    final end = decoded - trailing;
    return end.isNegative ? Duration.zero : end;
  }
}

/// A user-chosen part of a recording (an Audio Edit): S-A6 never trims
/// inside it, and Fusion never drops content from it.
@immutable
class PlaybackBounds {
  const PlaybackBounds({required this.start, this.end});

  final Duration start;

  /// Null plays to the end of the recording.
  final Duration? end;
}

/// Whether an album (one edition) plays continuously (S-A6 §2.5).
enum AlbumContinuity {
  /// At least one consecutive pair has sound across its boundary, or the
  /// album carries gapless metadata. Every track is protected.
  continuous,

  /// Every consecutive boundary is known and none is continuous (or the
  /// recording is alone on its edition).
  notContinuous,

  /// Some boundary is not known (a track not analysed, or not trusted) and
  /// none is known to be continuous. Treated as protected by S-A6.
  unknown,
}

/// One recording as transition planning sees it.
@immutable
class TrackTransitionFacts {
  const TrackTransitionFacts({
    required this.songId,
    required this.duration,
    this.analysis,
    this.albumEditionId,
    this.albumContinuity = AlbumContinuity.unknown,
    this.live = false,
    this.keepSilence = false,
    this.audioEdit,
    this.playbackGainDb = 0,
  });

  final String songId;

  /// The recording's own duration, as precisely as known (the engine's, or
  /// the analysis's declared length).
  final Duration duration;

  /// Null when the recording has no usable analysis (missing, stale,
  /// failed, cancelled or unavailable).
  final TrackAnalysisFacts? analysis;

  final String? albumEditionId;
  final AlbumContinuity albumContinuity;

  /// Marked live (album, edition or song title, or the song's `live`
  /// version characteristic).
  final bool live;

  /// The per-song or per-album "Keep silence" exemption (S-A6 §2.5; the
  /// switch itself is a later UI ticket).
  final bool keepSilence;

  /// The Audio Edit that plays instead of the whole recording, if any.
  final PlaybackBounds? audioEdit;

  /// The gain the engine applies (loudness levelling), so Fusion predicts
  /// the levels that are actually heard. Zero when levelling is off.
  final double playbackGainDb;
}

/// The two recordings of one transition, in play order.
@immutable
class TransitionPairFacts {
  const TransitionPairFacts({
    required this.current,
    required this.next,
    this.consecutiveInAlbum = false,
    this.sameEntry = false,
  });

  /// The outgoing recording.
  final TrackTransitionFacts current;

  /// The incoming recording.
  final TrackTransitionFacts next;

  /// Both are on the same album edition and [next] directly follows
  /// [current] in the album's own order (D3 §1.3: protection applies only
  /// when the two are adjacent in the play order, which they are here).
  final bool consecutiveInAlbum;

  /// The same queue entry plays again (Repeat One, or a one-entry Repeat
  /// All queue): never a self-transition (D3 §1.3).
  final bool sameEntry;
}
