import 'package:flutter/foundation.dart';

/// The cached harmony evidence of a recording (Sonus 1.7 Fusion key
/// analysis): its opening and closing pitch-class profiles, each with its
/// confidence. A side is null when it was not measured confidently enough
/// to keep at all (too little audible audio).
@immutable
class CachedHarmony {
  const CachedHarmony({
    this.intro,
    this.outro,
    this.introConfidence = 0,
    this.outroConfidence = 0,
  });

  /// 12 values (C … B), each 0..1 of the profile's largest.
  final List<double>? intro;
  final List<double>? outro;
  final double introConfidence;
  final double outroConfidence;

  bool get isEmpty => intro == null && outro == null;

  @override
  bool operator ==(Object other) =>
      other is CachedHarmony &&
      listEquals(other.intro, intro) &&
      listEquals(other.outro, outro) &&
      other.introConfidence == introConfidence &&
      other.outroConfidence == outroConfidence;

  @override
  int get hashCode => Object.hash(
    intro == null ? null : Object.hashAll(intro!),
    outro == null ? null : Object.hashAll(outro!),
    introConfidence,
    outroConfidence,
  );
}

/// The `harmony_profile` blob (28 bytes):
/// - byte 0: format version (1);
/// - byte 1: flags, bit 0 intro present, bit 1 outro present;
/// - bytes 2, 3: intro and outro confidence, 0..255 for 0..1;
/// - bytes 4–15: intro profile, 16–27: outro profile, each value 0..255 of
///   the profile's largest (0 when the side is absent).
///
/// A profile is quantised to 1/255 of its peak: far finer than the key
/// estimate needs (which only compares shapes).
abstract final class HarmonyProfileCodec {
  static const int version = 1;
  static const int length = 28;

  static Uint8List encode(CachedHarmony harmony) {
    final out = Uint8List(length);
    out[0] = version;
    out[1] = (harmony.intro == null ? 0 : 1) | (harmony.outro == null ? 0 : 2);
    out[2] = _unitByte(harmony.introConfidence);
    out[3] = _unitByte(harmony.outroConfidence);
    _write(out, 4, harmony.intro);
    _write(out, 16, harmony.outro);
    return out;
  }

  static CachedHarmony decode(Uint8List bytes) {
    if (bytes.length != length || bytes[0] != version) {
      throw const FormatException('Unknown harmony profile format.');
    }
    final flags = bytes[1];
    if (flags & ~3 != 0) {
      throw const FormatException('Unknown harmony profile flags.');
    }
    return CachedHarmony(
      intro: flags & 1 == 0 ? null : _read(bytes, 4),
      outro: flags & 2 == 0 ? null : _read(bytes, 16),
      introConfidence: bytes[2] / 255,
      outroConfidence: bytes[3] / 255,
    );
  }

  static int _unitByte(double x) =>
      x.isFinite ? (x.clamp(0, 1) * 255).round() : 0;

  static void _write(Uint8List out, int at, List<double>? profile) {
    if (profile == null) return;
    if (profile.length != 12) {
      throw ArgumentError.value(profile.length, 'profile', 'needs 12 values');
    }
    var peak = 0.0;
    for (final v in profile) {
      if (v.isFinite && v > peak) peak = v;
    }
    for (var i = 0; i < 12; i++) {
      final v = profile[i];
      out[at + i] = peak <= 0 || !v.isFinite || v <= 0
          ? 0
          : (v / peak * 255).round().clamp(0, 255);
    }
  }

  static List<double> _read(Uint8List bytes, int at) =>
      List.unmodifiable([for (var i = 0; i < 12; i++) bytes[at + i] / 255]);
}
