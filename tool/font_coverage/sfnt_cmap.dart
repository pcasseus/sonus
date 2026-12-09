// Reads which characters a TrueType/OpenType font file can draw, from its
// `cmap` table. Shared by the coverage generator and the test that checks
// the generated table against the bundled files.
import 'dart:typed_data';

/// The code points [bytes] maps to a real glyph (not glyph 0), from every
/// Unicode `cmap` subtable in formats 4 and 12.
Set<int> sfntCodePoints(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final tables = data.getUint16(4);
  int? cmap;
  for (var i = 0; i < tables; i++) {
    final record = 12 + 16 * i;
    final tag = String.fromCharCodes(bytes.sublist(record, record + 4));
    if (tag == 'cmap') cmap = data.getUint32(record + 8);
  }
  if (cmap == null) {
    throw const FormatException('The font has no cmap table.');
  }
  final base = cmap;
  final subtables = data.getUint16(base + 2);
  final points = <int>{};
  for (var i = 0; i < subtables; i++) {
    final platform = data.getUint16(base + 4 + 8 * i);
    final encoding = data.getUint16(base + 4 + 8 * i + 2);
    final unicode =
        platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
    if (!unicode) continue;
    final offset = base + data.getUint32(base + 4 + 8 * i + 4);
    switch (data.getUint16(offset)) {
      case 4:
        _format4(data, offset, points);
      case 12:
        _format12(data, offset, points);
    }
  }
  return points;
}

void _format4(ByteData data, int offset, Set<int> points) {
  final segments = data.getUint16(offset + 6) ~/ 2;
  final ends = offset + 14;
  final starts = ends + 2 * segments + 2;
  final deltas = starts + 2 * segments;
  final rangeOffsets = deltas + 2 * segments;
  for (var s = 0; s < segments; s++) {
    final end = data.getUint16(ends + 2 * s);
    final start = data.getUint16(starts + 2 * s);
    final delta = data.getUint16(deltas + 2 * s);
    final rangeOffset = data.getUint16(rangeOffsets + 2 * s);
    if (start == 0xFFFF) continue;
    for (var c = start; c <= end; c++) {
      int glyph;
      if (rangeOffset == 0) {
        glyph = (c + delta) & 0xFFFF;
      } else {
        final at = rangeOffsets + 2 * s + rangeOffset + 2 * (c - start);
        glyph = data.getUint16(at);
        if (glyph != 0) glyph = (glyph + delta) & 0xFFFF;
      }
      if (glyph != 0) points.add(c);
    }
  }
}

void _format12(ByteData data, int offset, Set<int> points) {
  final groups = data.getUint32(offset + 12);
  for (var g = 0; g < groups; g++) {
    final start = data.getUint32(offset + 16 + 12 * g);
    final end = data.getUint32(offset + 20 + 12 * g);
    final glyph = data.getUint32(offset + 24 + 12 * g);
    for (var c = start; c <= end; c++) {
      if (glyph + (c - start) != 0) points.add(c);
    }
  }
}

/// [points] as inclusive start, end pairs in ascending order.
List<int> codePointRanges(Set<int> points) {
  final sorted = points.toList()..sort();
  final ranges = <int>[];
  for (final point in sorted) {
    if (ranges.isNotEmpty && ranges.last == point - 1) {
      ranges[ranges.length - 1] = point;
    } else {
      ranges
        ..add(point)
        ..add(point);
    }
  }
  return ranges;
}

/// The font files of each family in pubspec.yaml's `fonts:` list, in
/// order. Read with a line scan: the section is plain and generated.
Map<String, List<String>> pubspecFontFiles(String pubspec) {
  final files = <String, List<String>>{};
  String? family;
  final familyLine = RegExp(r'^\s*-\s*family:\s*(.+?)\s*$');
  final assetLine = RegExp(r'^\s*-\s*asset:\s*(assets/fonts/\S+\.(?:ttf|otf))');
  for (final line in pubspec.split('\n')) {
    final familyMatch = familyLine.firstMatch(line);
    if (familyMatch != null) {
      family = familyMatch.group(1);
      files[family!] = [];
      continue;
    }
    final assetMatch = assetLine.firstMatch(line);
    if (assetMatch != null && family != null) {
      files[family]!.add(assetMatch.group(1)!);
    }
  }
  return files;
}
