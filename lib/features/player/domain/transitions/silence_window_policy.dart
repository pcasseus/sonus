import 'package:flutter/foundation.dart';

import 'transition_facts.dart';
import 'transition_plan.dart';

/// App Update 1.7 Audio Lab, S-A6 (owner-approved 2026-12-15, decision
/// document §2 and §7.3): which part of a recording is played when silence
/// handling is on. Files are never modified; anything unknown, untrusted
/// or protected plays in full.
@immutable
class SilenceWindowParameters {
  const SilenceWindowParameters({
    this.minimumLeading = const Duration(milliseconds: 500),
    this.minimumTrailing = const Duration(seconds: 1),
    this.leadingMargin = const Duration(milliseconds: 200),
    this.trailingMargin = const Duration(milliseconds: 500),
    this.maximumLeading = const Duration(seconds: 5),
    this.maximumTrailing = const Duration(seconds: 15),
    this.fadeIn = const Duration(milliseconds: 5),
    this.fadeOut = const Duration(milliseconds: 20),
    this.minimumTrackLength = const Duration(seconds: 30),
    this.durationTolerance = 0.01,
    this.maximumDurationMismatch = const Duration(seconds: 1),
  });

  /// Detected silence below these is left alone.
  final Duration minimumLeading;
  final Duration minimumTrailing;

  /// Kept before the first sound and after the last (decay and reverb).
  final Duration leadingMargin;
  final Duration trailingMargin;

  /// Detected silence above these is treated as intentional or unusual,
  /// and nothing at all is trimmed at that end.
  final Duration maximumLeading;
  final Duration maximumTrailing;

  /// Ramps at a new edge, only when the trimmed silence was not digital.
  final Duration fadeIn;
  final Duration fadeOut;

  /// Shorter recordings (interludes, short pieces) are never trimmed.
  final Duration minimumTrackLength;

  /// Decoded and declared durations must agree within this fraction and
  /// [maximumDurationMismatch], whichever is smaller.
  final double durationTolerance;
  final Duration maximumDurationMismatch;
}

/// Why a recording is protected from trimming (S-A6 §2.5).
enum SilenceProtection {
  none,

  /// An Audio Edit plays: its own bounds are used.
  audioEdit,

  /// Its album plays continuously: every track of it is exempt.
  continuousAlbum,

  /// Its album's continuity is not yet known (some track not analysed or
  /// not trusted); unknown is treated as protected.
  unknownAlbumContinuity,

  /// A live album or track.
  live,

  /// The listener's "Keep silence" exemption.
  keepSilence,

  /// Shorter than 30 s.
  shortTrack,
}

/// Why an unprotected recording's analysis cannot be acted on (S-A6 §2.3).
enum SilenceIneligibility {
  noAnalysis,
  notComplete,
  notTrusted,
  otherVersion,
  identityNotVerified,
  durationUnknown,
  durationMismatch,
  reliabilityFlags,
  silenceUnknown,
}

class SilenceWindowPolicy {
  const SilenceWindowPolicy([
    this.parameters = const SilenceWindowParameters(),
  ]);

  final SilenceWindowParameters parameters;

  /// The window [track] plays in. With [skipSilence] off the whole file
  /// plays (or the Audio Edit's bounds, which are always its own).
  PlaybackWindow windowFor(
    TrackTransitionFacts track, {
    required bool skipSilence,
  }) {
    final edit = track.audioEdit;
    if (edit != null) {
      return PlaybackWindow(
        start: edit.start,
        end: edit.end,
        reason: PlaybackWindowReason.protected,
      );
    }
    if (!skipSilence) return const PlaybackWindow.full();
    if (protectionOf(track) != SilenceProtection.none) {
      return const PlaybackWindow(
        start: Duration.zero,
        end: null,
        reason: PlaybackWindowReason.protected,
      );
    }
    if (ineligibilityOf(track) != null) {
      return const PlaybackWindow(
        start: Duration.zero,
        end: null,
        reason: PlaybackWindowReason.notEligible,
      );
    }
    return _trimmed(track, track.analysis!);
  }

  /// What protects [track] from trimming, or [SilenceProtection.none].
  SilenceProtection protectionOf(TrackTransitionFacts track) {
    if (track.audioEdit != null) return SilenceProtection.audioEdit;
    if (track.keepSilence) return SilenceProtection.keepSilence;
    if (track.live) return SilenceProtection.live;
    switch (track.albumContinuity) {
      case AlbumContinuity.continuous:
        return SilenceProtection.continuousAlbum;
      case AlbumContinuity.unknown:
        return SilenceProtection.unknownAlbumContinuity;
      case AlbumContinuity.notContinuous:
        break;
    }
    if (track.duration < parameters.minimumTrackLength) {
      return SilenceProtection.shortTrack;
    }
    return SilenceProtection.none;
  }

  /// Why [track]'s analysis cannot be trusted for trimming, or null when it
  /// can (S-A6 §2.3). Protection is a separate question.
  SilenceIneligibility? ineligibilityOf(TrackTransitionFacts track) {
    final analysis = track.analysis;
    if (analysis == null) return SilenceIneligibility.noAnalysis;
    if (!analysis.complete) return SilenceIneligibility.notComplete;
    if (!analysis.silenceTrusted) return SilenceIneligibility.notTrusted;
    if (!analysis.currentVersion) return SilenceIneligibility.otherVersion;
    if (!analysis.identityVerified) {
      return SilenceIneligibility.identityNotVerified;
    }
    if (analysis.hasReliabilityFlags) {
      return SilenceIneligibility.reliabilityFlags;
    }
    final declared = analysis.declaredDuration;
    final decoded = analysis.decodedDuration;
    if (declared == null || decoded == null) {
      return SilenceIneligibility.durationUnknown;
    }
    if (!_durationsAgree(declared, decoded)) {
      return SilenceIneligibility.durationMismatch;
    }
    if (analysis.leadingSilence == null || analysis.trailingSilence == null) {
      return SilenceIneligibility.silenceUnknown;
    }
    return null;
  }

  /// Whether [track]'s silence may be trimmed at all: eligible and not
  /// protected. Fusion uses the same test (S-A6 §2.6).
  bool mayTrim(TrackTransitionFacts track) =>
      protectionOf(track) == SilenceProtection.none &&
      ineligibilityOf(track) == null;

  bool _durationsAgree(Duration declared, Duration decoded) {
    final difference = (decoded - declared).abs();
    final relative = Duration(
      microseconds: (declared.inMicroseconds * parameters.durationTolerance)
          .floor(),
    );
    final limit = relative < parameters.maximumDurationMismatch
        ? relative
        : parameters.maximumDurationMismatch;
    return difference <= limit;
  }

  PlaybackWindow _trimmed(
    TrackTransitionFacts track,
    TrackAnalysisFacts analysis,
  ) {
    final start = _leadingStart(analysis.leadingSilence!);
    final end = _trailingEnd(analysis, track.duration);
    if (start == Duration.zero && end == null) {
      return const PlaybackWindow.full();
    }
    return PlaybackWindow(
      start: start,
      end: end,
      fadeIn: start > Duration.zero && analysis.leadingDigital != true
          ? parameters.fadeIn
          : Duration.zero,
      fadeOut: end != null && analysis.trailingDigital != true
          ? parameters.fadeOut
          : Duration.zero,
      reason: PlaybackWindowReason.trimmed,
    );
  }

  /// The new start, or zero when the leading silence is too short or so
  /// long that it is treated as intentional.
  Duration _leadingStart(Duration leading) {
    if (leading < parameters.minimumLeading) return Duration.zero;
    if (leading > parameters.maximumLeading) return Duration.zero;
    final start = leading - parameters.leadingMargin;
    return start.isNegative ? Duration.zero : start;
  }

  /// The new end, or null (the file's end) when nothing is trimmed.
  Duration? _trailingEnd(TrackAnalysisFacts analysis, Duration duration) {
    final trailing = analysis.trailingSilence!;
    if (trailing < parameters.minimumTrailing) return null;
    if (trailing > parameters.maximumTrailing) return null;
    final end = analysis.lastSound! + parameters.trailingMargin;
    return end < duration ? end : null;
  }
}
