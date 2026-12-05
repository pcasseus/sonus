# Fraunces (bundled for App Update 1.4 Homecoming)

- Licence: SIL Open Font License 1.1, `OFL.txt` (shipped with these files). No Reserved Font Name is
  declared. Copyright 2018 The Fraunces Project Authors (https://github.com/undercasetype/Fraunces).
- Source: Google Fonts repository, `ofl/fraunces` (upstream https://github.com/undercasetype/Fraunces,
  commit d6d385783609ceb11ac0f220f3abd9f1631c8a36 per its METADATA.pb), retrieved 2026-12-04.
- Unmodified. Only the file names are shortened:
  - `Fraunces-VF.ttf` <- `Fraunces[SOFT,WONK,opsz,wght].ttf`
  - `Fraunces-Italic-VF.ttf` <- `Fraunces-Italic[SOFT,WONK,opsz,wght].ttf`
- SHA-256:
  - `177ff6c0f14e5550a3c624247cd1189611d4eb65d000b14944c63d967958abbb  Fraunces-VF.ttf`
  - `b24448c43702fac4ee856781d461a0dfba8d8e594b6e8e190234b75fed2c0e01  Fraunces-Italic-VF.ttf`
  - `bdf4c22802eaf804f998195871c6b8938aac2ac14b2d78a8bd66a6f1eced833b  OFL.txt`
- Why the variable files: the masthead uses weight 900 at optical size 144 and the cover names weight
  800 italic at optical size 72, both with SOFT 0 and WONK 0, exactly as reviewed. Static instances
  would mean generating new font files (a modification) or using upstream statics with different
  defaults. These two files are the only ones bundled.
- The licence is shown on the app's licences page (`registerHomecomingFontLicenses`, called from
  `main`).
