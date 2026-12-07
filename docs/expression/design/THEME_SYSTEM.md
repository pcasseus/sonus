# Theme system: approved contract

Decisions TH-01 to TH-11 and BR-01 to BR-04 in `../DECISION_REGISTER.md`.

## Architecture (approved)

- **A theme is a token set.** One implementation renders every theme; screens never branch on theme identity.
- **Token groups:**
  - palette, with contrast checks per theme;
  - type: Display, Editorial, Interface and Accent faces;
  - shape;
  - surface;
  - texture;
  - decoration;
  - lighting;
  - atmosphere;
  - optional decorative motion.
- **Themes differ in kind, not in accent colour alone.**
- **Six families organise the gallery:** Editorial & Luxury, Electric & Pop, Atmospheric & Cinematic, Minimal & Modern, Retro & Experimental, Street & Culture. The architecture holds 33 candidates now and scales past 50: adding a theme is data, not code.
- **Launch is 14 themes:** the nine historical themes, **modernized**, plus new themes. The five new launch names await confirmation (TH-05). The remaining candidates ship in expansion waves.

## Identity and preferences (approved)

- **The nine historical storage keys are permanent:**

  ```
  concrete_spray, kickflip, after_hours, y2k_replay, neon_mixtape,
  haze_2017, monochrome, daylight, evergreen
  ```

  A user's saved choice keeps pointing at the same key. The **visual design behind a historical key may be replaced**: these themes are modernized, not frozen.
- **Defaults:** Sonus Signal is the default for new installations. Existing installations keep their theme.
- **Decorative motion** is opt-in, off by default. It is always off under Reduce motion, the device's animation settings, and low-effects mode.

## Ownership contracts (approved)

- **Brand:** the Waveform S logo is preserved and does not change with themes. The brand core is Sonus Signal.
- **Editorial category inks are fixed in every theme:**

  | Category | Ink |
  |---|---|
  | Artist | `#E8333C` |
  | Song | `#3D7BFF` |
  | Album | `#E9B949` |

  Text on them uses a contrast-safe foreground.
- **Artwork atmospheres:** artwork-derived backgrounds (Now Playing, Artist and Album heroes) belong to the artwork. Themes may supply type and control colours, never the atmosphere.
- **Library:** the locked roster design is preserved (see `NAVIGATION.md`).

## Pending

- Theme names and per-theme treatments (TH-02).
- Light themes (TH-10).
- Appearance preferences in backup (TH-11).
