// F6-1..F6-3: behaviour of the rhythm analysis on single, labelled
// synthetic signals: the cases that must hold exactly, and the cases where
// it must say "unknown" or report low confidence rather than guess.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';

import 'rhythm_test_signals.dart';
import 'rhythm_test_support.dart';

void main() {
  group('tempo and beats', () {
    final track = renderTrack(const TrackSpec(bpm: 124, seconds: 40, seed: 9));
    final result = rhythmOf(track.samples);

    test('a steady groove: tempo within 0.5 %, beats on the onsets', () {
      expect(result.tempo!.bpm, closeTo(124, 0.62));
      expect(result.tempo!.confidence, greaterThan(0.8));
      expect(fMeasure(result.beats!.times, track.beats), greaterThan(0.97));
      final offsets = beatOffsets(result.beats!.times, track.beats)
        ..sort((a, b) => a.abs().compareTo(b.abs()));
      expect(offsets[offsets.length ~/ 2].abs(), lessThan(0.010));
    });

    test('beats are increasing and their strengths are 0..1', () {
      final times = result.beats!.times;
      for (var i = 1; i < times.length; i++) {
        expect(times[i], greaterThan(times[i - 1]));
      }
      expect(result.beats!.strengths.every((s) => s >= 0 && s <= 1), isTrue);
    });

    test('the same audio always gives the same result', () {
      final again = rhythmOf(track.samples);
      expect(again.toJson(), result.toJson());
      expect(again.beats!.times, result.beats!.times);
    });

    test('the level of the recording does not matter (-20 dB)', () {
      final quiet = rhythmOf(scaled(track.samples, -20));
      expect(quiet.tempo!.bpm, closeTo(result.tempo!.bpm, 0.62));
      expect(fMeasure(quiet.beats!.times, track.beats), greaterThan(0.97));
    });

    test('the 22,050 Hz analysis rate agrees', () {
      final wide = renderTrack(
        const TrackSpec(bpm: 124, seconds: 40, seed: 9),
        rate: 22050,
      );
      final r = rhythmOf(wide.samples, rate: 22050);
      expect(r.tempo!.bpm, closeTo(124, 0.62));
      expect(fMeasure(r.beats!.times, wide.beats), greaterThan(0.97));
    });

    test('no beat is placed inside a silence, and tracking resumes', () {
      final gap = renderTrack(
        const TrackSpec(bpm: 100, seconds: 40, gaps: [(15, 4)], seed: 4),
      );
      final r = rhythmOf(gap.samples);
      final inside = r.beats!.times.where((t) => t > 15.05 && t < 18.95);
      expect(inside, isEmpty);
      expect(r.beats!.times.where((t) => t > 19.5), isNotEmpty);
      expect(fMeasure(r.beats!.times, gap.beats), greaterThan(0.95));
    });

    test('a 200 BPM click track is 200, not 100', () {
      final click = renderTrack(
        const TrackSpec(bpm: 200, style: RhythmStyle.click, seconds: 30),
      );
      expect(rhythmOf(click.samples).tempo!.bpm, closeTo(200, 4));
    });

    test('a 60 BPM groove with eighth-note hats is 60, not 120', () {
      final slow = renderTrack(const TrackSpec(bpm: 60, seconds: 40));
      expect(rhythmOf(slow.samples).tempo!.bpm, closeTo(60, 1.2));
    });
  });

  group('unknown rather than wrong', () {
    test('switched off: nothing is computed', () {
      final r = rhythmOf(
        renderTrack(const TrackSpec(bpm: 120, seconds: 20)).samples,
        parameters: const RhythmParameters(enabled: false),
      );
      expect(r.tempo, isNull);
      expect(r.tempoUnknown, RhythmUnknownReason.disabled);
    });

    test('under 8 s of sound has no tempo', () {
      final r = rhythmOf(
        renderTrack(const TrackSpec(bpm: 120, seconds: 6)).samples,
      );
      expect(r.tempo, isNull);
      expect(r.tempoUnknown, RhythmUnknownReason.tooLittleAudio);
    });

    test('digital silence has no tempo', () {
      final r = rhythmOf(Float32List(11025 * 30));
      expect(r.tempo, isNull);
      expect(r.beats, isNull);
      expect(r.downbeats, isNull);
    });

    test('white noise has no tempo, or a low confidence', () {
      final r = rhythmOf(noiseOnly(30));
      expect(r.tempo == null || r.tempo!.confidence < 0.5, isTrue);
      expect(r.downbeats, isNull);
    });

    test('a 3:2 polyrhythm of equal streams is capped as ambiguous', () {
      for (final bpm in const [100.0, 120.0]) {
        final r = rhythmOf(polyrhythm(bpm, 30));
        expect(r.tempo!.competitorRatio, greaterThanOrEqualTo(0.85));
        expect(r.tempo!.confidence, lessThanOrEqualTo(0.5));
        expect(r.beats!.confidence, lessThanOrEqualTo(0.5));
      }
    });

    test('unaccented clicks give no downbeats (nothing marks the bar)', () {
      final r = rhythmOf(
        renderTrack(
          const TrackSpec(bpm: 120, style: RhythmStyle.click, seconds: 40),
        ).samples,
      );
      expect(r.tempo!.bpm, closeTo(120, 1));
      expect(r.downbeats, isNull);
      expect(r.phrases, isEmpty);
      expect(r.phrasesUnknown, RhythmUnknownReason.noDownbeats);
    });

    test('three-beat bars are not reported as four-beat bars', () {
      final r = rhythmOf(
        renderTrack(
          const TrackSpec(bpm: 150, style: RhythmStyle.waltz, seconds: 40),
        ).samples,
      );
      expect(r.downbeats, isNull);
      expect(r.downbeatsUnknown, RhythmUnknownReason.notFourBeatBars);
    });

    test('a loop with no sections has no phrase boundaries', () {
      final r = rhythmOf(
        renderTrack(const TrackSpec(bpm: 120, seconds: 60)).samples,
      );
      expect(r.downbeats, isNotNull);
      expect(r.phrases, isEmpty);
      expect(r.phrasesUnknown, RhythmUnknownReason.ambiguous);
    });
  });

  group('downbeats and phrases', () {
    test('kick, chords and bass mark the bar: downbeats exact', () {
      final track = renderTrack(const TrackSpec(bpm: 110, seconds: 40));
      final r = rhythmOf(track.samples);
      expect(r.downbeats!.beatsPerBar, 4);
      expect(r.downbeats!.confidence, greaterThan(0.6));
      expect(fMeasure(r.downbeats!.times, track.downbeats), greaterThan(0.95));
    });

    test('8-bar sections give boundaries every 8 bars', () {
      final track = renderTrack(
        const TrackSpec(bpm: 120, sectionBars: 8, seconds: 81),
      );
      final r = rhythmOf(track.samples);
      expect(
        fMeasure([for (final p in r.phrases) p.time], track.sectionStarts),
        1,
      );
      expect([for (final p in r.phrases) p.barsSincePrevious], [0, 8, 8, 8]);
      expect(r.phrases.every((p) => p.confidence >= 0.5), isTrue);
    });
  });
}
