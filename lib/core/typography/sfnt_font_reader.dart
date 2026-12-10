// A bounds-checked reader for the parts of a TrueType/OpenType file Sonus
// needs: that it is a single font with outlines, its family and full name
// (`name`), and which characters it draws (`cmap` formats 4 and 12). Every
// read is checked against the file's length, so a damaged or hostile file
// is refused with a reason and never crashes the reader.
import 'dart:convert';
import 'dart:typed_data';

/// Why a file is not a font Sonus can use.
enum SfntProblem {
  /// Not a TrueType/OpenType file (wrong magic bytes), or a web font,
  /// collection or other wrapper.
  notAFont,

  /// The file ends before a table it declares, or a table points outside
  /// the file.
  damaged,

  /// It has no character map (`cmap`), or the map holds no Unicode
  /// characters.
  noCharacterMap,

  /// Its family or full name cannot be read.
  noName,

  /// It has no glyph outlines (`glyf`/`loca` or `CFF `/`CFF2`).
  noOutlines,
}

class SfntFormatException implements Exception {
  const SfntFormatException(this.problem, [this.detail = '']);

  final SfntProblem problem;
  final String detail;

  @override
  String toString() => 'SfntFormatException(${problem.name}: $detail)';
}

/// What Sonus reads from a font file.
class SfntFontInfo {
  const SfntFontInfo({
    required this.isOpenTypeCff,
    required this.familyName,
    required this.fullName,
    required this.codePointRanges,
  });

  /// True for an OpenType font with CFF outlines (`OTTO`), false for
  /// TrueType outlines.
  final bool isOpenTypeCff;
  final String familyName;
  final String fullName;

  /// The characters drawn (by a real glyph, never glyph 0), as inclusive
  /// start, end pairs in ascending order.
  final List<int> codePointRanges;

  /// Whether every character of [text] is drawn.
  bool covers(String text) {
    for (final rune in text.runes) {
      if (!codePointRangesContain(codePointRanges, rune)) return false;
    }
    return true;
  }

  /// The characters of [text] that are not drawn, each once.
  List<String> missing(String text) {
    final seen = <int>{};
    return [
      for (final rune in text.runes)
        if (!codePointRangesContain(codePointRanges, rune) && seen.add(rune))
          String.fromCharCode(rune),
    ];
  }
}

/// Whether [codePoint] is in [ranges] (inclusive start, end pairs in
/// ascending order).
bool codePointRangesContain(List<int> ranges, int codePoint) {
  var low = 0;
  var high = ranges.length ~/ 2 - 1;
  while (low <= high) {
    final mid = (low + high) >> 1;
    if (codePoint < ranges[mid * 2]) {
      high = mid - 1;
    } else if (codePoint > ranges[mid * 2 + 1]) {
      low = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

/// Reads [bytes] as one TrueType/OpenType font, or throws
/// [SfntFormatException] saying why it cannot be used.
SfntFontInfo readSfntFont(Uint8List bytes) {
  final reader = _Reader(bytes);
  final tables = _tables(reader);
  final tag = reader.tag(0);
  final cff = tag == 'OTTO';
  final hasGlyf = tables.containsKey('glyf') && tables.containsKey('loca');
  final hasCff = tables.containsKey('CFF ') || tables.containsKey('CFF2');
  if (!tables.containsKey('head') || !(cff ? hasCff : hasGlyf)) {
    throw const SfntFormatException(SfntProblem.noOutlines);
  }
  final cmap = tables['cmap'];
  if (cmap == null) {
    throw const SfntFormatException(SfntProblem.noCharacterMap);
  }
  final ranges = _codePointRanges(reader, cmap);
  if (ranges.isEmpty) {
    throw const SfntFormatException(SfntProblem.noCharacterMap);
  }
  final name = tables['name'];
  if (name == null) throw const SfntFormatException(SfntProblem.noName);
  final names = _names(reader, name);
  final family = names[16] ?? names[1];
  final full = names[4];
  if (family == null || full == null) {
    throw const SfntFormatException(SfntProblem.noName);
  }
  return SfntFontInfo(
    isOpenTypeCff: cff,
    familyName: family,
    fullName: full,
    codePointRanges: ranges,
  );
}

/// The code points [bytes] maps to a real glyph, from every Unicode `cmap`
/// subtable in formats 4 and 12 (bounds-checked).
Set<int> sfntCodePoints(Uint8List bytes) {
  final reader = _Reader(bytes);
  final cmap = _tables(reader)['cmap'];
  if (cmap == null) {
    throw const SfntFormatException(SfntProblem.noCharacterMap);
  }
  final ranges = _codePointRanges(reader, cmap);
  return {
    for (var i = 0; i < ranges.length; i += 2)
      for (var c = ranges[i]; c <= ranges[i + 1]; c++) c,
  };
}

/// [points] as inclusive start, end pairs in ascending order.
List<int> codePointRanges(Iterable<int> points) {
  final sorted = points.toSet().toList()..sort();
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

typedef _Table = ({int offset, int length});

class _Reader {
  _Reader(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;

  int get length => bytes.length;

  void need(int offset, int count) {
    if (offset < 0 || count < 0 || offset + count > bytes.length) {
      throw const SfntFormatException(SfntProblem.damaged);
    }
  }

  int u16(int offset) {
    need(offset, 2);
    return data.getUint16(offset);
  }

  int u32(int offset) {
    need(offset, 4);
    return data.getUint32(offset);
  }

  String tag(int offset) {
    need(offset, 4);
    return String.fromCharCodes(bytes, offset, offset + 4);
  }
}

Map<String, _Table> _tables(_Reader reader) {
  if (reader.length < 12) {
    throw const SfntFormatException(SfntProblem.notAFont);
  }
  final version = reader.u32(0);
  final tag = reader.tag(0);
  if (version != 0x00010000 && tag != 'OTTO' && tag != 'true') {
    throw SfntFormatException(SfntProblem.notAFont, tag);
  }
  final count = reader.u16(4);
  if (count == 0 || count > 128) {
    throw const SfntFormatException(SfntProblem.damaged);
  }
  final tables = <String, _Table>{};
  for (var i = 0; i < count; i++) {
    final record = 12 + 16 * i;
    final name = reader.tag(record);
    final offset = reader.u32(record + 8);
    final length = reader.u32(record + 12);
    reader.need(offset, length);
    tables[name] = (offset: offset, length: length);
  }
  return tables;
}

List<int> _codePointRanges(_Reader reader, _Table cmap) {
  final base = cmap.offset;
  final end = cmap.offset + cmap.length;
  final subtables = reader.u16(base + 2);
  final points = <int>{};
  final groups = <int>[];
  for (var i = 0; i < subtables; i++) {
    final record = base + 4 + 8 * i;
    if (record + 8 > end) {
      throw const SfntFormatException(SfntProblem.damaged);
    }
    final platform = reader.u16(record);
    final encoding = reader.u16(record + 2);
    final unicode =
        platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
    if (!unicode) continue;
    final offset = base + reader.u32(record + 4);
    if (offset >= end) throw const SfntFormatException(SfntProblem.damaged);
    switch (reader.u16(offset)) {
      case 4:
        _format4(reader, offset, end, points);
      case 12:
        _format12(reader, offset, end, groups);
    }
  }
  final ranges = codePointRanges(points);
  if (groups.isEmpty) return ranges;
  // Merge the format 12 groups with the format 4 ranges.
  final all = <(int, int)>[
    for (var i = 0; i < ranges.length; i += 2) (ranges[i], ranges[i + 1]),
    for (var i = 0; i < groups.length; i += 2) (groups[i], groups[i + 1]),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <int>[];
  for (final (start, stop) in all) {
    if (merged.isNotEmpty && start <= merged.last + 1) {
      if (stop > merged.last) merged[merged.length - 1] = stop;
    } else {
      merged
        ..add(start)
        ..add(stop);
    }
  }
  return merged;
}

void _format4(_Reader reader, int offset, int end, Set<int> points) {
  final length = reader.u16(offset + 2);
  if (offset + length > end) {
    throw const SfntFormatException(SfntProblem.damaged);
  }
  final segments = reader.u16(offset + 6) ~/ 2;
  final ends = offset + 14;
  final starts = ends + 2 * segments + 2;
  final deltas = starts + 2 * segments;
  final rangeOffsets = deltas + 2 * segments;
  reader.need(ends, 8 * segments + 2);
  for (var s = 0; s < segments; s++) {
    final stop = reader.u16(ends + 2 * s);
    final start = reader.u16(starts + 2 * s);
    final delta = reader.u16(deltas + 2 * s);
    final rangeOffset = reader.u16(rangeOffsets + 2 * s);
    if (start == 0xFFFF || stop < start) continue;
    for (var c = start; c <= stop; c++) {
      int glyph;
      if (rangeOffset == 0) {
        glyph = (c + delta) & 0xFFFF;
      } else {
        final at = rangeOffsets + 2 * s + rangeOffset + 2 * (c - start);
        if (at + 2 > end) continue;
        glyph = reader.u16(at);
        if (glyph != 0) glyph = (glyph + delta) & 0xFFFF;
      }
      if (glyph != 0) points.add(c);
    }
  }
}

void _format12(_Reader reader, int offset, int end, List<int> groups) {
  final count = reader.u32(offset + 12);
  if (offset + 16 + 12 * count > end) {
    throw const SfntFormatException(SfntProblem.damaged);
  }
  for (var g = 0; g < count; g++) {
    var start = reader.u32(offset + 16 + 12 * g);
    final stop = reader.u32(offset + 20 + 12 * g);
    final glyph = reader.u32(offset + 24 + 12 * g);
    if (stop < start || stop > 0x10FFFF) continue;
    // Glyph 0 draws nothing.
    if (glyph == 0) start++;
    if (start > stop) continue;
    groups
      ..add(start)
      ..add(stop);
  }
}

/// The `name` table's strings by name id (Windows Unicode English first,
/// then any Unicode, then Macintosh Roman), cleaned of control characters.
Map<int, String> _names(_Reader reader, _Table table) {
  final base = table.offset;
  final count = reader.u16(base + 2);
  final storage = base + reader.u16(base + 4);
  final best = <int, (int, String)>{};
  for (var i = 0; i < count; i++) {
    final record = base + 6 + 12 * i;
    final platform = reader.u16(record);
    final encoding = reader.u16(record + 2);
    final language = reader.u16(record + 4);
    final nameId = reader.u16(record + 6);
    if (nameId != 1 && nameId != 4 && nameId != 16) continue;
    final length = reader.u16(record + 8);
    final offset = storage + reader.u16(record + 10);
    reader.need(offset, length);
    final raw = reader.bytes.sublist(offset, offset + length);
    final int rank;
    final String text;
    if (platform == 3 && (encoding == 1 || encoding == 10)) {
      rank = language == 0x409 ? 0 : 1;
      text = _utf16(raw);
    } else if (platform == 0) {
      rank = 2;
      text = _utf16(raw);
    } else if (platform == 1 && encoding == 0) {
      rank = 3;
      text = latin1.decode(raw.map((b) => b & 0x7F).toList());
    } else {
      continue;
    }
    final cleaned = text
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F]'), '')
        .trim();
    if (cleaned.isEmpty) continue;
    final current = best[nameId];
    if (current == null || rank < current.$1) {
      best[nameId] = (
        rank,
        cleaned.length > 128 ? cleaned.substring(0, 128) : cleaned,
      );
    }
  }
  return {for (final MapEntry(:key, :value) in best.entries) key: value.$2};
}

String _utf16(List<int> raw) {
  final units = <int>[
    for (var i = 0; i + 1 < raw.length; i += 2) (raw[i] << 8) | raw[i + 1],
  ];
  return String.fromCharCodes(units);
}
