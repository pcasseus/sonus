// Profile Title Typography test files: OFL fonts copied from the bundled
// set, and PNG wordmarks generated here (never a real artist's logo).
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

/// An OFL font from the bundled set (`assets/fonts/<folder>/<file>`).
Future<Uint8List> bundledFontBytes([
  String folder = 'anton',
  String file = 'Anton-Regular.ttf',
]) => File(path.join('assets', 'fonts', folder, file)).readAsBytes();

/// A PNG of [width] x [height]: with [transparent], an RGBA image whose
/// border is fully transparent around an opaque block (a stand-in for
/// lettering); otherwise an opaque RGB image. [rgba] fills the pixels
/// instead (one 0xRRGGBBAA value per pixel, row by row).
Uint8List testPng({
  int width = 320,
  int height = 96,
  bool transparent = true,
  List<int>? rgba,
}) {
  final channels = transparent ? 4 : 3;
  final raw = BytesBuilder();
  for (var y = 0; y < height; y++) {
    raw.addByte(0); // filter: none
    for (var x = 0; x < width; x++) {
      final inside =
          x > width * 0.1 &&
          x < width * 0.9 &&
          y > height * 0.2 &&
          y < height * 0.8;
      final pixel = rgba != null
          ? rgba[y * width + x]
          : inside
          ? 0xF2F2F2FF
          : 0x00000000;
      raw
        ..addByte((pixel >> 24) & 0xFF)
        ..addByte((pixel >> 16) & 0xFF)
        ..addByte((pixel >> 8) & 0xFF);
      if (channels == 4) raw.addByte(pixel & 0xFF);
    }
  }
  final header = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, transparent ? 6 : 2);
  return Uint8List.fromList([
    137, 80, 78, 71, 13, 10, 26, 10, //
    ..._chunk('IHDR', header.buffer.asUint8List()),
    ..._chunk('IDAT', ZLibCodec().encode(raw.takeBytes())),
    ..._chunk('IEND', const []),
  ]);
}

List<int> _chunk(String type, List<int> data) {
  final length = ByteData(4)..setUint32(0, data.length);
  final body = [...type.codeUnits, ...data];
  final crc = ByteData(4)..setUint32(0, _crc32(body));
  return [...length.buffer.asUint8List(), ...body, ...crc.buffer.asUint8List()];
}

int _crc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c ^= b;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
  }
  return c ^ 0xFFFFFFFF;
}

/// [font] with the table directory entry [from] renamed to [to] (so the
/// table is missing, or stands in for another), and with [magic] as its
/// first four bytes when given.
Uint8List renamedSfntTable(
  Uint8List font, {
  required String from,
  required String to,
  String? magic,
}) {
  final copy = Uint8List.fromList(font);
  final data = ByteData.sublistView(copy);
  final count = data.getUint16(4);
  for (var i = 0; i < count; i++) {
    final record = 12 + 16 * i;
    if (String.fromCharCodes(copy, record, record + 4) == from) {
      copy.setRange(record, record + 4, to.codeUnits);
    }
  }
  if (magic != null) copy.setRange(0, 4, magic.codeUnits);
  return copy;
}

/// A synthetic OpenType (CFF) font: the bundled Anton's tables under the
/// `OTTO` magic, with its outlines listed as `CFF ` (the bundled set has no
/// OTF; the structure is what the import check reads).
Future<Uint8List> syntheticOtfBytes() async => renamedSfntTable(
  await bundledFontBytes(),
  from: 'glyf',
  to: 'CFF ',
  magic: 'OTTO',
);
