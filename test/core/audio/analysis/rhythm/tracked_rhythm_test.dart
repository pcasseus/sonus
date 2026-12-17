import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/tracked_rhythm.dart';

import 'rhythm_test_signals.dart';
import 'rhythm_test_support.dart';

// Sonus 1.7 Fusion: rhythm facts from the on-device beat tracker's beats.

const on = RhythmParameters(enabled: true);

List<double> grid(double start, double period, int n) => [
  for (var i = 0; i < n; i++) start + i * period,
];

void main() {
  // A 64 s groove with a section change every 8 bars, so phrases exist.
  final track = renderTrack(
    const TrackSpec(bpm: 120, seconds: 64, sectionBars: 8),
  );
  final features = onsetsOf(track.samples);

  test('true beats and downbeats give a confident four-beat grid', () {
    final r = rhythmFromTrackedBeats(
      TrackedBeats(beats: track.beats, downbeats: track.downbeats),
      features,
      on,
    );
    expect(r.tempo!.bpm, closeTo(120, 0.1));
    expect(r.tempo!.confidence, greaterThan(0.9));
    expect(r.beats!.times, track.beats);
    expect(r.beats!.confidence, greaterThan(0.9));
    expect(r.downbeats!.beatsPerBar, 4);
    expect(r.downbeats!.times, track.downbeats);
    expect(r.downbeats!.confidence, 1);
    expect(r.downbeatsUnknown, isNull);
    // Section starts are bar lines every 8 bars: every phrase found is one.
    expect(r.phrases, isNotEmpty);
    for (final phrase in r.phrases) {
      expect(
        track.sectionStarts.any((s) => (s - phrase.time).abs() < 0.05),
        isTrue,
        reason: 'phrase at ${phrase.time}',
      );
    }
  });

  test('three-beat bars are not claimed as four-beat bars', () {
    final beats = grid(0.3, 0.5, 120);
    final r = rhythmFromTrackedBeats(
      TrackedBeats(
        beats: beats,
        downbeats: [for (var i = 0; i < beats.length; i += 3) beats[i]],
      ),
      features,
      on,
    );
    expect(r.beats, isNotNull);
    expect(r.downbeats, isNull);
    expect(r.downbeatsUnknown, RhythmUnknownReason.notFourBeatBars);
    expect(r.phrases, isEmpty);
    expect(r.phrasesUnknown, RhythmUnknownReason.noDownbeats);
  });

  test('inconsistent bar lengths fail the downbeat gate', () {
    final beats = grid(0.3, 0.5, 120);
    // Bars of 4, 3, 5, 4, 3, 5, ...: four is the mode at only a third.
    final downbeats = <double>[];
    var i = 0;
    for (var k = 0; i < beats.length; k++) {
      downbeats.add(beats[i]);
      i += const [4, 3, 5][k % 3];
    }
    final r = rhythmFromTrackedBeats(
      TrackedBeats(beats: beats, downbeats: downbeats),
      features,
      on,
    );
    expect(r.downbeats, isNull);
    expect(r.downbeatsUnknown, isNotNull);
  });

  test('too few downbeats leave them unknown, beats kept', () {
    final r = rhythmFromTrackedBeats(
      TrackedBeats(beats: grid(0.3, 0.5, 120), downbeats: const [0.3, 2.3]),
      features,
      on,
    );
    expect(r.tempo!.bpm, closeTo(120, 0.1));
    expect(r.downbeats, isNull);
    expect(r.downbeatsUnknown, RhythmUnknownReason.ambiguous);
  });

  test('too few beats is no rhythm', () {
    final r = rhythmFromTrackedBeats(
      TrackedBeats(beats: grid(0.3, 0.5, 5), downbeats: const []),
      features,
      on,
    );
    expect(r.tempo, isNull);
    expect(r.tempoUnknown, RhythmUnknownReason.noPeriodicity);
  });

  test('irregular beats lower the tempo and beat confidence', () {
    // Alternating 0.4 / 0.6 s: neither steady nor regular.
    final beats = <double>[0.3];
    for (var i = 1; i < 120; i++) {
      beats.add(beats.last + (i.isEven ? 0.4 : 0.6));
    }
    final r = rhythmFromTrackedBeats(
      TrackedBeats(beats: beats, downbeats: const []),
      features,
      on,
    );
    final steady = rhythmFromTrackedBeats(
      TrackedBeats(beats: grid(0.3, 0.5, 120), downbeats: const []),
      features,
      on,
    );
    expect(r.beats!.confidence, lessThan(0.6));
    expect(steady.beats!.confidence, greaterThan(0.9));
  });

  test('beats covering a fraction of the music are not confident', () {
    final r = rhythmFromTrackedBeats(
      TrackedBeats(beats: grid(0.3, 0.5, 30), downbeats: const []),
      features,
      on,
    );
    expect(r.tempo!.confidence, lessThan(0.3));
    expect(r.beats!.confidence, lessThan(0.3));
  });

  test('disabled and silent inputs stay unknown', () {
    final tracked = TrackedBeats(
      beats: track.beats,
      downbeats: track.downbeats,
    );
    expect(
      rhythmFromTrackedBeats(
        tracked,
        features,
        const RhythmParameters(),
      ).tempoUnknown,
      RhythmUnknownReason.disabled,
    );
    expect(
      rhythmFromTrackedBeats(tracked, onsetsOf(noiseOnly(2)), on).tempoUnknown,
      RhythmUnknownReason.tooLittleAudio,
    );
  });
}
