import 'dart:typed_data';

import 'png_wordmark_reader.dart';
import 'sfnt_font_reader.dart';

/// The limits an imported font or wordmark must meet, at import and again
/// whenever a backup brings one back.
abstract final class TypographyFileRules {
  /// A font file's largest size.
  static const int maxFontBytes = 10 * 1024 * 1024;

  /// A wordmark PNG's largest size.
  static const int maxWordmarkBytes = 5 * 1024 * 1024;

  /// A wordmark's longest side, in pixels.
  static const int maxWordmarkSide = 4096;

  /// A wordmark's smallest height, in pixels (sharp at hero size).
  static const int minWordmarkHeight = 64;

  /// The extension a file of [bytes] is stored with: `ttf`, `otf` or
  /// `png`; null for anything else (SVG, web fonts and collections are not
  /// accepted).
  static String? extensionOf(Uint8List bytes) {
    if (hasPngSignature(bytes)) return 'png';
    if (bytes.length < 4) return null;
    final tag = String.fromCharCodes(bytes, 0, 4);
    if (tag == 'OTTO') return 'otf';
    if (tag == 'true' ||
        (bytes[0] == 0 && bytes[1] == 1 && bytes[2] == 0 && bytes[3] == 0)) {
      return 'ttf';
    }
    return null;
  }

  /// Whether [bytes] is still a usable file of [extension] (the structural
  /// checks; decoding a wordmark's pixels needs the image codec and is done
  /// at import). Used when a backup brings a file back.
  static bool isUsable(Uint8List bytes, String extension) {
    try {
      switch (extension) {
        case 'ttf' || 'otf':
          if (bytes.length > maxFontBytes || extensionOf(bytes) != extension) {
            return false;
          }
          readSfntFont(bytes);
          return true;
        case 'png':
          if (bytes.length > maxWordmarkBytes) return false;
          final header = readPngHeader(bytes);
          return wordmarkSizeProblem(header.width, header.height) == null;
        default:
          return false;
      }
    } on SfntFormatException {
      return false;
    } on PngFormatException {
      return false;
    }
  }

  /// Why a wordmark of [width] x [height] pixels is refused, or null.
  static WordmarkSizeProblem? wordmarkSizeProblem(int width, int height) {
    if (width > maxWordmarkSide || height > maxWordmarkSide) {
      return WordmarkSizeProblem.tooLarge;
    }
    if (height < minWordmarkHeight) return WordmarkSizeProblem.tooSmall;
    return null;
  }
}

enum WordmarkSizeProblem { tooLarge, tooSmall }
