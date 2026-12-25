import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'fusion_intelligence.dart';
import 'musical_facts.dart';

/// Why no beat-matched blend was found (diagnostics, tests, evaluation).
enum BeatMatchRefusal {
  /// A song has no rhythm facts.
  noRhythm,

  /// Tempo, beat or downbeat confidence below the gate.
  lowConfidence,

  /// The incoming song has no downbeat soon after its entry.
  noIncomingDownbeat,

  /// The incoming song's beats over the overlap are not steady enough to
  /// fit a tempo.
  incomingIrregular,

  /// No outgoing downbeat gives an overlap and exit inside the bounds.
  noPlacement,

  /// The outgoing beats near the window are not steady enough to fit a
  /// tempo.
  outgoingIrregular,

  /// Every placement needs a rate beyond the varispeed limit.
  tempoMismatch,

  /// The outgoing beats stop inside every placement's overlap (an outro
  /// or ring-out longer than the music the personality may drop).
  outgoingBeatsEnd,

  /// Every placement in range predicts beat offsets above the §9 bar.
  beatsDrift,
}

/// The bounds a beat-matched blend must stay inside, all in the outgoing
/// file's time except the heard overlap lengths.
@immutable
class BeatMatchBounds {
  const BeatMatchBounds({
    required this.earliestGlideStart,
    required this.earliestExit,
    required this.latestExit,
    required this.entry,
    required this.minimumOverlap,
    required this.maximumOverlap,
  });

  /// The glide may not begin before this (the outgoing window start).
  final Duration earliestGlideStart;

  /// The exit may not come earlier (the drop ceiling) or later (the window
  /// end).
  final Duration earliestExit;
  final Duration latestExit;

  /// Incoming-file time where the incoming song enters.
  final Duration entry;

  /// The heard overlap's range. Each placement takes the longest overlap
  /// that ends by [latestExit].
  final Duration minimumOverlap;
  final Duration maximumOverlap;
}

/// One beat-matched placement and its predicted agreement.
@immutable
class BeatMatch {
  const BeatMatch({
    required this.fadeStart,
    required this.exit,
    required this.overlap,
    required this.rate,
    required this.glide,
    required this.outgoingDownbeat,
    required this.onPhrase,
    required this.incomingOnPhrase,
    required this.matchedBeats,
    required this.medianOffset,
    required this.p95Offset,
    required this.swapOffset,
  });

  /// Outgoing-file times of the overlap start and the exit.
  final Duration fadeStart;
  final Duration exit;

  /// Heard length of the overlap.
  final Duration overlap;

  /// Outgoing rate (varispeed) over the overlap, and the glide to it (the
  /// outgoing file span before [fadeStart]).
  final double rate;
  final Duration glide;

  /// The outgoing downbeat the incoming song's first downbeat lands on.
  final Duration outgoingDownbeat;

  /// Whether that downbeat starts an outgoing phrase, and whether the
  /// incoming anchor downbeat starts an incoming one.
  final bool onPhrase;
  final bool incomingOnPhrase;

  /// Incoming beats in the overlap that meet an outgoing beat, and the
  /// predicted |offset| between them (heard time).
  final int matchedBeats;
  final Duration medianOffset;
  final Duration p95Offset;

  /// Heard offset from the overlap start of the incoming downbeat nearest
  /// the overlap's midpoint: where a bass swap goes.
  final Duration? swapOffset;
}

@immutable
class BeatMatchResult {
  const BeatMatchResult.matched(this.matches) : refusal = null;

  const BeatMatchResult.refused(BeatMatchRefusal this.refusal)
    : matches = const [];

  /// Acceptable placements, best first.
  final List<BeatMatch> matches;
  final BeatMatchRefusal? refusal;
}

/// Sonus 1.7 Fusion: finds beat-matched blends between two songs.
///
/// The overlap starts at outgoing-file time F; from then the outgoing song
/// plays at rate r (it glides there before F), so heard time τ after F is
/// outgoing time F + r·τ and incoming time E + τ. r is the ratio of the two
/// songs' local beat periods (least-squares fits over the overlap), so
/// their beats meet; F puts the incoming song's first downbeat D_in on an
/// outgoing downbeat D_out: F = D_out − r·(D_in − E). Every candidate is
/// checked against the §9 offset bar on the analysed beats, and must keep
/// its exit inside [BeatMatchBounds] (the window end and the drop ceiling).
///
/// Preference: an outgoing phrase boundary, then an incoming one, then the
/// latest exit (least dropped), then the smaller offsets, then the longer
/// overlap. Pure and deterministic; the offsets are a prediction on the
/// beat grids, the bar itself is measured on a rendered mix.
class BeatMatcher {
  const BeatMatcher(this.settings);

  final FusionIntelligence settings;

  BeatMatchResult match({
    required TrackRhythmFacts? outgoing,
    required TrackRhythmFacts? incoming,
    required BeatMatchBounds bounds,
    void Function(String placement)? trace,
  }) {
    if (outgoing == null || incoming == null) {
      return const BeatMatchResult.refused(BeatMatchRefusal.noRhythm);
    }
    if (!_confident(outgoing) || !_confident(incoming)) {
      return const BeatMatchResult.refused(BeatMatchRefusal.lowConfidence);
    }
    final entry = bounds.entry;
    final anchor = _firstAtOrAfter(incoming.downbeats, entry);
    if (anchor == null || anchor - entry > settings.incomingDownbeatSearch) {
      return const BeatMatchResult.refused(BeatMatchRefusal.noIncomingDownbeat);
    }
    final lead = _seconds(anchor - entry);
    final longest = _seconds(bounds.maximumOverlap);
    final shortest = _seconds(bounds.minimumOverlap);
    final latest = _seconds(bounds.latestExit);
    // The incoming tempo from its first downbeat: a beatless lead-in
    // before it is not irregular beats.
    final inPeriod = _fitPeriod(
      incoming.beats,
      _seconds(anchor) - 0.01,
      _seconds(entry) + longest + 1,
    );
    if (inPeriod == null) {
      return const BeatMatchResult.refused(BeatMatchRefusal.incomingIrregular);
    }
    final incomingOnPhrase = _onPhrase(incoming, anchor);
    final matches = <BeatMatch>[];
    // How far the best placement got: 1 out of bounds, 2 irregular
    // outgoing beats near the window, 3 rate beyond the limit, 4 outgoing beats end in the overlap,
    // 5 beats do not agree.
    var stage = 0;
    final earliest = _seconds(bounds.earliestExit - _exitSnap);
    for (final downbeat in outgoing.downbeats.reversed) {
      final dOut = _seconds(downbeat);
      if (dOut >= latest) continue;
      // Earlier downbeats can only exit earlier still.
      if (dOut - lead + longest * (1 + settings.maximumRateDeviation) <
          earliest) {
        break;
      }
      // The outgoing tempo where it plays: from just before the anchor to
      // the exit (the rate is not known yet, so the span is approximate).
      final outPeriod = _fitPeriod(
        outgoing.beats,
        dOut - lead - 2,
        math.min(latest, dOut - lead + longest * 1.05) + 1,
      );
      if (outPeriod == null) {
        trace?.call('${dOut.toStringAsFixed(2)} outgoing irregular');
        stage = math.max(stage, 2);
        continue;
      }
      // A fitted rate this close to 1 is the same tempo: native speed, no
      // glide (the planner snaps the same way).
      final fitted = outPeriod / inPeriod;
      final rate = (fitted - 1).abs() < nativeRateTolerance ? 1.0 : fitted;
      final anchored = dOut - rate * lead;
      // The longest overlap that ends by the latest exit, in whole ms.
      final glideFile = _glide(rate) * (1 + rate) / 2;
      var fadeStart = anchored;
      var length = _lengthBy(latest, fadeStart, rate, longest);
      var exit = fadeStart + rate * length;
      if (length < shortest ||
          exit < _seconds(bounds.earliestExit - _exitSnap) ||
          fadeStart - glideFile < _seconds(bounds.earliestGlideStart)) {
        trace?.call(
          '${dOut.toStringAsFixed(2)} out of bounds: L ${length.toStringAsFixed(2)} '
          'exit ${exit.toStringAsFixed(2)}',
        );
        stage = math.max(stage, 1);
        continue;
      }
      if ((rate - 1).abs() > settings.maximumRateDeviation) {
        trace?.call(
          '${dOut.toStringAsFixed(2)} rate ${rate.toStringAsFixed(4)}',
        );
        stage = math.max(stage, 3);
        continue;
      }
      final fit = _fit(
        outgoing,
        incoming,
        anchored,
        rate,
        length,
        entry,
        onFailure: (coverage) => stage = math.max(stage, coverage ? 4 : 5),
        trace: trace == null
            ? null
            : (n, of, median, p95) => trace(
                '${dOut.toStringAsFixed(2)} rate ${rate.toStringAsFixed(4)} '
                'F ${fadeStart.toStringAsFixed(3)} L ${length.toStringAsFixed(3)} '
                'matched $n/$of median ${(median * 1000).toStringAsFixed(1)} '
                'p95 ${(p95 * 1000).toStringAsFixed(1)} ms',
              ),
      );
      if (fit == null) continue;
      // The phase from every matched beat, not the one downbeat: shift the
      // whole overlap by the median offset, then keep it inside the bounds.
      fadeStart = anchored + fit.$4;
      length = _lengthBy(latest, fadeStart, rate, longest);
      exit = fadeStart + rate * length;
      if (length < shortest ||
          exit < _seconds(bounds.earliestExit - _exitSnap) ||
          fadeStart - glideFile < _seconds(bounds.earliestGlideStart)) {
        continue;
      }
      final overlap = _duration(length);
      final start = _duration(fadeStart);
      // Whole milliseconds; an exit within a few of the latest is the
      // latest (the window end), so rounding never reads as a drop.
      var exitAt = start + _duration(rate * length);
      if ((bounds.latestExit - exitAt).abs() <= _exitSnap) {
        exitAt = bounds.latestExit;
      }
      matches.add(
        BeatMatch(
          fadeStart: start,
          exit: exitAt,
          overlap: overlap,
          rate: rate,
          glide: rate == 1 ? Duration.zero : _duration(glideFile),
          outgoingDownbeat: downbeat,
          onPhrase: _onPhrase(outgoing, downbeat),
          incomingOnPhrase: incomingOnPhrase,
          matchedBeats: fit.$1,
          medianOffset: fit.$2,
          p95Offset: fit.$3,
          swapOffset: _swapOffset(incoming, entry, overlap),
        ),
      );
    }
    if (matches.isEmpty) {
      return BeatMatchResult.refused(switch (stage) {
        0 || 1 => BeatMatchRefusal.noPlacement,
        2 => BeatMatchRefusal.outgoingIrregular,
        3 => BeatMatchRefusal.tempoMismatch,
        4 => BeatMatchRefusal.outgoingBeatsEnd,
        _ => BeatMatchRefusal.beatsDrift,
      });
    }
    matches.sort(_byPreference);
    return BeatMatchResult.matched(List.unmodifiable(matches));
  }

  static int _byPreference(BeatMatch a, BeatMatch b) {
    if (a.onPhrase != b.onPhrase) return a.onPhrase ? -1 : 1;
    if (a.incomingOnPhrase != b.incomingOnPhrase) {
      return a.incomingOnPhrase ? -1 : 1;
    }
    final byExit = b.exit.compareTo(a.exit);
    if (byExit != 0) return byExit;
    final byP95 = a.p95Offset.compareTo(b.p95Offset);
    if (byP95 != 0) return byP95;
    return b.overlap.compareTo(a.overlap);
  }

  bool _confident(TrackRhythmFacts rhythm) =>
      rhythm.tempoBpm > 0 &&
      rhythm.tempoConfidence >= settings.minimumTempoConfidence &&
      rhythm.beatConfidence >= settings.minimumBeatConfidence &&
      rhythm.downbeatConfidence >= settings.minimumDownbeatConfidence &&
      rhythm.beats.length >= 8 &&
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

  /// The glide's heard length (seconds) for [rate].
  double _glide(double rate) {
    if (rate == 1) return 0;
    final seconds = (rate - 1).abs() * _seconds(settings.glidePerRateDeviation);
    return seconds.clamp(
      _seconds(settings.minimumGlide),
      _seconds(settings.maximumGlide),
    );
  }

  /// Heard offset of the incoming downbeat nearest the overlap's middle.
  Duration? _swapOffset(
    TrackRhythmFacts incoming,
    Duration entry,
    Duration overlap,
  ) {
    final middle = entry + overlap ~/ 2;
    Duration? best;
    for (final downbeat in incoming.downbeats) {
      if (downbeat < entry || downbeat >= entry + overlap) continue;
      if (best == null || (downbeat - middle).abs() < (best - middle).abs()) {
        best = downbeat;
      }
    }
    return best == null ? null : best - entry;
  }

  /// The matched beat count and the median and p95 heard |offset| between
  /// the incoming beats and the outgoing ones played at [rate] from
  /// [fadeStart], or null when they do not agree well enough.
  (int, Duration, Duration, double)? _fit(
    TrackRhythmFacts outgoing,
    TrackRhythmFacts incoming,
    double fadeStart,
    double rate,
    double length,
    Duration entry, {
    required void Function(bool coverage) onFailure,
    void Function(int matched, int considered, double median, double p95)?
    trace,
  }) {
    final out = [for (final b in outgoing.beats) _seconds(b)];
    final halfPeriod = _seconds(outgoing.beatPeriod) / 2;
    final signedOffsets = <double>[];
    var considered = 0;
    var heard = 0;
    final e = _seconds(entry);
    for (final beat in incoming.beats) {
      final tau = _seconds(beat) - e;
      if (tau < 0) continue;
      if (tau >= length) break;
      final at = fadeStart + rate * tau;
      heard++;
      // Only where the outgoing song still has beats.
      if (at < out.first - halfPeriod || at > out.last + halfPeriod) continue;
      considered++;
      final signed = _signedNearest(out, at);
      if (signed.abs() > halfPeriod) continue;
      signedOffsets.add(signed);
    }
    // The outgoing beats must run through the overlap: beats that stop
    // half way (an outro, a ring-out) leave nothing to match.
    if (considered < heard * settings.minimumMatchedShare) {
      onFailure(true);
      return null;
    }
    if (signedOffsets.length < settings.minimumMatchedBeats ||
        signedOffsets.length < considered * settings.minimumMatchedShare) {
      onFailure(false);
      return null;
    }
    // Moving the incoming song by the median offset (file time) lines the
    // two up as well as one shift can; more than a tenth of a beat means
    // the anchor was on the wrong beat, not that it needs a nudge.
    final phase = _quantile([...signedOffsets]..sort(), 0.5);
    if (phase.abs() > _maximumPhaseShare * 2 * halfPeriod) {
      onFailure(false);
      return null;
    }
    final offsets = [for (final o in signedOffsets) (o - phase).abs() / rate]
      ..sort();
    if (trace != null && offsets.isNotEmpty) {
      trace(
        offsets.length,
        considered,
        _quantile(offsets, 0.5),
        _quantile(offsets, 0.95),
      );
    }
    final median = _duration(_quantile(offsets, 0.5));
    final p95 = _duration(_quantile(offsets, 0.95));
    if (median > settings.maximumMedianOffset ||
        p95 > settings.maximumP95Offset) {
      onFailure(false);
      return null;
    }
    return (offsets.length, median, p95, phase);
  }
}

/// The beat period (seconds) of [beats] within [from, to), or null when
/// they are not steady enough to fit.
///
/// Robust to the tracker's occasional slips: each beat is given its index
/// on the median interval (a skipped beat leaves a gap in the indices),
/// beats more than a quarter of a period off that grid are left out (a
/// doubled or spurious beat), and the period is the least-squares slope of
/// time over index. Null with fewer than 6 beats left, under 5 periods
/// spanned, or a residual above [_maximumResidual] of a period (a tempo
/// that wanders: nothing to match).
double? _fitPeriod(List<Duration> beats, double from, double to) {
  final times = [
    for (final b in beats)
      if (_seconds(b) >= from && _seconds(b) < to) _seconds(b),
  ];
  if (times.length < 6) return null;
  final intervals = [
    for (var i = 1; i < times.length; i++) times[i] - times[i - 1],
  ]..sort();
  final median = intervals[intervals.length ~/ 2];
  if (median <= 0) return null;
  // The grid's phase from whichever of the first beats has the most
  // others on it, so one stray beat cannot push every real beat off.
  var xs = <double>[];
  var ys = <double>[];
  for (final origin in times.take(4)) {
    final gx = <double>[];
    final gy = <double>[];
    var last = -1 << 30;
    for (final t in times) {
      final k = ((t - origin) / median).round();
      final off = (t - origin - k * median).abs();
      if (off > median / 4 || k == last) continue;
      gx.add(k.toDouble());
      gy.add(t);
      last = k;
    }
    if (gx.length > xs.length) {
      xs = gx;
      ys = gy;
    }
  }
  // A stray beat or two may be left out; most of them may not.
  if (xs.length < 6 ||
      xs.length < times.length * 0.75 ||
      xs.last - xs.first < 5) {
    return null;
  }
  final n = xs.length;
  var sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
  for (var i = 0; i < n; i++) {
    sx += xs[i];
    sy += ys[i];
    sxx += xs[i] * xs[i];
    sxy += xs[i] * ys[i];
  }
  final slope = (n * sxy - sx * sy) / (n * sxx - sx * sx);
  final intercept = (sy - slope * sx) / n;
  var squares = 0.0;
  for (var i = 0; i < n; i++) {
    final r = ys[i] - (intercept + slope * xs[i]);
    squares += r * r;
  }
  if (math.sqrt(squares / n) > _maximumResidual * slope) return null;
  return slope;
}

/// Beats wander from a straight line by at most this share of a period
/// (RMS) for a tempo to be fitted: 20 ms quantisation alone is about
/// 0.012 s RMS, 2.5 % of a 120 BPM period.
const double _maximumResidual = 0.08;

Duration? _firstAtOrAfter(List<Duration> times, Duration from) {
  for (final time in times) {
    if (time >= from) return time;
  }
  return null;
}

/// The longest overlap (seconds, whole ms) from [fadeStart] at [rate]
/// that ends by [latest], at most [longest].
double _lengthBy(
  double latest,
  double fadeStart,
  double rate,
  double longest,
) => (math.min(longest, (latest - fadeStart) / rate) * 1000).floor() / 1000;

/// A phase correction is at most this share of a beat.
const double _maximumPhaseShare = 0.1;

/// The nearest of [sorted] to [at], minus [at].
double _signedNearest(List<double> sorted, double at) {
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
  var best = sorted[low] - at;
  if (low > 0 && (sorted[low - 1] - at).abs() < best.abs()) {
    best = sorted[low - 1] - at;
  }
  return best;
}

double _quantile(List<double> sorted, double q) {
  final rank = (q * sorted.length).ceil() - 1;
  return sorted[rank.clamp(0, sorted.length - 1)];
}

/// Rates within this of 1 play at native speed.
const double nativeRateTolerance = 1e-4;

/// Exits this close to a bound are on it (millisecond rounding).
const Duration _exitSnap = Duration(milliseconds: 5);

double _seconds(Duration d) => d.inMicroseconds / 1e6;

/// Seconds to a whole-millisecond duration (plans travel in milliseconds).
Duration _duration(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());
