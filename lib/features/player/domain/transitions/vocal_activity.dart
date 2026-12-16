import 'musical_facts.dart';

/// A timed lyric line as vocal activity needs it: when it starts and
/// whether it holds words (an empty LRC line marks an instrumental part).
typedef TimedLyricLine = ({Duration start, bool sung});

/// F6-6 vocal-likelihood heuristic from synced lyrics.
///
/// The F6 analysis measures no voice (the mono 11 kHz onset features
/// cannot separate a voice from the band), and the cache's reserved
/// `vocal_likelihood` column stays empty. Synced lyrics already say where
/// words are sung: a line with words is taken as sung from its timestamp
/// until the next line starts, for at most [maximumLineLength] (a long
/// gap before the next line is an instrumental break). Everything else is
/// taken as not sung.
///
/// The curve is only as good as the lyrics' timing, so its confidence is
/// the caller's trust in that timing (for example lower for an AutoLyrics
/// draft than for verified lyrics). Unverified on real music.
class VocalActivityFromLyrics {
  const VocalActivityFromLyrics({
    this.maximumLineLength = const Duration(seconds: 8),
    this.sungLikelihood = 0.9,
    this.pointDuration = const Duration(milliseconds: 100),
  });

  final Duration maximumLineLength;
  final double sungLikelihood;
  final Duration pointDuration;

  /// The vocal facts of a recording of [duration] with [lines] (any
  /// order), or null when there are no sung lines (unknown, not "no
  /// vocals": instrumentals simply have no lyrics).
  TrackVocalFacts? estimate(
    List<TimedLyricLine> lines,
    Duration duration, {
    required double timingConfidence,
  }) {
    final sorted = [...lines]..sort((a, b) => a.start.compareTo(b.start));
    if (!sorted.any((line) => line.sung) || duration <= Duration.zero) {
      return null;
    }
    final points = (duration.inMicroseconds / pointDuration.inMicroseconds)
        .ceil();
    final likelihood = List<double>.filled(points, 0);
    for (var i = 0; i < sorted.length; i++) {
      final line = sorted[i];
      if (!line.sung) continue;
      final next = i + 1 < sorted.length ? sorted[i + 1].start : duration;
      final cap = line.start + maximumLineLength;
      final end = next < cap ? next : cap;
      final first = line.start.inMicroseconds ~/ pointDuration.inMicroseconds;
      final last = (end.inMicroseconds / pointDuration.inMicroseconds).ceil();
      for (var p = first < 0 ? 0 : first; p < last && p < points; p++) {
        likelihood[p] = sungLikelihood;
      }
    }
    return TrackVocalFacts(
      likelihood: List.unmodifiable(likelihood),
      confidence: timingConfidence.clamp(0, 1).toDouble(),
      pointDuration: pointDuration,
    );
  }
}

/// How long both songs are likely singing at once during an overlap
/// (plan §9: likelihood above the threshold on both decks), sampled every
/// [step]. Unknown points (outside a curve) count as not singing; callers
/// gate on each curve's confidence first.
Duration vocalOverlap({
  required TrackVocalFacts outgoing,
  required TrackVocalFacts incoming,
  required Duration outgoingStart,
  required Duration incomingStart,
  required Duration overlap,
  required double threshold,
  Duration step = const Duration(milliseconds: 100),
}) {
  var both = Duration.zero;
  for (var t = Duration.zero; t < overlap; t += step) {
    final out = outgoing.at(outgoingStart + t) ?? 0;
    final into = incoming.at(incomingStart + t) ?? 0;
    if (out > threshold && into > threshold) both += step;
  }
  return both;
}
