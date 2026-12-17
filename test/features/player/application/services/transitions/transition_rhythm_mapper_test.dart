// Sonus 1.7 DP9: cached F6 rhythm and key evidence reach the transition
// facts, and a row without them (every normal build) gives none.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_models.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_models.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/audio/analysis_cache/harmony_profile_codec.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_analysis_mapper.dart';

CachedAudioAnalysis _row({
  double? bpm,
  double? confidence,
  BeatGrid? beats,
  DownbeatGrid? downbeats,
  List<PhraseBoundary>? phrases,
  CachedHarmony? harmony,
}) => CachedAudioAnalysis(
  signature: 'sig',
  fullHash: null,
  analysisVersion: AudioAnalysis.currentVersion,
  status: CachedAnalysisStatus.complete,
  analysedAt: DateTime.utc(2026, 12, 16),
  decodedDurationMs: 60000,
  declaredDurationMs: 60000,
  leadingSilenceMs: 0,
  trailingSilenceMs: 0,
  tempoBpm: bpm,
  tempoConfidence: confidence,
  beats: CachedAnalysisMapper.beatEvents(beats),
  downbeats: CachedAnalysisMapper.downbeatEvents(downbeats),
  phraseBoundaries: phrases == null
      ? null
      : CachedAnalysisMapper.phraseEvents(phrases, downbeats!.confidence),
  harmony: harmony,
);

void main() {
  final beats = BeatGrid(
    times: Float64List.fromList([0.5, 1.0, 1.5, 2.0, 2.5]),
    strengths: Float32List.fromList([1, 1, 1, 1, 1]),
    confidence: 0.9,
  );
  final downbeats = DownbeatGrid(
    beatsPerBar: 4,
    beatIndices: Int32List.fromList([0, 4]),
    times: Float64List.fromList([0.5, 2.5]),
    strengths: Float32List.fromList([1, 1]),
    confidence: 0.7,
  );

  test('a row without rhythm (normal builds) has no rhythm facts', () {
    final facts = TransitionAnalysisMapper.factsOf(
      _row(),
      identityVerified: true,
    );
    expect(facts, isNotNull);
    expect(facts!.rhythm, isNull);
  });

  test('a tempo without a beat grid is not enough', () {
    expect(
      TransitionAnalysisMapper.rhythmOf(_row(bpm: 120, confidence: 0.9)),
      isNull,
    );
  });

  test('tempo, beats, downbeats and phrases map with their confidences', () {
    final rhythm = TransitionAnalysisMapper.rhythmOf(
      _row(
        bpm: 120,
        confidence: 0.85,
        beats: beats,
        downbeats: downbeats,
        phrases: const [
          PhraseBoundary(
            time: 2.5,
            bar: 1,
            barsSincePrevious: 0,
            confidence: 0.6,
          ),
        ],
      ),
    )!;
    expect(rhythm.tempoBpm, 120);
    expect(rhythm.tempoConfidence, 0.85);
    expect(rhythm.beats, [
      for (final ms in [500, 1000, 1500, 2000, 2500])
        Duration(milliseconds: ms),
    ]);
    expect(rhythm.beatConfidence, closeTo(0.9, 1e-4));
    expect(rhythm.downbeats, const [
      Duration(milliseconds: 500),
      Duration(milliseconds: 2500),
    ]);
    expect(rhythm.downbeatConfidence, closeTo(0.7, 1e-4));
    expect(rhythm.phrases.single.time, const Duration(milliseconds: 2500));
    expect(rhythm.phrases.single.confidence, closeTo(0.6, 0.005));
  });

  test('beats without downbeats map with no downbeats', () {
    final rhythm = TransitionAnalysisMapper.rhythmOf(
      _row(bpm: 120, confidence: 0.9, beats: beats),
    )!;
    expect(rhythm.downbeats, isEmpty);
    expect(rhythm.downbeatConfidence, 0);
    expect(rhythm.phrases, isEmpty);
  });

  group('harmony', () {
    const intro = <double>[1, 0, 0.5, 0, 0.7, 0.4, 0, 0.8, 0, 0.4, 0, 0.3];
    const outro = <double>[0.4, 0, 0.7, 0, 0.4, 0, 0.4, 1, 0, 0.4, 0, 0.8];

    test('the profiles and each end\'s confidence reach the facts', () {
      final facts = TransitionAnalysisMapper.harmonyOf(
        _row(
          harmony: const CachedHarmony(
            intro: intro,
            outro: outro,
            introConfidence: 0.8,
            outroConfidence: 0.4,
          ),
        ),
      )!;
      expect(facts.introChroma, intro);
      expect(facts.outroChroma, outro);
      expect(facts.introConfidence, 0.8);
      expect(facts.outroConfidence, 0.4);
      expect(facts.confidence, 0.4, reason: 'the lower, for any reader of one');
    });

    test('no harmony row means no facts, never a guessed key', () {
      expect(TransitionAnalysisMapper.harmonyOf(_row()), isNull);
      expect(
        TransitionAnalysisMapper.harmonyOf(
          _row(harmony: const CachedHarmony()),
        ),
        isNull,
      );
    });
  });
}
