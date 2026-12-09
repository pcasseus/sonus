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

## Profile Title Typography: persistence and imported assets (EXPR-1.5-REFINEMENT, owner-approved 2026-12-09)

Per-entity hero title styles on exactly three surfaces: the Artist Profile
name, the Album/Release title (with per-edition overrides) and the Song
Stats title. Every other surface keeps the theme's typography (pinned by
`profile_title_surfaces_test.dart`). The default title is drawn by the
pre-existing widget, pixel for pixel (pinned by the parity tests).

**Schema (Option A): local database version 51** (`databaseVersion` 50 → 51,
`ProfileTitleTypographySchema`, additive only, app-only, no cloud or
production migration):

- `entity_title_styles(entity_kind, entity_id, style_json, updated_at)`,
  primary key `(entity_kind, entity_id)`; kinds `artist`, `album`,
  `album_edition`, `song`. No foreign keys: rows for entities that no longer
  exist are skipped when read and on restore; permanent deletion removes
  them.
- `typography_assets(id, kind, file_name, sha256, byte_size, family_name,
  full_name, pixel_width, pixel_height, title_snapshot,
  permission_confirmed_at, created_at)`; kind `font` or `wordmark`; unique by
  `(kind, sha256, title_snapshot)`.
- **Downgrade limitation:** a build older than v51 cannot open a v51
  database (sqflite has no downgrade path) and cannot restore a v51 backup
  (the backup's database version is refused). Installing an older build over
  this one needs a reinstall and a restore from an older backup.
- **Stage 2 dependency:** milestone persistence Stage 2
  (`MILESTONE_PERSISTENCE.md`) moves to version **52**; its migration must be
  written as `case 52` after this one.

**Files:** imported fonts and wordmarks live in `<app support>/sonus/typography/`
as `<sha256>.<ttf|otf|png>` (content addressed: the same file is stored
once). Never in `sonus/artwork/`, never in `artwork_assets` or any synced
table, never uploaded.

**Local backup:** the two tables are portable (`requiredInEveryBackup:
false`, so older backups still restore). Their files travel in a
`typography/` folder of the archive, listed under an optional third manifest
key `typography` (`[{archivePath, byteLength, sha256}]`), written only when
there are files. The verifier allows only `typography/<64 hex>.<ttf|otf|png>`
whose name is its content hash, at most 10 MB a font and 5 MB a PNG, each
listed and each matching a `typography_assets` row; anything else refuses the
archive. A listed file that is absent, damaged or no longer valid is skipped
(its titles fall back) and the rest restores. On restore, assets merge with
this device's by content (never deleted), files are reused by hash (no
duplicates after repeated restores), the backup's styles replace this
device's for entities that exist, and a failed restore removes the files it
created. Other artwork is never touched. **Not cloud-backed:** Settings lists
"Title styles, fonts and wordmarks" as never synced.

**Import checks (before the permission step; nothing is kept until it is
confirmed, and the confirmation time is stored on the asset):**

- Font: TTF (`00 01 00 00` or `true`) or OTF (`OTTO`) magic bytes, whatever
  the file name; at most 10 MB; the sfnt table directory and every table are
  in bounds; outlines (`glyf`+`loca`, or `CFF `/`CFF2`), `head`, a Unicode
  `cmap` (formats 4/12) and readable family and full names (name ids 16 or 1,
  and 4); and it loads through Flutter's `FontLoader` (registered once per
  process as `SonusImportedFont_<sha prefix>`; fonts cannot be unloaded).
- Wordmark: PNG signature, every chunk's CRC, IHDR first, IDAT and IEND;
  an alpha channel or `tRNS`; at most 4096 px a side and at least 64 px high;
  at most 5 MB; it decodes; at least 5% of its pixels transparent and 0.5%
  visible. SVG is out of scope.

**Drawing and fallbacks:**

- An imported font draws like a display face: kept at large text (with word
  fitting and the size cap), the whole default title under High contrast,
  when the font cannot draw every character of the title (its own `cmap`), or
  when its file is missing, damaged or failed to load (never a mix of faces).
- A wordmark is tied to the exact title it was imported for. It is drawn only
  while the title is exactly that text, fitted to the hero's width and at
  most two lines of the surface's title tall (times the style's size),
  keeping its proportions and the style's alignment. It is replaced by the
  letters (the style's face, else the default title) after a rename ("Lettering
  is for '<old title>' — update or remove" in the editor and the Studio row),
  when its file is missing, under High contrast and at text 1.6 and above
  (a picture cannot grow with the text). Screen readers hear the plain title
  once, as a heading; the picture is excluded from semantics.
- Removing a font or wordmark first says which titles use it; those styles
  go back to the default face (or their letters).

**Editor at large text:** from text 1.3, or on a short screen, the preview
modes become one sideways row with no heading, the preview takes at most 20%
of the height and scrolls away with the controls, Save moves to the app bar
and Reset to the end of the list, so a whole face row shows on the first
screen above the mini-player (verified in the shell at S26 text 2.0 and
320 dp at 1.3).
