import 'dart:typed_data';

import '../decoding/audio_decode_models.dart';

// App Update 1.7 Audio Lab, F0-2: incremental accumulators. They consume a
// decode chunk by chunk and keep only reduced statistics, never the PCM:
// 12 bytes per 10 ms window of the mono stream (about 72 KB per minute of
// audio) and 24 bytes per 100 ms level segment (about 14 KB per minute).
// Results do not depend on how the audio was split into chunks.

/// A growable Float32 buffer that doubles its storage.
class GrowableFloat32 {
  GrowableFloat32([int capacity = 1024]) : _data = Float32List(capacity);

  Float32List _data;
  int _length = 0;

  int get length => _length;

  void add(double value) {
    if (_length == _data.length) {
      _data = Float32List(_data.length * 2)..setRange(0, _length, _data);
    }
    _data[_length++] = value;
  }

  void addAll(List<double> values) {
    for (final v in values) {
      add(v);
    }
  }

  /// An exact-length copy.
  Float32List toList() =>
      Float32List.fromList(Float32List.sublistView(_data, 0, _length));
}

class GrowableFloat64 {
  GrowableFloat64([int capacity = 256]) : _data = Float64List(capacity);

  Float64List _data;
  int _length = 0;

  int get length => _length;

  void add(double value) {
    if (_length == _data.length) {
      _data = Float64List(_data.length * 2)..setRange(0, _length, _data);
    }
    _data[_length++] = value;
  }

  Float64List toList() =>
      Float64List.fromList(Float64List.sublistView(_data, 0, _length));
}

class GrowableInt32 {
  GrowableInt32([int capacity = 256]) : _data = Int32List(capacity);

  Int32List _data;
  int _length = 0;

  int get length => _length;

  void add(int value) {
    if (_length == _data.length) {
      _data = Int32List(_data.length * 2)..setRange(0, _length, _data);
    }
    _data[_length++] = value;
  }

  Int32List toList() =>
      Int32List.fromList(Int32List.sublistView(_data, 0, _length));
}

/// 10 ms window statistics of the mono analysis stream.
///
/// Window k covers frames floor(k * rate / 100) up to
/// floor((k + 1) * rate / 100): exact for every rate, so window times never
/// drift. The last window may be shorter.
class MonoWindowAccumulator {
  MonoWindowAccumulator(this.sampleRate) : _end = _boundary(1, sampleRate) {
    if (sampleRate <= 0) throw ArgumentError.value(sampleRate, 'sampleRate');
  }

  static const int windowsPerSecond = 100;

  final int sampleRate;
  final GrowableFloat32 _meanSquare = GrowableFloat32();
  final GrowableFloat32 _min = GrowableFloat32();
  final GrowableFloat32 _max = GrowableFloat32();

  int _window = 0;
  int _position = 0;
  int _start = 0;
  int _end;
  double _sum = 0;
  double _lo = double.infinity;
  double _hi = double.negativeInfinity;
  double _peak = 0;
  bool _finished = false;

  int get frameCount => _position;
  double get peak => _peak;

  static int _boundary(int window, int rate) =>
      window * rate ~/ windowsPerSecond;

  void add(Float32List samples) {
    if (_finished) throw StateError('add after finish');
    for (var i = 0; i < samples.length; i++) {
      final x = samples[i];
      _sum += x * x;
      if (x < _lo) _lo = x;
      if (x > _hi) _hi = x;
      final magnitude = x < 0 ? -x : x;
      if (magnitude > _peak) _peak = magnitude;
      _position++;
      if (_position == _end) _close();
    }
  }

  void finish() {
    if (_finished) return;
    _finished = true;
    if (_position > _start) _close();
  }

  void _close() {
    final frames = _position - _start;
    _meanSquare.add(_sum / frames);
    _min.add(_lo);
    _max.add(_hi);
    _window++;
    _start = _position;
    _end = _boundary(_window + 1, sampleRate);
    _sum = 0;
    _lo = double.infinity;
    _hi = double.negativeInfinity;
  }

  MonoWindows snapshot() => MonoWindows(
    sampleRate: sampleRate,
    frameCount: _position,
    meanSquare: _meanSquare.toList(),
    minimums: _min.toList(),
    maximums: _max.toList(),
    peak: _peak,
  );
}

/// Finished window statistics (sendable to another isolate).
class MonoWindows {
  const MonoWindows({
    required this.sampleRate,
    required this.frameCount,
    required this.meanSquare,
    required this.minimums,
    required this.maximums,
    required this.peak,
  });

  final int sampleRate;
  final int frameCount;
  final Float32List meanSquare;
  final Float32List minimums;
  final Float32List maximums;
  final double peak;

  int get length => meanSquare.length;

  int startFrame(int window) =>
      window * sampleRate ~/ MonoWindowAccumulator.windowsPerSecond;

  int endFrame(int window) => window + 1 >= length
      ? frameCount
      : (window + 1) * sampleRate ~/ MonoWindowAccumulator.windowsPerSecond;

  int frames(int window) => endFrame(window) - startFrame(window);

  Duration timeOfFrame(int frame) =>
      Duration(microseconds: frame * 1000000 ~/ sampleRate);
}

/// Collects the decoder's full-fidelity level segments.
class LevelAccumulator {
  final GrowableFloat64 _meanSquare = GrowableFloat64();
  final GrowableInt32 _frames = GrowableInt32();
  double _samplePeak = 0;
  double _truePeak = 0;
  int _overs = 0;
  int? _sampleRate;
  int? _channels;
  bool _knownLayout = true;
  int? _oversampling;

  bool get isEmpty => _frames.length == 0;

  void add(AudioDecodeLevels levels) {
    _sampleRate = levels.sampleRate;
    _channels = levels.channels;
    _knownLayout = levels.knownLayout;
    _oversampling = levels.oversampling;
    for (var i = 0; i < levels.length; i++) {
      _meanSquare.add(levels.weightedMeanSquare[i]);
      _frames.add(levels.frames[i]);
      final sample = levels.samplePeak[i];
      final truePeak = levels.truePeak[i];
      if (sample > _samplePeak) _samplePeak = sample;
      if (truePeak > _truePeak) _truePeak = truePeak;
      _overs += levels.overs[i];
    }
  }

  LevelSegments? snapshot() {
    final rate = _sampleRate;
    if (rate == null) return null;
    return LevelSegments(
      sampleRate: rate,
      channels: _channels!,
      knownLayout: _knownLayout,
      oversampling: _oversampling!,
      weightedMeanSquare: _meanSquare.toList(),
      frames: _frames.toList(),
      samplePeak: _samplePeak,
      truePeak: _truePeak,
      overs: _overs,
    );
  }
}

/// Finished level segments (sendable to another isolate).
class LevelSegments {
  const LevelSegments({
    required this.sampleRate,
    required this.channels,
    required this.knownLayout,
    required this.oversampling,
    required this.weightedMeanSquare,
    required this.frames,
    required this.samplePeak,
    required this.truePeak,
    required this.overs,
  });

  final int sampleRate;
  final int channels;
  final bool knownLayout;
  final int oversampling;
  final Float64List weightedMeanSquare;
  final Int32List frames;
  final double samplePeak;
  final double truePeak;
  final int overs;

  int get length => frames.length;

  /// Frames a full segment k has: floor((k+1)*rate/10) - floor(k*rate/10).
  int fullFrames(int segment) =>
      (segment + 1) * sampleRate ~/ AudioDecodeLevels.segmentsPerSecond -
      segment * sampleRate ~/ AudioDecodeLevels.segmentsPerSecond;
}
