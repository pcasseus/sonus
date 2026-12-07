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
