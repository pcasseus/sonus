// Sonus 1.7 F6-6 (DP9): vocal activity from synced lyrics, and the
// overlap measure of the vocal guard.
import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/features/player/domain/transitions/vocal_activity.dart';

import 'musical_test_support.dart';

const _estimator = VocalActivityFromLyrics();

TimedLyricLine _line(double s, {bool sung = true}) =>
    (start: seconds(s), sung: sung);

void main() {
  group('from synced lyrics', () {
    test('a line is sung until the next line, at most 8 s', () {
      final facts = _estimator.estimate(
        [_line(10), _line(13), _line(30), _line(32, sung: false), _line(40)],
        seconds(60),
        timingConfidence: 0.8,
      )!;
      expect(facts.confidence, 0.8);
      expect(facts.at(seconds(9.9)), 0.0);
      expect(facts.at(seconds(10)), 0.9);
      expect(facts.at(seconds(12.9)), 0.9);
      expect(facts.at(seconds(13)), 0.9);
      // 13 → 21 is capped at 8 s: an instrumental break until 30.
      expect(facts.at(seconds(20.9)), 0.9);
      expect(facts.at(seconds(21.1)), 0.0);
      expect(facts.at(seconds(31)), 0.9);
      // An empty line marks an instrumental part.
      expect(facts.at(seconds(35)), 0.0);
      expect(facts.at(seconds(47.9)), 0.9);
      expect(facts.at(seconds(48.1)), 0.0);
      expect(facts.at(seconds(61)), isNull);
    });

    test('lines in any order give the same curve', () {
      final a = _estimator.estimate(
        [_line(5), _line(20), _line(12)],
        seconds(30),
        timingConfidence: 1,
      )!;
      final b = _estimator.estimate(
        [_line(20), _line(5), _line(12)],
        seconds(30),
        timingConfidence: 1,
      )!;
      expect(a.likelihood, b.likelihood);
    });

    test('no sung line (an instrumental) is unknown, not "no vocals"', () {
      expect(_estimator.estimate([], seconds(30), timingConfidence: 1), isNull);
      expect(
        _estimator.estimate(
          [_line(1, sung: false)],
          seconds(30),
          timingConfidence: 1,
        ),
        isNull,
      );
    });
  });

  group('overlap measure', () {
    test('counts only time where both sides likely sing', () {
      final out = vocalsOf(100, [(80, 95)]);
      final into = vocalsOf(100, [(2, 20)]);
      // Overlap: outgoing 88..98 against incoming 0..10. Both sing from
      // incoming 2 (outgoing 90) to outgoing 95: 5 s.
      final both = vocalOverlap(
        outgoing: out,
        incoming: into,
        outgoingStart: seconds(88),
        incomingStart: Duration.zero,
        overlap: seconds(10),
        threshold: 0.6,
      );
      expect(both, seconds(5));
    });

    test('an instrumental intro under a sung outro does not count', () {
      final both = vocalOverlap(
        outgoing: vocalsOf(100, [(0, 100)]),
        incoming: vocalsOf(100, [(30, 60)]),
        outgoingStart: seconds(90),
        incomingStart: Duration.zero,
        overlap: seconds(10),
        threshold: 0.6,
      );
      expect(both, Duration.zero);
    });
  });
}
