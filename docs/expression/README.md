# Sonus Expression (App Update 1.5)

Expression is the visual redesign of Sonus: a permanent brand identity, a token-driven theme library, an expanded typography system, reorganized navigation and immersive profile and playback screens. It builds on the existing data, playback, chart and sync architecture; it does not rewrite them.

| File | What it is |
|---|---|
| `EXPRESSION_SPEC.md` | The master brief, verbatim |
| `DECISION_REGISTER.md` | **Authoritative decisions**: approved, direction, recommended, pending |
| `design/THEME_SYSTEM.md` | The approved theme architecture and its ownership contracts |
| `design/TYPOGRAPHY.md` | The approved typography roles, catalog rules and licence rules |
| `design/NAVIGATION.md` | The approved navigation direction and the Library contract |
| `design/PROFILES.md` | The immersive Artist and Album Profiles (B5): map, contracts and limits |
| `design/PLAYER_STUDIOS.md` | The immersive Now Playing and the Studios (B6): map, contracts and limits |
| `design/CHART_HISTORY.md` | The approved chart-history direction, and what is still under review |
| `design/CHARTS_EDITORIAL.md` | The Sonus 100, its weekly history, Chart Administration and Moments (B7): audit, contract, as built and limits |

**Rules for this folder:**
- Only approved material is tracked here. Each file says what is still pending.
- Proposals, renders, measurements, reference artwork and font specimens stay in the ignored `_internal/expression/` folder. The approved bundled fonts live in `assets/fonts/` (B3 S2).
- No real artwork or personal data goes here; the repository is public.
- A design contract changes in the same commit as the decision that changes it.

**Status (2026-12-08):**
- Checkpoints A, B1 and B2 are reviewed and closed.
- B3 (themes and typography), B4 (shell), B5 (immersive profiles), B6 (immersive Now Playing and the Studios) and B7 (Sonus 100, historical charts, Moments and Chart Administration) are implemented locally, pending the full regression at the pre-merge gate and device QA. See `DECISION_REGISTER.md`.
