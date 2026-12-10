# Imports and Import Review (EXPR-1.5-ACCEPTANCE items 13, 14, 39)

App Update 1.5 Expression, acceptance refinement. Branch `acc-imports`.

## Item 13: the review queue follows current metadata

### What was wrong

`song_import_reviews` rows got their reasons once, at import time, from the
file's raw metadata (`AtomicLibraryImporter._deriveReviewReasons`). The only
automatic re-check was the startup duration cleanup. Track Studio
(`TrackProfileEditingService`) and Release Studio
(`AlbumProfileEditingService`) never touched review rows, and the queue never
read the provenance they write to `metadata_field_states`. A song corrected in
either studio stayed in the queue until it was saved again from the review
page.

### What changed

`ImportReviewCleanupService` (the startup duration cleanup, generalised; no
parallel mechanism) gained `reconcile()`. It judges every unresolved review
against the song, artist and album rows as they are now and their
provenance, with the pure rules in `ImportReviewReconciliationRules`.

| Reason | Kind | Clears when |
| --- | --- | --- |
| `unknownArtist` | missing | the song's primary artist is no longer named Unknown Artist |
| `unknownAlbum` | missing | the song's album is no longer titled Unknown Album |
| `missingTrackNumber` | missing | the song's track number is above 0 |
| `missingDuration` | missing | the song's duration is above 0 |
| `fallbackMetadata` | uncertain | title, artist and album are each user-confirmed, or recorded as read from the file's own tags; at least one must be user-confirmed |
| `ambiguousArtistCredit` | uncertain | the song's credits or its primary artist were user-confirmed |
| `looseFolder` | uncertain | the song's album or edition was user-confirmed (the user placed it) |
| `alternateRecording` | uncertain | never automatically (see below) |
| `tagsNameAnotherRelease` | uncertain | never automatically (see below) |

"User-confirmed" means `manual` or `confirmed` authority in
`metadata_field_states` (written by Track Studio, Release Studio, Artist
Studio and the review page), recorded no earlier than the review's
`created_at`: a confirmation made before the song was flagged cannot answer
the review. For `fallbackMetadata` the album also counts as confirmed when
the album's own title was user-confirmed (a Release Studio rename), and the
artist when the artist's name was (an Artist Studio rename).

Missing reasons clear on the value alone, whoever supplied it. Uncertain
reasons clear only on a user confirmation of the fields they are about, so an
unrelated edit (lyrics, genre, disc number, artwork) never clears them.
`external` (MusicBrainz) authority is not a user confirmation.

Only the reasons that no longer apply are removed; the others stay and the
song stays in the count. `resolved_at` is set only when no reason is left.
Each cleared reason is appended to the review's `review_payload` JSON under
`clearedReasons` (`reason`, `clearedAt`, `basis`: `fieldPresent` or
`userConfirmed`), so the history survives without a schema change; older app
versions ignore the new key, and unknown entries are skipped on read. Review
rows are never deleted, and no song id, artist or album identity, or metadata
value is changed to clear the queue. Nothing is mass-dismissed.

Write safety is the duration cleanup's: the listing (one bulk evidence read,
`ImportReviewEvidenceDao.findForUnresolvedReviews`, three indexed queries
however long the queue is) only nominates candidates; each candidate is
re-read and decided in its own short transaction that participates in
restore admission. A restore stops the pass. A second pass over an unchanged
library writes nothing. Concurrent calls coalesce.

### When it runs

- At startup, in place of the duration-only cleanup, after duration repair
  (`runStartupDurationMaintenance`).
- After every library edit: Track Studio, Release Studio and Artist Studio
  save through `SyncMutationTransactionRunner`, which sends
  `LibraryChangeKind.libraryEdited`; `ImportReviewReconciliationTrigger`
  (created by `ImportScope`) settles a burst into one pass over the whole
  queue, so a Release Studio edit reaches every song on the release.
- Before the queue is read: `ImportReviewService.countUnresolved()` and
  `getUnresolved()` reconcile first (a failure never blocks the read). The
  Imports page "N items need review" card, the review page and Settings'
  library overview therefore show the current count. The Imports page also
  reloads its count on `libraryEdited`.

The review page: an album edit made from the review page can now fix the
current song's last reason (an Unknown Album renamed); the song then leaves
the list and the snackbar says "Album details updated." instead of "This
song still needs review." If reconciliation resolved a song after the page
listed it, saving it from the page still applies the edit and leaves the
review resolved, instead of failing.

### Reasons left for the review page, and why

- `alternateRecording`: the decision is "same recording (merge) or a
  different one (keep)". The library has no field whose provenance records
  that decision. A version label or characteristic set by the user is
  suggestive but is not an answer to this question, so it is not used.
- `tagsNameAnotherRelease`: raised because the file's tags name another
  artist or release and the song was not moved automatically, often
  *because* a value was already set or confirmed in Sonus. A user
  confirmation therefore cannot be told apart from the one that caused the
  reason, and the review row does not record when this reason was added
  (it can be appended to an older review), so the `created_at` guard cannot
  separate them either.

### Real-data dry run

A copy of the phone database backup of 2026-12-08
(`phone_backups/2026-12-08-final-polish-postcheck/...`, `before-db-a.db`,
schema v50) was copied into the evidence folder and opened read-only; a
Python script mirroring the rules above counted what reconciliation would do.
Counts only.

| | Count |
| --- | --- |
| Review rows | 496 |
| Unresolved reviews | 353 (all `mixed` metadata source) |
| `fallbackMetadata` on unresolved reviews | 353 |
| `missingTrackNumber` on unresolved reviews | 348 |
| `missingTrackNumber` that would clear (track number now above 0) | 293 |
| `fallbackMetadata` that would clear | 0 |
| Reviews that would resolve | 0 |
| Reviews that would lose a reason but stay | 293 |
| Unresolved after reconciliation | 353 |

Why `fallbackMetadata` stays on all 353: for every one of these songs the
artist and album provenance is still `inferred` from the folder names (the
artist name of 351 songs' artists is `inferred`; 257 songs' album titles are
`external` from MusicBrainz, 96 `inferred`). Only 6 songs have a
user-confirmed title, and none has a user-confirmed artist or album after it
was flagged. Under the rule that uncertain reasons clear only on explicit
confirmation, these songs correctly remain. The 293 cleared track-number
reasons make the remaining reason honest ("Metadata guessed from file or
folder") instead of also claiming a missing track number.

### Needs the owner's decision

The queue will only shrink substantially once the user can confirm guessed
values explicitly. Options, none implemented:

1. Count a Track Studio save as confirming the title, artist and album shown
   even when unchanged (today only changed fields are recorded). Consequence:
   those fields become `manual` and stop following later tag changes
   automatically.
2. Count an accepted MusicBrainz match (`external`) as confirming the album.
   On the real data this alone resolves nothing (the artists are still
   guesses).
3. An explicit "Mark release as reviewed" action in Release Studio that
   writes `confirmed` provenance for every song on the release (one user
   action per release, not a mass dismissal).

## Items 14 and 39: compact contextual help

### Shared control

`lib/core/design/widgets/sonus_info_sheet.dart`:

- `SonusInfoButton`: a round 48 dp `IconButton` with
  `Icons.info_outline_rounded` in the theme's secondary text colour. Its
  screen reader label and its tooltip are both "About <topic>"; the tooltip
  is excluded from semantics so the label is announced once.
- `showSonusInfoSheet` / `SonusInfoSheet`: a modal bottom sheet with a drag
  handle, a title (a semantic header) and `SonusInfoSection`s (optional
  heading, body and illustration). It is a `DraggableScrollableSheet` over a
  `ListView`, as `showChartInfoSheet` is, so long help scrolls at 2x text; it
  uses `SonusTheme` text colours, so High Contrast applies; it opens without
  animation when motion is reduced (`motion.reduced`). Dismissed by drag,
  barrier tap or Back.

The charts' `showChartInfoSheet` and Pulse's "About these numbers" sheet are
unchanged; they could adopt the shared control later.

### What moved behind information buttons

Imports page (`imports_page.dart`):

- Page heading "Add music to Sonus" gains "About importing music": the
  import workflow (two ways to import, what Sonus reads, Import Review, saved
  folders, supported files). The one-sentence intro stays.
- "Import one song": the description shortens to "Choose a single MP3
  file." (the embedded-metadata sentence is in the workflow sheet).
- "Import a music folder": keeps its one-line description ("...using the
  Sonus folder structure.") and gains "About folder structure", whose sheet
  holds the folder structure (now drawn with folder and file icons instead of
  box-drawing characters, and read to screen readers as one sentence), the
  folder rules and "Only MP3 files are supported right now." The
  `ImportFolderStructureCard` at the bottom of the page is removed (its file
  became `import_help.dart`).
- "Saved music folders": the explanatory paragraph moves into "About saved
  music folders".

Import review page (`import_review_page.dart`, the one other import place):
the paragraph under "N songs need review" moves into "About metadata
review", which also explains the reasons and that songs corrected in Track
Studio or Release Studio leave the list by themselves.

Unchanged on purpose: the needs-review notice and its message, every error
card and message, the import result card, the progress card, the file
review sections' descriptions (they explain the decision being asked), the
device folder browser's one-line hint, and every snackbar.

### New wording for the owner to approve

The sheet titles and section headings ("About importing music", "Two ways
to import", "What Sonus reads", "Import Review", "Saved music folders",
"Supported files", "Folder structure", "Rules", "About saved music folders",
"About metadata review", "How to review", "Why a song is here", "Corrections
made elsewhere"), the new workflow and review paragraphs in
`ImportHelp`, and the snackbar "Album details updated." Existing sentences
were moved verbatim where possible.

### Evidence

`test/visual_evidence/imports_page_render_test.dart` renders the real page
with fixture services (one saved folder, 312 songs in review) at the S26
Ultra (384x832) and 360x780, at 1x and 2x text. Before and after PNGs are in
`test_runs/2026-12-08-acceptance-evidence/renders/imports_agent/`.

## Closure: "Mark release as reviewed" (EXPR-1.5-ACCEPTANCE-CLOSURE, imports)

Owner-approved direction (option 3 above, placed in Import Review): one
explicit, release-level confirmation of a release's artist and album
identity. Not a mass dismissal: one release per action, and there is no
"mark all releases".

### Where and what

- Import Review page, below the current song: a "This release" card (album
  title, album artist, "N songs from this release need review") with **Mark
  release as reviewed**. It shows only when at least one of the release's
  songs in the queue has an identity reason. For Unknown Album or Unknown
  Artist the button is replaced by "Name this album and its artist before
  marking the release as reviewed."
- The button opens a confirmation sheet listing the release, the exact
  values confirmed (Album, Album artist, Artist), and every song of the
  release in review with what happens to it: "Leaves Import Review",
  "Clears: ... / Stays in review: ...", or "Not changed. Stays in review:
  ..." for songs without an identity reason. A live summary counts songs
  leaving and staying. The sheet scrolls at 2x text with the buttons pinned.
- A release is an album (all its editions), keyed by album id.

### What it resolves

Only the reasons about the release's artist and album identity
(`ImportReviewReconciliationRules.releaseIdentityReasons`):

- `fallbackMetadata`: the confirmation settles the artist and the album.
  The title is a separate guess (from the file name); the reason clears
  only if the title is from the file's tags, user-confirmed, an accepted
  MusicBrainz recording, or the user switched on "Song titles are correct
  too" (default off) in the sheet. When only the title is left, the chip
  reads "Song title guessed from file name".
- `looseFolder`: the confirmation is a confirmed album placement.

Every other reason stays: missing track number or duration, unknown
artist or album (the action is unavailable then), ambiguous artist credit
(credits are not shown or confirmed in the sheet), possibly a different
recording, tags naming another release.

### Provenance

No schema change. Each affected review's `review_payload` JSON gains
`identityConfirmation` (confirmedAt, albumId, albumTitle, albumArtistId,
albumArtistName, artistId, artistName, and title only when titles were
included); each cleared reason is appended to `clearedReasons` with basis
`releaseReviewed`. Older versions skip the unknown basis and key. Review
rows are never deleted. Nothing else is written: no song, artist or album
value, no `metadata_field_states` row (so no sync record and no change to
how later tag edits or MusicBrainz lookups treat the fields), no listening
history or play count. The confirmation counts in later reconciliation only
while the song is still by that artist on that album (so a release
confirmed without titles finishes when the title is later fixed in Track
Studio, and stops counting if the song is moved).

The write is one transaction with restore admission. It re-reads the
release and refuses (writing nothing) if the album title or artist, the
songs in review, their titles, artists or reasons differ from what the
sheet showed. A repeated confirmation writes nothing.

### MusicBrainz

The identity workflow records an applied MusicBrainz match in
`metadata_field_states`: Artist, Release and Track Studio's search writes
`external` / `musicBrainz` with `musicbrainz:artist:<id>`,
`musicbrainz:release-group:<id>` or `musicbrainz:recording:<id>` (only on a
user's apply; nothing applies MusicBrainz automatically), and a reviewed
match writes `confirmed` / `review` (already a user confirmation). The
reconciler now treats an `external` MusicBrainz value with a well-formed
identifier, applied after the song was flagged, as settling that field
(album, artist or title) of `fallbackMetadata`. It is not itself a user
confirmation of the song, so it never resolves a review alone; at least one
user confirmation (including a release confirmation) is still required.

### "Song titles are correct too" (owner decision, 2026-12-09)

Kept, as an opt-in. It is **off by default** and never turns itself on.
The switch is shown only when a song's title is still a guess.

Its explanation says what the owner is vouching for, with the count
(wording APPROVED by the owner 2026-12-09, W-I-31, AR-14):

> Turn on only if you have checked them: you confirm that the guessed
> titles of N songs below are correct. Leave it off if a title still needs
> fixing.

With 1 song, the singular is used ("the guessed title of 1 song below is
correct").

What the switch does and does not change:
- Guessed titles are never cleared automatically.
- Without the switch, those songs stay in review with "Song title guessed
  from file name".
- Unresolved flags for other reasons stay, and so does provenance.
- With the switch on, the payload records basis `releaseReviewed`
  including titles.

### Track Studio saves

Unchanged: a Track Studio save records provenance only for fields it
changes, so saving without changes confirms nothing (tested).

### Real-data dry run

Read-only (`mode=ro&immutable=1`) on a copy of the 2026-12-08 audit copy
(`test_runs/2026-12-09-closure-evidence/imports/dryrun/`; script and output
there; source and copy hashes unchanged).

| | Count |
| --- | --- |
| Unresolved reviews | 353 |
| Releases with reviews | 26 (none Unknown Album or Unknown Artist) |
| Resolve if every release is confirmed, artist and album only | 6 |
| Resolve if every release is confirmed with "Song titles are correct too" | 298 |
| Remain with titles included | 55, all for missing track number (YHLQMDLG 18, Under The Mistletoe 15, X 100PRE 14, OASIS 8) |
| Album titles from an accepted MusicBrainz match | 257 (255 applied after the song was flagged) |
| Artist names or song titles from MusicBrainz | 0 |
| Reviews MusicBrainz resolves on its own | 0 |

Artist and album only resolves just the 6 songs whose title the user
already set: 347 of 353 titles are guessed from file names. MusicBrainz
settles the album of 255 songs but changes no count, because the release
confirmation already confirms the album and no title has a MusicBrainz
recording match.
