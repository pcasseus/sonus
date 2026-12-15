import 'package:flutter/foundation.dart';

import 'transition_facts.dart';

/// App Update 1.7 Audio Lab, S-A6 §2.5 and F5-2: which recordings and
/// pairs are protected from silence trimming, overlaps and content drops.
///
/// Every input is plain data, so each rule is testable without a library.

/// Continuous-album detection (S-A6 §2.5): an album (one edition) is
/// continuous when at least one consecutive pair has sound across its
/// boundary, or when it carries gapless metadata.
abstract final class AlbumContinuityClassifier {
  /// A side "has sound at the boundary" when its silence there is at most
  /// this: the music runs into the very end (or start) of the file. 50 ms
  /// is five F0-2 silence windows.
  static const Duration soundingEdge = Duration(milliseconds: 50);

  /// ...and the two silences together are at most this, so a track that
  /// starts instantly after a normal gap is not mistaken for a segue.
  static const Duration maximumJoinedGap = Duration(milliseconds: 300);

  /// Whether the boundary from [outgoing] into [incoming] has sound across
  /// it. Unknown when either side's silence is not trusted.
  static AlbumContinuity boundary(
    TrackAnalysisFacts? outgoing,
    TrackAnalysisFacts? incoming,
  ) {
    final tail = _trustedTrailing(outgoing);
    final head = _trustedLeading(incoming);
    if (tail == null || head == null) return AlbumContinuity.unknown;
    final sounding = tail <= soundingEdge || head <= soundingEdge;
    return sounding && tail + head <= maximumJoinedGap
        ? AlbumContinuity.continuous
        : AlbumContinuity.notContinuous;
  }

  /// The continuity of an edition from its tracks' analyses in the album's
  /// own order. [gaplessMetadata] is a tag-level flag; the library does
  /// not import one today, so callers pass false (documented in §20).
  static AlbumContinuity classify(
    List<TrackAnalysisFacts?> tracksInAlbumOrder, {
    bool gaplessMetadata = false,
  }) {
    if (gaplessMetadata) return AlbumContinuity.continuous;
    var anyUnknown = false;
    for (var i = 0; i + 1 < tracksInAlbumOrder.length; i++) {
      switch (boundary(tracksInAlbumOrder[i], tracksInAlbumOrder[i + 1])) {
        case AlbumContinuity.continuous:
          return AlbumContinuity.continuous;
        case AlbumContinuity.unknown:
          anyUnknown = true;
        case AlbumContinuity.notContinuous:
          break;
      }
    }
    return anyUnknown ? AlbumContinuity.unknown : AlbumContinuity.notContinuous;
  }

  static Duration? _trustedTrailing(TrackAnalysisFacts? facts) =>
      facts != null && facts.complete && facts.silenceTrusted
      ? facts.trailingSilence
      : null;

  static Duration? _trustedLeading(TrackAnalysisFacts? facts) =>
      facts != null && facts.complete && facts.silenceTrusted
      ? facts.leadingSilence
      : null;
}

/// The titles and markers that say a recording is live.
@immutable
class LiveMarkers {
  const LiveMarkers({
    this.songTitle,
    this.versionLabel,
    this.liveCharacteristic = false,
    this.albumTitle,
    this.editionTitle,
  });

  final String? songTitle;
  final String? versionLabel;

  /// The song's `live` version characteristic.
  final bool liveCharacteristic;
  final String? albumTitle;
  final String? editionTitle;
}

/// Live detection (S-A6 §2.5, F5-2) from titles only.
///
/// The spec also allows "detected continuous crowd noise at the
/// boundaries"; F0-2 measures level, not content, so it cannot tell crowd
/// noise from music, and no such heuristic is attempted (§20).
abstract final class LiveRecordingClassifier {
  // "(Live)", "[Live at Wembley]", "(Live from Paris, 1999)".
  static final RegExp _bracketed = RegExp(
    r'[\(\[][^\)\]]*\blive\b[^\)\]]*[\)\]]',
    caseSensitive: false,
  );

  // "Song - Live", "Song - Live at the BBC".
  static final RegExp _dashed = RegExp(
    r'\s[-–—]\s*live\b',
    caseSensitive: false,
  );

  // Album titles such as "Live at Leeds", "Live in Paris", "Live from
  // Austin". A bare leading "Live" is not enough ("Live Forever").
  static final RegExp _leading = RegExp(
    r'^\s*live\s+(at|in|from)\b',
    caseSensitive: false,
  );

  // "MTV Unplugged in New York", "In Concert".
  static final RegExp _concert = RegExp(
    r'\b(unplugged|in concert)\b',
    caseSensitive: false,
  );

  static bool isLive(LiveMarkers markers) {
    if (markers.liveCharacteristic) return true;
    final label = markers.versionLabel?.trim().toLowerCase();
    if (label != null && RegExp(r'\blive\b').hasMatch(label)) return true;
    return [
      markers.songTitle,
      markers.albumTitle,
      markers.editionTitle,
    ].any(isLiveTitle);
  }

  static bool isLiveTitle(String? title) {
    if (title == null || title.trim().isEmpty) return false;
    return _bracketed.hasMatch(title) ||
        _dashed.hasMatch(title) ||
        _leading.hasMatch(title) ||
        _concert.hasMatch(title);
  }
}

/// Why a pair must play gapless with no trimming (D3 §1.3, F5-2).
enum PairProtection {
  /// Nothing protects the pair.
  none,

  /// Album-consecutive tracks of a continuous album, or whose own
  /// boundary has sound across it.
  continuousAlbum,

  /// Album-consecutive tracks of a live album.
  liveAlbum,

  /// Album-consecutive tracks whose boundary is not known (Fusion only:
  /// it never guesses at an album's continuity).
  unknownContinuity,
}

abstract final class PairProtectionClassifier {
  /// The protection of [pair]. [unknownIsProtected] makes an unknown
  /// boundary protected (Fusion); a conventional crossfade acts only on
  /// continuity that is known (§20).
  static PairProtection classify(
    TransitionPairFacts pair, {
    required bool unknownIsProtected,
  }) {
    if (!pair.consecutiveInAlbum) return PairProtection.none;
    final current = pair.current;
    final next = pair.next;
    if (current.albumContinuity == AlbumContinuity.continuous ||
        next.albumContinuity == AlbumContinuity.continuous) {
      return PairProtection.continuousAlbum;
    }
    if (current.live && next.live) return PairProtection.liveAlbum;
    final boundary = AlbumContinuityClassifier.boundary(
      current.analysis,
      next.analysis,
    );
    return switch (boundary) {
      AlbumContinuity.continuous => PairProtection.continuousAlbum,
      AlbumContinuity.notContinuous => PairProtection.none,
      AlbumContinuity.unknown =>
        unknownIsProtected
            ? PairProtection.unknownContinuity
            : PairProtection.none,
    };
  }
}
