import 'dart:math' as math;
import 'dart:typed_data';

import '../analysis_accumulators.dart';
import 'real_fft.dart';
import 'rhythm_parameters.dart';

// App Update 1.7 Fusion F6-1: the onset-strength envelope, computed while
// the analysis stream is decoded. Like the F0-2 accumulators it keeps only
// reduced data, never the PCM: per 20 ms frame two floats (flux, low-band
// flux) and eight band levels (one byte each), and per 100 ms a 12-byte
// chroma vector. That is about 55 KB per minute of audio. Results do not
// depend on how the audio was split into chunks.

/// Bark-scale band edges (Hz) used for the spectral flux.
const List<double> _barkEdges = [
  20, 100, 200, 300, 400, 510, 630, 770, 920, 1080, 1270, 1480, 1720, //
  2000, 2320, 2700, 3150, 3700, 4400, 5300, 6400, 7700, 9500, 12000,
];

/// Coarse band edges (Hz) for the timbre features (octaves from 100 Hz).
const List<double> _coarseEdges = [20, 100, 200, 400, 800, 1600, 3200, 6400];

/// The low band (kick drum and bass) for the downbeat cue.
const double _lowBandTopHz = 200;

/// Chroma uses bins in this range (harmonics carry the pitch classes; the
/// 20 ms window cannot resolve semitones lower down).
const double _chromaLowHz = 400;
const double _chromaHighHz = 5000;

class OnsetAccumulator {
  OnsetAccumulator(
    this.sampleRate, [
    this.parameters = const RhythmParameters(),
  ]) : fftSize = parameters.fftSizeFor(sampleRate),
       framesPerSecond = parameters.framesPerSecond {
    if (sampleRate <= 0) throw ArgumentError.value(sampleRate, 'sampleRate');
    _fft = RealFft(fftSize);
    _history = Float64List(fftSize);
    _frame = Float64List(fftSize);
    _power = Float64List(fftSize ~/ 2 + 1);
    _window = Float64List(fftSize);
    for (var i = 0; i < fftSize; i++) {
      _window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / fftSize);
    }
    // A full-scale sine reads about 0 dB in its band.
    _normalisation = math.pow(fftSize / 4, 2).toDouble();
    final bins = fftSize ~/ 2 + 1;
    _band = Int16List(bins);
    _coarse = Int16List(bins);
    _pitchClass = Int16List(bins);
    var bands = 0;
    for (var b = 0; b < bins; b++) {
      final hz = b * sampleRate / fftSize;
      _band[b] = _indexOf(_barkEdges, hz);
      _coarse[b] = _indexOf(_coarseEdges, hz);
      if (_band[b] >= 0) bands = math.max(bands, _band[b] + 1);
      _pitchClass[b] = hz >= _chromaLowHz && hz < _chromaHighHz && b > 0
          ? ((12 * math.log(hz / 261.6256) / math.ln2).round() % 12)
          : -1;
    }
    _bandCount = bands;
    _bandPower = Float64List(bands);
    _absoluteFloor = parameters.floorDb;
    _release = parameters.loudReleaseDbPerSecond / framesPerSecond;
    _loud = _absoluteFloor;
    _previousDb = Float64List(bands)..fillRange(0, bands, _absoluteFloor);
    var low = 0;
    while (low < bands && _barkEdges[low + 1] <= _lowBandTopHz) {
      low++;
    }
    _lowBands = low;
    _readyAt = _centre(0) + fftSize ~/ 2;
  }

  static int _indexOf(List<double> edges, double hz) {
    for (var i = 0; i + 1 < edges.length; i++) {
      if (hz >= edges[i] && hz < edges[i + 1]) return i;
    }
    return -1;
  }

  static const int coarseBands = 7;
  static const int chromaPerSecond = 10;

  final int sampleRate;
  final RhythmParameters parameters;
  final int fftSize;
  final int framesPerSecond;

  late final RealFft _fft;
  late final Float64List _history;
  late final Float64List _frame;
  late final Float64List _power;
  late final Float64List _window;
  late final double _normalisation;
  late final Int16List _band;
  late final Int16List _coarse;
  late final Int16List _pitchClass;
  late final int _bandCount;
  late final int _lowBands;
  late final Float64List _bandPower;
  late final Float64List _previousDb;
  late final double _absoluteFloor;
  late final double _release;
  late double _loud;
  final Float64List _coarsePower = Float64List(coarseBands);
  final Float64List _chroma = Float64List(12);
  int _chromaFrames = 0;

  final GrowableFloat32 _flux = GrowableFloat32();
  final GrowableFloat32 _lowFlux = GrowableFloat32();
  final _ByteList _levels = _ByteList();
  final _ByteList _chromaBytes = _ByteList();

  int _position = 0;
  int _next = 0;
  int _readyAt = 0;
  bool _finished = false;

  int get frameCount => _flux.length;

  int _centre(int frame) => frame * sampleRate ~/ framesPerSecond;

  void add(Float32List samples) {
    if (_finished) throw StateError('add after finish');
    final mask = fftSize - 1;
    for (var i = 0; i < samples.length; i++) {
      _history[_position & mask] = samples[i];
      _position++;
      if (_position == _readyAt) _compute();
    }
  }

  /// Computes the remaining frames (their windows run past the end, which
  /// counts as zeros).
  void finish() {
    if (_finished) return;
    _finished = true;
    while (_centre(_next) < _position) {
      _compute();
    }
    if (_chromaFrames > 0) _closeChroma();
  }

  void _compute() {
    final mask = fftSize - 1;
    final start = _centre(_next) - fftSize ~/ 2;
    for (var i = 0; i < fftSize; i++) {
      final s = start + i;
      final x = s < 0 || s >= _position ? 0.0 : _history[s & mask];
      _frame[i] = x * _window[i];
    }
    _fft.powerSpectrum(_frame, _power);
    _bandPower.fillRange(0, _bandCount, 0);
    _coarsePower.fillRange(0, coarseBands, 0);
    for (var b = 1; b < _power.length; b++) {
      final p = _power[b];
      final band = _band[b];
      if (band >= 0) _bandPower[band] += p;
      final coarse = _coarse[b];
      if (coarse >= 0) _coarsePower[coarse] += p;
      final pc = _pitchClass[b];
      if (pc >= 0) _chroma[pc] += p;
    }
    // The flux floor follows the recording's level: a peak hold of the
    // frame level with a slow release, minus the flux range. Quiet
    // recordings then behave like loud ones, and soft sounds far below the
    // music (a hat in an empty band) cannot rise as much as the beat.
    var total = 0.0;
    for (var k = 0; k < _bandCount; k++) {
      total += _bandPower[k];
    }
    final level = _db(total, _absoluteFloor);
    _loud = math.max(level, _loud - _release);
    final floor = math.max(_absoluteFloor, _loud - parameters.fluxRangeDb);
    var flux = 0.0;
    var low = 0.0;
    for (var k = 0; k < _bandCount; k++) {
      final db = _db(_bandPower[k], floor);
      final rise = db - _previousDb[k];
      if (rise > 0) {
        flux += rise;
        if (k < _lowBands) low += rise;
      }
      _previousDb[k] = db;
    }
    _flux.add(flux / _bandCount);
    _lowFlux.add(_lowBands == 0 ? 0 : low / _lowBands);
    for (var c = 0; c < coarseBands; c++) {
      _levels.add(encodeLevel(_db(_coarsePower[c], _absoluteFloor)));
    }
    if (++_chromaFrames == framesPerSecond ~/ chromaPerSecond) _closeChroma();
    _next++;
    _readyAt = _centre(_next) + fftSize ~/ 2;
  }

  void _closeChroma() {
    var top = 0.0;
    for (final v in _chroma) {
      if (v > top) top = v;
    }
    final audible =
        top > 0 && _db(top / _chromaFrames, _absoluteFloor) > _loud - 60;
    for (var c = 0; c < 12; c++) {
      _chromaBytes.add(audible ? (_chroma[c] / top * 255).round() : 0);
    }
    _chroma.fillRange(0, 12, 0);
    _chromaFrames = 0;
  }

  double _db(double power, double floor) {
    final p = power / _normalisation;
    if (p <= 0) return floor;
    final db = 10 * math.log(p) / math.ln10;
    return db < floor ? floor : db;
  }

  /// Band levels are kept in half-dB steps from -100 dB.
  static int encodeLevel(double db) => ((db + 100) * 2).round().clamp(0, 255);

  static double decodeLevel(int byte) => byte / 2 - 100;

  OnsetFeatures snapshot() => OnsetFeatures(
    framesPerSecond: framesPerSecond,
    sampleRate: sampleRate,
    flux: _flux.toList(),
    lowFlux: _lowFlux.toList(),
    levels: _levels.toList(),
    chroma: _chromaBytes.toList(),
  );
}

/// The finished onset data (plain, sendable to another isolate).
class OnsetFeatures {
  const OnsetFeatures({
    required this.framesPerSecond,
    required this.sampleRate,
    required this.flux,
    required this.lowFlux,
    required this.levels,
    required this.chroma,
  });

  final int framesPerSecond;
  final int sampleRate;

  /// Mean positive rise of the Bark band levels (dB) per frame. Frame k is
  /// centred on analysis frame floor(k * sampleRate / framesPerSecond).
  final Float32List flux;

  /// The same for the bands below 200 Hz.
  final Float32List lowFlux;

  /// [OnsetAccumulator.coarseBands] levels per frame (see encodeLevel).
  final Uint8List levels;

  /// 12 pitch-class bytes per 100 ms, scaled to the loudest class (255).
  final Uint8List chroma;

  int get length => flux.length;

  /// The centre time of frame [frame], in seconds (within one sample of
  /// the frame's centre).
  double timeOf(num frame) => frame / framesPerSecond;
}

class _ByteList {
  Uint8List _data = Uint8List(4096);
  int length = 0;

  void add(int value) {
    if (length == _data.length) {
      _data = Uint8List(_data.length * 2)..setRange(0, length, _data);
    }
    _data[length++] = value;
  }

  Uint8List toList() =>
      Uint8List.fromList(Uint8List.sublistView(_data, 0, length));
}
