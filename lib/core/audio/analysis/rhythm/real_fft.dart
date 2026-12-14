import 'dart:math' as math;
import 'dart:typed_data';

/// App Update 1.7 Fusion F6-1: a small real-input FFT for the onset
/// envelope. Pure Dart (no dependency): one N/2-point complex radix-2 FFT
/// plus the standard split step, so a 512-point frame costs about half of
/// a complex 512-point transform.
class RealFft {
  RealFft(this.size)
    : _half = size ~/ 2,
      _re = Float64List(size ~/ 2),
      _im = Float64List(size ~/ 2),
      _cos = Float64List(size ~/ 2),
      _sin = Float64List(size ~/ 2),
      _bitReverse = Int32List(size ~/ 2) {
    if (size < 4 || size & (size - 1) != 0) {
      throw ArgumentError.value(size, 'size', 'must be a power of two >= 4');
    }
    for (var k = 0; k < _half; k++) {
      _cos[k] = math.cos(2 * math.pi * k / size);
      _sin[k] = math.sin(2 * math.pi * k / size);
    }
    var bits = 0;
    while (1 << bits < _half) {
      bits++;
    }
    for (var i = 0; i < _half; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        if (i & (1 << b) != 0) r |= 1 << (bits - 1 - b);
      }
      _bitReverse[i] = r;
    }
  }

  final int size;
  final int _half;
  final Float64List _re;
  final Float64List _im;

  /// cos and sin of 2*pi*k/size, k < size/2.
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _bitReverse;

  /// Writes |X[k]|^2 for k = 0 .. size/2 into [power] (size/2 + 1 values).
  void powerSpectrum(Float64List input, Float64List power) {
    if (input.length != size || power.length != _half + 1) {
      throw ArgumentError('Wrong buffer length.');
    }
    final m = _half;
    // Pack even samples into the real part, odd into the imaginary part,
    // in bit-reversed order.
    for (var n = 0; n < m; n++) {
      final r = _bitReverse[n];
      _re[r] = input[2 * n];
      _im[r] = input[2 * n + 1];
    }
    // Iterative radix-2 over M = size/2 points. The twiddle for a stage
    // of length len is exp(-2*pi*i*j/len) = table index j * (size / len).
    for (var len = 2; len <= m; len <<= 1) {
      final halfLen = len >> 1;
      final step = size ~/ len;
      for (var start = 0; start < m; start += len) {
        for (var j = 0; j < halfLen; j++) {
          final wr = _cos[j * step];
          final wi = -_sin[j * step];
          final a = start + j;
          final b = a + halfLen;
          final xr = _re[b] * wr - _im[b] * wi;
          final xi = _re[b] * wi + _im[b] * wr;
          _re[b] = _re[a] - xr;
          _im[b] = _im[a] - xi;
          _re[a] += xr;
          _im[a] += xi;
        }
      }
    }
    // Split: X[k] = Ze[k] + W^k Zo[k], with
    // Ze = (Z[k] + conj Z[M-k]) / 2 and Zo = (Z[k] - conj Z[M-k]) / 2i.
    power[0] = (_re[0] + _im[0]) * (_re[0] + _im[0]);
    power[m] = (_re[0] - _im[0]) * (_re[0] - _im[0]);
    for (var k = 1; k < m; k++) {
      final a = _re[k];
      final b = _im[k];
      final c = _re[m - k];
      final d = _im[m - k];
      final eR = (a + c) / 2;
      final eI = (b - d) / 2;
      final oR = (b + d) / 2;
      final oI = -(a - c) / 2;
      final cs = _cos[k];
      final sn = _sin[k];
      final xr = eR + cs * oR + sn * oI;
      final xi = eI + cs * oI - sn * oR;
      power[k] = xr * xr + xi * xi;
    }
  }
}
