// App Update 1.7 Audio Lab: invariants of the Fusion and crossfade
// planners over random (seeded, so reproducible) analysis profiles.
// Above all: dropped content never exceeds the owner's ceiling (§7.2).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/crossfade_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/silence_window_policy.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_curves.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'transition_test_support.dart';

const _iterations = 4000;
const _policy = SilenceWindowPolicy();
const _fusion = FusionPlanner();
const _crossfade = CrossfadePlanner();
const _parameters = FusionParameters();

double _between(math.Random r, double low, double high) =>
    low + r.nextDouble() * (high - low);

T _pick<T>(math.Random r, List<T> values) => values[r.nextInt(values.length)];

List<Segment> _randomSegments(math.Random r) {
  final body = _between(r, -32, -6);
  final segments = <Segment>[];
  if (r.nextBool()) segments.add(Segment.silence(_between(r, 0.05, 7)));
  if (r.nextInt(3) == 0) {
    segments.add(Segment(_between(r, 1, 15), body - 25, body));
  }
  // Mostly songs; some interludes shorter than 30 s, some around it.
  final length = _pick(r, [
    _between(r, 5, 28),
    _between(r, 28, 40),
    _between(r, 40, 400),
    _between(r, 40, 400),
  ]);
  segments.add(Segment(length, body));
  switch (r.nextInt(4)) {
    case 0: // hard ending
      break;
    case 1: // fade-out tail
      segments.add(Segment(_between(r, 0.5, 40), body, _between(r, -90, -40)));
    case 2: // decay
      segments.add(Segment(_between(r, 0.5, 4), body, -70));
    case 3: // hidden track or long internal pause
      segments
        ..add(Segment(_between(r, 1, 4), body, -70))
        ..add(Segment.silence(_between(r, 2, 40)))
        ..add(Segment(_between(r, 5, 60), body - _between(r, 0, 10)));
  }
  if (r.nextInt(4) != 0) segments.add(Segment.silence(_between(r, 0.05, 20)));
  return segments;
}

TrackTransitionFacts _randomTrack(math.Random r, String id) {
  final segments = _randomSegments(r);
  final roll = r.nextInt(10);
  final TrackAnalysisFacts? analysis = switch (roll) {
    0 => null,
    1 => analysisOf(
      segments,
      complete: false,
      trusted: false,
      flags: true,
      trailingKnown: false,
    ),
    2 => analysisOf(segments, identityVerified: false),
    3 => analysisOf(segments, lufs: null, truePeak: null),
    _ => analysisOf(
      segments,
      lufs: _between(r, -30, -6),
      truePeak: _between(r, -12, 0),
      digitalEdges: r.nextBool() ? null : r.nextBool(),
    ),
  };
  final total = segments.fold(0.0, (sum, s) => sum + s.seconds);
  return trackOf(
    id,
    segments,
    analysis: analysis,
    withAnalysis: analysis != null,
    continuity: _pick(r, [
      AlbumContinuity.notContinuous,
      AlbumContinuity.notContinuous,
      AlbumContinuity.notContinuous,
      AlbumContinuity.continuous,
      AlbumContinuity.unknown,
    ]),
    live: r.nextInt(8) == 0,
    keepSilence: r.nextInt(8) == 0,
    edit: r.nextInt(10) == 0
        ? PlaybackBounds(
            start: Duration(milliseconds: (total * 100).round()),
            end: r.nextBool()
                ? null
                : Duration(milliseconds: (total * 800).round()),
          )
        : null,
    gainDb: r.nextInt(3) == 0 ? _between(r, -12, 12) : 0,
  );
}

TransitionPairFacts _randomPair(math.Random r) {
  final current = _randomTrack(r, 'a');
  return TransitionPairFacts(
    current: current,
    next: r.nextInt(20) == 0 ? current : _randomTrack(r, 'b'),
    consecutiveInAlbum: r.nextInt(4) == 0,
    sameEntry: r.nextInt(20) == 0,
  );
}

Duration _played(TrackTransitionFacts track) {
  final window = _policy.windowFor(track, skipSilence: true);
  final end = window.end == null || window.end! > track.duration
      ? track.duration
      : window.end!;
  return end - window.start;
}

void _expectCommonInvariants(TransitionPairFacts pair, TransitionPlan plan) {
  final current = pair.current;
  final next = pair.next;
  final context = '$plan';

  // Geometry.
  expect(plan.outgoingFadeStart, greaterThanOrEqualTo(Duration.zero));
  expect(plan.outgoingFadeStart, lessThanOrEqualTo(plan.outgoingExit));
  expect(plan.outgoingExit, lessThanOrEqualTo(current.duration));
  expect(plan.incomingEntry, greaterThanOrEqualTo(Duration.zero));
  expect(plan.trimmedTrailing, greaterThanOrEqualTo(Duration.zero));
  expect(plan.trimmedLeading, greaterThanOrEqualTo(Duration.zero));

  // Kinds: an overlap is a fade or a blend; none is gapless or a cut.
  final overlapping =
      plan.kind == TransitionKind.fade || plan.kind == TransitionKind.blend;
  expect(plan.overlaps, overlapping, reason: context);

  // R-13 and the same-entry rule.
  if (pair.sameEntry ||
      current.duration < const Duration(seconds: 30) ||
      next.duration < const Duration(seconds: 30)) {
    expect(plan.overlaps, isFalse, reason: context);
  }
  if (plan.overlaps) {
    final third = Duration(
      milliseconds:
          math.min(
            current.duration.inMilliseconds,
            next.duration.inMilliseconds,
          ) ~/
          3,
    );
    expect(plan.overlap, lessThanOrEqualTo(third), reason: context);
  }

  // C: the first instant the incoming gain reaches the outgoing gain.
  if (plan.overlaps) {
    final total = plan.overlap.inMilliseconds;
    final atC = plan.crossoverOffset.inMilliseconds / total;
    expect(
      TransitionCurves.fadeInGain(plan.inCurve, atC) +
          TransitionCurves.gainTolerance,
      greaterThanOrEqualTo(TransitionCurves.fadeOutGain(plan.outCurve, atC)),
    );
    if (plan.crossoverOffset > Duration.zero) {
      final before = (plan.crossoverOffset.inMilliseconds - 1) / total;
      expect(
        TransitionCurves.fadeInGain(plan.inCurve, before) +
            TransitionCurves.gainTolerance,
        lessThan(TransitionCurves.fadeOutGain(plan.outCurve, before)),
      );
    }
  } else {
    expect(plan.crossoverOffset, Duration.zero);
  }
}

/// A trusted, unprotected song ending in a fade-out tail (the only ending
/// Fusion may drop from), 30 s to 6 min long.
TrackTransitionFacts _dropProneTrack(math.Random r, String id) {
  final body = _between(r, -24, -6);
  final segments = [
    Segment.silence(_between(r, 0.5, 3)),
    Segment(_between(r, 20, 340), body),
    Segment(_between(r, 2, 45), body, _between(r, -95, -45)),
    Segment.silence(_between(r, 1, 12)),
  ];
  return trackOf(
    id,
    segments,
    analysis: analysisOf(
      segments,
      lufs: body - _between(r, 0, 4),
      truePeak: _between(r, -12, -0.1),
    ),
  );
}

/// Plans [pair] with Fusion and checks every invariant; returns the plan.
TransitionPlan _checkFusion(
  TransitionPairFacts pair,
  FusionSettings settings,
  String label,
) {
  final plan = _fusion.plan(pair, settings);
  final current = pair.current;
  final next = pair.next;
  final context = '$label: $plan';

  _expectCommonInvariants(pair, plan);
  expect(plan.origin, TransitionOrigin.fusion);

  // The §7.2 ceiling: a ceiling, never a target.
  final ceiling = fusionDropCeiling(settings.personality, current.duration);
  expect(plan.droppedContent, lessThanOrEqualTo(ceiling), reason: context);
  if (settings.personality == FusionPersonality.subtle ||
      !_policy.mayTrim(current)) {
    expect(plan.droppedContent, Duration.zero, reason: context);
  }
  // Nothing early unless S-A6 would trim this song's silence.
  if (!_policy.mayTrim(current)) {
    expect(plan.trimmedTrailing, Duration.zero, reason: context);
    final end = current.audioEdit?.end ?? current.duration;
    expect(plan.outgoingExit, end > current.duration ? current.duration : end);
  }

  // Personality bounds.
  expect(
    plan.overlap,
    lessThanOrEqualTo(_parameters.maximumOverlap(settings.personality)),
  );
  if (plan.overlaps) {
    expect(
      plan.overlap,
      lessThanOrEqualTo(
        Duration(
          milliseconds:
              math.min(
                _played(current).inMilliseconds,
                _played(next).inMilliseconds,
              ) ~/
              3,
        ),
      ),
      reason: context,
    );
  }

  // The incoming song never starts after its trusted first sound, and
  // never later than 0 unless S-A6 may trim it (or an edit says so).
  if (next.audioEdit == null) {
    if (_policy.mayTrim(next) && !pair.sameEntry) {
      expect(
        plan.incomingEntry,
        lessThanOrEqualTo(next.analysis!.firstSound!),
        reason: context,
      );
    } else if (!pair.sameEntry) {
      expect(plan.incomingEntry, Duration.zero, reason: context);
    }
  }

  // Blends only with trusted analysis on both sides.
  if (plan.kind == TransitionKind.blend) {
    expect(settings.personality, isNot(FusionPersonality.subtle));
    expect(_policy.ineligibilityOf(current), isNull, reason: context);
    expect(_policy.ineligibilityOf(next), isNull, reason: context);
    expect(current.live || next.live, isFalse);
  }

  // Deterministic.
  expect(_fusion.plan(pair, settings), plan);
  return plan;
}

void main() {
  test('Fusion: dropped content never exceeds the ceiling, and every plan '
      'keeps the R-13, entry, protection and C rules', () {
    final random = math.Random(20261215);
    var blends = 0;
    for (var i = 0; i < _iterations; i++) {
      final plan = _checkFusion(
        _randomPair(random),
        FusionSettings(
          personality: _pick(random, FusionPersonality.values),
          skipSilence: random.nextBool(),
        ),
        'iteration $i',
      );
      if (plan.kind == TransitionKind.blend) blends++;
    }
    // The random profiles do exercise blends (about 1 in 200 pairs: both
    // sides must be trusted, unprotected tails).
    expect(blends, greaterThan(10));
  });

  test('Fusion: drop-prone profiles (trusted fade-out tails of every length, '
      'short songs with small ceilings) never exceed the ceiling', () {
    final random = math.Random(72);
    var drops = 0;
    var maxShare = 0.0;
    for (var i = 0; i < _iterations; i++) {
      final personality = _pick(random, [
        FusionPersonality.balanced,
        FusionPersonality.bold,
        FusionPersonality.subtle,
      ]);
      final pair = TransitionPairFacts(
        current: _dropProneTrack(random, 'a'),
        next: _dropProneTrack(random, 'b'),
      );
      final plan = _checkFusion(
        pair,
        FusionSettings(personality: personality),
        'drop-prone $i',
      );
      if (plan.droppedContent > Duration.zero) {
        drops++;
        final ceiling = fusionDropCeiling(personality, pair.current.duration);
        maxShare = math.max(
          maxShare,
          plan.droppedContent.inMilliseconds / ceiling.inMilliseconds,
        );
      }
    }
    expect(drops, greaterThan(200));
    expect(maxShare, lessThanOrEqualTo(1));
  });

  test('Crossfade: never drops, honours R-13 and the requested length', () {
    final random = math.Random(1215);
    for (var i = 0; i < _iterations; i++) {
      final pair = _randomPair(random);
      final requested = Duration(milliseconds: random.nextInt(14000));
      final settings = CrossfadeSettings(
        duration: requested,
        skipSilence: random.nextBool(),
      );
      final plan = _crossfade.plan(pair, settings);
      _expectCommonInvariants(pair, plan);
      expect(plan.origin, TransitionOrigin.crossfade);
      expect(plan.droppedContent, Duration.zero);
      expect(plan.overlap, lessThanOrEqualTo(requested));
      expect(plan.kind, isNot(TransitionKind.blend));
      expect(_crossfade.plan(pair, settings), plan);
    }
  });
}
