// App Update 1.5 Expression, B1 refinement: the theme library as DATA.
// Every theme is a token set (palette, four type roles, surface treatment,
// texture, decoration, lighting, atmosphere, motion). One set of screens
// renders all of them: no theme has screens of its own. Lab only; names,
// counts and phasing are proposals for review.
//
// Textures, decorations and lighting are painted procedurally, so a theme
// costs bytes only for the fonts it uses.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'brand_proposal.dart';
import 'fitted_title.dart';
import 'typography_catalog.dart';

enum ThemeFamily {
  editorial('Editorial & Luxury'),
  electric('Electric & Pop'),
  atmospheric('Atmospheric & Cinematic'),
  minimal('Minimal & Modern'),
  retro('Retro & Experimental'),
  street('Street & Culture');

  const ThemeFamily(this.label);
  final String label;
}

/// How cards and panels are built.
enum SurfaceTreatment { flat, glass, paper, metal, satin, matte }

/// A full-bleed texture behind content.
enum ThemeTexture { none, grain, halftone, scanlines, paperFibre, grid, starfield, brushed, tapeStripes }

/// A decoration on headers and cards.
enum ThemeDecoration {
  none, rules, cropMarks, stickers, neonOutline, chromeBevel, stamp,
  pixelFrame, spray, glitch, organic, lightTrails, letterbox,
}

/// Light falling on the page.
enum ThemeLighting { none, topGlow, spotlight, vignette, neonBloom, sunset, rimLight }

/// Optional motion (always off under Reduce motion).
enum ThemeMotion {
  none('None'), drift('Slow atmosphere drift'), pulse('Beat pulse on accents'),
  shimmer('Highlight shimmer'), scan('Scanline roll'), glitch('Occasional glitch');

  const ThemeMotion(this.label);
  final String label;
}

enum ThemePhase {
  launch('1.5 launch'), wave2('Expansion wave 2'), wave3('Expansion wave 3');

  const ThemePhase(this.label);
  final String label;
}

class ThemeType {
  const ThemeType(this.display, this.editorial, this.interface, this.accent,
      {this.upperDisplay = false});
  final String display, editorial, interface, accent;
  final bool upperDisplay;

  List<String> get families => {display, editorial, interface, accent}.toList();
}

class ThemeSpec {
  const ThemeSpec({
    required this.name,
    required this.family,
    required this.story,
    required this.tokens,
    required this.type,
    required this.phase,
    this.surface = SurfaceTreatment.flat,
    this.texture = ThemeTexture.none,
    this.textureStrength = 0.06,
    this.decoration = ThemeDecoration.none,
    this.lighting = ThemeLighting.none,
    this.atmosphere = const [],
    this.motion = ThemeMotion.none,
    this.legacyKey,
  });

  final String name;
  final ThemeFamily family;
  final String story;
  final BrandTokens tokens;
  final ThemeType type;
  final ThemePhase phase;
  final SurfaceTreatment surface;
  final ThemeTexture texture;
  final double textureStrength;
  final ThemeDecoration decoration;
  final ThemeLighting lighting;

  /// Soft colour fields behind content (top-left to bottom-right).
  final List<Color> atmosphere;
  final ThemeMotion motion;

  /// The 1.4 `SonusThemeId.storageKey` this theme continues, if any.
  final String? legacyKey;

  String get id => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
}

const _up = Color(0xFF4ADE80);
const _down = Color(0xFFFF6B6B);

BrandTokens _p(String name, int bg, int surface, int raised, int text, int sec,
    int divider, int primary, int secondary, int onPrimary,
    {double glass = 0.84, double radius = 16, double glow = 0.2, Color? atmosphere}) =>
    BrandTokens(
      name: name, summary: '',
      background: Color(bg), surface: Color(surface), raised: Color(raised),
      text: Color(text), secondaryText: Color(sec), divider: Color(divider),
      primary: Color(primary), secondary: Color(secondary), onPrimary: Color(onPrimary),
      up: _up, down: _down, glass: glass, cardRadius: radius, glow: glow,
      atmosphere: atmosphere,
    );

/// The candidate library: 33 themes in six families. The nine 1.4 themes
/// continue under their own storage keys (rebuilt, same identity).
abstract final class ThemeLibrary {
  static ThemeSpec byName(String name) => all.firstWhere((t) => t.name == name);

  static final all = <ThemeSpec>[
    // Editorial & Luxury.
    ThemeSpec(name: 'Newsprint Night', family: ThemeFamily.editorial, phase: ThemePhase.launch,
        story: 'A night edition: ink, hairline rules and a red folio.',
        tokens: _newsprint, type: ThemeType('Playfair Display', 'Newsreader', 'Roboto', 'Bebas Neue'),
        surface: SurfaceTreatment.paper, texture: ThemeTexture.paperFibre, textureStrength: 0.05,
        decoration: ThemeDecoration.rules),
    ThemeSpec(name: 'Gallery', family: ThemeFamily.editorial, phase: ThemePhase.wave2,
        story: 'White-cube restraint: bone, gold leaf, crop marks, one spotlight.',
        tokens: _gallery, type: ThemeType('Bodoni Moda', 'Cormorant', 'Manrope', 'Italiana', upperDisplay: false),
        surface: SurfaceTreatment.matte, decoration: ThemeDecoration.cropMarks,
        lighting: ThemeLighting.spotlight),
    ThemeSpec(name: 'Daylight', family: ThemeFamily.editorial, phase: ThemePhase.launch,
        legacyKey: 'daylight',
        story: 'Warm editorial minimalism: cream type on warm black, late-sun wash.',
        tokens: _daylight, type: ThemeType('Instrument Serif', 'Newsreader', 'Figtree', 'Space Mono'),
        surface: SurfaceTreatment.paper, texture: ThemeTexture.paperFibre, textureStrength: 0.05,
        decoration: ThemeDecoration.rules, lighting: ThemeLighting.sunset),
    ThemeSpec(name: 'Couture', family: ThemeFamily.editorial, phase: ThemePhase.wave2,
        story: 'Fashion week: Didone caps, blush satin, a shimmer on highlights.',
        tokens: _couture, type: ThemeType('Bodoni Moda', 'Cormorant', 'Plus Jakarta Sans', 'Italiana', upperDisplay: true),
        surface: SurfaceTreatment.satin, decoration: ThemeDecoration.rules,
        lighting: ThemeLighting.spotlight, motion: ThemeMotion.shimmer),
    ThemeSpec(name: 'Velvet Room', family: ThemeFamily.editorial, phase: ThemePhase.wave3,
        story: 'Burgundy velvet, gold brackets and a lounge vignette.',
        tokens: _velvet, type: ThemeType('Gloock', 'Newsreader', 'Manrope', 'Cinzel'),
        surface: SurfaceTreatment.satin, texture: ThemeTexture.grain, textureStrength: 0.05,
        decoration: ThemeDecoration.cropMarks, lighting: ThemeLighting.vignette),
    ThemeSpec(name: 'Broadsheet', family: ThemeFamily.editorial, phase: ThemePhase.wave3,
        story: 'Tabloid front page: fat-face headlines, halftone, red flag.',
        tokens: _broadsheet, type: ThemeType('Abril Fatface', 'Source Serif 4', 'IBM Plex Sans', 'Oswald'),
        surface: SurfaceTreatment.flat, texture: ThemeTexture.halftone, textureStrength: 0.07,
        decoration: ThemeDecoration.rules),

    // Electric & Pop.
    ThemeSpec(name: 'Voltage', family: ThemeFamily.electric, phase: ThemePhase.launch,
        story: 'Stage light: brand blue at full current, neon edges, bloom.',
        tokens: PaletteDirections.c, type: ThemeType('Anton', 'DM Serif Display', 'Plus Jakarta Sans', 'Big Shoulders', upperDisplay: true),
        surface: SurfaceTreatment.glass, decoration: ThemeDecoration.neonOutline,
        lighting: ThemeLighting.neonBloom, atmosphere: [Color(0xFF1B2A6B), Color(0xFF3A0F3D)],
        motion: ThemeMotion.pulse),
    ThemeSpec(name: 'Rose Signal', family: ThemeFamily.electric, phase: ThemePhase.wave2,
        story: 'The logo\'s pink leads; soft glass and a rose glow overhead.',
        tokens: _rose, type: ThemeType('Fredoka', 'Instrument Serif', 'Outfit', 'Dancing Script'),
        surface: SurfaceTreatment.glass, texture: ThemeTexture.grain, textureStrength: 0.03,
        lighting: ThemeLighting.topGlow, atmosphere: [Color(0xFF4A1030), Color(0xFF120910)]),
    ThemeSpec(name: 'Neon Mixtape', family: ThemeFamily.electric, phase: ThemePhase.launch,
        legacyKey: 'neon_mixtape',
        story: 'Early-2010s electro: cyan and magenta tubes over faint scanlines.',
        tokens: _neon, type: ThemeType('Syne', 'Space Grotesk', 'DM Sans', 'Big Shoulders'),
        surface: SurfaceTreatment.glass, texture: ThemeTexture.scanlines, textureStrength: 0.05,
        decoration: ThemeDecoration.neonOutline, lighting: ThemeLighting.neonBloom,
        atmosphere: [Color(0xFF2A0C40), Color(0xFF07233A)], motion: ThemeMotion.pulse),
    ThemeSpec(name: 'Strobe', family: ThemeFamily.electric, phase: ThemePhase.wave2,
        story: 'Warehouse rave: acid green, black, a grid and a single strobe.',
        tokens: _strobe, type: ThemeType('Syne', 'Space Grotesk', 'DM Sans', 'Unbounded', upperDisplay: true),
        surface: SurfaceTreatment.flat, texture: ThemeTexture.grid, textureStrength: 0.06,
        decoration: ThemeDecoration.stamp, lighting: ThemeLighting.spotlight,
        motion: ThemeMotion.pulse),
    ThemeSpec(name: 'Pop Sugar', family: ThemeFamily.electric, phase: ThemePhase.wave3,
        story: 'Candy pop: glossy satin, lilac and pink, sticker tags.',
        tokens: _popSugar, type: ThemeType('Lilita One', 'Fraunces', 'Outfit', 'Yellowtail'),
        surface: SurfaceTreatment.satin, decoration: ThemeDecoration.stickers,
        lighting: ThemeLighting.topGlow, atmosphere: [Color(0xFF3A1240), Color(0xFF1A0E2E)],
        motion: ThemeMotion.shimmer),
    ThemeSpec(name: 'Arena', family: ThemeFamily.electric, phase: ThemePhase.wave3,
        story: 'Stadium night: scoreboard type, white floodlight, gold.',
        tokens: _arena, type: ThemeType('Big Shoulders', 'Young Serif', 'Archivo', 'Oswald', upperDisplay: true),
        surface: SurfaceTreatment.metal, texture: ThemeTexture.halftone, textureStrength: 0.05,
        decoration: ThemeDecoration.stamp, lighting: ThemeLighting.spotlight),

    // Atmospheric & Cinematic.
    ThemeSpec(name: 'Dusk', family: ThemeFamily.atmospheric, phase: ThemePhase.launch,
        story: 'Violet to apricot horizon behind frosted glass; slow drift.',
        tokens: _dusk, type: ThemeType('Cinzel', 'Instrument Serif', 'Figtree', 'Oswald', upperDisplay: true),
        surface: SurfaceTreatment.glass, texture: ThemeTexture.grain, textureStrength: 0.04,
        lighting: ThemeLighting.sunset, atmosphere: [Color(0xFF3B2266), Color(0xFF7A3B4A), Color(0xFF120D1C)],
        motion: ThemeMotion.drift),
    ThemeSpec(name: 'Tide', family: ThemeFamily.atmospheric, phase: ThemePhase.wave2,
        story: 'Deep water: teal light from above, glass, tall gothic labels.',
        tokens: _tide, type: ThemeType('Outfit', 'Newsreader', 'Figtree', 'League Gothic'),
        surface: SurfaceTreatment.glass, lighting: ThemeLighting.topGlow,
        atmosphere: [Color(0xFF0E4A55), Color(0xFF061217)], motion: ThemeMotion.drift),
    ThemeSpec(name: 'After Hours', family: ThemeFamily.atmospheric, phase: ThemePhase.launch,
        legacyKey: 'after_hours',
        story: 'Night skating through the city: light trails and reflections.',
        tokens: _afterHours, type: ThemeType('Sora', 'Instrument Serif', 'Sora', 'Oxanium'),
        surface: SurfaceTreatment.glass, texture: ThemeTexture.starfield, textureStrength: 0.5,
        decoration: ThemeDecoration.lightTrails, lighting: ThemeLighting.neonBloom,
        atmosphere: [Color(0xFF0B2A3A), Color(0xFF2A0F14)], motion: ThemeMotion.drift),
    ThemeSpec(name: '2017 Haze', family: ThemeFamily.atmospheric, phase: ThemePhase.launch,
        legacyKey: 'haze_2017',
        story: 'Late-2010s haze: lilac fog, heavy blur, condensed serif.',
        tokens: _haze, type: ThemeType('Instrument Serif', 'Instrument Serif', 'Manrope', 'Space Mono'),
        surface: SurfaceTreatment.glass, texture: ThemeTexture.grain, textureStrength: 0.06,
        lighting: ThemeLighting.vignette, atmosphere: [Color(0xFF3A2D4F), Color(0xFF4A2C38)],
        motion: ThemeMotion.drift),
    ThemeSpec(name: 'Premiere', family: ThemeFamily.atmospheric, phase: ThemePhase.wave2,
        story: 'Opening night: film grain, letterbox, marquee gold in a spotlight.',
        tokens: _premiere, type: ThemeType('Limelight', 'Cormorant', 'Manrope', 'Bebas Neue', upperDisplay: true),
        surface: SurfaceTreatment.matte, texture: ThemeTexture.grain, textureStrength: 0.08,
        decoration: ThemeDecoration.letterbox, lighting: ThemeLighting.spotlight),
    ThemeSpec(name: 'Evergreen', family: ThemeFamily.atmospheric, phase: ThemePhase.launch,
        legacyKey: 'evergreen',
        story: 'Forest calm: moss light, paper grain, organic curves, handwriting.',
        tokens: _evergreen, type: ThemeType('Cormorant', 'Literata', 'Figtree', 'Caveat'),
        surface: SurfaceTreatment.matte, texture: ThemeTexture.paperFibre, textureStrength: 0.05,
        decoration: ThemeDecoration.organic, lighting: ThemeLighting.topGlow,
        atmosphere: [Color(0xFF16402A), Color(0xFF07100C)], motion: ThemeMotion.drift),

    // Minimal & Modern.
    ThemeSpec(name: 'Sonus Signal', family: ThemeFamily.minimal, phase: ThemePhase.launch,
        story: 'The brand core (Direction A): logo blue and rose on charcoal.',
        tokens: PaletteDirections.a, type: ThemeType('Fraunces', 'Newsreader', 'Roboto', 'Bebas Neue'),
        surface: SurfaceTreatment.glass, lighting: ThemeLighting.topGlow,
        atmosphere: [Color(0xFF16233F), Color(0xFF111318)]),
    ThemeSpec(name: 'Graphite', family: ThemeFamily.minimal, phase: ThemePhase.wave2,
        story: 'Pencil and steel: no colour until it matters.',
        tokens: _graphite, type: ThemeType('Outfit', 'Literata', 'Inter', 'Space Mono'),
        surface: SurfaceTreatment.matte),
    ThemeSpec(name: 'Monochrome', family: ThemeFamily.minimal, phase: ThemePhase.launch,
        legacyKey: 'monochrome',
        story: 'Pure black and white, solid geometric blocks.',
        tokens: _mono, type: ThemeType('Montserrat', 'Newsreader', 'Inter', 'Bebas Neue', upperDisplay: true),
        surface: SurfaceTreatment.flat),
    ThemeSpec(name: 'Ink & Rose', family: ThemeFamily.minimal, phase: ThemePhase.wave2,
        story: 'Direction B: near-black ink, paper text, rose only for stories.',
        tokens: PaletteDirections.b, type: ThemeType('Playfair Display', 'Newsreader', 'Roboto', 'Italiana'),
        surface: SurfaceTreatment.flat, decoration: ThemeDecoration.rules),
    ThemeSpec(name: 'Slate', family: ThemeFamily.minimal, phase: ThemePhase.wave3,
        story: 'Cool blue-grey, a quiet grid and one amber signal.',
        tokens: _slate, type: ThemeType('Figtree', 'Figtree', 'Figtree', 'Space Grotesk'),
        surface: SurfaceTreatment.matte, texture: ThemeTexture.grid, textureStrength: 0.035),

    // Retro & Experimental.
    ThemeSpec(name: 'Y2K Replay', family: ThemeFamily.retro, phase: ThemePhase.launch,
        legacyKey: 'y2k_replay',
        story: 'Bubblegum gel, translucent plastic, pixel stickers.',
        tokens: _y2k, type: ThemeType('Tilt Warp', 'Sora', 'Sora', 'Silkscreen'),
        surface: SurfaceTreatment.satin, decoration: ThemeDecoration.stickers,
        lighting: ThemeLighting.topGlow, atmosphere: [Color(0xFF3A1A55), Color(0xFF0B0B14)],
        motion: ThemeMotion.shimmer),
    ThemeSpec(name: 'Chrome Era', family: ThemeFamily.retro, phase: ThemePhase.wave2,
        story: 'Hi-fi chrome: brushed metal, bevels, extended techno caps.',
        tokens: _chrome, type: ThemeType('Michroma', 'Sora', 'Sora', 'Audiowide', upperDisplay: true),
        surface: SurfaceTreatment.metal, texture: ThemeTexture.brushed, textureStrength: 0.05,
        decoration: ThemeDecoration.chromeBevel, lighting: ThemeLighting.rimLight,
        motion: ThemeMotion.shimmer),
    ThemeSpec(name: 'Tape Deck', family: ThemeFamily.retro, phase: ThemePhase.launch,
        story: '1970s cassette: tape stripes, label stickers, warm amber.',
        tokens: _tape, type: ThemeType('Shrikhand', 'Young Serif', 'Space Grotesk', 'Space Mono'),
        surface: SurfaceTreatment.paper, texture: ThemeTexture.tapeStripes, textureStrength: 0.5,
        decoration: ThemeDecoration.stickers, lighting: ThemeLighting.sunset),
    ThemeSpec(name: 'Arcade', family: ThemeFamily.retro, phase: ThemePhase.wave2,
        story: 'Coin-op night: pixel frames, CRT scanlines, mint and magenta.',
        tokens: _arcade, type: ThemeType('Press Start 2P', 'Space Grotesk', 'Space Grotesk', 'VT323', upperDisplay: true),
        surface: SurfaceTreatment.flat, texture: ThemeTexture.scanlines, textureStrength: 0.08,
        decoration: ThemeDecoration.pixelFrame, lighting: ThemeLighting.neonBloom,
        motion: ThemeMotion.scan),
    ThemeSpec(name: 'Glitch', family: ThemeFamily.retro, phase: ThemePhase.wave3,
        story: 'Corrupted signal: RGB split titles, cyan and red, scan noise.',
        tokens: _glitch, type: ThemeType('Rubik Glitch', 'Space Grotesk', 'DM Sans', 'Space Mono', upperDisplay: true),
        surface: SurfaceTreatment.flat, texture: ThemeTexture.scanlines, textureStrength: 0.06,
        decoration: ThemeDecoration.glitch, motion: ThemeMotion.glitch),
    ThemeSpec(name: 'Disco', family: ThemeFamily.retro, phase: ThemePhase.wave3,
        story: 'Mirror-ball sparkle, satin and gold under a coloured spot.',
        tokens: _disco, type: ThemeType('Righteous', 'Instrument Serif', 'Outfit', 'Bebas Neue'),
        surface: SurfaceTreatment.satin, texture: ThemeTexture.starfield, textureStrength: 0.8,
        lighting: ThemeLighting.spotlight, atmosphere: [Color(0xFF3A1640), Color(0xFF0D0814)],
        motion: ThemeMotion.shimmer),

    // Street & Culture (a sixth family: the 1.4 street themes and zine culture).
    ThemeSpec(name: 'Concrete & Spray', family: ThemeFamily.street, phase: ThemePhase.launch,
        legacyKey: 'concrete_spray',
        story: 'Urban concrete and graffiti: marker headlines, spray drips.',
        tokens: _concrete, type: ThemeType('Permanent Marker', 'Archivo', 'Roboto', 'Bebas Neue'),
        surface: SurfaceTreatment.matte, texture: ThemeTexture.grain, textureStrength: 0.08,
        decoration: ThemeDecoration.spray),
    ThemeSpec(name: 'Kickflip', family: ThemeFamily.street, phase: ThemePhase.launch,
        legacyKey: 'kickflip',
        story: 'Skate decks and asphalt: sticker edges, lime and orange.',
        tokens: _kickflip, type: ThemeType('Bungee', 'Archivo', 'Plus Jakarta Sans', 'Rubik Mono One'),
        surface: SurfaceTreatment.flat, texture: ThemeTexture.grain, textureStrength: 0.07,
        decoration: ThemeDecoration.stickers),
    ThemeSpec(name: 'Zine', family: ThemeFamily.street, phase: ThemePhase.wave2,
        story: 'Photocopied fanzine: halftone, crop marks, marker notes.',
        tokens: _zine, type: ThemeType('Anton', 'Young Serif', 'Space Grotesk', 'Permanent Marker', upperDisplay: true),
        surface: SurfaceTreatment.paper, texture: ThemeTexture.halftone, textureStrength: 0.09,
        decoration: ThemeDecoration.cropMarks),
    ThemeSpec(name: 'Set List', family: ThemeFamily.street, phase: ThemePhase.wave3,
        story: 'Gaffer tape on the stage floor; the set list in marker.',
        tokens: _setList, type: ThemeType('Permanent Marker', 'Newsreader', 'Figtree', 'Caveat'),
        surface: SurfaceTreatment.matte, texture: ThemeTexture.grain, textureStrength: 0.06,
        decoration: ThemeDecoration.stickers, lighting: ThemeLighting.spotlight),
  ];
}

final _newsprint = _p('Newsprint Night', 0xFF0E0E10, 0xFF17171A, 0xFF202024, 0xFFF3EEE3, 0xFFB5AEA2, 0xFF2E2C2A, 0xFF8FA6FF, 0xFFE8333C, 0xFF0A0E1E, radius: 6);
final _gallery = _p('Gallery', 0xFF0B0B0C, 0xFF141415, 0xFF1E1E20, 0xFFF5F3EF, 0xFFA8A6A2, 0xFF2A2A2C, 0xFFD8D2C4, 0xFFC9A86A, 0xFF111111, radius: 2);
final _daylight = _p('Daylight', 0xFF0F0E0C, 0xFF1A1814, 0xFF24211C, 0xFFF1E9D8, 0xFFB8AE9A, 0xFF34302A, 0xFFEDE4CF, 0xFF9DB38E, 0xFF1A1814, radius: 10);
final _couture = _p('Couture', 0xFF0A0809, 0xFF151113, 0xFF1F191C, 0xFFF7EFEA, 0xFFBFAFA8, 0xFF2E2528, 0xFFF2C6D0, 0xFFC9A86A, 0xFF2A1418, radius: 0);
final _velvet = _p('Velvet Room', 0xFF12060A, 0xFF1E0C12, 0xFF2A121A, 0xFFF6E9E4, 0xFFC7A9A6, 0xFF3A1C24, 0xFFE0B66A, 0xFFFF6F91, 0xFF2A1406, radius: 12);
final _broadsheet = _p('Broadsheet', 0xFF101010, 0xFF191919, 0xFF232323, 0xFFF0F0EC, 0xFFADADA8, 0xFF333333, 0xFFF0F0EC, 0xFFE8333C, 0xFF101010, radius: 0);
final _rose = _p('Rose Signal', 0xFF120910, 0xFF1C0F19, 0xFF281624, 0xFFFFF0F6, 0xFFD4AFC2, 0xFF3A2234, 0xFFFF5C98, 0xFF6F9BFF, 0xFF23060F, radius: 22);
final _neon = _p('Neon Mixtape', 0xFF0B0714, 0xFF150E22, 0xFF1F1530, 0xFFF4EEFF, 0xFFB6A8D0, 0xFF2E2244, 0xFF22E3F0, 0xFFFF4FAE, 0xFF04161A, radius: 14);
final _strobe = _p('Strobe', 0xFF050505, 0xFF101010, 0xFF1A1A1A, 0xFFFFFFFF, 0xFFB3B3B3, 0xFF2A2A2A, 0xFFD4FF3A, 0xFFFF2BD6, 0xFF0A0F00, radius: 4);
final _popSugar = _p('Pop Sugar', 0xFF140A14, 0xFF20101F, 0xFF2C1729, 0xFFFFF2FB, 0xFFDDB3D2, 0xFF3E2240, 0xFFFF8AD0, 0xFFB79CFF, 0xFF2A0A1E, radius: 26);
final _arena = _p('Arena', 0xFF06101F, 0xFF0D1A2E, 0xFF14243D, 0xFFF2F6FF, 0xFFA9B7D1, 0xFF1F3150, 0xFFFFFFFF, 0xFFFFC43D, 0xFF06101F, radius: 8);
final _dusk = _p('Dusk', 0xFF120D1C, 0xFF1C1528, 0xFF271D36, 0xFFF6EEFF, 0xFFBBAED0, 0xFF342848, 0xFFB79CFF, 0xFFFF9A7A, 0xFF170C2A, radius: 22, glass: 0.72);
final _tide = _p('Tide', 0xFF061217, 0xFF0C1D24, 0xFF132A33, 0xFFEAF8FB, 0xFFA2C2CA, 0xFF1C3740, 0xFF4FD1E0, 0xFF8FA6FF, 0xFF03181C, radius: 20, glass: 0.74);
final _afterHours = _p('After Hours', 0xFF060A14, 0xFF0D1322, 0xFF151D31, 0xFFEAF2FF, 0xFFA3B2CC, 0xFF1E2A42, 0xFF2EE6D6, 0xFFFF6A4D, 0xFF03201D, radius: 16, glass: 0.76);
final _haze = _p('2017 Haze', 0xFF131116, 0xFF1D1A21, 0xFF28242D, 0xFFF3EEF6, 0xFFBDB3C4, 0xFF36303D, 0xFFC3A8F0, 0xFFE59AA8, 0xFF1C1328, radius: 24, glass: 0.7);
final _premiere = _p('Premiere', 0xFF0A0606, 0xFF160E0E, 0xFF211515, 0xFFF8EEE6, 0xFFC4AFA4, 0xFF33221F, 0xFFF2C14E, 0xFFFF6B5A, 0xFF231803, radius: 4);
final _evergreen = _p('Evergreen', 0xFF07100C, 0xFF0E1A14, 0xFF15241C, 0xFFECF6EF, 0xFFA7C2B1, 0xFF1F3528, 0xFF6FD3A4, 0xFFA7C4A0, 0xFF04170E, radius: 18);
final _graphite = _p('Graphite', 0xFF121314, 0xFF1B1C1E, 0xFF25272A, 0xFFECEDEE, 0xFFA9ACB1, 0xFF303236, 0xFFC9CDD3, 0xFF7FA7FF, 0xFF121314, radius: 10);
final _mono = _p('Monochrome', 0xFF000000, 0xFF0E0E0E, 0xFF1A1A1A, 0xFFFFFFFF, 0xFFBDBDBD, 0xFF2C2C2C, 0xFFFFFFFF, 0xFFBDBDBD, 0xFF000000, radius: 0);
final _slate = _p('Slate', 0xFF0E1216, 0xFF161B21, 0xFF1F262E, 0xFFE9EEF3, 0xFFA4AFBB, 0xFF2A333D, 0xFF8FB4FF, 0xFFF2A65A, 0xFF0C1626, radius: 12);
final _y2k = _p('Y2K Replay', 0xFF0B0B14, 0xFF15152A, 0xFF1F1F3A, 0xFFF5F2FF, 0xFFBDB5DE, 0xFF2D2D52, 0xFFFF6FB5, 0xFFB9A6FF, 0xFF2A0716, radius: 28);
final _chrome = _p('Chrome Era', 0xFF0A0C10, 0xFF141820, 0xFF1E242E, 0xFFEEF2F7, 0xFFAEB7C4, 0xFF2B323D, 0xFFC8D3E0, 0xFF6EC8FF, 0xFF0A0C10, radius: 12);
final _tape = _p('Tape Deck', 0xFF15110C, 0xFF211A12, 0xFF2D2419, 0xFFF6ECDD, 0xFFC6B49A, 0xFF3B3022, 0xFFF2A13A, 0xFFE3553F, 0xFF241503, radius: 8);
final _arcade = _p('Arcade', 0xFF07060F, 0xFF110F22, 0xFF1A1733, 0xFFF1F0FF, 0xFFABA7D6, 0xFF29254C, 0xFF3DFFB0, 0xFFFF4FD8, 0xFF03170F, radius: 0);
final _glitch = _p('Glitch', 0xFF050608, 0xFF0E1014, 0xFF171A20, 0xFFF0F4F8, 0xFFA6AFBB, 0xFF252A33, 0xFF00E5FF, 0xFFFF2E63, 0xFF00161A, radius: 2);
final _disco = _p('Disco', 0xFF0D0814, 0xFF180F22, 0xFF231632, 0xFFFFF4E8, 0xFFD2B9C9, 0xFF342447, 0xFFFFC43D, 0xFFFF5FA2, 0xFF221602, radius: 20);
final _concrete = _p('Concrete & Spray', 0xFF17191D, 0xFF22252B, 0xFF2D3138, 0xFFEDE9DF, 0xFFADB2BA, 0xFF3B4048, 0xFF4D8DFF, 0xFFFF4F91, 0xFF07101F, radius: 14);
final _kickflip = _p('Kickflip', 0xFF111310, 0xFF1C1F17, 0xFF272B20, 0xFFF1F3E8, 0xFFB4B9A6, 0xFF363B2D, 0xFFC6F432, 0xFFF2763A, 0xFF141A00, radius: 10);
final _zine = _p('Zine', 0xFF101010, 0xFF1A1A1A, 0xFF242424, 0xFFF2F2EE, 0xFFB0B0AA, 0xFF333333, 0xFFFFE14D, 0xFFFF5A3D, 0xFF1A1600, radius: 0);
final _setList = _p('Set List', 0xFF0F0F0F, 0xFF1A1A18, 0xFF252522, 0xFFF4F1E8, 0xFFB7B2A5, 0xFF34332F, 0xFFF4F1E8, 0xFFFFB000, 0xFF0F0F0F, radius: 6);

/// Fixed colours themes never touch: the Homecoming category inks (B1R
/// preferred trio) and the Sonus mark.
abstract final class FixedColours {
  static const artist = Color(0xFFE8333C);
  static const song = Color(0xFF3D7BFF);
  static const album = Color(0xFFE9B949);
  static const coverInk = Color(0xFF0B0B0F);
}

/// Resolves a theme's four roles to loaded faces (catalog fonts when the
/// specimens are loaded; Fraunces and Roboto otherwise).
class ResolvedType {
  ResolvedType(ThemeType t, bool loaded)
      : display = _pick(t.display, loaded, FontCatalog.byFamily('Fraunces')),
        editorial = _pick(t.editorial, loaded, FontCatalog.byFamily('Fraunces')),
        interface = _pick(t.interface, loaded, FontCatalog.roboto),
        accent = _pick(t.accent, loaded, FontCatalog.roboto),
        readable = _pick('Atkinson Hyperlegible Next', loaded, FontCatalog.byFamily('Fraunces')),
        upper = t.upperDisplay;

  final FontCandidate display, editorial, interface, accent;

  /// The readable fallback for showpiece faces and long titles.
  final FontCandidate readable;
  final bool upper;

  static FontCandidate _pick(String name, bool loaded, FontCandidate fallback) {
    final f = FontCatalog.byFamily(name);
    return f.bundled || loaded ? f : fallback;
  }

  TextStyle style(FontCandidate f, double size, Color color,
      {double? weight, double? height, double letterSpacing = 0}) {
    final w = weight == null ? 400.0 : (weight > f.heavy ? f.heavy : weight);
    return TextStyle(
      fontFamily: f.labFamily, fontSize: size, color: color, height: height,
      letterSpacing: letterSpacing,
      fontWeight: FontWeight.values[((w / 100).round() - 1).clamp(0, 8)],
      fontVariations: [if (f.variable && f.hasWeightAxis) FontVariation('wght', w)],
    );
  }

  TextStyle d(double size, Color c, {double? height}) =>
      style(display, size, c, weight: display.heavy, height: height ?? 1.05);
  TextStyle e(double size, Color c, {double? height}) =>
      style(editorial, size, c, weight: editorial.medium, height: height ?? 1.2);
  TextStyle i(double size, Color c, {double weight = 400}) =>
      style(interface, size, c, weight: weight);
  TextStyle a(double size, Color c, {double letterSpacing = 1}) =>
      style(accent, size, c, weight: accent.heavy, letterSpacing: letterSpacing);
}

/// Background: colour, atmosphere fields, texture, lighting. Painted once
/// per screen (a static layer the engine can cache).
class ThemeBackdrop extends StatelessWidget {
  const ThemeBackdrop(this.spec, {super.key});
  final ThemeSpec spec;

  @override
  Widget build(BuildContext context) {
    final t = spec.tokens;
    return Stack(fit: StackFit.expand, children: [
      ColoredBox(color: t.background),
      if (spec.atmosphere.isNotEmpty)
        DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(
          center: const Alignment(-0.5, -1.0), radius: 1.5,
          colors: [
            for (final (i, c) in spec.atmosphere.indexed)
              c.withValues(alpha: i == spec.atmosphere.length - 1 ? 0 : 0.85),
            t.background.withValues(alpha: 0),
          ],
        ))),
      if (spec.texture != ThemeTexture.none)
        CustomPaint(painter: TexturePainter(spec.texture, spec.textureStrength, t)),
      if (spec.lighting != ThemeLighting.none)
        IgnorePointer(child: CustomPaint(painter: LightingPainter(spec.lighting, t))),
    ]);
  }
}

class TexturePainter extends CustomPainter {
  TexturePainter(this.texture, this.strength, this.t);
  final ThemeTexture texture;
  final double strength;
  final BrandTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(7);
    final ink = Paint()..color = t.text.withValues(alpha: strength);
    switch (texture) {
      case ThemeTexture.none:
        return;
      case ThemeTexture.grain:
        for (var n = 0; n < (size.width * size.height / 40); n++) {
          canvas.drawRect(Rect.fromLTWH(r.nextDouble() * size.width,
              r.nextDouble() * size.height, 1, 1),
              Paint()..color = (r.nextBool() ? t.text : Colors.black)
                  .withValues(alpha: strength * (0.5 + r.nextDouble())));
        }
      case ThemeTexture.halftone:
        for (var y = 0.0; y < size.height; y += 7) {
          for (var x = (y ~/ 7).isOdd ? 3.5 : 0.0; x < size.width; x += 7) {
            final k = 0.4 + 0.6 * (1 - y / size.height);
            canvas.drawCircle(Offset(x, y), 1.6 * k, ink);
          }
        }
      case ThemeTexture.scanlines:
        for (var y = 0.0; y < size.height; y += 3) {
          canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1),
              Paint()..color = Colors.black.withValues(alpha: strength * 4));
        }
      case ThemeTexture.paperFibre:
        final p = Paint()..color = t.text.withValues(alpha: strength)
          ..style = PaintingStyle.stroke..strokeWidth = 0.6;
        for (var n = 0; n < size.width * size.height / 900; n++) {
          final o = Offset(r.nextDouble() * size.width, r.nextDouble() * size.height);
          final a = r.nextDouble() * math.pi;
          final l = 3 + r.nextDouble() * 9;
          canvas.drawLine(o, o + Offset(math.cos(a) * l, math.sin(a) * l), p);
        }
      case ThemeTexture.grid:
        final p = Paint()..color = t.text.withValues(alpha: strength)..strokeWidth = 0.6;
        for (var x = 0.0; x < size.width; x += 24) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
        }
        for (var y = 0.0; y < size.height; y += 24) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
        }
      case ThemeTexture.starfield:
        for (var n = 0; n < size.width * size.height / 1400; n++) {
          final o = Offset(r.nextDouble() * size.width, r.nextDouble() * size.height);
          final big = r.nextDouble() < 0.08;
          canvas.drawCircle(o, big ? 1.4 : 0.7, Paint()
            ..color = (big ? t.primary : t.text).withValues(alpha: strength * r.nextDouble())
            ..maskFilter = big ? const MaskFilter.blur(BlurStyle.normal, 1.5) : null);
        }
      case ThemeTexture.brushed:
        for (var y = 0.0; y < size.height; y += 1.5) {
          canvas.drawRect(Rect.fromLTWH(0, y, size.width, 0.8), Paint()
            ..color = t.text.withValues(alpha: strength * r.nextDouble()));
        }
      case ThemeTexture.tapeStripes:
        final colours = [t.primary, t.secondary, t.text];
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(Rect.fromLTWH(0, size.height * 0.62 + i * 7, size.width, 4),
              Paint()..color = colours[i].withValues(alpha: strength * 0.5));
        }
    }
  }

  @override
  bool shouldRepaint(covariant TexturePainter old) =>
      old.texture != texture || old.strength != strength || old.t != t;
}

class LightingPainter extends CustomPainter {
  LightingPainter(this.lighting, this.t);
  final ThemeLighting lighting;
  final BrandTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    Shader radial(Alignment c, double radius, List<Color> colours) =>
        RadialGradient(center: c, radius: radius, colors: colours).createShader(rect);
    final p = Paint();
    switch (lighting) {
      case ThemeLighting.none:
        return;
      case ThemeLighting.topGlow:
        p.shader = radial(const Alignment(0, -1.2), 0.9,
            [t.primary.withValues(alpha: 0.22), t.primary.withValues(alpha: 0)]);
      case ThemeLighting.spotlight:
        p.shader = radial(const Alignment(0.3, -0.9), 0.75,
            [Colors.white.withValues(alpha: 0.12), Colors.white.withValues(alpha: 0)]);
      case ThemeLighting.vignette:
        p.shader = radial(Alignment.center, 0.95,
            [Colors.black.withValues(alpha: 0), Colors.black.withValues(alpha: 0.55)]);
      case ThemeLighting.neonBloom:
        canvas.drawRect(rect, Paint()..shader = radial(const Alignment(-1, -0.6), 0.8,
            [t.secondary.withValues(alpha: 0.22), t.secondary.withValues(alpha: 0)]));
        p.shader = radial(const Alignment(1, 0.3), 0.8,
            [t.primary.withValues(alpha: 0.2), t.primary.withValues(alpha: 0)]);
      case ThemeLighting.sunset:
        p.shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter,
            colors: [t.secondary.withValues(alpha: 0.2), t.secondary.withValues(alpha: 0)],
            stops: const [0, 0.6]).createShader(rect);
      case ThemeLighting.rimLight:
        p.shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: [Colors.white.withValues(alpha: 0.1), Colors.transparent,
                t.secondary.withValues(alpha: 0.12)],
            stops: const [0, 0.5, 1]).createShader(rect);
    }
    canvas.drawRect(rect, p);
  }

  @override
  bool shouldRepaint(covariant LightingPainter old) =>
      old.lighting != lighting || old.t != t;
}

/// A card in the theme's surface treatment and decoration.
class ThemeCard extends StatelessWidget {
  const ThemeCard({super.key, required this.spec, required this.child,
      this.padding = const EdgeInsets.all(14), this.decorate = true});
  final ThemeSpec spec;
  final Widget child;
  final EdgeInsets padding;
  final bool decorate;

  static int blurLayers(ThemeSpec s) => s.surface == SurfaceTreatment.glass ? 1 : 0;

  @override
  Widget build(BuildContext context) {
    final t = spec.tokens;
    final radius = BorderRadius.circular(t.cardRadius);
    final Decoration deco = switch (spec.surface) {
      SurfaceTreatment.flat => BoxDecoration(color: t.surface, borderRadius: radius),
      SurfaceTreatment.matte => BoxDecoration(color: t.surface, borderRadius: radius,
          border: Border.all(color: t.divider)),
      SurfaceTreatment.glass => BoxDecoration(color: t.raised.withValues(alpha: t.glass * 0.8),
          borderRadius: radius, border: Border.all(color: t.text.withValues(alpha: 0.1))),
      SurfaceTreatment.paper => BoxDecoration(color: Color.lerp(t.surface, t.text, 0.03),
          borderRadius: radius, boxShadow: const [BoxShadow(color: Colors.black54,
              blurRadius: 10, offset: Offset(0, 4))]),
      SurfaceTreatment.metal => BoxDecoration(borderRadius: radius,
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color.lerp(t.raised, t.text, 0.12)!, t.surface]),
          border: Border(top: BorderSide(color: t.text.withValues(alpha: 0.35)))),
      SurfaceTreatment.satin => BoxDecoration(borderRadius: radius,
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color.lerp(t.raised, t.primary, 0.14)!, t.surface,
                  Color.lerp(t.surface, t.secondary, 0.1)!])),
    };
    Widget card = DecoratedBox(decoration: deco, child: Padding(padding: padding, child: child));
    if (spec.surface == SurfaceTreatment.glass) {
      card = ClipRRect(borderRadius: radius, child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: card));
    }
    if (!decorate) return card;
    return switch (spec.decoration) {
      ThemeDecoration.neonOutline => DecoratedBox(
          decoration: BoxDecoration(borderRadius: radius, boxShadow: [
            BoxShadow(color: t.primary.withValues(alpha: 0.45), blurRadius: 14),
          ], border: Border.all(color: t.primary.withValues(alpha: 0.9), width: 1.2)),
          child: card),
      ThemeDecoration.chromeBevel => Container(
          padding: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(borderRadius: radius, gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Colors.white.withValues(alpha: 0.8), t.surface,
                  t.secondary.withValues(alpha: 0.7), t.surface])),
          child: card),
      ThemeDecoration.pixelFrame => CustomPaint(
          foregroundPainter: _PixelFramePainter(t.primary), child: card),
      ThemeDecoration.cropMarks => CustomPaint(
          foregroundPainter: _CropMarksPainter(t.secondary), child: card),
      ThemeDecoration.stickers => Stack(clipBehavior: Clip.none, children: [
          card,
          Positioned(left: -6, top: -9, child: Transform.rotate(angle: -0.12,
            child: Container(width: 54, height: 16,
                color: t.secondary.withValues(alpha: 0.85)))),
        ]),
      ThemeDecoration.stamp => Stack(clipBehavior: Clip.none, children: [
          card,
          Positioned(right: -4, top: -12, child: Transform.rotate(angle: 0.25,
            child: Container(
              width: 46, height: 46, alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle,
                  border: Border.all(color: t.secondary, width: 2)),
              child: Text('No.1', style: TextStyle(color: t.secondary, fontSize: 11,
                  fontWeight: FontWeight.w900)),
            ))),
        ]),
      ThemeDecoration.spray => Stack(clipBehavior: Clip.none, children: [
          card,
          Positioned(right: 18, top: -3, child: CustomPaint(
              size: const Size(26, 30), painter: _SprayPainter(t.secondary))),
        ]),
      ThemeDecoration.rules => Container(
          padding: const EdgeInsets.only(top: 6),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: t.text, width: 2))),
          child: Container(
            padding: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: t.text.withValues(alpha: 0.6), width: 0.6))),
            child: card,
          )),
      ThemeDecoration.organic => CustomPaint(
          foregroundPainter: _OrganicPainter(t.primary), child: card),
      ThemeDecoration.lightTrails => CustomPaint(
          painter: _TrailsPainter(t.primary, t.secondary), child: card),
      ThemeDecoration.letterbox || ThemeDecoration.glitch || ThemeDecoration.none => card,
    };
  }
}

class _PixelFramePainter extends CustomPainter {
  _PixelFramePainter(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = c;
    for (var x = 0.0; x < s.width; x += 8) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, 3), p);
      canvas.drawRect(Rect.fromLTWH(x, s.height - 3, 4, 3), p);
    }
    for (var y = 0.0; y < s.height; y += 8) {
      canvas.drawRect(Rect.fromLTWH(0, y, 3, 4), p);
      canvas.drawRect(Rect.fromLTWH(s.width - 3, y, 3, 4), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _CropMarksPainter extends CustomPainter {
  _CropMarksPainter(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = c..strokeWidth = 1.2;
    const l = 12.0, o = 5.0;
    for (final (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (s.width, 0.0, -1.0, 1.0),
        (0.0, s.height, 1.0, -1.0), (s.width, s.height, -1.0, -1.0)]) {
      canvas.drawLine(Offset(x - o * dx, y), Offset(x - o * dx - l * dx, y), p);
      canvas.drawLine(Offset(x, y - o * dy), Offset(x, y - o * dy - l * dy), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _SprayPainter extends CustomPainter {
  _SprayPainter(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = c.withValues(alpha: 0.85);
    final r = math.Random(3);
    for (var n = 0; n < 60; n++) {
      canvas.drawCircle(Offset(13 + (r.nextDouble() - 0.5) * 22, 6 + (r.nextDouble() - 0.5) * 10),
          r.nextDouble() * 1.6, p);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(11, 6, 3, 22),
        const Radius.circular(2)), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _OrganicPainter extends CustomPainter {
  _OrganicPainter(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    final path = Path()..moveTo(s.width * 0.55, s.height)
      ..cubicTo(s.width * 0.7, s.height * 0.6, s.width * 0.9, s.height * 0.9, s.width, s.height * 0.35);
    canvas.drawPath(path, Paint()..color = c.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke..strokeWidth = 1.4);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _TrailsPainter extends CustomPainter {
  _TrailsPainter(this.a, this.b);
  final Color a, b;
  @override
  void paint(Canvas canvas, Size s) {
    for (var i = 0; i < 3; i++) {
      final y = s.height * (0.3 + i * 0.22);
      canvas.drawLine(Offset(-20, y + 10), Offset(s.width + 20, y - 18), Paint()
        ..shader = LinearGradient(colors: [Colors.transparent, (i.isEven ? a : b).withValues(alpha: 0.5), Colors.transparent])
            .createShader(Rect.fromLTWH(0, 0, s.width, 1))
        ..strokeWidth = 1.2);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

/// A display title in the theme's display face; Glitch splits RGB.
class ThemeTitle extends StatelessWidget {
  const ThemeTitle(this.text, {super.key, required this.spec, required this.type,
      required this.size, this.color, this.maxLines = 2});
  final String text;
  final ThemeSpec spec;
  final ResolvedType type;
  final double size;
  final Color? color;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final shown = type.upper ? text.toUpperCase() : text;
    final style = type.d(size, color ?? spec.tokens.text);
    Widget t(Color c) => Text(shown, maxLines: maxLines, overflow: TextOverflow.ellipsis,
        style: style.copyWith(color: c));
    if (spec.decoration != ThemeDecoration.glitch) {
      // Display titles follow the fitting rule: shrink, wrap, fall back.
      return FittedTitle(shown, font: type.display, fallback: type.readable,
          size: size, color: style.color!, maxLines: maxLines, height: 1.05);
    }
    return Stack(children: [
      Transform.translate(offset: const Offset(-2, 0), child: t(spec.tokens.primary.withValues(alpha: 0.8))),
      Transform.translate(offset: const Offset(2, 0), child: t(spec.tokens.secondary.withValues(alpha: 0.8))),
      t(style.color!),
    ]);
  }
}
