// App Update 1.7 Audio Lab, S-A6 (decision document §2, §7.3): every row
// of eligibility, thresholds, margins, ramps and protection.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/silence_window_policy.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

import 'transition_test_support.dart';

const _policy = SilenceWindowPolicy();

Duration _ms(int ms) => Duration(milliseconds: ms);

/// [leading] s of silence, 180 s of music, [trailing] s of silence.
List<Segment> _song({double leading = 1.2, double trailing = 8}) => [
  Segment.silence(leading),
  const Segment(180, -12),
  Segment.silence(trailing),
];

PlaybackWindow _window(
  List<Segment> segments, {
  TrackAnalysisFacts? analysis,
  bool skipSilence = true,
  AlbumContinuity continuity = AlbumContinuity.notContinuous,
  bool live = false,
  bool keepSilence = false,
  PlaybackBounds? edit,
  bool withAnalysis = true,
}) => _policy.windowFor(
  trackOf(
    'song',
    segments,
    analysis: analysis,
    withAnalysis: withAnalysis,
    continuity: continuity,
    live: live,
    keepSilence: keepSilence,
    edit: edit,
  ),
  skipSilence: skipSilence,
);

void main() {
  group('eligible recordings', () {
    test('trims both ends with the margins and ramps', () {
      final window = _window(_song());
      // First sound at 1.2 s, kept 0.2 s before it.
      expect(window.start, _ms(1000));
      // Last sound at 181.2 s, kept 0.5 s after it.
      expect(window.end, _ms(181700));
      expect(window.fadeIn, _ms(5));
      expect(window.fadeOut, _ms(20));
      expect(window.reason, PlaybackWindowReason.trimmed);
      expect(window.trimmedLeading, _ms(1000));
    });

    test('digital silence gets no ramps', () {
      final segments = _song();
      final window = _window(
        segments,
        analysis: analysisOf(segments, digitalEdges: true),
      );
      expect(window.fadeIn, Duration.zero);
      expect(window.fadeOut, Duration.zero);
      expect(window.reason, PlaybackWindowReason.trimmed);
    });

    test('with the switch off the whole file plays', () {
      expect(_window(_song(), skipSilence: false), const PlaybackWindow.full());
    });
  });

  group('thresholds', () {
    test('below the minimum (0.5 s lead, 1.0 s trail) nothing is trimmed', () {
      final window = _window(_song(leading: 0.4, trailing: 0.9));
      expect(window.isFullFile, isTrue);
      expect(window.reason, PlaybackWindowReason.fullFile);
    });

    test('exactly the minimum is acted on', () {
      final window = _window(_song(leading: 0.5, trailing: 1.0));
      expect(window.start, _ms(300));
      expect(window.end, _ms(180500 + 500));
    });

    test('exactly the maximum (5 s, 15 s) is trimmed', () {
      final window = _window(_song(leading: 5, trailing: 15));
      expect(window.start, _ms(4800));
      expect(window.end, _ms(185000 + 500));
    });

    test('above the maximum nothing at all is trimmed at that end', () {
      final lead = _window(_song(leading: 5.1, trailing: 8));
      expect(lead.start, Duration.zero);
      expect(lead.end, _ms(185100 + 500));

      final trail = _window(_song(leading: 1.2, trailing: 15.1));
      expect(trail.start, _ms(1000));
      expect(trail.end, isNull);
    });

    test('one end can be trimmed while the other is not', () {
      final window = _window(_song(leading: 0.3, trailing: 4));
      expect(window.start, Duration.zero);
      expect(window.fadeIn, Duration.zero);
      expect(window.end, _ms(180300 + 500));
    });
  });

  group('ineligible analysis plays in full', () {
    final segments = _song();
    final cases = <String, (TrackAnalysisFacts?, SilenceIneligibility)>{
      'missing': (null, SilenceIneligibility.noAnalysis),
      'incomplete': (
        analysisOf(segments, complete: false),
        SilenceIneligibility.notComplete,
      ),
      'untrusted silence': (
        analysisOf(segments, trusted: false),
        SilenceIneligibility.notTrusted,
      ),
      'another version': (
        analysisOf(segments, currentVersion: false),
        SilenceIneligibility.otherVersion,
      ),
      'file changed or session-only': (
        analysisOf(segments, identityVerified: false),
        SilenceIneligibility.identityNotVerified,
      ),
      'reliability flag': (
        analysisOf(segments, flags: true),
        SilenceIneligibility.reliabilityFlags,
      ),
      'trailing silence unknown': (
        analysisOf(segments, trailingKnown: false),
        SilenceIneligibility.silenceUnknown,
      ),
      // 189.2 s decoded vs 192 s declared: 1.5 % apart.
      'decoded 1.5 % short': (
        analysisOf(segments, declared: const Duration(seconds: 192)),
        SilenceIneligibility.durationMismatch,
      ),
    };
    for (final entry in cases.entries) {
      test(entry.key, () {
        final track = trackOf(
          'song',
          segments,
          analysis: entry.value.$1,
          withAnalysis: entry.value.$1 != null,
        );
        expect(_policy.ineligibilityOf(track), entry.value.$2);
        final window = _policy.windowFor(track, skipSilence: true);
        expect(window.isFullFile, isTrue);
        expect(window.reason, PlaybackWindowReason.notEligible);
      });
    }

    test('durations must agree within 1 % and at most 1 s', () {
      // A 10-minute recording: 1 % is 6 s, so the 1 s cap governs.
      final long = [
        const Segment.silence(1.2),
        const Segment(600, -12),
        const Segment.silence(4),
      ];
      final decoded = const Duration(milliseconds: 605200);
      bool eligibleWithDeclared(Duration declared) =>
          _policy.ineligibilityOf(
            trackOf(
              'long',
              long,
              analysis: analysisOf(long, declared: declared),
            ),
          ) ==
          null;
      expect(eligibleWithDeclared(decoded + _ms(1000)), isTrue);
      expect(eligibleWithDeclared(decoded + _ms(1001)), isFalse);
      expect(eligibleWithDeclared(decoded - _ms(1001)), isFalse);
    });
  });

  group('protection', () {
    test('a continuous album exempts every track', () {
      final window = _window(_song(), continuity: AlbumContinuity.continuous);
      expect(window.isFullFile, isTrue);
      expect(window.reason, PlaybackWindowReason.protected);
    });

    test('an album whose continuity is unknown is treated as protected', () {
      final window = _window(_song(), continuity: AlbumContinuity.unknown);
      expect(window.reason, PlaybackWindowReason.protected);
      expect(window.isFullFile, isTrue);
    });

    test('live recordings and "Keep silence" are never trimmed', () {
      expect(
        _window(_song(), live: true).reason,
        PlaybackWindowReason.protected,
      );
      expect(
        _window(_song(), keepSilence: true).reason,
        PlaybackWindowReason.protected,
      );
    });

    test('recordings shorter than 30 s are never trimmed', () {
      final short = [
        const Segment.silence(1.2),
        const Segment(20, -12),
        const Segment.silence(4),
      ];
      final track = trackOf('short', short);
      expect(_policy.protectionOf(track), SilenceProtection.shortTrack);
      expect(
        _policy.windowFor(track, skipSilence: true).reason,
        PlaybackWindowReason.protected,
      );
    });

    test('an Audio Edit plays its own bounds, never trimmed inside', () {
      const edit = PlaybackBounds(
        start: Duration(seconds: 30),
        end: Duration(seconds: 90),
      );
      for (final skip in [true, false]) {
        final window = _window(_song(), edit: edit, skipSilence: skip);
        expect(window.start, const Duration(seconds: 30));
        expect(window.end, const Duration(seconds: 90));
        expect(window.fadeIn, Duration.zero);
        expect(window.reason, PlaybackWindowReason.protected);
      }
    });

    test('a hidden track: the internal gap is never trimmed', () {
      final window = _window(hiddenTrack());
      // Only the 2 s after the hidden track goes; the 30 s gap stays.
      expect(window.start, Duration.zero);
      expect(window.end, _ms(254300 + 500));
    });

    test('a hidden track followed by long silence is not trimmed at all', () {
      final segments = [...hiddenTrack()]
        ..removeLast()
        ..add(const Segment.silence(20));
      expect(_window(segments).end, isNull);
    });
  });
}
