// Sonus 1.7 Fusion research harness: the real Fusion planner on real songs.
//
// Each song goes through the app's own analysis (AudioAnalysisService, fed
// by a decoder that replays research PCM and level segments, and a beat
// tracker that returns the on-device tracker's beats computed on the host),
// the cache's rules (CachedAnalysisMapper.prepare) and the transition
// mappers, exactly as on the phone. Every ordered pair is then planned by
// FusionPlanner under each personality and each intelligence setting.
//
// Inputs (research workspace, never committed): 11025 Hz mono f32 PCM, the
// level segments of scripts/levels.py and the tracker's beats JSON. Output:
// one JSON line per decision. Research tooling; nothing here ships. Run
// with --dart-define=SONUS_RHYTHM_ANALYSIS=true (see fusion_pairs_test.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sonus_next/core/audio/analysis/analysis_parameters.dart';
import 'package:sonus_next/core/audio/analysis/audio_analysis_service.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/beat_tracker_client.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/rhythm_parameters.dart';
import 'package:sonus_next/core/audio/analysis/rhythm/tracked_rhythm.dart';
import 'package:sonus_next/core/audio/analysis_cache/cached_audio_analysis.dart';
import 'package:sonus_next/core/audio/decoding/audio_decode_models.dart';
import 'package:sonus_next/core/audio/decoding/audio_decoder.dart';
import 'package:sonus_next/features/player/application/services/transitions/transition_analysis_mapper.dart';
import 'package:sonus_next/features/player/domain/transitions/beat_match.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_intelligence.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_parameters.dart';
import 'package:sonus_next/features/player/domain/transitions/fusion_planner.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_facts.dart';
import 'package:sonus_next/features/player/domain/transitions/transition_plan.dart';

const int _rate = 11025;
const int _chunk = 4096;

/// The intelligence settings compared.
const Map<String, FusionIntelligence> configs = {
  'v1': FusionIntelligence(),
  'dp9': FusionIntelligence(
    phraseAlignment: true,
    harmonicGuard: true,
    energyGuard: true,
    vocalGuard: true,
  ),
  'beatmatch': FusionIntelligence.experimental(),
  // Research only: coverage if a time-stretcher allowed ±4 %.
  'bm4': FusionIntelligence(
    phraseAlignment: true,
    harmonicGuard: true,
    energyGuard: true,
    vocalGuard: true,
    beatMatching: true,
    bassSwap: true,
    maximumRateDeviation: 0.04,
  ),
  // Research only: coverage if a time-stretcher allowed ±6 %.
  'bm6': FusionIntelligence(
    phraseAlignment: true,
    harmonicGuard: true,
    energyGuard: true,
    vocalGuard: true,
    beatMatching: true,
    bassSwap: true,
    maximumRateDeviation: 0.06,
  ),
  // Research only: coverage if a time-stretcher allowed ±8 %.
  'bm8': FusionIntelligence(
    phraseAlignment: true,
    harmonicGuard: true,
    energyGuard: true,
    vocalGuard: true,
    beatMatching: true,
    bassSwap: true,
    maximumRateDeviation: 0.08,
  ),
  // Research only: beat gates relaxed so near misses are planned and their
  // real alignment can be measured from the audio.
  'loose': FusionIntelligence(
    phraseAlignment: true,
    harmonicGuard: true,
    energyGuard: true,
    vocalGuard: true,
    beatMatching: true,
    bassSwap: true,
    maximumMedianOffset: Duration(milliseconds: 40),
    maximumP95Offset: Duration(milliseconds: 80),
  ),
};

/// Analyses every song and plans every ordered pair; writes JSON lines to
/// [outFile] and returns the per-song analysis summaries.
Future<void> planPairs({
  required String pcmDir,
  required String levelsDir,
  required String trackedDir,
  required String outFile,
}) async {
  final names = [
    for (final f in Directory(levelsDir).listSync().whereType<File>())
      if (f.path.endsWith('.json'))
        f.uri.pathSegments.last.replaceAll('.json', ''),
  ]..sort();
  final songs = <String, TrackTransitionFacts>{};
  final summary = <Map<String, Object?>>[];
  for (final (i, name) in names.indexed) {
    final levels =
        jsonDecode(File('$levelsDir/$name.json').readAsStringSync())
            as Map<String, dynamic>;
    final tracked =
        jsonDecode(File('$trackedDir/$name.json').readAsStringSync())
            as Map<String, dynamic>;
    final pcm = _f32(File('$pcmDir/$name.f32'));
    final analysis =
        await AudioAnalysisService(
              _ReplayDecoder(pcm, levels),
              runner: runAnalysisInline,
              beatTracker: _SavedBeats(tracked),
            )
            .analyse(
              name,
              parameters: const AnalysisParameters(
                rhythm: RhythmParameters(enabled: true),
              ),
            )
            .result;
    final prepared = CachedAnalysisMapper.prepare(
      analysis,
      identity: null,
      analysedAt: DateTime.utc(2026, 12, 24),
    );
    if (prepared is! Cacheable) {
      throw StateError('$name not cacheable: $prepared');
    }
    final facts = TransitionAnalysisMapper.factsOf(
      prepared.entry,
      identityVerified: true,
    );
    final duration = Duration(
      milliseconds: (levels['durationMs'] as num).toInt(),
    );
    songs[name] = TrackTransitionFacts(
      songId: 'research-${i + 1}',
      duration: duration,
      analysis: facts,
    );
    final r = facts?.rhythm;
    summary.add({
      'song': name,
      'durationMs': duration.inMilliseconds,
      'lufs': analysis.loudness?.integratedLufs,
      'complete': facts?.complete,
      'silenceTrusted': facts?.silenceTrusted,
      'truePeakDbtp': facts?.truePeakDbtp,
      'bpm': r?.tempoBpm,
      'tempoConfidence': r?.tempoConfidence,
      'beatConfidence': r?.beatConfidence,
      'downbeatConfidence': r?.downbeatConfidence,
      'phrases': r?.phrases.length,
      'harmony': facts?.harmony?.confidence,
    });
  }
  final sink = File(outFile).openWrite();
  // Placement traces for chosen pairs (approximate bounds: Bold, the file
  // end as the latest exit), for diagnosis only.
  for (final spec in const String.fromEnvironment('DIAG_PAIRS').split(',')) {
    final parts = spec.split('~');
    if (parts.length != 2) continue;
    final out = songs[parts[0]]!, into = songs[parts[1]]!;
    final end = out.duration - (out.analysis?.trailingSilence ?? Duration.zero);
    final ceiling = fusionDropCeiling(FusionPersonality.bold, out.duration);
    sink.writeln(jsonEncode({'type': 'diag', 'pair': spec}));
    BeatMatcher(FusionIntelligence.experimental()).match(
      outgoing: out.analysis?.rhythm,
      incoming: into.analysis?.rhythm,
      bounds: BeatMatchBounds(
        earliestGlideStart: Duration.zero,
        earliestExit: end - ceiling,
        latestExit: end,
        entry: into.analysis?.leadingSilence ?? Duration.zero,
        minimumOverlap: const Duration(seconds: 6),
        maximumOverlap: const Duration(seconds: 12),
      ),
      trace: (line) => sink.writeln(jsonEncode({'type': 'diag', 'line': line})),
    );
  }
  for (final s in summary) {
    sink.writeln(jsonEncode({'type': 'song', ...s}));
  }
  // Calibration (research only): mid-song placements of close-tempo pairs,
  // a song with itself included, under relaxed beat gates, so the audio
  // can show how well the beat facts line real music up.
  if (const bool.fromEnvironment('CALIBRATE')) {
    const loose = FusionIntelligence(
      beatMatching: true,
      maximumMedianOffset: Duration(milliseconds: 40),
      maximumP95Offset: Duration(milliseconds: 80),
    );
    for (final a in names) {
      for (final b in names) {
        final out = songs[a]!.analysis?.rhythm;
        final into = songs[b]!.analysis?.rhythm;
        if (out == null || into == null) continue;
        if ((into.tempoBpm / out.tempoBpm - 1).abs() > 0.021) continue;
        for (final (exitAt, entryAt) in const [(100, 40), (140, 70)]) {
          final r = const BeatMatcher(loose).match(
            outgoing: out,
            incoming: into,
            bounds: BeatMatchBounds(
              earliestGlideStart: Duration.zero,
              earliestExit: Duration(seconds: exitAt - 20),
              latestExit: Duration(seconds: exitAt),
              entry: Duration(seconds: entryAt),
              minimumOverlap: const Duration(seconds: 8),
              maximumOverlap: const Duration(seconds: 12),
            ),
          );
          for (final m in r.matches.take(3)) {
            sink.writeln(
              jsonEncode({
                'type': 'calib',
                'config': 'calib',
                'personality': 'calib',
                'choice': 'beatMatchedBlend',
                'out': a,
                'in': b,
                'plan': {
                  'outgoingFadeStartMs': m.fadeStart.inMilliseconds,
                  'outgoingExitMs': m.exit.inMilliseconds,
                  'incomingEntryMs': entryAt * 1000,
                  'outgoingRate': m.rate,
                },
                'bestMatch': {
                  'medianOffsetMs': m.medianOffset.inMicroseconds / 1000,
                  'p95OffsetMs': m.p95Offset.inMicroseconds / 1000,
                  'matchedBeats': m.matchedBeats,
                },
              }),
            );
          }
        }
      }
    }
  }
  for (final a in names) {
    for (final b in names) {
      if (a == b) continue;
      final pair = TransitionPairFacts(current: songs[a]!, next: songs[b]!);
      for (final personality in FusionPersonality.values) {
        for (final MapEntry(key: config, value: intelligence)
            in configs.entries) {
          final decision = FusionPlanner(
            intelligence: intelligence,
          ).decide(pair, FusionSettings(personality: personality));
          sink.writeln(jsonEncode(_row(a, b, personality, config, decision)));
        }
      }
    }
  }
  await sink.close();
}

Map<String, Object?> _row(
  String a,
  String b,
  FusionPersonality personality,
  String config,
  FusionDecision d,
) {
  final p = d.plan;
  final match = d.beatMatch;
  final best = match == null || match.matches.isEmpty
      ? null
      : match.matches.first;
  return {
    'type': 'pair',
    'out': a,
    'in': b,
    'personality': personality.name,
    'config': config,
    'choice': d.choice.name,
    'plan': _plan(p),
    'rejections': [
      for (final c in d.candidates)
        if (c.rejection != null)
          '${c.plan.kind.name}${c.plan.overlap.inMilliseconds}:${c.rejection!.name}',
    ],
    'alignmentRefusal': d.alignment?.refusal?.name,
    'beatMatchRefusal': match?.refusal?.name,
    'beatMatches': match?.matches.length,
    if (best != null)
      'bestMatch': {
        'rate': best.rate,
        'onPhrase': best.onPhrase,
        'incomingOnPhrase': best.incomingOnPhrase,
        'matchedBeats': best.matchedBeats,
        'medianOffsetMs': best.medianOffset.inMicroseconds / 1000,
        'p95OffsetMs': best.p95Offset.inMicroseconds / 1000,
      },
  };
}

Map<String, Object?> _plan(TransitionPlan p) => {
  'kind': p.kind.name,
  'outgoingFadeStartMs': p.outgoingFadeStart.inMilliseconds,
  'outgoingExitMs': p.outgoingExit.inMilliseconds,
  'incomingEntryMs': p.incomingEntry.inMilliseconds,
  'crossoverOffsetMs': p.crossoverOffset.inMilliseconds,
  'overlapMs': p.overlap.inMilliseconds,
  'droppedMs': p.droppedContent.inMilliseconds,
  'outCurve': p.outCurve.name,
  'inCurve': p.inCurve.name,
  'outgoingRate': p.outgoingRate,
  'rateGlideMs': p.rateGlide.inMilliseconds,
  'bassSwapOffsetMs': p.bassSwapOffset?.inMilliseconds,
};

Float32List _f32(File file) {
  final bytes = file.readAsBytesSync();
  return bytes.buffer.asFloat32List(
    bytes.offsetInBytes,
    bytes.lengthInBytes ~/ 4,
  );
}

/// Replays one song as the native decoder would report it.
class _ReplayDecoder implements AudioDecoder {
  _ReplayDecoder(this.pcm, this.levels);

  final Float32List pcm;
  final Map<String, dynamic> levels;

  @override
  AudioDecodeJob decode(
    String source, {
    int targetSampleRate = 11025,
    int? chunkFrames,
    bool measureLevels = false,
    String? decoderName,
  }) => _ReplayJob(source, _events(measureLevels));

  List<AudioDecodeEvent> _events(bool measureLevels) {
    final sampleRate = (levels['sampleRate'] as num).toInt();
    final frames = [
      for (final f in levels['frames'] as List) (f as num).toInt(),
    ];
    final totalFrames = frames.fold<int>(0, (a, b) => a + b);
    List<double> list(String key) => [
      for (final v in levels[key] as List) (v as num).toDouble(),
    ];
    return [
      AudioDecodeInfo(
        AudioSourceInfo(
          mime: 'audio/mpeg',
          decoderName: 'research-replay',
          sampleRate: sampleRate,
          channelCount: 2,
          duration: Duration(
            milliseconds: (levels['durationMs'] as num).toInt(),
          ),
          bitrate: null,
          targetSampleRate: _rate,
        ),
      ),
      if (measureLevels)
        AudioDecodeLevels(
          firstSegment: 0,
          sampleRate: sampleRate,
          channels: 2,
          channelWeights: Float64List.fromList([1, 1]),
          knownLayout: true,
          oversampling: 4,
          frames: Int32List.fromList(frames),
          weightedMeanSquare: Float64List.fromList(list('weightedMeanSquare')),
          samplePeak: Float32List.fromList(list('samplePeak')),
          truePeak: Float32List.fromList(list('truePeak')),
          overs: Int32List.fromList([
            for (final v in levels['overs'] as List) (v as num).toInt(),
          ]),
        ),
      for (var i = 0, n = 0; i < pcm.length; i += _chunk, n++)
        AudioDecodeChunk(
          index: n,
          startFrame: i,
          samples: Float32List.sublistView(
            pcm,
            i,
            i + _chunk < pcm.length ? i + _chunk : pcm.length,
          ),
        ),
      AudioDecodeCompleted(
        AudioDecodeStats(
          inputFrames: totalFrames,
          inputSampleRate: sampleRate,
          outputFrames: pcm.length,
          outputSampleRate: _rate,
          elapsed: Duration.zero,
          startMemoryBytes: 0,
          peakMemoryBytes: 0,
          cancelLatency: null,
        ),
      ),
    ];
  }
}

class _ReplayJob implements AudioDecodeJob {
  _ReplayJob(this.id, List<AudioDecodeEvent> events)
    : events = Stream.fromIterable(events);

  @override
  final String id;

  @override
  final Stream<AudioDecodeEvent> events;

  @override
  Future<void> cancel() async {}
}

/// The tracker's beats as computed on the host by the same ggml port.
class _SavedBeats implements BeatTracker {
  _SavedBeats(this.json);

  final Map<String, dynamic> json;

  @override
  BeatTrackingJob track(String source) => _SavedJob(
    TrackedBeats(
      beats: [for (final b in json['beats'] as List) (b as num).toDouble()],
      downbeats: [
        for (final b in json['downbeats'] as List) (b as num).toDouble(),
      ],
    ),
  );
}

class _SavedJob implements BeatTrackingJob {
  _SavedJob(this.beats);

  final TrackedBeats beats;

  @override
  Future<TrackedBeats?> get result async => beats;

  @override
  Future<void> cancel() async {}
}
