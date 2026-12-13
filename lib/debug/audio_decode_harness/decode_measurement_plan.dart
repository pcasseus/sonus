import 'dart:async';

import '../../core/audio/decoding/audio_decode_measurement.dart';
import '../../core/audio/decoding/audio_decoder.dart';

/// A scripted measurement run for the device QA of F0-1 (F0-1-D).
///
/// A plan is a JSON file placed in the QA app's own files folder:
///
/// ```json
/// {
///   "label": "pass-1",
///   "repeats": 3,
///   "cancelRepeats": 3,
///   "cancelAtFraction": 0.3,
///   "targetSampleRate": 11025,
///   "playback": {"source": "/…/files/f01d/bed.flac", "volume": 0.15},
///   "analyse": false,
///   "measureLevels": true,
///   "detail": false,
///   "decoderName": null,
///   "sources": [{"id": "R1", "source": "/storage/…/song.mp3"}]
/// }
/// ```
///
/// Every source is decoded [repeats] times in full and cancelled
/// [cancelRepeats] times. With `playback`, the whole plan runs while the
/// harness plays that file, and each run records what the player did.
///
/// F0-2 adds two options. With `analyse`, each full run is an F0-2
/// analysis (silence, loudness, peaks, curves) and records its summary,
/// timings and the decoder's end-of-stream trace; its cancellation runs
/// cancel an analysis. `measureLevels: false` analyses without the
/// full-rate level meter (to measure its cost); `detail` adds the energy
/// curve, 100 ms waveform and momentary loudness to each record.
/// `decoderName` asks for a specific installed decoder, to compare a vendor
/// decoder with Android's own (diagnostics only).
class DecodeMeasurementPlan {
  const DecodeMeasurementPlan({
    required this.label,
    required this.sources,
    this.repeats = 3,
    this.cancelRepeats = 3,
    this.cancelAtFraction = 0.3,
    this.targetSampleRate = 11025,
    this.playbackSource,
    this.playbackVolume = 0.15,
    this.analyse = false,
    this.decoderName,
    this.measureLevels = true,
    this.detail = false,
  });

  final String label;
  final List<PlanSource> sources;
  final int repeats;
  final int cancelRepeats;
  final double cancelAtFraction;
  final int targetSampleRate;
  final String? playbackSource;
  final double playbackVolume;
  final bool analyse;
  final String? decoderName;
  final bool measureLevels;
  final bool detail;

  /// The plan, or a [FormatException] saying what is wrong with [json].
  static DecodeMeasurementPlan parse(Object? json) {
    if (json is! Map) throw const FormatException('A plan is a JSON object.');
    final label = json['label'];
    if (label is! String || label.trim().isEmpty) {
      throw const FormatException('The plan needs a label.');
    }
    final rawSources = json['sources'];
    if (rawSources is! List || rawSources.isEmpty) {
      throw const FormatException('The plan needs at least one source.');
    }
    final sources = <PlanSource>[];
    for (final entry in rawSources) {
      if (entry is! Map ||
          entry['id'] is! String ||
          entry['source'] is! String) {
        throw const FormatException('Each source needs an id and a source.');
      }
      sources.add(
        PlanSource(
          id: entry['id'] as String,
          source: entry['source'] as String,
        ),
      );
    }
    int count(String key, int fallback) {
      final value = json[key] ?? fallback;
      if (value is! int || value < 0 || value > 20) {
        throw FormatException('$key must be a whole number from 0 to 20.');
      }
      return value;
    }

    final fraction = json['cancelAtFraction'] ?? 0.3;
    if (fraction is! num || fraction <= 0 || fraction >= 1) {
      throw const FormatException('cancelAtFraction must be between 0 and 1.');
    }
    final rate = json['targetSampleRate'] ?? 11025;
    if (!AudioDecoder.supportedTargetSampleRates.contains(rate)) {
      throw const FormatException('targetSampleRate must be 11025 or 22050.');
    }
    final playback = json['playback'];
    String? playbackSource;
    var volume = 0.15;
    if (playback != null) {
      if (playback is! Map || playback['source'] is! String) {
        throw const FormatException('playback needs a source.');
      }
      playbackSource = playback['source'] as String;
      final rawVolume = playback['volume'] ?? 0.15;
      if (rawVolume is! num || rawVolume < 0 || rawVolume > 1) {
        throw const FormatException('playback volume must be from 0 to 1.');
      }
      volume = rawVolume.toDouble();
    }
    final analyse = json['analyse'] ?? false;
    if (analyse is! bool) {
      throw const FormatException('analyse must be true or false.');
    }
    final measureLevels = json['measureLevels'] ?? true;
    final detail = json['detail'] ?? false;
    if (measureLevels is! bool || detail is! bool) {
      throw const FormatException(
        'measureLevels and detail must be true or false.',
      );
    }
    final decoderName = json['decoderName'];
    if (decoderName != null &&
        (decoderName is! String ||
            !RegExp(r'^[A-Za-z0-9._-]{1,128}$').hasMatch(decoderName))) {
      throw const FormatException('decoderName is not a decoder name.');
    }
    return DecodeMeasurementPlan(
      label: label.trim(),
      sources: sources,
      repeats: count('repeats', 3),
      cancelRepeats: count('cancelRepeats', 3),
      cancelAtFraction: fraction.toDouble(),
      targetSampleRate: rate as int,
      playbackSource: playbackSource,
      playbackVolume: volume,
      analyse: analyse,
      decoderName: decoderName as String?,
      measureLevels: measureLevels,
      detail: detail,
    );
  }
}

/// Runs one F0-2 analysis for a plan and returns its record fields.
typedef PlanAnalyser =
    Future<Map<String, Object?>> Function(
      String source, {
      required int targetSampleRate,
      String? decoderName,
      double? cancelAtFraction,
      bool measureLevels,
      bool detail,
    });

class PlanSource {
  const PlanSource({required this.id, required this.source});

  final String id;
  final String source;
}

/// Plays audio while a plan runs and reports what the player did during
/// each measurement.
abstract interface class PlaybackProbe {
  Future<void> start(String source, {required double volume});

  /// Starts recording a window (one measurement).
  void beginWindow();

  /// Ends the window and returns what the player did during it.
  Map<String, Object?> endWindow();

  Future<void> stop();
}

/// Runs a [DecodeMeasurementPlan] and reports each run as a JSON map.
class DecodeMeasurementPlanRunner {
  DecodeMeasurementPlanRunner(
    this._measurer, {
    this.playbackProbe,
    this.analyser,
  });

  final AudioDecodeMeasurer _measurer;
  final PlaybackProbe? playbackProbe;
  final PlanAnalyser? analyser;

  Future<void> run(
    DecodeMeasurementPlan plan, {
    required FutureOr<void> Function(Map<String, Object?> record) onRecord,
  }) async {
    final probe = plan.playbackSource == null ? null : playbackProbe;
    if (plan.playbackSource != null && probe == null) {
      throw StateError('This plan needs playback, but no player is available.');
    }
    final analyser = this.analyser;
    if (plan.analyse && analyser == null) {
      throw StateError('This plan analyses, but no analyser is available.');
    }
    if (probe != null) {
      await probe.start(plan.playbackSource!, volume: plan.playbackVolume);
    }
    try {
      for (final source in plan.sources) {
        final runs = [
          for (var i = 0; i < plan.repeats; i++) (kind: 'full', repeat: i),
          for (var i = 0; i < plan.cancelRepeats; i++)
            (kind: 'cancel', repeat: i),
        ];
        for (final run in runs) {
          probe?.beginWindow();
          final Map<String, Object?> fields;
          if (plan.analyse) {
            fields = await analyser!(
              source.source,
              targetSampleRate: plan.targetSampleRate,
              decoderName: plan.decoderName,
              cancelAtFraction: run.kind == 'cancel'
                  ? plan.cancelAtFraction
                  : null,
              measureLevels: plan.measureLevels,
              detail: plan.detail,
            );
          } else {
            final measurement = await _measurer.measure(
              source.source,
              targetSampleRate: plan.targetSampleRate,
              cancelAtFraction: run.kind == 'cancel'
                  ? plan.cancelAtFraction
                  : null,
              decoderName: plan.decoderName,
            );
            fields = measurement.toJson();
          }
          final playback = probe?.endWindow();
          await onRecord({
            'plan': plan.label,
            'id': source.id,
            'kind': plan.analyse
                ? (run.kind == 'full' ? 'analysis' : 'analysisCancel')
                : run.kind,
            'repeat': run.repeat,
            'playbackActive': probe != null,
            ...fields,
            'playback': ?playback,
          });
        }
      }
    } finally {
      await probe?.stop();
    }
  }
}
