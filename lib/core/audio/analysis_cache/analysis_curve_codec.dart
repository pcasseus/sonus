import 'dart:typed_data';

/// App Update 1.7 Audio Lab, F1-1: the binary format of the curves kept in
/// the analysis cache (`audio_analysis`). Deterministic: equal input gives
/// byte-for-byte equal output. Little-endian throughout.
///
/// **Level curve** (energy dBFS, momentary loudness LUFS), format 1:
/// ```
/// 0  'S' 'L'            magic
/// 2  u8   format        1
/// 3  u8   kind          1 = energy dBFS, 2 = momentary LUFS
/// 4  u16  pointsPerSecond
/// 6  u32  count
/// 10 i16  × count       hundredths of a dB; -32768 = no value
/// ```
/// Values are rounded to 0.01 dB and clamped to ±327.67.
///
/// **Waveform peaks**, format 1:
/// ```
/// 0  'S' 'W'            magic
/// 2  u8   format        1
/// 3  u8   reserved      0
/// 4  u32  bucketMicros  duration of one bucket
/// 8  u32  count
/// 12 (i16 min, i16 max) × count, sample value × 16384
/// ```
/// The scale holds −2.0 to +1.99994 with 6.1e-5 resolution. Decoded audio
/// can exceed ±1.0 (lossy overshoot); anything beyond the range is clamped.
///
/// **Rhythm events** (F6: beats, downbeats, phrase boundaries), format 1:
/// ```
/// 0  'S' 'E'            magic
/// 2  u8   format        1
/// 3  u8   kind          1 = beats, 2 = downbeats, 3 = phrase boundaries
/// 4  u16  confidence    overall, × 65535
/// 6  u8   beatsPerBar   downbeats only; 0 otherwise
/// 7  u8   reserved      0
/// 8  u32  count
/// 12 (u32 timeMs, u8 strength × 255, u8 tag) × count
/// ```
/// Times are milliseconds from the start of the decoded audio, rounded to
/// the nearest and never decreasing. The tag is the bars since the previous
/// phrase boundary (4, 8 or 16, else 0) and 0 for other kinds. About 2.9 KB
/// for 480 beats.
///
/// A decoder never guesses: wrong magic, an unknown format or kind, or a
/// length that disagrees with the count is a [FormatException]. A new
/// layout gets a new format number; readers keep reading older formats.
abstract final class AnalysisCurveCodec {
  static const int levelFormat = 1;
  static const int waveformFormat = 1;
  static const int eventFormat = 1;
  static const int noValue = -32768;
  static const double waveformScale = 16384;

  static const int _levelHeader = 10;
  static const int _waveformHeader = 12;
  static const int _eventHeader = 12;
  static const int _eventSize = 6;

  static Uint8List encodeLevels(
    LevelCurveKind kind,
    int pointsPerSecond,
    List<double> values,
  ) {
    _checkU16(pointsPerSecond, 'pointsPerSecond');
    final bytes = ByteData(_levelHeader + values.length * 2)
      ..setUint8(0, 0x53)
      ..setUint8(1, 0x4C)
      ..setUint8(2, levelFormat)
      ..setUint8(3, kind.code)
      ..setUint16(4, pointsPerSecond, Endian.little)
      ..setUint32(6, values.length, Endian.little);
    for (var i = 0; i < values.length; i++) {
      bytes.setInt16(_levelHeader + i * 2, _centiDb(values[i]), Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  static LevelCurve decodeLevels(Uint8List data) {
    final bytes = ByteData.sublistView(data);
    if (data.length < _levelHeader || data[0] != 0x53 || data[1] != 0x4C) {
      throw const FormatException('Not a level curve.');
    }
    if (data[2] != levelFormat) {
      throw FormatException('Unknown level curve format ${data[2]}.');
    }
    final kind = LevelCurveKind.fromCode(data[3]);
    final pointsPerSecond = bytes.getUint16(4, Endian.little);
    final count = bytes.getUint32(6, Endian.little);
    if (pointsPerSecond == 0 || data.length != _levelHeader + count * 2) {
      throw const FormatException('Level curve length or rate is wrong.');
    }
    final values = Float64List(count);
    for (var i = 0; i < count; i++) {
      final raw = bytes.getInt16(_levelHeader + i * 2, Endian.little);
      values[i] = raw == noValue ? double.negativeInfinity : raw / 100;
    }
    return LevelCurve(kind, pointsPerSecond, values);
  }

  static Uint8List encodeWaveform(
    int bucketMicros,
    List<double> minimums,
    List<double> maximums,
  ) {
    if (minimums.length != maximums.length) {
      throw ArgumentError('Waveform minimums and maximums differ in length.');
    }
    if (bucketMicros <= 0 || bucketMicros > 0xFFFFFFFF) {
      throw ArgumentError.value(bucketMicros, 'bucketMicros');
    }
    final count = minimums.length;
    final bytes = ByteData(_waveformHeader + count * 4)
      ..setUint8(0, 0x53)
      ..setUint8(1, 0x57)
      ..setUint8(2, waveformFormat)
      ..setUint8(3, 0)
      ..setUint32(4, bucketMicros, Endian.little)
      ..setUint32(8, count, Endian.little);
    for (var i = 0; i < count; i++) {
      final at = _waveformHeader + i * 4;
      bytes
        ..setInt16(at, _sample(minimums[i]), Endian.little)
        ..setInt16(at + 2, _sample(maximums[i]), Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  static WaveformCurve decodeWaveform(Uint8List data) {
    final bytes = ByteData.sublistView(data);
    if (data.length < _waveformHeader || data[0] != 0x53 || data[1] != 0x57) {
      throw const FormatException('Not a waveform.');
    }
    if (data[2] != waveformFormat || data[3] != 0) {
      throw FormatException('Unknown waveform format ${data[2]}.');
    }
    final bucketMicros = bytes.getUint32(4, Endian.little);
    final count = bytes.getUint32(8, Endian.little);
    if (bucketMicros == 0 || data.length != _waveformHeader + count * 4) {
      throw const FormatException('Waveform length or bucket is wrong.');
    }
    final mins = Float32List(count);
    final maxs = Float32List(count);
    for (var i = 0; i < count; i++) {
      final at = _waveformHeader + i * 4;
      mins[i] = bytes.getInt16(at, Endian.little) / waveformScale;
      maxs[i] = bytes.getInt16(at + 2, Endian.little) / waveformScale;
    }
    return WaveformCurve(bucketMicros, mins, maxs);
  }

  static Uint8List encodeEvents(RhythmEventList events) {
    final count = events.length;
    if (events.strengths.length != count || events.tags.length != count) {
      throw ArgumentError('Event lists differ in length.');
    }
    final bytes = ByteData(_eventHeader + count * _eventSize)
      ..setUint8(0, 0x53)
      ..setUint8(1, 0x45)
      ..setUint8(2, eventFormat)
      ..setUint8(3, events.kind.code)
      ..setUint16(4, _unit16(events.confidence), Endian.little)
      ..setUint8(6, events.beatsPerBar.clamp(0, 255))
      ..setUint8(7, 0)
      ..setUint32(8, count, Endian.little);
    var previous = 0;
    for (var i = 0; i < count; i++) {
      final ms = events.timesMs[i];
      if (ms < previous || ms > 0x7FFFFFFF) {
        throw ArgumentError.value(ms, 'timesMs', 'must not decrease');
      }
      previous = ms;
      final at = _eventHeader + i * _eventSize;
      bytes
        ..setUint32(at, ms, Endian.little)
        ..setUint8(at + 4, events.strengths[i])
        ..setUint8(at + 5, events.tags[i]);
    }
    return bytes.buffer.asUint8List();
  }

  static RhythmEventList decodeEvents(Uint8List data) {
    final bytes = ByteData.sublistView(data);
    if (data.length < _eventHeader || data[0] != 0x53 || data[1] != 0x45) {
      throw const FormatException('Not a rhythm event list.');
    }
    if (data[2] != eventFormat || data[7] != 0) {
      throw FormatException('Unknown rhythm event format ${data[2]}.');
    }
    final kind = RhythmEventKind.fromCode(data[3]);
    final count = bytes.getUint32(8, Endian.little);
    if (data.length != _eventHeader + count * _eventSize) {
      throw const FormatException('Rhythm event list length is wrong.');
    }
    final times = Int32List(count);
    final strengths = Uint8List(count);
    final tags = Uint8List(count);
    var previous = 0;
    for (var i = 0; i < count; i++) {
      final at = _eventHeader + i * _eventSize;
      final ms = bytes.getUint32(at, Endian.little);
      if (ms < previous || ms > 0x7FFFFFFF) {
        throw const FormatException('Rhythm event times decrease.');
      }
      previous = ms;
      times[i] = ms;
      strengths[i] = data[at + 4];
      tags[i] = data[at + 5];
    }
    return RhythmEventList(
      kind: kind,
      confidence: bytes.getUint16(4, Endian.little) / 65535,
      beatsPerBar: data[6],
      timesMs: times,
      strengths: strengths,
      tags: tags,
    );
  }

  static int _unit16(double value) =>
      value.isNaN ? 0 : (value.clamp(0, 1) * 65535).round();

  static int _centiDb(double value) {
    if (value.isNaN || value == double.negativeInfinity) return noValue;
    return (value * 100).round().clamp(-32767, 32767);
  }

  static int _sample(double value) {
    if (value.isNaN) return 0;
    return (value * waveformScale).round().clamp(-32768, 32767);
  }

  static void _checkU16(int value, String name) {
    if (value <= 0 || value > 0xFFFF) throw ArgumentError.value(value, name);
  }
}

enum LevelCurveKind {
  energyDbfs(1),
  momentaryLufs(2);

  const LevelCurveKind(this.code);

  final int code;

  static LevelCurveKind fromCode(int code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    throw FormatException('Unknown level curve kind $code.');
  }
}

/// A decoded level curve; [values] hold −infinity where there was none.
class LevelCurve {
  const LevelCurve(this.kind, this.pointsPerSecond, this.values);

  final LevelCurveKind kind;
  final int pointsPerSecond;
  final Float64List values;
}

/// Decoded waveform buckets.
class WaveformCurve {
  const WaveformCurve(this.bucketMicros, this.minimums, this.maximums);

  final int bucketMicros;
  final Float32List minimums;
  final Float32List maximums;
}

enum RhythmEventKind {
  beats(1),
  downbeats(2),
  phraseBoundaries(3);

  const RhythmEventKind(this.code);

  final int code;

  static RhythmEventKind fromCode(int code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    throw FormatException('Unknown rhythm event kind $code.');
  }
}

/// Decoded rhythm events (F6): times in milliseconds, per-event strength
/// (0..255 for 0..1) and tag (see the format).
class RhythmEventList {
  const RhythmEventList({
    required this.kind,
    required this.confidence,
    required this.timesMs,
    required this.strengths,
    required this.tags,
    this.beatsPerBar = 0,
  });

  final RhythmEventKind kind;

  /// Overall confidence, 0..1 (stored to 1/65535).
  final double confidence;
  final int beatsPerBar;
  final Int32List timesMs;
  final Uint8List strengths;
  final Uint8List tags;

  int get length => timesMs.length;
}
