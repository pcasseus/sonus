// A bounds-checked structural reader for PNG files: the signature, every
// chunk's length and CRC, the header (size, colour type) and whether the
// format can carry transparency. Decoding the pixels (to prove there is
// real transparency) is left to the caller, which has the image codec.
import 'dart:typed_data';

/// Why a file is not a PNG Sonus can use as a wordmark.
enum PngProblem {
  /// Not a PNG (wrong magic bytes).
  notAPng,

  /// A chunk is cut short, its CRC is wrong, or the header or image data
  /// is missing.
  damaged,

  /// The format cannot hold transparency: no alpha channel and no `tRNS`.
  noTransparency,
}

class PngFormatException implements Exception {
  const PngFormatException(this.problem);

  final PngProblem problem;

  @override
  String toString() => 'PngFormatException(${problem.name})';
}

/// The header facts of a structurally sound PNG.
class PngHeader {
  const PngHeader({
    required this.width,
    required this.height,
    required this.colorType,
    required this.hasTransparencyChunk,
  });

  final int width;
  final int height;

  /// 0 grey, 2 RGB, 3 palette, 4 grey and alpha, 6 RGBA.
  final int colorType;
  final bool hasTransparencyChunk;

  /// Whether the format can carry any transparency.
  bool get canBeTransparent =>
      colorType == 4 || colorType == 6 || hasTransparencyChunk;
}

const List<int> pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

/// Whether [bytes] starts with the PNG signature.
bool hasPngSignature(List<int> bytes) {
  if (bytes.length < pngSignature.length) return false;
  for (var i = 0; i < pngSignature.length; i++) {
    if (bytes[i] != pngSignature[i]) return false;
  }
  return true;
}

/// Reads [bytes] as a PNG and checks every chunk, or throws
/// [PngFormatException]. With [requireTransparency], a format that cannot
/// carry transparency is refused too.
PngHeader readPngHeader(Uint8List bytes, {bool requireTransparency = true}) {
  if (!hasPngSignature(bytes)) {
    throw const PngFormatException(PngProblem.notAPng);
  }
  final data = ByteData.sublistView(bytes);
  var offset = 8;
  int? width;
  int? height;
  int? colorType;
  var transparency = false;
  var imageData = false;
  var ended = false;
  var first = true;
  while (offset + 12 <= bytes.length) {
    final length = data.getUint32(offset);
    final typeStart = offset + 4;
    final dataStart = offset + 8;
    if (length > 0x7FFFFFFF || dataStart + length + 4 > bytes.length) {
      throw const PngFormatException(PngProblem.damaged);
    }
    final type = String.fromCharCodes(bytes, typeStart, typeStart + 4);
    final crc = data.getUint32(dataStart + length);
    if (_crc32(bytes, typeStart, 4 + length) != crc) {
      throw const PngFormatException(PngProblem.damaged);
    }
    if (first) {
      if (type != 'IHDR' || length != 13) {
        throw const PngFormatException(PngProblem.damaged);
      }
      width = data.getUint32(dataStart);
      height = data.getUint32(dataStart + 4);
      colorType = bytes[dataStart + 9];
      first = false;
    } else if (type == 'tRNS') {
      transparency = true;
    } else if (type == 'IDAT') {
      imageData = true;
    } else if (type == 'IEND') {
      ended = true;
      break;
    }
    offset = dataStart + length + 4;
  }
  if (!ended ||
      !imageData ||
      width == null ||
      height == null ||
      width == 0 ||
      height == 0 ||
      !const {0, 2, 3, 4, 6}.contains(colorType)) {
    throw const PngFormatException(PngProblem.damaged);
  }
  final header = PngHeader(
    width: width,
    height: height,
    colorType: colorType!,
    hasTransparencyChunk: transparency,
  );
  if (requireTransparency && !header.canBeTransparent) {
    throw const PngFormatException(PngProblem.noTransparency);
  }
  return header;
}

final List<int> _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(Uint8List bytes, int start, int length) {
  var c = 0xFFFFFFFF;
  for (var i = start; i < start + length; i++) {
    c = _crcTable[(c ^ bytes[i]) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}
