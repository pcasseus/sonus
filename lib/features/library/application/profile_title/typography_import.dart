import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' as crypto;

import '../../../../core/typography/png_wordmark_reader.dart';
import '../../../../core/typography/sfnt_font_reader.dart';
import '../../../../core/typography/typography_file_rules.dart';
import 'typography_asset_library.dart';

/// A file the listener picked: its name (for the extension hint only) and
/// its size, with its bytes read only once the size is known to be within
/// the caps.
class PickedTypographyFile {
  const PickedTypographyFile({
    required this.name,
    required this.byteSize,
    required this.readBytes,
  });

  final String name;
  final int byteSize;
  final Future<Uint8List> Function() readBytes;
}

/// Picks one font or wordmark file from the device. Null when cancelled.
abstract interface class TypographyFilePicker {
  Future<PickedTypographyFile?> pickFont();
  Future<PickedTypographyFile?> pickWordmark();
}

/// Why an imported file is refused, before anything is stored.
enum TypographyImportProblem {
  notAFont,
  fontTooLarge,
  fontDamaged,
  fontNoCharacterMap,
  fontNoName,
  fontDoesNotLoad,
  notAPng,
  pngTooLarge,
  pngDamaged,
  pngNotTransparent,
  pngEmpty,
  pngTooWide,
  pngTooShort,
}

class TypographyImportException implements Exception {
  const TypographyImportException(this.problem);

  final TypographyImportProblem problem;

  @override
  String toString() => 'TypographyImportException(${problem.name})';
}

/// A font that passed every check: ready for the permission step.
class CheckedFont {
  const CheckedFont({
    required this.bytes,
    required this.extension,
    required this.info,
  });

  final Uint8List bytes;

  /// `ttf` or `otf`, from the file's own magic bytes (never its name).
  final String extension;
  final SfntFontInfo info;
}

/// A wordmark that passed every check: ready for the permission step.
class CheckedWordmark {
  const CheckedWordmark({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;
}

/// The pixels of a PNG as RGBA bytes, with its size.
typedef PngPixelDecoder =
    Future<({int width, int height, Uint8List rgba})> Function(Uint8List bytes);

/// Decodes with the engine's image codec.
Future<({int width, int height, Uint8List rgba})> decodePngWithCodec(
  Uint8List bytes,
) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) {
        throw const TypographyImportException(
          TypographyImportProblem.pngDamaged,
        );
      }
      return (
        width: image.width,
        height: image.height,
        rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

/// Checks an imported font or wordmark before the listener is asked to
/// confirm it. Nothing is stored until it passes and is confirmed.
///
/// A font: at most 10 MB; TTF or OTF magic bytes (a PNG or anything else
/// named .ttf is refused); its tables, outlines, character map and names
/// parse; and it really loads with Flutter's FontLoader.
///
/// A wordmark: at most 5 MB; PNG magic bytes and sound chunks; an alpha
/// channel or tRNS; at most 4096 px a side and at least 64 px high; it
/// decodes; and it has real transparency (at least [minTransparentShare]
/// of its pixels are see-through) and real lettering (at least
/// [minVisibleShare] are visible).
class TypographyImportChecker {
  const TypographyImportChecker({this.decode = decodePngWithCodec});

  final PngPixelDecoder decode;

  static const double minTransparentShare = 0.05;
  static const double minVisibleShare = 0.005;

  /// [file] as a font, or throws [TypographyImportException]. A font that
  /// passes is registered with [library] (proving it loads).
  Future<CheckedFont> checkFont(
    PickedTypographyFile file,
    TypographyAssetLibrary library,
  ) async {
    if (file.byteSize > TypographyFileRules.maxFontBytes) {
      throw const TypographyImportException(
        TypographyImportProblem.fontTooLarge,
      );
    }
    final bytes = await file.readBytes();
    if (bytes.length > TypographyFileRules.maxFontBytes) {
      throw const TypographyImportException(
        TypographyImportProblem.fontTooLarge,
      );
    }
    final extension = TypographyFileRules.extensionOf(bytes);
    if (extension != 'ttf' && extension != 'otf') {
      throw const TypographyImportException(TypographyImportProblem.notAFont);
    }
    final SfntFontInfo info;
    try {
      info = readSfntFont(bytes);
    } on SfntFormatException catch (error) {
      throw TypographyImportException(switch (error.problem) {
        SfntProblem.notAFont => TypographyImportProblem.notAFont,
        SfntProblem.noCharacterMap =>
          TypographyImportProblem.fontNoCharacterMap,
        SfntProblem.noName => TypographyImportProblem.fontNoName,
        SfntProblem.damaged ||
        SfntProblem.noOutlines => TypographyImportProblem.fontDamaged,
      });
    }
    try {
      await library.registerForCheck(
        crypto.sha256.convert(bytes).toString(),
        bytes,
      );
    } on Object {
      throw const TypographyImportException(
        TypographyImportProblem.fontDoesNotLoad,
      );
    }
    return CheckedFont(bytes: bytes, extension: extension!, info: info);
  }

  /// [file] as a wordmark, or throws [TypographyImportException].
  Future<CheckedWordmark> checkWordmark(PickedTypographyFile file) async {
    if (file.byteSize > TypographyFileRules.maxWordmarkBytes) {
      throw const TypographyImportException(
        TypographyImportProblem.pngTooLarge,
      );
    }
    final bytes = await file.readBytes();
    if (bytes.length > TypographyFileRules.maxWordmarkBytes) {
      throw const TypographyImportException(
        TypographyImportProblem.pngTooLarge,
      );
    }
    final PngHeader header;
    try {
      header = readPngHeader(bytes);
    } on PngFormatException catch (error) {
      throw TypographyImportException(switch (error.problem) {
        PngProblem.notAPng => TypographyImportProblem.notAPng,
        PngProblem.damaged => TypographyImportProblem.pngDamaged,
        PngProblem.noTransparency => TypographyImportProblem.pngNotTransparent,
      });
    }
    switch (TypographyFileRules.wordmarkSizeProblem(
      header.width,
      header.height,
    )) {
      case WordmarkSizeProblem.tooLarge:
        throw const TypographyImportException(
          TypographyImportProblem.pngTooWide,
        );
      case WordmarkSizeProblem.tooSmall:
        throw const TypographyImportException(
          TypographyImportProblem.pngTooShort,
        );
      case null:
        break;
    }
    final ({int width, int height, Uint8List rgba}) pixels;
    try {
      pixels = await decode(bytes);
    } on TypographyImportException {
      rethrow;
    } on Object {
      throw const TypographyImportException(TypographyImportProblem.pngDamaged);
    }
    final count = pixels.width * pixels.height;
    if (pixels.width != header.width ||
        pixels.height != header.height ||
        pixels.rgba.length < count * 4) {
      throw const TypographyImportException(TypographyImportProblem.pngDamaged);
    }
    // Sampled evenly (at most about a million pixels).
    final step = math.max(1, count ~/ 1000000);
    var sampled = 0;
    var clear = 0;
    var visible = 0;
    for (var i = 0; i < count; i += step) {
      final alpha = pixels.rgba[i * 4 + 3];
      sampled++;
      if (alpha < 128) {
        clear++;
      } else {
        visible++;
      }
    }
    if (clear < sampled * minTransparentShare) {
      throw const TypographyImportException(
        TypographyImportProblem.pngNotTransparent,
      );
    }
    if (visible < sampled * minVisibleShare) {
      throw const TypographyImportException(TypographyImportProblem.pngEmpty);
    }
    return CheckedWordmark(
      bytes: bytes,
      width: header.width,
      height: header.height,
    );
  }
}
