# Sonus 1.7: missing file identity repair (pkg12)

## Problem
- Recovery's "relink audio" builds `LibraryImportService` without a `FileIdentityService`.
- The bindings it creates have no `audio_signature`, `audio_full_hash`, `signature_version`, `file_size_bytes` or `modified_at`.
- Libraries never rescanned since migration 43 are in the same state, because that migration added the columns without a backfill.
- Without an identity, `TrackSourceResolver` trusts no cache key. Analysis then stays session-only, and the transition planner and loudness levelling get no facts.
- Full evidence: `test_runs/2026-12-16-sonus-1-7-device-qa/gap-investigation/IDENTITY_FINDINGS.md`.

## Fix: lazy first-sight baseline
`BindingIdentityBaseline` (`lib/features/import/application/services/binding_identity_baseline.dart`) records the identity of one binding that has none. It is the same "first sight" a library scan takes, using the shared `FileIdentityReading.read`. That code was extracted from `FileIdentityService` and is not duplicated.

**What it does**
- Reads the file at the binding's path read-only: signature, full SHA-256 of the audio, size, time and tag fingerprint.
- Writes only those columns, in one guarded update:
  `WHERE id = ? AND song_id = ? AND file_path = ? AND audio_signature IS NULL`.

**When it writes nothing**
- The file is missing, unreadable, not permitted or not MP3.
- The file has no reported modification time.
- The file's size or time changed between before and after the read.
- Another song's binding already holds the same signature or full hash.
- A restore is running, or one started during the read (checked by the restore generation).
- The binding was re-pointed, removed or given an identity meanwhile.

**What it never touches**
- Songs, tags, lyrics, history, charts, reviews and the sync outbox.
- `song_id`, `updated_at` and the file itself.

**Where it runs**
- Only the analysis service's resolver (`deviceTrackAnalysisService`) is given the baseline. The scheduler asks it for the current and next songs only.
- The planner, levelling and Audio Lab resolvers stay read-only. They see the identity on their next resolve.
- The cost is one extra full read of each played restored song, once.

## Decisions
- **No eager baseline in Recovery.**
  - Hashing every relinked file would turn a relink of about 45 s into roughly 5–10 minutes of I/O for about 1,000 files. That costs battery and time for songs that may never be played.
  - Recovery's relink contract ("no metadata change, nothing queued for sync") stays as it is.
  - The lazy path covers exactly the songs that need analysis.
- **No bulk backfill job.** It is not needed for correctness. If wanted later, it can loop the same `record` call over `audio_signature IS NULL` bindings: that is idempotent, and resumable because finished rows drop out.
- **Stricter than the scan on duplicates.** The scan's first sight writes even when another song shares the audio. The baseline does not: such a song stays session-only until a library scan's identity rules decide.

## Idempotence and failure
- A recorded binding is no longer a candidate, so a second call does not open the file.
- Every failure returns before the single-row write, which runs in one transaction. An interrupted repair leaves the binding as it was, and the next play retries.

## Tests
- `test/features/import/application/services/binding_identity_baseline_test.dart`
- `test/features/player/application/services/track_analysis/track_analysis_identity_repair_test.dart`
- `test/features/recovery/application/services/recovery_relink_identity_repair_test.dart`: a real Recovery relink on real files, then analysis is stored and reused.

## QA phone check
Play two songs to completion, about 3 s past the settle delay. Then, on a pulled copy of the QA database:

```sql
SELECT count(*), sum(audio_signature IS NOT NULL), sum(file_size_bytes IS NOT NULL)
  FROM media_file_bindings;                        -- the second and third counts grow by 2
SELECT song_id, signature_version, file_size_bytes, modified_at
  FROM media_file_bindings WHERE audio_signature IS NOT NULL;  -- the two played songs
SELECT count(*) FROM audio_analysis;              -- at least 2, keyed by those signatures
```

- The counts of `songs`, `playback_sessions`, `qualified_plays`, `chart_*` and `sync_outbox` change only through ordinary listening.
- Replaying either song later is answered from the cache, with no new decode logged.
