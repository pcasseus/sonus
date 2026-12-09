// Reads which characters a TrueType/OpenType font file can draw, from its
// `cmap` table. Shared by the coverage generator and the test that checks
// the generated table against the bundled files.
// The cmap reading itself lives in the app (lib/core/typography), where
// imported fonts are checked with the same bounds-checked reader.
export 'package:sonus_next/core/typography/sfnt_font_reader.dart'
    show codePointRanges, sfntCodePoints;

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
