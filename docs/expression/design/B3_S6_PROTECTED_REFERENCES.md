# B3 S6: protected reference updates (EXPR-B3-LEGACY-THEMES)

Re-recorded 2026-12-08 on `app-update-1.5` after the S6 merge, the S7 covers and the
typography weight fix (2141f45). Approval: EXPR-B3-LEGACY-THEMES (modernize the nine
historical themes; keep identifiers, preferences, the responsive roster composition,
Concrete & Spray's Revision 9 colours and Y2K Replay's chrome).

## Review before re-recording

- Every protected scenario was rendered exactly as its baseline test does and compared
  pixel by pixel with the old reference (`test/visual_lab/expression_b3/legacy_themes_diff_lab_test.dart`).
- Every area changed beyond the protected tolerance (8/255) was located and classified:
  - **Monochrome (roster, home, navigation, now playing):** secondary text uniformly
    10/255 lighter; glyph positions identical (3x crops reviewed).
  - **Every other scenario:** isolated grain pixels on the page background, at most
    14/255.
  - Nothing else: largest change anywhere 14/255.
- The first review found the time labels and Queue/Lyrics on Now Playing (Monochrome)
  shifted 1-2 px (change up to 216/255): named faces had flattened Material's medium
  label weight to regular. That was a typography defect, not an approved treatment. It
  was fixed in 2141f45 before anything was re-recorded; afterwards the largest change
  there is 10/255.
- **Not changed:** High contrast (identical), Now Playing outside Monochrome
  (identical), all geometry (the four geometry.json records and the roster, home,
  navigation and playback geometry tests are unchanged and pass), roster layout and
  composition.
- After re-recording, the same lab reports 33 of 33 images identical to fresh renders.

## Changed references (24 of 33)

| Reference | Pixels changed | Beyond 8/255 | Max change | Rationale |
|---|---|---|---|---|
| `roster/s26_track.png` | 0.23% | 0.00% | 8 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `roster/s26_no_track.png` | 0.21% | 0.00% | 7 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `roster/s26_monochrome.png` | 7.06% | 0.20% | 10 | Monochrome secondary text #B3B3B3 -> #BDBDBD (about 10/255 lighter, contrast on black 10.0:1 -> 11.2:1); surfaces #111111/#1C1C1C -> #0E0E0E/#1A1A1A; divider #2A2A2A -> #2C2C2C |
| `roster/s26_text_1_3.png` | 0.30% | 0.00% | 8 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `roster/360x780_track.png` | 0.25% | 0.00% | 8 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `roster/412x915_track.png` | 0.25% | 0.00% | 7 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/s26_track.png` | 0.83% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/s26_no_track.png` | 0.77% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/s26_monochrome.png` | 8.68% | 0.46% | 10 | Monochrome secondary text #B3B3B3 -> #BDBDBD (about 10/255 lighter, contrast on black 10.0:1 -> 11.2:1); surfaces #111111/#1C1C1C -> #0E0E0E/#1A1A1A; divider #2A2A2A -> #2C2C2C |
| `home/s26_text_1_3.png` | 1.00% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/360x780_track.png` | 0.90% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/412x915_track.png` | 0.65% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/s26_scrolled_track.png` | 0.59% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `home/s26_scrolled_no_track.png` | 0.64% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/s26_track.png` | 1.21% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/s26_no_track.png` | 1.21% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/s26_monochrome.png` | 6.99% | 0.19% | 10 | Monochrome secondary text #B3B3B3 -> #BDBDBD (about 10/255 lighter, contrast on black 10.0:1 -> 11.2:1); surfaces #111111/#1C1C1C -> #0E0E0E/#1A1A1A; divider #2A2A2A -> #2C2C2C |
| `navigation/s26_text_1_3.png` | 1.29% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/360x780_track.png` | 1.22% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/412x915_track.png` | 1.10% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/s26_text_2_0.png` | 1.17% | 0.00% | 14 | Concrete & Spray grain now drawn once in the page backdrop (expressive theme) instead of per surface; single grain pixels, palette unchanged (Revision 9) |
| `navigation/s26_monochrome_no_track.png` | 0.46% | 0.17% | 10 | Monochrome secondary text #B3B3B3 -> #BDBDBD (about 10/255 lighter, contrast on black 10.0:1 -> 11.2:1); surfaces #111111/#1C1C1C -> #0E0E0E/#1A1A1A; divider #2A2A2A -> #2C2C2C |
| `now_playing/s26_monochrome.png` | 59.09% | 0.21% | 10 | Monochrome secondary text #B3B3B3 -> #BDBDBD (about 10/255 lighter, contrast on black 10.0:1 -> 11.2:1); surfaces #111111/#1C1C1C -> #0E0E0E/#1A1A1A; divider #2A2A2A -> #2C2C2C |
| `now_playing/s26_monochrome_high_contrast.png` | 1.22% | 0.00% | 4 | High contrast keeps its own palette; sub-threshold tone shift from the darker Monochrome surfaces only |

Unchanged (9): every `s26_high_contrast`, and Now Playing `s26_track`, `s26_text_1_3`,
`360x780_track`, `412x915_track`, `s26_text_2_0`.

## Other approved updates

- **Theme equivalence fixture:** `test/core/design/fixtures/theme_equivalence_pre_b2.json`
  (pre-B2 definitions) retired. It is replaced by `theme_equivalence_post_b3_s6.json`: the
  same 1,755-spec matrix, hashed from the modernized themes, so future engine work is held
  to S6.
- **Protected manifest:** recorded under EXPR-B3-LEGACY-THEMES.
