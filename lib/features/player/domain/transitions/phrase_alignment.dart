import 'package:flutter/foundation.dart';

import 'fusion_intelligence.dart';
import 'musical_facts.dart';

/// Why a blend was not phrase-aligned (diagnostics and tests).
enum AlignmentRefusal {
  /// A song has no rhythm facts.
  noRhythm,

  /// Tempo, beat or downbeat confidence below the gate.
  lowConfidence,

  /// Tempos further apart than ±2 % (no time-stretching in 1.7).
  tempoMismatch,

  /// The incoming song has no downbeat soon after its entry.
  noIncomingDownbeat,

  /// No outgoing downbeat fits inside the v1 blend's span.
  noOutgoingDownbeat,

  /// Every fitting start predicts beat offsets above the §9 bar.
  beatsDrift,
}

/// A phrase-aligned blend start and its predicted beat agreement.
@immutable
class PhraseAlignment {
  const PhraseAlignment({
    required this.fadeStart,
    required this.outgoingDownbeat,
    required this.onPhrase,
    required this.matchedBeats,
    required this.medianOffset,
    required this.p95Offset,
  });

  /// Outgoing-file time where the aligned overlap starts.
  final Duration fadeStart;

  /// The outgoing downbeat the incoming song's first downbeat lands on.
  final Duration outgoingDownbeat;

  /// Whether that downbeat starts an outgoing phrase.
  final bool onPhrase;

  /// Incoming beats in the overlap that meet an outgoing beat.
  final int matchedBeats;

  /// Predicted |offset| between the two grids over the overlap.
  final Duration medianOffset;
  final Duration p95Offset;
}

/// The result of [PhraseAligner.align]: an alignment, or why not.
@immutable
class AlignmentResult {
  const AlignmentResult.aligned(PhraseAlignment this.alignment)
    : refusal = null;

  const AlignmentResult.refused(AlignmentRefusal this.refusal)
    : alignment = null;

  final PhraseAlignment? alignment;
  final AlignmentRefusal? refusal;
}

/// F6-4: finds where a blend should start so the two songs' bars line up.
///
/// The overlap starts at outgoing time F with the incoming song at its
/// entry E, so an incoming time t sounds at outgoing time F + (t − E).
/// With the incoming song's first downbeat D_in after E, F = D_out −
/// (D_in − E) puts it on an outgoing downbeat D_out. F may only lie in
/// [earliest, exit − minimumAlignedOverlap]: never earlier than the v1
/// blend, so an aligned blend is never longer and never drops more.
///
/// There is no time-stretching: at a tempo ratio r the grids drift apart
/// by |1 − r| per beat, so each candidate is checked against the §9
/// offset bar over the whole overlap, on the analysed beat grids. A
/// candidate on an outgoing phrase boundary is preferred, then the longest.
///
/// Pure and deterministic. The offsets are a prediction from the grids;
/// the §9 metric itself is measured on a rendered mix (device or offline
/// render).
class PhraseAligner {
  const PhraseAligner(this.settings);

  final FusionIntelligence settings;

  AlignmentResult align({
    required TrackRhythmFacts? outgoing,
    required TrackRhythmFacts? incoming,
    required Duration earliestFadeStart,
    required Duration exit,
    required Duration entry,
  }) {
    if (outgoing == null || incoming == null) {
      return const AlignmentResult.refused(AlignmentRefusal.noRhythm);
    }
    if (!_confident(outgoing) || !_confident(incoming)) {
      return const AlignmentResult.refused(AlignmentRefusal.lowConfidence);
    }
    final ratio = incoming.tempoBpm / outgoing.tempoBpm;
    if ((ratio - 1).abs() > settings.maximumTempoDeviation) {
      return const AlignmentResult.refused(AlignmentRefusal.tempoMismatch);
    }
    final anchor = _firstAtOrAfter(incoming.downbeats, entry);
    if (anchor == null || anchor - entry > settings.incomingDownbeatSearch) {
      return const AlignmentResult.refused(AlignmentRefusal.noIncomingDownbeat);
    }
    final lead = anchor - entry;
    final latest = exit - settings.minimumAlignedOverlap;
    final candidates = <(Duration, Duration, bool)>[
      for (final downbeat in outgoing.downbeats)
        if (downbeat - lead >= earliestFadeStart &&
            downbeat - lead <= latest &&
            downbeat < exit)
          (downbeat - lead, downbeat, _onPhrase(outgoing, downbeat)),
    ];
    if (candidates.isEmpty) {
      return const AlignmentResult.refused(AlignmentRefusal.noOutgoingDownbeat);
    }
    // Phrase boundaries first, then the longest overlap (earliest start).
    candidates.sort((a, b) {
      if (a.$3 != b.$3) return a.$3 ? -1 : 1;
      return a.$1.compareTo(b.$1);
    });
    for (final (fadeStart, downbeat, onPhrase) in candidates) {
      final fit = _fit(outgoing, incoming, fadeStart, exit, entry);
      if (fit == null) continue;
      return AlignmentResult.aligned(
        PhraseAlignment(
          fadeStart: fadeStart,
          outgoingDownbeat: downbeat,
          onPhrase: onPhrase,
          matchedBeats: fit.$1,
          medianOffset: fit.$2,
          p95Offset: fit.$3,
        ),
      );
    }
    return const AlignmentResult.refused(AlignmentRefusal.beatsDrift);
  }

  bool _confident(TrackRhythmFacts rhythm) =>
      rhythm.tempoBpm > 0 &&
      rhythm.tempoConfidence >= settings.minimumTempoConfidence &&
      rhythm.beatConfidence >= settings.minimumBeatConfidence &&
      rhythm.downbeatConfidence >= settings.minimumDownbeatConfidence &&
      rhythm.beats.length >= 2 &&
      rhythm.downbeats.isNotEmpty;

  bool _onPhrase(TrackRhythmFacts rhythm, Duration downbeat) {
    for (final phrase in rhythm.phrases) {
      if (phrase.confidence < settings.minimumPhraseConfidence) continue;
      if ((phrase.time - downbeat).abs() <= settings.phraseTolerance) {
        return true;
      }
    }
    return false;
  }

  /// The matched beat count and the median and p95 |offset|, or null when
  /// the grids do not agree well enough over [fadeStart, exit).
  (int, Duration, Duration)? _fit(
    TrackRhythmFacts outgoing,
    TrackRhythmFacts incoming,
    Duration fadeStart,
    Duration exit,
    Duration entry,
  ) {
    final out = outgoing.beats;
    final halfPeriod = outgoing.beatPeriod ~/ 2;
    final gridStart = out.first - halfPeriod;
    final gridEnd = out.last + halfPeriod;
    final offsets = <int>[];
    var considered = 0;
    for (final beat in incoming.beats) {
      if (beat < entry) continue;
      final at = fadeStart + (beat - entry);
      if (at >= exit) break;
      // Only where the outgoing song still has beats: a fade-out tail
      // whose beats faded away cannot clash.
      if (at < gridStart || at > gridEnd) continue;
      considered++;
      final nearest = _nearest(out, at);
      if (nearest > halfPeriod) continue;
      offsets.add(nearest.inMicroseconds);
    }
    if (offsets.length < settings.minimumMatchedBeats ||
        offsets.length < considered * settings.minimumMatchedShare) {
      return null;
    }
    offsets.sort();
    final median = Duration(microseconds: _quantile(offsets, 0.5));
    final p95 = Duration(microseconds: _quantile(offsets, 0.95));
    if (median > settings.maximumMedianOffset ||
        p95 > settings.maximumP95Offset) {
      return null;
    }
    return (offsets.length, median, p95);
  }
}

Duration? _firstAtOrAfter(List<Duration> times, Duration from) {
  for (final time in times) {
    if (time >= from) return time;
  }
  return null;
}

/// The distance from [at] to the nearest of [sorted] (binary search).
Duration _nearest(List<Duration> sorted, Duration at) {
  var low = 0;
  var high = sorted.length - 1;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (sorted[mid] < at) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  var best = (sorted[low] - at).abs();
  if (low > 0) {
    final before = (sorted[low - 1] - at).abs();
    if (before < best) best = before;
  }
  return best;
}

/// The nearest-rank quantile of sorted [values].
int _quantile(List<int> sorted, double q) {
  final rank = (q * sorted.length).ceil() - 1;
  return sorted[rank.clamp(0, sorted.length - 1)];
}
