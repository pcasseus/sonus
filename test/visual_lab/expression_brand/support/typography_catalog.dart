// App Update 1.5 Expression, B1 refinement: the curated typography catalog
// (60 families). Lab data only: nothing here is bundled or approved.
//
// Licences and Reserved Font Names were read per family from its own
// METADATA.pb and licence file in github.com/google/fonts (see the ignored
// font_specimens/LICENSE_REGISTER.md); the values below repeat them so the
// boards can show them.
import '../../../support/device_layout.dart';
import 'brand_proposal.dart';

/// Aesthetic tags for search and filtering.
enum FontAesthetic {
  editorial('Editorial'),
  luxury('Luxury'),
  cinematic('Cinematic'),
  bold('Bold'),
  condensed('Condensed'),
  retro('Retro'),
  y2k('Y2K'),
  futuristic('Futuristic'),
  geometric('Geometric'),
  handwritten('Handwritten'),
  script('Script'),
  playful('Playful'),
  minimalist('Minimalist'),
  experimental('Experimental');

  const FontAesthetic(this.label);
  final String label;
}

/// How small a face may be set before readability suffers.
enum Readability {
  /// Safe for body text and interface sizes.
  text('Text-safe', 11),

  /// Headlines and titles from 18 sp.
  display('Display', 18),

  /// Short words at 28 sp and up; needs the readable fallback whenever the
  /// user asks for readable display text, and for long titles.
  showpiece('Showpiece', 28);

  const Readability(this.label, this.minSize);
  final String label;
  final double minSize;
}

/// Proposed delivery (for review; see the typography library design).
enum DeliveryTier {
  /// Bundled in the first Expression release.
  core('Core: bundled'),

  /// Bundled if the size option allows, otherwise the first download pack.
  standard('Standard: bundled or pack 1'),

  /// Optional download pack, later.
  pack('Expansion pack');

  const DeliveryTier(this.label);
  final String label;
}

class FontCandidate {
  const FontCandidate({
    required this.family,
    required this.folder,
    required this.files,
    required this.roles,
    required this.aesthetics,
    required this.readability,
    required this.tier,
    required this.character,
    this.licence = 'OFL-1.1',
    this.reservedNames = const [],
    this.bundled = false,
    this.variable = true,
    this.maxWeight = 900,
    this.hasWeightAxis = true,
    this.accessible = false,
    this.systemFamily,
  });

  final String family;
  final String folder;
  final List<String> files;
  final List<TypeRole> roles;
  final List<FontAesthetic> aesthetics;
  final Readability readability;
  final DeliveryTier tier;
  final String character;

  /// SPDX-style licence id: OFL-1.1 or Apache-2.0.
  final String licence;

  /// OFL Reserved Font Names: a modified copy (for example a subset) must
  /// be renamed and must not use these names.
  final List<String> reservedNames;

  /// Already in the app (Fraunces).
  final bool bundled;
  final bool variable;

  /// The heaviest weight the file offers.
  final double maxWeight;

  /// False for variable fonts whose axes are not weight (Tilt Warp, Climate
  /// Crisis, League Gothic): set them at 400.
  final bool hasWeightAxis;

  /// Designed for legibility: a readable fallback for showpiece faces.
  final bool accessible;

  String? get reservedName => reservedNames.isEmpty ? null : reservedNames.join(', ');

  /// The heaviest sensible display weight this face really has (no faux
  /// bold on single-weight files).
  double get heavy => variable && hasWeightAxis
      ? (maxWeight < 800 ? maxWeight : 800)
      : (files.any((f) => f.contains('Bold')) ? 700 : 400);

  double get medium => variable && hasWeightAxis
      ? (maxWeight < 600 ? maxWeight : 600)
      : 400;

  /// A family the platform provides (Roboto): no file, no licence entry.
  final String? systemFamily;

  /// Name the lab registers the family under.
  String get labFamily => systemFamily ?? (bundled ? family : 'B1 $family');
}

const _d = TypeRole.display;
const _e = TypeRole.editorial;
const _i = TypeRole.interface;
const _a = TypeRole.accent;

/// The curated catalog: 60 families, ordered by primary aesthetic.
abstract final class FontCatalog {
  /// The platform interface face today (not part of the catalog).
  static const roboto = FontCandidate(family: 'Roboto', folder: '', files: [],
      roles: [_i], aesthetics: [FontAesthetic.minimalist],
      readability: Readability.text, tier: DeliveryTier.core, bundled: true,
      systemFamily: realRobotoFamily, character: 'Android system sans.');

  static FontCandidate byFamily(String family) => family == 'Roboto'
      ? roboto : all.firstWhere((f) => f.family == family);

  static const all = <FontCandidate>[
    // Editorial and luxury serifs.
    FontCandidate(family: 'Fraunces', folder: '', files: [],
        roles: [_d, _e], aesthetics: [FontAesthetic.editorial, FontAesthetic.luxury],
        readability: Readability.text, tier: DeliveryTier.core, bundled: true,
        character: 'Soft, wonky old-style serif; the Homecoming masthead today.'),
    FontCandidate(family: 'Playfair Display', folder: 'playfairdisplay',
        files: ['PlayfairDisplay-VF.ttf'], roles: [_d, _e],
        aesthetics: [FontAesthetic.editorial, FontAesthetic.luxury],
        readability: Readability.display, tier: DeliveryTier.core,
        reservedNames: ['Playfair Display'],
        character: 'High-contrast fashion-magazine serif.'),
    FontCandidate(family: 'Newsreader', folder: 'newsreader',
        files: ['Newsreader[opsz,wght].ttf'], roles: [_e],
        aesthetics: [FontAesthetic.editorial], maxWeight: 800,
        readability: Readability.text, tier: DeliveryTier.core,
        character: 'Contemporary news serif with optical sizes; long reads.'),
    FontCandidate(family: 'Instrument Serif', folder: 'instrumentserif',
        files: ['InstrumentSerif-Regular.ttf'], roles: [_e, _d],
        aesthetics: [FontAesthetic.editorial, FontAesthetic.luxury, FontAesthetic.cinematic],
        readability: Readability.display, tier: DeliveryTier.core, variable: false,
        character: 'Condensed, elegant editorial serif (one weight).'),
    FontCandidate(family: 'DM Serif Display', folder: 'dmserifdisplay',
        files: ['DMSerifDisplay-Regular.ttf'], roles: [_d],
        aesthetics: [FontAesthetic.editorial, FontAesthetic.bold],
        readability: Readability.display, tier: DeliveryTier.standard, variable: false,
        reservedNames: ['Source'],
        character: 'Compact, punchy transitional display serif.'),
    FontCandidate(family: 'Gloock', folder: 'gloock', files: ['Gloock-Regular.ttf'],
        roles: [_d], aesthetics: [FontAesthetic.editorial, FontAesthetic.bold],
        readability: Readability.display, tier: DeliveryTier.standard, variable: false,
        character: 'Heavy, warm high-contrast serif; cover headlines.'),
    FontCandidate(family: 'Young Serif', folder: 'youngserif',
        files: ['YoungSerif-Regular.ttf'], roles: [_d, _e],
        aesthetics: [FontAesthetic.editorial, FontAesthetic.retro],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        character: 'Chunky 1970s book serif.'),
    FontCandidate(family: 'Source Serif 4', folder: 'sourceserif4',
        files: ['SourceSerif4[opsz,wght].ttf'], roles: [_e],
        aesthetics: [FontAesthetic.editorial],
        readability: Readability.text, tier: DeliveryTier.pack,
        character: 'Sturdy reading serif; large file (optical sizes).'),
    FontCandidate(family: 'Literata', folder: 'literata',
        files: ['Literata[opsz,wght].ttf'], roles: [_e],
        aesthetics: [FontAesthetic.editorial],
        readability: Readability.text, tier: DeliveryTier.pack,
        character: 'Bookish serif made for screens; large file.'),
    FontCandidate(family: 'Bodoni Moda', folder: 'bodonimoda',
        files: ['BodoniModa-VF.ttf'], roles: [_d, _a],
        aesthetics: [FontAesthetic.luxury, FontAesthetic.editorial],
        readability: Readability.display, tier: DeliveryTier.core,
        character: 'Didone luxury; hairlines thin out below 20 sp.'),
    FontCandidate(family: 'Cormorant', folder: 'cormorant',
        files: ['Cormorant[wght].ttf'], roles: [_d, _e],
        aesthetics: [FontAesthetic.luxury, FontAesthetic.editorial], maxWeight: 700,
        readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Garamond-like display; delicate, couture.'),
    FontCandidate(family: 'Italiana', folder: 'italiana', files: ['Italiana-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.luxury, FontAesthetic.minimalist],
        readability: Readability.showpiece, tier: DeliveryTier.standard, variable: false,
        reservedNames: ['Italiana'],
        character: 'Thin, tall fashion caps; perfume-bottle elegance.'),
    FontCandidate(family: 'Cinzel', folder: 'cinzel', files: ['Cinzel[wght].ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.cinematic, FontAesthetic.luxury],
        readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Roman inscriptional caps; film-poster gravitas.'),
    FontCandidate(family: 'Abril Fatface', folder: 'abrilfatface',
        files: ['AbrilFatface-Regular.ttf'], roles: [_d],
        aesthetics: [FontAesthetic.editorial, FontAesthetic.retro, FontAesthetic.bold],
        readability: Readability.display, tier: DeliveryTier.standard, variable: false,
        reservedNames: ['Abril', 'Abril Fatface'],
        character: 'Fat-face Didone; loud magazine cover.'),
    FontCandidate(family: 'Limelight', folder: 'limelight', files: ['Limelight-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.cinematic, FontAesthetic.retro],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        reservedNames: ['Limelight'],
        character: 'Art-deco marquee; old Hollywood.'),

    // Bold and condensed.
    FontCandidate(family: 'Anton', folder: 'anton', files: ['Anton-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.bold, FontAesthetic.condensed],
        readability: Readability.display, tier: DeliveryTier.standard, variable: false,
        character: 'Condensed poster grotesque; chart-board energy.'),
    FontCandidate(family: 'Bebas Neue', folder: 'bebasneue', files: ['BebasNeue-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.condensed, FontAesthetic.bold, FontAesthetic.cinematic],
        readability: Readability.display, tier: DeliveryTier.core, variable: false,
        character: 'All-caps condensed headline face.'),
    FontCandidate(family: 'Big Shoulders', folder: 'bigshoulders',
        files: ['BigShoulders[opsz,wght].ttf'], roles: [_d, _a],
        aesthetics: [FontAesthetic.condensed, FontAesthetic.bold, FontAesthetic.retro],
        readability: Readability.display, tier: DeliveryTier.core,
        character: 'Industrial condensed; scoreboard and stadium.'),
    FontCandidate(family: 'Oswald', folder: 'oswald', files: ['Oswald[wght].ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.condensed, FontAesthetic.bold, FontAesthetic.cinematic],
        maxWeight: 700, readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Reworked gothic; trailer titles and credits.'),
    FontCandidate(family: 'League Gothic', folder: 'leaguegothic',
        files: ['LeagueGothic[wdth].ttf'], roles: [_d, _a],
        aesthetics: [FontAesthetic.condensed, FontAesthetic.retro, FontAesthetic.cinematic],
        hasWeightAxis: false, readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Tall vintage gothic with a width axis; tiny file.'),
    FontCandidate(family: 'Archivo', folder: 'archivo', files: ['Archivo[wdth,wght].ttf'],
        roles: [_d, _i], aesthetics: [FontAesthetic.bold, FontAesthetic.minimalist],
        readability: Readability.text, tier: DeliveryTier.pack,
        character: 'Grotesque with a width axis: compressed to expanded.'),
    FontCandidate(family: 'Rubik Mono One', folder: 'rubikmonoone',
        files: ['RubikMonoOne-Regular.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.bold, FontAesthetic.playful],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        character: 'Heavy all-caps mono; stickers and stamps.'),

    // Geometric and minimalist (interface candidates).
    FontCandidate(family: 'Manrope', folder: 'manrope', files: ['Manrope[wght].ttf'],
        roles: [_i, _d], aesthetics: [FontAesthetic.geometric, FontAesthetic.minimalist],
        maxWeight: 800, readability: Readability.text, tier: DeliveryTier.core,
        character: 'Rounded-geometric UI sans; friendly, compact file.'),
    FontCandidate(family: 'Plus Jakarta Sans', folder: 'plusjakartasans',
        files: ['PlusJakartaSans[wght].ttf'], roles: [_i, _d],
        aesthetics: [FontAesthetic.geometric, FontAesthetic.minimalist],
        maxWeight: 800, readability: Readability.text, tier: DeliveryTier.core,
        character: 'Modern geometric sans with personality in caps.'),
    FontCandidate(family: 'DM Sans', folder: 'dmsans', files: ['DMSans[opsz,wght].ttf'],
        roles: [_i], aesthetics: [FontAesthetic.minimalist, FontAesthetic.geometric],
        readability: Readability.text, tier: DeliveryTier.standard,
        character: 'Low-contrast geometric sans; clean metadata.'),
    FontCandidate(family: 'Inter', folder: 'inter', files: ['Inter[opsz,wght].ttf'],
        roles: [_i], aesthetics: [FontAesthetic.minimalist],
        readability: Readability.text, tier: DeliveryTier.pack,
        character: 'Neutral UI grotesque; largest interface file.'),
    FontCandidate(family: 'IBM Plex Sans', folder: 'ibmplexsans',
        files: ['IBMPlexSans[wdth,wght].ttf'], roles: [_i],
        aesthetics: [FontAesthetic.minimalist, FontAesthetic.futuristic], maxWeight: 700,
        readability: Readability.text, tier: DeliveryTier.pack, reservedNames: ['Plex'],
        character: 'Engineered grotesque; analytics voice.'),
    FontCandidate(family: 'Montserrat', folder: 'montserrat', files: ['Montserrat[wght].ttf'],
        roles: [_d, _i], aesthetics: [FontAesthetic.geometric, FontAesthetic.bold],
        readability: Readability.text, tier: DeliveryTier.pack,
        character: 'Urban geometric; strong in heavy caps.'),
    FontCandidate(family: 'Outfit', folder: 'outfit', files: ['Outfit[wght].ttf'],
        roles: [_d, _i], aesthetics: [FontAesthetic.geometric, FontAesthetic.minimalist],
        readability: Readability.text, tier: DeliveryTier.standard,
        character: 'Clean geometric with round bowls; pop-friendly.'),
    FontCandidate(family: 'Sora', folder: 'sora', files: ['Sora[wght].ttf'],
        roles: [_d, _i], aesthetics: [FontAesthetic.geometric, FontAesthetic.futuristic],
        maxWeight: 800, readability: Readability.text, tier: DeliveryTier.standard,
        character: 'Wide-set techno geometric.'),
    FontCandidate(family: 'Figtree', folder: 'figtree', files: ['Figtree[wght].ttf'],
        roles: [_i], aesthetics: [FontAesthetic.minimalist, FontAesthetic.geometric],
        readability: Readability.text, tier: DeliveryTier.standard,
        character: 'Plain, open geometric; tiny file.'),
    FontCandidate(family: 'Lexend', folder: 'lexend', files: ['Lexend[wght].ttf'],
        roles: [_i], aesthetics: [FontAesthetic.minimalist], accessible: true,
        readability: Readability.text, tier: DeliveryTier.core,
        reservedNames: ['RevReading Lexend'],
        character: 'Widened spacing designed for reading proficiency.'),
    FontCandidate(family: 'Atkinson Hyperlegible Next', folder: 'atkinsonhyperlegiblenext',
        files: ['AtkinsonHyperlegibleNext[wght].ttf'], roles: [_i, _d],
        aesthetics: [FontAesthetic.minimalist], accessible: true, maxWeight: 800,
        readability: Readability.text, tier: DeliveryTier.core,
        character: 'Braille Institute face; letterforms that never confuse.'),

    // Retro, Y2K and futuristic.
    FontCandidate(family: 'Space Grotesk', folder: 'spacegrotesk',
        files: ['SpaceGrotesk[wght].ttf'], roles: [_a, _i],
        aesthetics: [FontAesthetic.futuristic, FontAesthetic.retro], maxWeight: 700,
        readability: Readability.text, tier: DeliveryTier.standard,
        character: 'Quirky grotesque; tech and retro-future labels.'),
    FontCandidate(family: 'Space Mono', folder: 'spacemono',
        files: ['SpaceMono-Regular.ttf', 'SpaceMono-Bold.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.retro, FontAesthetic.futuristic],
        readability: Readability.display, tier: DeliveryTier.standard, variable: false,
        character: 'Monospace; tracklists, timestamps, receipts.'),
    FontCandidate(family: 'Righteous', folder: 'righteous', files: ['Righteous-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.retro, FontAesthetic.playful],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        reservedNames: ['Righteous'],
        character: 'Streamline deco; diner signage.'),
    FontCandidate(family: 'Shrikhand', folder: 'shrikhand', files: ['Shrikhand-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.retro, FontAesthetic.playful, FontAesthetic.bold],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        character: 'Fat italic display; 1970s record sleeves.'),
    FontCandidate(family: 'Bungee', folder: 'bungee', files: ['Bungee-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.bold, FontAesthetic.retro, FontAesthetic.playful],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        character: 'Urban vertical signage caps.'),
    FontCandidate(family: 'Press Start 2P', folder: 'pressstart2p',
        files: ['PressStart2P-Regular.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.retro, FontAesthetic.experimental],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        reservedNames: ['Press Start 2P'],
        character: '8-bit arcade pixels.'),
    FontCandidate(family: 'VT323', folder: 'vt323', files: ['VT323-Regular.ttf'],
        roles: [_a], aesthetics: [FontAesthetic.retro, FontAesthetic.futuristic],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        character: 'Terminal phosphor; VHS on-screen display.'),
    FontCandidate(family: 'Silkscreen', folder: 'silkscreen',
        files: ['Silkscreen-Regular.ttf', 'Silkscreen-Bold.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.retro, FontAesthetic.y2k],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        character: 'Tiny pixel caps; early-web buttons.'),
    FontCandidate(family: 'Orbitron', folder: 'orbitron', files: ['Orbitron[wght].ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.futuristic, FontAesthetic.y2k],
        readability: Readability.display, tier: DeliveryTier.standard,
        reservedNames: ['Orbitron'],
        character: 'Squared sci-fi geometric.'),
    FontCandidate(family: 'Audiowide', folder: 'audiowide', files: ['Audiowide-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.y2k, FontAesthetic.futuristic],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        reservedNames: ['Audiowide'],
        character: 'Rounded techno; 2000s audio branding.'),
    FontCandidate(family: 'Michroma', folder: 'michroma', files: ['Michroma-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.y2k, FontAesthetic.futuristic, FontAesthetic.minimalist],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        character: 'Extended square sans; chrome hi-fi.'),
    FontCandidate(family: 'Oxanium', folder: 'oxanium', files: ['Oxanium[wght].ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.futuristic],
        maxWeight: 800, readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Angular game-UI sans.'),
    FontCandidate(family: 'Unbounded', folder: 'unbounded', files: ['Unbounded[wght].ttf'],
        roles: [_a, _d], aesthetics: [FontAesthetic.futuristic, FontAesthetic.y2k, FontAesthetic.bold],
        readability: Readability.showpiece, tier: DeliveryTier.standard,
        character: 'Wide, rounded, futuristic; big statements only.'),
    FontCandidate(family: 'Syne', folder: 'syne', files: ['Syne[wght].ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.experimental, FontAesthetic.geometric],
        maxWeight: 800, readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Art-school grotesque; widens dramatically when bold.'),

    // Experimental.
    FontCandidate(family: 'Tilt Warp', folder: 'tiltwarp',
        files: ['TiltWarp[XROT,YROT].ttf'], roles: [_d, _a],
        aesthetics: [FontAesthetic.playful, FontAesthetic.experimental, FontAesthetic.y2k],
        hasWeightAxis: false, readability: Readability.display, tier: DeliveryTier.pack,
        character: 'Chunky letters on a 3-D tilt axis.'),
    FontCandidate(family: 'Climate Crisis', folder: 'climatecrisis',
        files: ['ClimateCrisis[YEAR].ttf'], roles: [_d, _a],
        aesthetics: [FontAesthetic.experimental, FontAesthetic.bold],
        hasWeightAxis: false, readability: Readability.showpiece, tier: DeliveryTier.pack,
        character: 'Melting heavy grotesque (YEAR axis); 3.6 MB unsubset.'),
    FontCandidate(family: 'Rubik Glitch', folder: 'rubikglitch',
        files: ['RubikGlitch-Regular.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.experimental, FontAesthetic.y2k],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        character: 'Sliced, glitched heavy sans.'),
    FontCandidate(family: 'Monoton', folder: 'monoton', files: ['Monoton-Regular.ttf'],
        roles: [_a], aesthetics: [FontAesthetic.retro, FontAesthetic.experimental],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        reservedNames: ['Monoton'],
        character: 'Neon-tube display; one word at a time.'),

    // Handwritten and script.
    FontCandidate(family: 'Caveat', folder: 'caveat', files: ['Caveat[wght].ttf'],
        roles: [_a, _e], aesthetics: [FontAesthetic.handwritten],
        maxWeight: 700, readability: Readability.display, tier: DeliveryTier.standard,
        character: 'Natural marker handwriting; liner notes.'),
    FontCandidate(family: 'Permanent Marker', folder: 'permanentmarker',
        files: ['PermanentMarker-Regular.ttf'], roles: [_a, _d],
        aesthetics: [FontAesthetic.handwritten, FontAesthetic.bold],
        licence: 'Apache-2.0', readability: Readability.display,
        tier: DeliveryTier.standard, variable: false,
        character: 'Felt marker caps; tour posters and set lists.'),
    FontCandidate(family: 'Dancing Script', folder: 'dancingscript',
        files: ['DancingScript[wght].ttf'], roles: [_a, _d],
        aesthetics: [FontAesthetic.script, FontAesthetic.playful], maxWeight: 700,
        readability: Readability.display, tier: DeliveryTier.standard,
        reservedNames: ['Dancing Script'],
        character: 'Lively casual script.'),
    FontCandidate(family: 'Great Vibes', folder: 'greatvibes',
        files: ['GreatVibes-Regular.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.script, FontAesthetic.luxury],
        readability: Readability.showpiece, tier: DeliveryTier.pack, variable: false,
        character: 'Formal copperplate; signatures.'),
    FontCandidate(family: 'Pacifico', folder: 'pacifico', files: ['Pacifico-Regular.ttf'],
        roles: [_a, _d], aesthetics: [FontAesthetic.script, FontAesthetic.retro, FontAesthetic.playful],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        character: 'Surf-brush script; summer singles.'),
    FontCandidate(family: 'Yellowtail', folder: 'yellowtail',
        files: ['Yellowtail-Regular.ttf'], roles: [_a],
        aesthetics: [FontAesthetic.script, FontAesthetic.retro],
        licence: 'Apache-2.0', readability: Readability.display,
        tier: DeliveryTier.pack, variable: false,
        character: '1950s sign-painter script.'),

    // Playful.
    FontCandidate(family: 'Fredoka', folder: 'fredoka', files: ['Fredoka[wdth,wght].ttf'],
        roles: [_d, _i], aesthetics: [FontAesthetic.playful, FontAesthetic.geometric],
        maxWeight: 700, readability: Readability.text, tier: DeliveryTier.standard,
        character: 'Rounded, bubbly geometric.'),
    FontCandidate(family: 'Lilita One', folder: 'lilitaone', files: ['LilitaOne-Regular.ttf'],
        roles: [_d, _a], aesthetics: [FontAesthetic.playful, FontAesthetic.bold],
        readability: Readability.display, tier: DeliveryTier.pack, variable: false,
        reservedNames: ['Lilita'],
        character: 'Friendly heavy display; cartoon titles.'),
    FontCandidate(family: 'Luckiest Guy', folder: 'luckiestguy',
        files: ['LuckiestGuy-Regular.ttf'], roles: [_d, _a],
        aesthetics: [FontAesthetic.playful, FontAesthetic.bold],
        licence: 'Apache-2.0', readability: Readability.display,
        tier: DeliveryTier.pack, variable: false,
        character: 'Comic-book bounce caps.'),
  ];
}
