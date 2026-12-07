// App Update 1.5 Expression, Checkpoint B1: the brand-core PROPOSAL.
//
// Lab data only. Nothing here is used by the app, and nothing here is
// approved: palettes, shades, theme families and font roles are review
// candidates. Working names are placeholders, not proposed product names.
import 'package:flutter/painting.dart';

/// The Waveform S mark's colours as the app draws them today
/// (`SonusBrandMark` brand style, from the Concrete & Spray palette).
abstract final class LogoReference {
  static const Color blue = Color(0xFF398BFF);
  static const Color pink = Color(0xFFFF4F91);
  static const Color charcoal = Color(0xFF17191D);
  static const Color text = Color(0xFFEDE9DF);
}

/// WCAG 2.x contrast ratio. Translucent colours are composited over [base]
/// (or over [b] when [base] is null) first.
double contrast(Color a, Color b, {Color? base}) {
  final under = base ?? b;
  final ca = a.a < 1 ? Color.alphaBlend(a, under) : a;
  final cb = b.a < 1 ? Color.alphaBlend(b, base ?? const Color(0xFF000000)) : b;
  final la = ca.computeLuminance(), lb = cb.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

String hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// One complete set of surface, text and accent tokens: what a palette
/// direction or a theme-family variation would hand the theme factory.
class BrandTokens {
  const BrandTokens({
    required this.name,
    required this.summary,
    required this.background,
    required this.surface,
    required this.raised,
    required this.text,
    required this.secondaryText,
    required this.divider,
    required this.primary,
    required this.secondary,
    required this.onPrimary,
    required this.up,
    required this.down,
    this.glow = 0.28,
    this.glass = 0.8,
    this.cardRadius = 16,
    this.controlRadius = 14,
    this.navRadius = 26,
    this.atmosphere,
    this.rules = false,
  });

  final String name;
  final String summary;
  final Color background;
  final Color surface;
  final Color raised;
  final Color text;
  final Color secondaryText;
  final Color divider;

  /// Brand blue role (selection, progress, primary actions).
  final Color primary;

  /// Brand pink role (highlights, new, editorial accents), used sparingly.
  final Color secondary;
  final Color onPrimary;
  final Color up;
  final Color down;

  /// Strength of accent glow, 0 (none) to 1.
  final double glow;

  /// Opacity of floating glass surfaces (navigation, mini-player).
  final double glass;
  final double cardRadius;
  final double controlRadius;
  final double navRadius;

  /// Optional top-of-page atmosphere colour (atmospheric families).
  final Color? atmosphere;

  /// Fine editorial rules between sections (editorial families).
  final bool rules;

  Color get navSurface => raised.withValues(alpha: glass);

  /// The token pairs every theme must pass, with their minimum ratio:
  /// 4.5 for text, 3.0 for large text, icons and control boundaries.
  List<ContrastCheck> get checks => [
    ContrastCheck('Text on background', text, background, 4.5),
    ContrastCheck('Text on surface', text, surface, 4.5),
    ContrastCheck('Text on raised', text, raised, 4.5),
    ContrastCheck('Secondary text on background', secondaryText, background, 4.5),
    ContrastCheck('Secondary text on surface', secondaryText, surface, 4.5),
    ContrastCheck('Blue role on background (icons, large text)', primary, background, 3.0),
    ContrastCheck('Blue role on raised', primary, raised, 3.0),
    ContrastCheck('Pink role on background (icons, large text)', secondary, background, 3.0),
    ContrastCheck('Label on blue button', onPrimary, primary, 4.5),
    ContrastCheck('Up movement on background', up, background, 3.0),
    ContrastCheck('Down movement on background', down, background, 3.0),
    ContrastCheck('Text on floating glass', text, navSurface, 4.5, over: background),
  ];
}

class ContrastCheck {
  const ContrastCheck(this.label, this.fg, this.bg, this.minimum, {this.over});
  final String label;
  final Color fg;
  final Color bg;
  final double minimum;
  final Color? over;

  double get ratio {
    final under = bg.a < 1 ? Color.alphaBlend(bg, over ?? const Color(0xFF000000)) : bg;
    return contrast(fg, under);
  }

  bool get passes => ratio >= minimum;
}

/// Three brand palette directions, all from the Waveform S colours.
abstract final class PaletteDirections {
  /// Closest to the mark: its blue and pink nearly as drawn, on charcoal.
  static const a = BrandTokens(
    name: 'Direction A · Signal',
    summary: 'Closest to the Waveform S. Electric blue leads, rose pink '
        'answers, neutral charcoal. The most recognisable continuation.',
    background: Color(0xFF111318),
    surface: Color(0xFF1A1D24),
    raised: Color(0xFF242833),
    text: Color(0xFFF2EFE8),
    secondaryText: Color(0xFFA9AFBC),
    divider: Color(0xFF2C313C),
    primary: Color(0xFF4D8DFF),
    secondary: Color(0xFFFF5C98),
    onPrimary: Color(0xFF07101F),
    up: Color(0xFF4ADE80),
    down: Color(0xFFFF6B6B),
  );

  /// Editorial: deeper ink, warm paper text, a periwinkle-leaning blue and
  /// a quieter rose kept for editorial moments.
  static const b = BrandTokens(
    name: 'Direction B · Ink & Rose',
    summary: 'Magazine ink. Near-black, warm paper text, a softer '
        'periwinkle blue and a muted rose used only for editorial moments. '
        'The most sophisticated, least loud.',
    background: Color(0xFF0C0C0F),
    surface: Color(0xFF16161B),
    raised: Color(0xFF202027),
    text: Color(0xFFF4EFE6),
    secondaryText: Color(0xFFB3ADA3),
    divider: Color(0xFF2A2A31),
    primary: Color(0xFF7B9BFF),
    secondary: Color(0xFFE86A93),
    onPrimary: Color(0xFF0A0E1E),
    up: Color(0xFF5BD18B),
    down: Color(0xFFF07A7A),
    glow: 0.12,
    glass: 0.72,
    cardRadius: 10,
    controlRadius: 10,
    navRadius: 22,
    rules: true,
  );

  /// Electric: blue-black, a saturated blue that glows, hot rose.
  static const c = BrandTokens(
    name: 'Direction C · Afterglow',
    summary: 'Stage light. Blue-black background, a saturated blue with '
        'real glow and a hot rose. The most expressive, closest to '
        'concert and campaign imagery.',
    background: Color(0xFF070A14),
    surface: Color(0xFF0F1424),
    raised: Color(0xFF18203A),
    text: Color(0xFFEEF2FF),
    secondaryText: Color(0xFFA7B0CC),
    divider: Color(0xFF222B45),
    primary: Color(0xFF3D7BFF),
    secondary: Color(0xFFFF3D8B),
    onPrimary: Color(0xFF050B1C),
    up: Color(0xFF3BE38A),
    down: Color(0xFFFF5C7A),
    glow: 0.5,
    glass: 0.74,
    cardRadius: 20,
    controlRadius: 18,
    navRadius: 30,
    atmosphere: Color(0xFF1B2A6B),
  );

  static const all = [a, b, c];
}

/// One editorial category colour candidate.
class CategoryShade {
  const CategoryShade(this.label, this.color, {this.current = false});
  final String label;
  final Color color;
  final bool current;
}

/// Living Magazine category colours (Artist red, Song blue, Album gold).
abstract final class CategoryShades {
  /// The cover's ink field (`MagazineCoverColors.ink`).
  static const Color ink = Color(0xFF0B0B0F);

  static const artistCurrent = CategoryShade('Current pink', Color(0xFFFF4FC8), current: true);
  static const artist = [
    CategoryShade('R1 Editorial red', Color(0xFFE8333C)),
    CategoryShade('R2 Signal red', Color(0xFFFF3B30)),
    CategoryShade('R3 Crimson', Color(0xFFD21F3C)),
    CategoryShade('R4 Vermilion', Color(0xFFF2462E)),
  ];

  static const songCurrent = CategoryShade('Current cyan', Color(0xFF3EF0F0), current: true);
  static const song = [
    CategoryShade('B1 Sonus blue', Color(0xFF3D7BFF)),
    CategoryShade('B2 Cobalt', Color(0xFF2D5BFF)),
    CategoryShade('B3 Azure', Color(0xFF2F8CFF)),
    CategoryShade('B4 Periwinkle', Color(0xFF6E8BFF)),
  ];

  static const albumCurrent = CategoryShade('Current gold', Color(0xFFE9B949), current: true);
  static const album = [
    CategoryShade('G1 Brass', Color(0xFFD9A63A)),
    CategoryShade('G2 Marigold', Color(0xFFF4C04A)),
  ];
}

/// One theme-family variation: a [BrandTokens] plus its family.
class FamilyVariation {
  const FamilyVariation(this.family, this.tokens);
  final String family;
  final BrandTokens tokens;
}

/// Five proposed families, two sketch variations each. Every variation
/// keeps the Sonus DNA: the Waveform S, a blue selection role and a pink
/// editorial role, the same layouts and the same typography roles.
abstract final class ThemeFamilies {
  static const families = [
    'Editorial',
    'Electric',
    'Atmospheric',
    'Minimal',
    'Retro / Experimental',
  ];

  static const all = [
    FamilyVariation('Editorial', BrandTokens(
      name: 'Editorial · Newsprint Night',
      summary: 'Warm ink, paper text, fine rules; colour only for meaning.',
      background: Color(0xFF0F0E0C), surface: Color(0xFF191714),
      raised: Color(0xFF23201C), text: Color(0xFFF3ECE0),
      secondaryText: Color(0xFFB4AA9B), divider: Color(0xFF2E2A25),
      primary: Color(0xFF7C9CFF), secondary: Color(0xFFE5708F),
      onPrimary: Color(0xFF0B0F1E), up: Color(0xFF6BCB8B),
      down: Color(0xFFEB7B6E), glow: 0.05, glass: 0.8,
      cardRadius: 6, controlRadius: 8, navRadius: 18, rules: true)),
    FamilyVariation('Editorial', BrandTokens(
      name: 'Editorial · Gallery',
      summary: 'Cool gallery grey, ivory type, generous space.',
      background: Color(0xFF121417), surface: Color(0xFF1B1E22),
      raised: Color(0xFF252930), text: Color(0xFFF1EFEA),
      secondaryText: Color(0xFFAAB0B8), divider: Color(0xFF2E333A),
      primary: Color(0xFF6F95FF), secondary: Color(0xFFF07AA0),
      onPrimary: Color(0xFF0A0F1E), up: Color(0xFF5FD08F),
      down: Color(0xFFF07A7A), glow: 0.08, glass: 0.78,
      cardRadius: 8, controlRadius: 10, navRadius: 20, rules: true)),
    FamilyVariation('Electric', BrandTokens(
      name: 'Electric · Voltage',
      summary: 'Blue-black and a glowing Sonus blue.',
      background: Color(0xFF060914), surface: Color(0xFF0D1324),
      raised: Color(0xFF16203C), text: Color(0xFFEEF2FF),
      secondaryText: Color(0xFFA6B1D0), divider: Color(0xFF1F2A48),
      primary: Color(0xFF3F7DFF), secondary: Color(0xFFFF4B95),
      onPrimary: Color(0xFF050B1C), up: Color(0xFF3BE38A),
      down: Color(0xFFFF5C7A), glow: 0.6, glass: 0.74,
      cardRadius: 20, controlRadius: 18, navRadius: 30,
      atmosphere: Color(0xFF1A2E7A))),
    FamilyVariation('Electric', BrandTokens(
      name: 'Electric · Rose Signal',
      summary: 'Pink leads, blue follows; club light.',
      background: Color(0xFF0E0710), surface: Color(0xFF1A0F1D),
      raised: Color(0xFF28182D), text: Color(0xFFFFF0F6),
      secondaryText: Color(0xFFC6AEBE), divider: Color(0xFF33223A),
      primary: Color(0xFFFF4F91), secondary: Color(0xFF5E93FF),
      onPrimary: Color(0xFF1A0610), up: Color(0xFF4ADE80),
      down: Color(0xFFFF7A7A), glow: 0.55, glass: 0.74,
      cardRadius: 20, controlRadius: 18, navRadius: 30,
      atmosphere: Color(0xFF5A1640))),
    FamilyVariation('Atmospheric', BrandTokens(
      name: 'Atmospheric · Dusk',
      summary: 'Navy-to-plum haze; soft light, soft edges.',
      background: Color(0xFF0D0E1A), surface: Color(0xFF161729),
      raised: Color(0xFF212238), text: Color(0xFFF1EEFA),
      secondaryText: Color(0xFFB0ABC6), divider: Color(0xFF2A2A44),
      primary: Color(0xFF7A9BFF), secondary: Color(0xFFF27EB0),
      onPrimary: Color(0xFF0B0F22), up: Color(0xFF63D69A),
      down: Color(0xFFF58A8A), glow: 0.35, glass: 0.72,
      cardRadius: 22, controlRadius: 18, navRadius: 30,
      atmosphere: Color(0xFF3B2A63))),
    FamilyVariation('Atmospheric', BrandTokens(
      name: 'Atmospheric · Tide',
      summary: 'Deep sea blue; cool and calm, never cyan-led.',
      background: Color(0xFF07111A), surface: Color(0xFF0E1B27),
      raised: Color(0xFF172836), text: Color(0xFFEAF4F8),
      secondaryText: Color(0xFFA2B6C2), divider: Color(0xFF1F3242),
      primary: Color(0xFF5A9BFF), secondary: Color(0xFFFF7AA8),
      onPrimary: Color(0xFF06101C), up: Color(0xFF53D79B),
      down: Color(0xFFF58080), glow: 0.3, glass: 0.72,
      cardRadius: 22, controlRadius: 18, navRadius: 30,
      atmosphere: Color(0xFF123A5A))),
    FamilyVariation('Minimal', BrandTokens(
      name: 'Minimal · Graphite',
      summary: 'Neutral graphite; colour only for state.',
      background: Color(0xFF111111), surface: Color(0xFF1A1A1A),
      raised: Color(0xFF242424), text: Color(0xFFF0F0F0),
      secondaryText: Color(0xFFA8A8A8), divider: Color(0xFF2C2C2C),
      primary: Color(0xFF5A92FF), secondary: Color(0xFFFF6A9E),
      onPrimary: Color(0xFF07101F), up: Color(0xFF59D68C),
      down: Color(0xFFF27272), glow: 0, glass: 0.9,
      cardRadius: 12, controlRadius: 12, navRadius: 24)),
    FamilyVariation('Minimal', BrandTokens(
      name: 'Minimal · Mono',
      summary: 'Black and white; blue appears only for focus and progress.',
      background: Color(0xFF000000), surface: Color(0xFF0E0E0E),
      raised: Color(0xFF1A1A1A), text: Color(0xFFFFFFFF),
      secondaryText: Color(0xFFB0B0B0), divider: Color(0xFF262626),
      primary: Color(0xFFFFFFFF), secondary: Color(0xFF4D8DFF),
      onPrimary: Color(0xFF000000), up: Color(0xFFE0E0E0),
      down: Color(0xFF9A9A9A), glow: 0, glass: 0.92,
      cardRadius: 4, controlRadius: 6, navRadius: 16)),
    FamilyVariation('Retro / Experimental', BrandTokens(
      name: 'Retro · Chrome Era',
      summary: 'Silver-blue chrome and gloss, turn-of-the-century pop.',
      background: Color(0xFF0E1116), surface: Color(0xFF181D25),
      raised: Color(0xFF262D38), text: Color(0xFFEFF3F8),
      secondaryText: Color(0xFFAAB4C2), divider: Color(0xFF313A47),
      primary: Color(0xFF8DB4FF), secondary: Color(0xFFFF8FC0),
      onPrimary: Color(0xFF0C1424), up: Color(0xFF7BE3A6),
      down: Color(0xFFFF8F8F), glow: 0.4, glass: 0.76,
      cardRadius: 24, controlRadius: 22, navRadius: 32,
      atmosphere: Color(0xFF2B3D5C))),
    FamilyVariation('Retro / Experimental', BrandTokens(
      name: 'Retro · Tape Deck',
      summary: 'Warm cassette tones; experimental colour pairings.',
      background: Color(0xFF130E0B), surface: Color(0xFF1E1712),
      raised: Color(0xFF2B2119), text: Color(0xFFFBEFE3),
      secondaryText: Color(0xFFC4B09E), divider: Color(0xFF382B21),
      primary: Color(0xFF6E9BFF), secondary: Color(0xFFFF6F8E),
      onPrimary: Color(0xFF0B1020), up: Color(0xFF7FD68E),
      down: Color(0xFFFF8A6E), glow: 0.2, glass: 0.7,
      cardRadius: 6, controlRadius: 4, navRadius: 14,
      atmosphere: Color(0xFF4A2A14))),
  ];
}

/// A typography role in the proposed four-role framework.
enum TypeRole {
  display('Display', 'Large featured titles, Sonus 100 headings, covers, '
      'artist and album identity'),
  editorial('Editorial', 'Headlines, decks and story text in Moments, '
      'Home sections and features'),
  interface('Interface', 'Buttons, menus, lists, metadata, settings and '
      'all ordinary text'),
  accent('Accent', 'Rare artistic treatments: kickers, badges, No. 1 '
      'stamps, short labels');

  const TypeRole(this.label, this.purpose);
  final String label;
  final String purpose;
}

/// One candidate typeface. [files] are relative to the specimen folder.
class FontCandidate {
  const FontCandidate({
    required this.family,
    required this.folder,
    required this.files,
    required this.roles,
    required this.character,
    this.reservedName,
    this.bundled = false,
    this.variable = true,
  });

  final String family;
  final String folder;
  final List<String> files;
  final List<TypeRole> roles;
  final String character;

  /// The OFL Reserved Font Name, when the licence declares one: a modified
  /// (for example subset) copy must then be renamed.
  final String? reservedName;

  /// Already in the app (Fraunces).
  final bool bundled;
  final bool variable;

  /// Name the lab registers the family under.
  String get labFamily => bundled ? family : 'B1 $family';
}

/// The shortlist: every face is SIL OFL 1.1 (checked from each family's
/// METADATA.pb and OFL.txt in google/fonts).
abstract final class FontShortlist {
  static const all = [
    FontCandidate(family: 'Fraunces', folder: '',
        files: [], roles: [TypeRole.display, TypeRole.editorial],
        character: 'Soft, wonky old-style display serif; the Homecoming masthead.',
        bundled: true),
    FontCandidate(family: 'Playfair Display', folder: 'playfairdisplay',
        files: ['PlayfairDisplay-VF.ttf'], roles: [TypeRole.display],
        character: 'High-contrast fashion-magazine serif.',
        reservedName: 'Playfair Display'),
    FontCandidate(family: 'Bodoni Moda', folder: 'bodonimoda',
        files: ['BodoniModa-VF.ttf'], roles: [TypeRole.display, TypeRole.accent],
        character: 'Didone luxury; hairlines thin out at small sizes.'),
    FontCandidate(family: 'DM Serif Display', folder: 'dmserifdisplay',
        files: ['DMSerifDisplay-Regular.ttf'], roles: [TypeRole.display],
        character: 'Compact, punchy transitional display serif.',
        reservedName: 'Source', variable: false),
    FontCandidate(family: 'Anton', folder: 'anton',
        files: ['Anton-Regular.ttf'], roles: [TypeRole.display, TypeRole.accent],
        character: 'Condensed poster grotesque; chart-board energy.',
        variable: false),
    FontCandidate(family: 'Bebas Neue', folder: 'bebasneue',
        files: ['BebasNeue-Regular.ttf'], roles: [TypeRole.display, TypeRole.accent],
        character: 'All-caps condensed headline face.', variable: false),
    FontCandidate(family: 'Archivo', folder: 'archivo',
        files: ['Archivo[wdth,wght].ttf'], roles: [TypeRole.display, TypeRole.interface],
        character: 'Grotesque with a width axis: compressed to expanded.'),
    FontCandidate(family: 'Big Shoulders', folder: 'bigshoulders',
        files: ['BigShoulders[opsz,wght].ttf'], roles: [TypeRole.display, TypeRole.accent],
        character: 'Industrial condensed; scoreboard and stadium.'),
    FontCandidate(family: 'Syne', folder: 'syne',
        files: ['Syne[wght].ttf'], roles: [TypeRole.display, TypeRole.accent],
        character: 'Art-school grotesque; widens dramatically when bold.'),
    FontCandidate(family: 'Newsreader', folder: 'newsreader',
        files: ['Newsreader[opsz,wght].ttf'], roles: [TypeRole.editorial],
        character: 'Contemporary news serif with optical sizes.'),
    FontCandidate(family: 'Source Serif 4', folder: 'sourceserif4',
        files: ['SourceSerif4[opsz,wght].ttf'], roles: [TypeRole.editorial],
        character: 'Sturdy reading serif; large file (opsz).',
        reservedName: 'Source'),
    FontCandidate(family: 'Literata', folder: 'literata',
        files: ['Literata[opsz,wght].ttf'], roles: [TypeRole.editorial],
        character: 'Bookish serif made for screens.'),
    FontCandidate(family: 'Instrument Serif', folder: 'instrumentserif',
        files: ['InstrumentSerif-Regular.ttf'], roles: [TypeRole.editorial, TypeRole.display],
        character: 'Condensed, elegant editorial serif (one weight).',
        variable: false),
    FontCandidate(family: 'Inter', folder: 'inter',
        files: ['Inter[opsz,wght].ttf'], roles: [TypeRole.interface],
        character: 'Neutral UI grotesque, tabular figures; largest UI file.'),
    FontCandidate(family: 'Manrope', folder: 'manrope',
        files: ['Manrope[wght].ttf'], roles: [TypeRole.interface],
        character: 'Rounded-geometric UI sans; friendly and compact file.'),
    FontCandidate(family: 'DM Sans', folder: 'dmsans',
        files: ['DMSans[opsz,wght].ttf'], roles: [TypeRole.interface],
        character: 'Low-contrast geometric sans; clean metadata.'),
    FontCandidate(family: 'Plus Jakarta Sans', folder: 'plusjakartasans',
        files: ['PlusJakartaSans[wght].ttf'], roles: [TypeRole.interface],
        character: 'Modern geometric sans with personality in caps.'),
    FontCandidate(family: 'IBM Plex Sans', folder: 'ibmplexsans',
        files: ['IBMPlexSans[wdth,wght].ttf'], roles: [TypeRole.interface],
        character: 'Engineered grotesque; analytics and data voice.',
        reservedName: 'Plex'),
    FontCandidate(family: 'Unbounded', folder: 'unbounded',
        files: ['Unbounded[wght].ttf'], roles: [TypeRole.accent, TypeRole.display],
        character: 'Wide, rounded, futuristic; big statements only.'),
    FontCandidate(family: 'Space Grotesk', folder: 'spacegrotesk',
        files: ['SpaceGrotesk[wght].ttf'], roles: [TypeRole.accent, TypeRole.interface],
        character: 'Quirky grotesque; tech and retro-future labels.'),
    FontCandidate(family: 'Space Mono', folder: 'spacemono',
        files: ['SpaceMono-Regular.ttf', 'SpaceMono-Bold.ttf'], roles: [TypeRole.accent],
        character: 'Monospace; tracklists, timestamps, receipts.',
        variable: false),
    FontCandidate(family: 'Rubik Mono One', folder: 'rubikmonoone',
        files: ['RubikMonoOne-Regular.ttf'], roles: [TypeRole.accent],
        character: 'Heavy all-caps mono; stickers and stamps.',
        variable: false),
    FontCandidate(family: 'Monoton', folder: 'monoton',
        files: ['Monoton-Regular.ttf'], roles: [TypeRole.accent],
        character: 'Neon-tube display; one word at a time.',
        reservedName: 'Monoton', variable: false),
  ];
}
