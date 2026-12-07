# Typography: approved contract

Decisions TY-01 to TY-08 in `../DECISION_REGISTER.md`.

## Roles (approved)

| Role | Used for | Constraint |
|---|---|---|
| Display | Hero titles, chart headings, big numbers | Any readability class, always with title fitting |
| Editorial | Headlines and copy with voice | Text-safe or display classes |
| Interface | Lists, controls, metadata | Readable at small sizes (text-safe only: TY-08, recommended) |
| Accent | Kickers, labels, badges | Short strings |

**Choices (approved):**
- global font selection;
- per-artist and per-album **Display and Editorial** overrides;
- theme defaults.

**Resolution order:** per-entity override → global choice → theme default → system fallback.

## Readability (approved)

- **Readable fallbacks are preserved.** A difficult display face meeting a long title falls back to a readable face. Titles shrink to the face's minimum, then wrap, then truncate. They never overflow and never break inside a word.
- **Accessibility settings win:** Bold text and High contrast use readable faces for interface text.

## Catalog and licences (approved)

- **The catalog** holds 60 families. Each family's own licence file is reviewed: SIL OFL 1.1 or Apache 2.0 only.
- **Reserved Font Names are honoured.** A modified (subset or instanced) copy of a family with a Reserved Font Name must not use that name.
- **Licence texts ship with the fonts** and appear in the app's licence page.
- **No font is assumed redistributable** without that review.

## Delivery (direction)

- Bundle every font the launch themes need if the measured APK cost stays reasonable; it is re-measured on a real release build (TY-04).
- Other catalog entries come as optional downloadable packs.
- **Gate before runtime downloads:** Flutter font-loading compatibility, Unicode coverage and real-device performance must be verified first (TY-05).

## Persistence (approved)

- Global choices and per-entity overrides are stored locally and included in backup first.
- Cloud sync of overrides needs separate approval (TY-06).

## Implemented in B3 S2 (EXPR-B3-CONSOLIDATED)

- **Bundled:** Fraunces and the 31 launch families, as unmodified upstream files (B3-D1, F-A) in `assets/fonts/<family>/`, each with its licence text. Provenance and SHA-256 per file: `assets/fonts/SOURCES.md`; a test checks every file against it. 30 families are SIL OFL 1.1, Permanent Marker is Apache 2.0. Playfair Display and DM Serif Display carry Reserved Font Names and are shipped unmodified.
- **Catalog:** `lib/core/design/sonus_font_catalog.dart` (types) and `sonus_font_catalog_data.dart` (generated data) hold all 60 families: category, aesthetics, curated roles, readability class, real weight range read from each file, scripts, licence, Reserved Font Names, designer, delivery. The 28 families not bundled are `catalogOnly`: never offered and never drawn. Nothing is downloaded; every bundled family works offline.
- **Availability:** `SonusFontAvailability` reads the catalog. A family suits a role when it was curated for it. Interface accepts text-safe families only (TY-08). Display also accepts any text-safe family. Editorial, drawn only at heading sizes (about 22 sp and up), also accepts text-safe and display-class faces, never showpiece faces (B3 S4: the approved launch themes set Archivo, Sora, Space Grotesk and DM Serif Display as Editorial).
- **Resolution order:** entity override (TY-02, per artist or album: API only, nothing stores one until a schema checkpoint), the user's global choice, the theme default, the platform face. Unavailable or unsuited families are skipped and wait. Bold text and High contrast keep Interface on the platform face.
- **Weights:** a role's styles are moved to a weight the family really has (`SonusFontWeights.clamp`), so single-weight display faces are never faux-bolded. Variable fonts take their weight from the requested `fontWeight` (verified in S1).
- **Accent:** `SonusThemeTreatment.accentStyle`, label-sized in Accent's family (Interface's when Accent has none). Condensed faces are scaled up by their `labelSizeAdjust` (Bebas Neue ×1.25, from the S1 finding).
- **Upper-case display (B3-D6):** `SonusThemeDefinition.displayUppercase`, rendered by `SonusDisplayText` (used by `SonusPageHeader`): capitals on screen, the original case as the screen-reader label.
- **Licences page:** `registerSonusFontLicenses()` adds one entry per bundled Expression family (Fraunces keeps its Homecoming entry).
- **Unicode:** characters a family lacks fall back, glyph by glyph, to the platform font. The catalog records each family's scripts (Latin, Latin Extended, Cyrillic, Greek, Vietnamese).
