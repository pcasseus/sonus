# Moments scenario inventory (Sonus 1.6 audit)

Branch audited: `app-update-1.6` (read-only audit, 2026-12-11). Scope: every Moments scenario that exists in code today, how it flows from listening/finalization to a persisted event, to a feed story, to a Homecoming "Music Headlines" item; and how a third editorial account, **Sonus Base** (statistics: chart battles, records, record watch, forecasts, comparisons, by-the-numbers), would plug in.

Method: exhaustive enumeration, not sampling. Every value of `ChartMomentEventType` (38), `MomentFamily` (62), `AllTimeAchievementType` (17), `ArtistDominanceKind` (3), `DominanceContextKind` (8), `MilestoneRecordKind` (5), `NewReleaseDebutKind` (2), `MomentPublisher` (2), `MomentCategory` (5), `ChartMomentScope` (3) and every catalog line id (Appendix A, generated from the source) is listed. Test references were found by searching `test/` for `MomentFamily.<x>` / `ChartMomentEventType.<x>` (and `"family": "<x>"` in the JSON goldens).

Related design records already in the repo: `docs/expression/design/MILESTONE_PERSISTENCE.md`, `docs/expression/design/MOMENTS_MILESTONES.md`, `docs/expression/design/CHARTS_EDITORIAL.md`.

---

## 1. Architecture overview

### 1.1 Pipeline at a glance

```
QualifiedPlay rows ──► AllTimeMomentService.record()  (all-time / "career" scope, per play)
                          │  AllTimeHistoryReplay.run() → AllTimeAchievement → ChartMomentEvent(scope: allTime)
                          │  _artistEvents() → artistBecomesTopArtist / artistStreamMilestone
                          │  _MilestoneRecords.events() → editionTrackMilestone / editionComplete / artistFastestToStreams
                          ▼
Completed chart week ─► ChartFinalizationService._detectFinalizedMoments()  (weekly / "finalized" scope)
                          │  ChartMomentFinalizedDetector, ChartMomentArtistAchievementDetector,
                          │  ChartMomentArtistDominanceDetector, ChartMomentArtistJointControlDetector,
                          │  ChartMomentMilestoneDetector
                          ▼
             chart_moment_events  (INSERT … ON CONFLICT(deduplication_key) DO NOTHING; never updated)
                          │
                          ▼  ChartMomentFeedPager (paged, newest first) → OfficialChartMomentRepository (correction effects)
             ChartMomentFeedAggregator.aggregate() → ChartMomentFeedItem (one group per play / entity-week / artist-week)
                          ▼
             MomentEditorialDesk.compose()
                ├─ MilestoneRecordStories.split/plan/write (1.5 records, always Sonus Daily)
                ├─ refined? MomentStoryPlanner.plan()  :  MomentFamily.of() (legacy)
                ├─ MomentChronicle.revise()/write()    (all-time stories after chronicleFromUtc)
                ├─ DevelopingStories (same-day repeated climbs → one story)
                ├─ NewReleaseDebutDesk.rewordingFor() (re-words debut stories)
                └─ _write(): publisher + headline variant + body + kicker + status + visual
                          ▼
             List<MomentStory> (newest first)  ─►  MomentStoryWordings.told() (kept words win)
                          │                        ChartsController._keepWordings() → moment_story_wordings
                          │                        ChartsController._publishNewReleases() → new_release_debut_publications
                          ▼
   Charts → Moments feed (MomentPostCard / moment_feed_cards / MomentStoryPage / MomentsArchivePage)
   Homecoming → ChartsControllerMomentsReader.read() → HomeHeadlinesAdapter.headlines() → MusicHeadlinesSection
```

### 1.2 Producers (where events are created)

| Producer | File | Scope written | Called from | Status in production |
|---|---|---|---|---|
| `AllTimeMomentService.record({required DateTime referenceLocal, ChartMomentRules rules})` | `lib/features/charts/application/services/all_time_moment_service.dart` | `allTime` | `ChartsController._load(finalizeCompletedWeeks: true)` after weekly finalization | **Active.** The main source of new Moments. Replays the full play history every pass; tells only from `_storiesFrom()` = max(start of last chart week, `activationUtc` = 2026-10-25 UTC), further cut by the deletion cutoff (`momentsCutoff`) and correction provenance (`ProvenanceMomentGuard` / `CorrectionMomentGuard`). |
| `AllTimeHistoryReplay.run(...)` | `lib/features/charts/domain/services/all_time_history_replay.dart` | (pure) | `AllTimeMomentService._eventsFor` / `_artistEvents` | Emits `AllTimeAchievement` with `deduplicationKey(chartType)`. Constants: `peakZones [50,25,10,5,3,2]`, `thresholdZones [75,50,40,30,25,20,15,10,5,3,2]`, `chronicleZones [50,25,20,15,10,5,3]`, `bigClimbPlaces 15`, `reentryAbsence 7 days`, `exitMinimumDays 1`. |
| `ChartFinalizationService._detectFinalizedMoments(ChartSnapshot)` | `lib/features/charts/application/services/chart_finalization_service.dart` | `finalized` | `finalizeCompletedWeeks()` → `_reconcileType()`; written atomically with the snapshot via `ChartWeekFinalizer.finalizeWeek(snapshot:, moments:)` (SqliteChartRepository) or `ChartMomentRepository.publishFinalizedForWeek` | **Retired for new weeks.** `ChartsScope` passes `momentsActivationWeekStartUtc = 2026-09-27` and `weeklyMomentsRetiredFromWeekStartUtc = ChartsScope.weeklyMomentsRetiredFromLocal = DateTime(2026,12,6)` (EXPR-1.5-FINAL-POLISH). Weeks starting on/after 2026-12-06 produce **no** weekly Moments; stored ones remain and are still told. |
| `ChartMomentFinalizedDetector.detect` | `domain/moments/chart_moment_finalized_detector.dart` | `finalized` | finalization | thresholds `[200,100,75,50,40,30,25,20,15,10,5,3,2,1]` |
| `ChartMomentArtistAchievementDetector.detect` | `domain/moments/chart_moment_artist_achievement_detector.dart` | `finalized` | finalization (artist-attributed snapshot) | thresholds = finalized thresholds minus 1 |
| `ChartMomentArtistDominanceDetector.detect` | `domain/moments/chart_moment_artist_dominance.dart` | `finalized` | finalization when `_dominanceApplies` (dominance start recorded) | songs only |
| `ChartMomentArtistJointControlDetector.detect` | `domain/moments/chart_moment_artist_joint_control.dart` | `finalized` | finalization when joint-control start recorded and song credits available | songs only |
| `ChartMomentMilestoneDetector.detect` | `domain/moments/chart_moment_milestone_detector.dart` | `finalized` | finalization, per entry | `weekMilestones [1,2,5,10,20,25,50,75,100]`, `streamMilestones [10,25,50,100,250,500,1000,2500,5000,10000]` |
| `EditionMilestoneDetector.detect` / `ArtistFastestRecordDetector.detect` / `StreamThresholdReaches.atMilestones` | `domain/moments/edition_milestone_detector.dart`, `artist_fastest_record_detector.dart`, `stream_threshold_reaches.dart` | `allTime` | `AllTimeMomentService._MilestoneRecords.events` | Active from `milestoneRecordsFromUtc`; held while `MomentRecordsHold.shared.held`. Thresholds = open-ended song cadence (`StreamMilestoneCadence.isOpenEndedSongMilestone`: 25, 50, then every 50). |
| `LiveChartMomentService.load` + `ChartMomentLiveDetector.detectRankTransition` | `application/services/live_chart_moment_service.dart`, `domain/moments/chart_moment_live_detector.dart` | `live` | **Not wired anywhere in `lib/`** (only `test/.../live_chart_moment_service_test.dart`) | **Dormant.** Even if live rows existed, `MomentFamily.of`, `MomentStoryPlanner.plan` and `NewReleaseDebutStart.applies` all return nothing for `ChartMomentScope.live`. |

Song stream milestone lists (`AllTimeMomentService`): `songStreamMilestones [25,50,100,250,500,1000,2500,5000,10000]` before the cadence start, `songStreamMilestoneCadence(fromUtc)` (25, 50, every 50, no end) after it; `releaseStreamMilestones [50,100,250,500,1000,2500,5000,10000,25000]`; `artistStreamMilestones [100,250,500,1000,2500,5000,10000,25000]`.

### 1.3 Persistence

**`chart_moment_events`** (`DatabaseTables.chartMomentEvents`; `ChartSchema.createChartMomentEvents` in `lib/core/database/schema/chart_schema.dart`). Columns:

`id TEXT PK`, `deduplication_key TEXT NOT NULL UNIQUE`, `user_id`, `source_id`, `chart_type` (`songs`|`albums`), `scope` (`live`|`finalized`|`allTime`), `event_type TEXT` (enum **name**, no CHECK list), `entity_id`, `entity_title`, `entity_artist_id`, `entity_artist_name`, `entity_album_title`, `related_entity_id/_title/_artist_id/_artist_name/_album_title` (all-or-nothing CHECK), `week_start_utc`, `week_end_utc` (CHECK end > start), `occurred_at`, `created_at`, `previous_rank`, `current_rank`, `threshold`, `previous_peak_rank`, `current_peak_rank` (each CHECK 1..200), `qualified_stream_count`, `milestone_value` (CHECK >= 0). Indexes: `idx_chart_moment_events_occurred (occurred_at DESC, id DESC)`, `_type_week (chart_type, week_start_utc, occurred_at DESC)`, `_entity (entity_id, occurred_at DESC)`, `_user (user_id, occurred_at DESC)`. No foreign keys (removing a library row never deletes published history).

Domain model: `ChartMomentEvent` (`domain/moments/chart_moment_event.dart`); row mapping `ChartMomentEventRowMapper` (`data/mappers/chart_moment_event_row_mapper.dart`) — `tryFromRow` **skips unknown `event_type` names** (App Update 1.1+); Sonus 1.0 used a strict `values.byName` and fails the whole feed on an unknown name. DAO `ChartMomentEventDao.insertIgnoreDuplicate` (`data/daos/chart_moment_event_dao.dart`): `INSERT … ON CONFLICT(deduplication_key) DO NOTHING`. Repository contract `ChartMomentRepository` (`domain/repositories/chart_moment_repository.dart`): `saveAll`, `publishFinalizedForWeek` (writes nothing if the week already has finalized Moments), `getById`, `getRecent`, `getPage(before:, limit:)`; implementation `SqliteChartMomentRepository`, wrapped by `OfficialChartMomentRepository` (applies chart-correction retractions/reinstatements/revised facts; re-earned ids `<key>|reearned|<correctionId>`).

Columns are overloaded to avoid schema changes (compatibility with older builds):

| Sub-scenario | Stored as | Discriminator |
|---|---|---|
| Daily #1 hold (1.1) | `rankSame`, scope `allTime`, threshold 1, rank 1→1 | `source_id` starts with `day:` (`ChartMomentEvent.dailyHoldSourcePrefix`); `milestone_value` = consecutive days |
| Artist dominance (1.2) | `artistSimultaneousThresholdSongs`, scope `finalized` | `source_id` = `dominance:<kind>:<tier>:<contextToken>:<snapshotId>` (`ArtistDominance.sourceIdFor`) |
| Joint control (1.2) | `artistSimultaneousThresholdSongs`, scope `finalized`, one row per artist | `source_id` = `joint:<positions>:<partnerArtistId>:<snapshotId>` (`ArtistJointControl.sourceIdFor`) |
| Milestone records (1.5) | new types `editionTrackMilestone`, `editionComplete`, `artistFastestToStreams` | key segments `trackMilestone` / `exclusiveTrackMilestone` / `editionComplete` / `exclusiveComplete`; `milestone_value` = N; `qualified_stream_count` = track count (editions) or elapsed seconds (speed); `threshold` NULL (CHECK 1..200 cannot hold open-ended N). Read back by `MilestoneRecordFact` |

Other Moments tables:
- **`moment_rule_starts`** (`name TEXT PK`, `from_utc TEXT`) and **`moment_story_wordings`** (`story_key PK`, `story_id`, `family`, `event_keys` JSON, `occurred_at`, `publisher` (enum name), `variant_id`, `headline`, `body`, `kicker`, `status`, `captured_at`): `MomentRecordsSchema.create` in `lib/core/database/schema/moment_records_schema.dart` (DB v52, Stage 2).
- **`new_release_debut_publications`** (`NewReleasePublicationSchema`, `lib/core/database/schema/new_release_publication_schema.dart`, DB v48): one row per song, written once; kept in local backups; **not synced**.

### 1.4 Event identity / dedup keys

`id == deduplication_key` for every producer. Formats:

| Producer | Key format |
|---|---|
| Live detector | `moment:live:<chart>:<weekStartMs>:<entityId>:<sourcePlayId>:<eventType>:<threshold or ->:<prevRank or out>:<curRank or out>` |
| Finalized detector | `moment:finalized:<chart>:<weekStartMs>:<entityId>:<snapshotId>:<eventType>:<threshold or ->:<prev or out>:<cur or out>` |
| Milestone detector (weeks/streams) | `moment:finalized:<chart>:<weekStartMs>:<entityId>:<snapshotId>:<eventType>:<threshold or ->:<milestoneValue>` |
| Artist achievement detector | `moment:finalized:<chart>:<weekStartMs>:<artistId>:<entityId>:<snapshotId>:<eventType>:<threshold>:<milestoneValue>:<prevPeak>:<curPeak>` |
| Dominance | `moment:finalized:songs:<weekStartMs>:<artistId>:dominance:<kind>:<tier>:<snapshotId>` (context deliberately **not** in key) |
| Joint control | `moment:finalized:songs:<weekStartMs>:<artistId>:joint:<positions>:<partnerId>:<snapshotId>` |
| All-time achievements | `AllTimeAchievement.deduplicationKey(chart)` = `alltime|<songs/albums>|<AllTimeAchievementType.name>|<entityId>|<disc>`; disc = '' (debut, top100Entry, numberOne, career*), `<zone>` (newPeak, thresholdEntry), `<playId>` (reentry, returnsToNumberOne, bigClimb, hot100Return, hot100Exit, chartExit, numberOneDay), `<milestone>` (streamMilestone), `<zone>|<playId>` (thresholdReturn) |
| Artist ranking | top artist: `alltime|artists|topArtist|<artistId>|<playId>`; artist streams: `alltime|artists|streamMilestone|<artistId>|<N>` |
| Edition records | `alltime|editions|trackMilestone|<editionId>|<N>|<ordinal>`, `…|exclusiveTrackMilestone|…`, completion `alltime|editions|editionComplete|<editionId>|<N>` / `…|exclusiveComplete|…` |
| Speed record | `alltime|artists|fastestToStreams|<artistId>|<N>|<songId>` |

Story identity (not persisted as rows, but used for wording keys and "last seen"): feed group id `moment-feed:<scope>:<chart>:<weekStartMs>:<groupKey>` where groupKey is `artist:<artistId>` (artist-level simultaneous/dominance rows), `entity:<entityId>` (finalized), `source:<playId>` (all-time: everything one play achieved is one group), else `entity:<id>:source:<sourceId>`. Planned stories append `#<kind>` (`#entry`, `#number-one`, `#career`, `#hot-100`, `#top-10`, `#top-<N>`, `#thresholds`, `#peak`, `#peak-match`, `#weeks`, `#gainer`, `#bu-climb`, `#hot-100-run`, `#hot-100-jump`, `#bu-fall`, `#hot-100-exit`, `#climb`, `#top-artist`, `#milestone`, `#dominance`, `#roundup`), chronicle stories `#chronicle-<hold|chart-exit|hot-100-exit|hot-100-return|move>`, milestone records `#record:<eventKey>`, developing stories `moment-developing:<chart>|<zone>|<entityId>|<localDay>`. New-release story key `new-release-debut:<chart>:<songId>`. Wording key `MomentStoryWording.keyFor(storyId)` = `w1:<sha256(storyId)>`.

### 1.5 Account attribution (Sonus Daily vs PulsePop)

`enum MomentPublisher { sonusDaily('Sonus Daily', '@sonusdaily'), pulsePop('PulsePop', '@pulsepop') }` — `lib/features/charts/presentation/editorial/moment_publisher.dart`. The account is decided at story-composition time (presentation layer), **never stored on the event**; it is persisted only in `moment_story_wordings.publisher` once a story is shown.

Decision order in `MomentEditorialDesk._write(...)` (`moment_editorial_desk.dart`):
1. `family == songStreamMilestone && rules.opensMilestoneCadence(occurredAt)` → **PulsePop** (App Update 1.5).
2. Story under refined rules (`facts.refined`, i.e. `rules.catalogVersionFor(...) != null`) → `MomentEditorialDesk.publisherFor(MomentFamily)` (exhaustive switch, by story character).
3. Legacy rules → FNV-1a `_hash('<itemId>|publisher').isEven ? sonusDaily : pulsePop` (a binary split; must not change or legacy stories change voice).
4. Candidates are filtered to that publisher's lines that `fit(facts)`; if none fit, **any** fitting line is used and the story's publisher becomes that line's publisher (`publisher: variant.publisher`). If nothing fits, a `neutral-<family>` line in the chosen voice.

Other writers: `MomentChronicle.write` (per-line publisher: holds/exits Sonus Daily, Hot 100 return PulsePop, chart move PulsePop if a first Top-10-or-better zone or 10+ places, else Sonus Daily); `MilestoneRecordStories` (`MilestoneRecordHeadlines.publisher = sonusDaily`, constant); `_writeDeveloping` (hash split); new-release debuts use the family's publisher (refined: songDebut/songBubblingUnderDebut → Sonus Daily, songDebutTop10/songDebutNumberOne → PulsePop).

Whether refined rules are active at all: `MomentRulesActivation.buildApproved = bool.fromEnvironment('SONUS_MOMENTS_REFINED_APPROVED')`. Without the define, `activatedAtUtc` is never set and everything except chronicle, device-polish, dominance, joint control, new releases, cadence and milestone records (each with its own start) follows legacy rules.

### 1.6 Rule activation / rule starts (no historical replay)

`ChartMomentRules` (`domain/moments/chart_moment_rules.dart`) carries write-once start instants: `activatedAtUtc`, `catalogStarts: List<RefinedCatalogStart>`, `devicePolishFromUtc`, `chronicleFromUtc`, `newReleaseDebutsFromUtc`, `milestoneCadenceFromUtc`, `milestoneRecordsFromUtc` (+ `currentCatalogVersion = 1`). Predicates: `appliesTo({scope, occurredAt, weekStartUtc})` (boundary = play instant for allTime, week start for live/finalized), `catalogVersionFor(...)`, `chronicles(occurredAt)`, `statesClimb`, `tellsEveryChartEvent`, `opensMilestoneCadence`.

`MomentRulesActivation` (`application/services/moment_rules_activation.dart`) resolves them: `Future<ChartMomentRules> rules()`; `dominanceFrom()`, `jointControlFrom()`, `newReleaseDebutsFrom()`, `milestoneCadenceFrom()`, `milestoneRecordsFrom()`, `wordingSnapshotsFrom()`, `reconcileStarts({bool adopt = true})`, `attachStartMirror(MomentRuleStartMirror)`. Each start is read from its store; if absent, `now()` is written, read back, and only then used (`_startOnce`), so a feature never reaches back before the first run of the build that carries it. One store interface per rule (`MomentRulesActivationStore`, `MomentDevicePolishStore`, `MomentChronicleStore`, `MomentDominanceStore`, `MomentJointControlStore`, `MomentNewReleaseDebutStore`, `MomentMilestoneCadenceStore`, `MomentMilestoneRecordsStore`, `MomentWordingStartStore`), all implemented by `SharedPreferencesMomentRulesActivationStore` (`data/services/shared_preferences_moment_rules_activation_store.dart`; keys `charts.moments.rules_activated_utc`, `…device_polish_from_utc`, `…chronicle_1_1_from_utc`, `…dominance_1_2_from_utc`, `…joint_control_1_2_from_utc`, `…new_release_debuts_1_3_from_utc`, `…milestone_cadence_1_5_from_utc`, `…milestone_records_1_5_from_utc`, `…wording_snapshots_from_utc`, `refined_catalog_v<N>_from_utc`). Gating by approval happens in `deviceMomentRulesActivation(...)` in `presentation/scopes/charts_scope.dart` (a store is passed only if `MomentHeadlines.artistDominanceApproved()`, `artistJointControlApproved()`, `milestoneRecordsApproved()`, new-release approvals).

`moment_rule_starts` (Stage 2) is a **mirror** of those preferences: `MomentRuleStartNames` (`application/services/moment_rule_starts.dart`): `rules_activated`, `refined_catalog_v<N>`, `device_polish`, `chronicle_1_1`, `dominance_1_2`, `joint_control_1_2`, `new_release_debuts_1_3`, `milestone_cadence_1_5`, `milestone_records_1_5`; `recordingOnly = {dominance, jointControl, milestoneRecords}` are never adopted from another device/backup. `MomentRuleStartNames.known(int catalogVersion)` must list every name. Mirror implementation `SqliteMomentRuleStartMirror` (`data/repositories/sqlite_moment_rule_start_mirror.dart`). `reconcileStarts` adopts an earlier foreign start only when it cannot re-word an already-shown story.

Additional anti-replay guards: `AllTimeMomentService._storiesFrom` (last chart week, never before 2026-10-25), deletion cutoff (`SqliteDeletionJournalReader.momentsCutoff`), chart-correction provenance (`ProvenanceMomentGuard`, `CorrectionMomentGuard`, `correction_effects.dart`), finalization activation week 2026-09-27 and retirement 2026-12-06, `publishFinalizedForWeek` write-once per week.

### 1.7 Records hold

`MomentRecordsHold` (`application/services/moment_records_hold.dart`): process-wide counter `MomentRecordsHold.shared` with `hold()`, `release()`, `bool get held`. `CloudArchiveSyncService` holds it during the first `moment_event` catch-up on a server with `moment_records_v1`; `AllTimeMomentService(milestoneRecordsHeld: () => MomentRecordsHold.shared.held)` skips milestone-record detection while held, so a recount from partly-synced plays never stores a different record before the cloud original arrives. Only milestone records are held; other all-time Moments are not.

### 1.8 Wording store and last-seen store

- `MomentStoryWording` / `MomentWordingStore` (`application/services/moment_wording_store.dart`; impl `SqliteMomentWordingRepository`): `readAll()`, `keep(Iterable<MomentStoryWording>, {required int restoreGeneration})` (first words stand). `MomentStoryWordings.keepable/of/told` (`presentation/editorial/moment_story_wordings.dart`): developing stories and unrecorded new-release stories are not kept; `told()` replaces headline/body/kicker/status/publisher/variant **only if** the stored `family` equals the story's family name and the stored `publisher` name resolves in `MomentPublisher.values`. `ChartsController._composeMomentStories()` applies kept words then calls `_keepWordings(shown)` and `_publishNewReleases(shown)`.
- `MomentsSeenMark` / `MomentsLastSeenStore` (`application/services/moments_last_seen_store.dart`; impl `SharedPreferencesMomentsLastSeenStore`, key `charts.moments.last_seen_utc`): newest story (occurredAt, id) seen, for the new-content dot. Device-local.

### 1.9 Feed cards and Homecoming

- Feed: `ChartsController.momentStories` (memoized), `visibleMomentStories` (filters by `MomentCategory.of(family)` and `MomentPublisher`; `charts_page.dart` builds menus from `MomentCategory.values` and `MomentPublisher.values`). Cards: `MomentPostCard` (`presentation/news/moment_post_card.dart`, exhaustive `switch (publisher)` for the avatar icon: newspaper / bolt), `moment_feed_cards.dart` (`MomentPublisherMark`, byline `"<label> · <age>"`), `MomentStoryFormat.of` / `MomentKind.of` (`presentation/news/moment_story_format.dart`, by family; `MomentStoryFormat.of` currently returns `bulletin` for all), `MomentEditorialPalette.publisherColor` (binary `== pulsePop ? purple : pink`), `MomentVisuals.select`. Story page `MomentStoryPage`, archive `MomentsArchivePage`.
- Homecoming "Music Headlines": `ChartsControllerMomentsReader.read()` → `PublishedMoments.ready(controller.momentStories)` (`lib/features/homecoming/application/sources/published_moments.dart`; no separate pipeline) → `HomeHeadlinesAdapter.headlines(List<MomentStory>, {int limit = 3, HomeHeadlineToLocal? toLocal})` (`application/services/home_headlines_adapter.dart`) → `HomeHeadlineStreaks.latestOfEachStreak` (collapses runs of `songNumberOneHold`/`releaseNumberOneHold`, `songWeeksMilestone`/`releaseWeeksMilestone`, `songHot100ClimbRun`, `artistChartSweep`) → `HomeHeadline(story)` (`publisher` getter) → `MusicHeadlinesSection` (`presentation/sections/music_headlines_section.dart`: exhaustive `_publisherColor` switch; caption via `HomecomingSectionCopy.headlinesCaptionFor({required bool sonusDaily, required bool pulsePop})`) and `MusicHeadlineQualifier` (`_noChartClaim` families; "Career standings" for allTime, "Week of …" for finalized).
- `magazine_headline_catalog.dart`, `cover_headline_library.dart`, `magazine_cover_copy.dart` (Homecoming magazine covers, ids like `AR-010`, `SO-003`) are **not** fed by Moments; they read listening facts directly. No overlap with the event pipeline (a Sonus Base cover line would be a separate catalog concern).

### 1.10 Sync and backup

- Cloud archive (`CloudArchiveKind`, `lib/features/sync/domain/models/cloud_archive_record.dart`; collected in `SqliteCloudArchiveStore`, `lib/features/sync/data/services/sqlite_cloud_archive_store.dart`):
  - `all_time_moment` (every version reads): `chart_moment_events` rows with `scope = 'allTime'` **and** `event_type` in `MomentArchiveCompatibility.sonus10EventTypes` (the 35 Sonus 1.0 names; "never add to this list").
  - `moment_event` (only with server capability `moment_records_v1`, migration `supabase/migrations/20261210000001_moment_records.sql`): all-time rows of any other type (milestone records, any future type) **plus** finalized rows whose `source_id` starts with `dominance:` or `joint:` (`MomentArchiveCompatibility.weeklySourcePrefixes`).
  - `moment_rule_start` (permanent; server trigger refuses changes) and `moment_wording` (first copy stands).
  - Not synced: other `finalized` rows (weekly debuts, peaks, weeks milestones, artist achievements), `live` rows, `new_release_debut_publications`, preferences (starts are mirrored via `moment_rule_starts`), last-seen mark.
  - Inbound: `CloudArchiveKind.allTimeMoment || momentEvent` rows are skipped if the deletion ledger has `DeletionLedgerEntity.moment` for the key; merge chains remap entity ids. Server CHECK on `sonus_archive_records.kind` enumerates allowed kinds; **a new kind needs a server migration + capability flag**.
  - Stale comment: `MilestoneRecordFact.localOnlyTypes` and the `ChartMomentEventType` header still say milestone records "never leave the device"; since Stage 2 they are uploaded as `moment_event` when the server has `moment_records_v1`. `all_time_moment_service_test.dart` still asserts `localOnlyTypes`.
- Local backup / restore: `BackupTableCoverage` (`lib/features/recovery/application/models/backup_table_coverage.dart`) covers `chart_moment_events`, `moment_rule_starts`, `moment_story_wordings`; `SqliteRestoreExecutor` restores them (wordings are replaced with the Moments they tell). `RecoveryDataCategory.chartMomentEvents`. Permanent deletion removes a song's Moments, wordings and new-release publications.

---

## 2. Scenario inventory

Legend used in the tables:
- **Account**: R = refined-rule attribution (`publisherFor`), L = legacy hash split (either account), D = Sonus Daily, P = PulsePop.
- **Persist**: E = `chart_moment_events` row(s), immutable, dedup by key; W = story words kept in `moment_story_wordings` on first show; NR = `new_release_debut_publications`. Sync: `atm` = `all_time_moment`, `me` = `moment_event`, `local` = backup only.
- **Weekly retired** = finalized-scope scenario that no longer gets new events from the chart week of 2026-12-06 on (stored ones are still told).
- **Sonus Base overlap** dimensions: battles (head-to-head, displacement, top artist), records (bests/firsts/speed/most), watch (record watch: approaching a record), forecast, compare (comparisons), numbers (by-the-numbers counts/totals).
- **Rec.** = recommendation for Sonus 1.6: **unchanged** (leave as is), **reuse** (Sonus Base reads the same persisted facts, no change to this scenario), **extend** (Sonus Base needs this scenario's detector/data extended).

### 2.1 Persisted event types — `ChartMomentEventType` (38 values, `domain/moments/chart_moment_event_type.dart`)

| Identifier | Trigger (producer) | Required data | Told as (family) | Dedup rule | Persist / sync | Relevant tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|
| `rankRise` | Weekly: rank better than last finalized week (finalized detector). All-time: `AllTimeAchievementType.bigClimb` (≥15 places into Top 100; any climb after device polish). Live: dormant | prev/current rank, play id (all-time) | songBigClimb, songBiggestGainer, songHot100MajorJump, songHot100ClimbRun, releaseClimb, songChartMove, songHot100Breakthrough (BU→Hot 100), developing | finalized key / all-time `…|bigClimb|<entity>|<playId>` | E; atm (allTime) / local (weekly) | all_time_moment_service_test, chart_moment_finalized_detector_test, chart_moment_live_detector_test, chart_moment_feed_aggregator_test, moment_developing_stories_test, bubbling_under_moments_test (+17 more) | numbers (places climbed), compare | reuse |
| `rankFall` | Weekly rank worse (finalized); live dormant | prev/current rank | songBubblingUnderFall (≥30 places within #101–200) only | finalized key | E; local | chart_moment_finalized_detector_test, refined_falls_and_exits_test, chart_moment_feed_aggregator_test | battles (loser side) | reuse |
| `rankSame` | Weekly same rank (finalized). All-time daily #1 hold (`numberOneDay`, `source_id day:YYYY-MM-DD`) | rank, day, consecutive days in `milestone_value` | songNumberOneHold / releaseNumberOneHold (holds only; weekly rankSame untold) | finalized key / `…|numberOneDay|<entity>|<playId>` | E; atm | moment_chronicle_test, all_time_moment_service_test, chart_moment_event_test, music_headlines_streaks_test | records (streak length), watch (days to beat), numbers | reuse |
| `debut` | First Top 200 appearance (finalized: absent from all history; all-time: `debut`) | rank, entity | songDebutNumberOne/Top10/Debut/BubblingUnderDebut, releaseDebut(NumberOne), new-release rewording | finalized key / `…|debut|<entity>|` | E; atm/local | chart_moment_finalized_detector_test, all_time_moment_service_test, new_release_eligibility_test (+27) | numbers | unchanged |
| `reentry` | Back after absence (finalized: charted before; all-time: ≥7 days out) | rank, prev peak | songReentry, releaseReentry | finalized key / `…|reentry|<entity>|<playId>` | E | chart_live_week_reentry_test, chart_moment_finalized_detector_test, moment_coverage_test | — | unchanged |
| `chartExit` | Weekly: in last week, absent now. All-time (chronicle): pushed out of Top 200 by another play; `milestone_value` = days on chart | days on chart | songChartDeparture, releaseChartDeparture | `…|chartExit|<entity>|<playId>` | E | moment_chronicle_test, chart_moment_finalized_detector_test | numbers (days on chart) | unchanged |
| `newPeak` | Best-ever rank (weekly any; all-time only when it reaches a new `peakZones` zone) | rank, prev peak | songNewPeak, releaseNewPeak, songChartMove, releaseChartMove | `…|newPeak|<entity>|<zone>` | E | chart_moment_finalized_detector_test, moment_chronicle_test, charts_controller_test (+14) | records (personal best) | reuse |
| `peakMatch` | Weekly: equals historical peak (finalized/live) | rank, peak | songPeakMatch (weekly Top 10 after a climb) | finalized key | E; local; weekly retired | chart_moment_finalized_detector_test, chart_moment_live_detector_test | records | unchanged |
| `firstThresholdEntry` | First entry into a zone (weekly thresholds; all-time `top100Entry` (100) and `thresholdEntry` zones) | zone, rank | songFirstThreshold, songThresholds, release*, songHot100Breakthrough, artist career via other types, chart move | `…|thresholdEntry|<entity>|<zone>` / `…|top100Entry|<entity>|` | E | chart_moment_finalized_detector_test, moments_reachability_test, top_20_top_15_moments_test, moment_chronicle_test | records (first time in Top N) | reuse |
| `thresholdReturn` | Back into a zone reached before (weekly; all-time chronicle zones, `hot100Return`) | zone, prev rank | songChartMove, releaseChartMove, songHot100Return, songReentry (BU→Hot 100 return, weekly) | `…|thresholdReturn|<entity>|<zone>|<playId>` / `…|hot100Return|<entity>|<playId>` | E | moment_chronicle_test, top_20_top_15_moments_test | — | unchanged |
| `thresholdExit` | Weekly: left a zone. All-time: pushed #100→#101 (`hot100Exit`), `milestone_value` = Hot 100 days | zone, days | songHot100Exit (weekly, notable), songHot100Departure (all-time) | `…|hot100Exit|<entity>|<playId>` | E | refined_falls_and_exits_test, moment_chronicle_test | numbers | unchanged |
| `firstNumberOne` | First time #1 (weekly; all-time `numberOne`; displaced leader in `related_entity`) | rank 1, related entity | songDebutNumberOne, songFirstNumberOne, songSelfReplacement, release equivalents, artist #1 families | `…|numberOne|<entity>|` | E; atm | all_time_moment_service_test, chart_moment_feed_aggregator_test, moment_post_card_semantics_test | **battles** (who was dethroned) | reuse |
| `returnToNumberOne` | #1 again after losing it (all-time `returnsToNumberOne`) | related (displaced) | songReturnsToNumberOne, releaseReturnsToNumberOne, self-replacement | `…|returnsToNumberOne|<entity>|<playId>` | E | moment_climb_wording_test, moment_chronicle_test | battles | reuse |
| `losesNumberOne` | Weekly: last week's #1 not #1 now | prev rank 1 | not told (planner reads it for `_displacedLeaders` → rival naming) | finalized key | E; local; weekly retired | chart_moment_finalized_detector_test, chart_moment_live_detector_test | **battles** (loser) | extend (if battles want the loser's side) |
| `consecutiveWeeksMilestone` | Weekly run on chart hits `weekMilestones` | weeks | songWeeksMilestone / releaseWeeksMilestone (`worthWeeks`: ≥5, or 2+ at #1) | milestone key | E; local; weekly retired | chart_moment_milestone_detector_test, music_headlines_weekly_streaks_test | records, watch | reuse |
| `totalWeeksMilestone` | Total chart weeks hits milestone | weeks | same | milestone key | E; local; weekly retired | chart_moment_milestone_detector_test | numbers | reuse |
| `consecutiveThresholdWeeksMilestone` | Consecutive weeks in zone (1/10/100 told) | zone, weeks | same | milestone key | E; local; weekly retired | chart_moment_milestone_detector_test, headline_streak_fixtures | records | reuse |
| `totalThresholdWeeksMilestone` | Total weeks in zone | zone, weeks | same | milestone key | E; local; weekly retired | chart_moment_milestone_detector_test | numbers | reuse |
| `lifetimeStreamMilestone` | Song/release qualified plays reach a milestone (all-time replay; also weekly milestone detector list) | N, play | songStreamMilestone, releaseStreamMilestone | `…|streamMilestone|<entity>|<N>` | E; atm | all_time_moment_service_milestone_cadence_test, stream_milestone_cadence_test, moment_milestone_cadence_publisher_test (+9) | **numbers** | reuse |
| `artistFirstThresholdSong` | Artist's first song in Top 10 / Hot 100 (all-time `careerTop10/careerTop100` milestone 1; weekly artist detector any threshold) | zone, artist | artistFirstTop10, artistFirstHot100 | `…|careerTop10|<entity>|` / artist key | E | chart_moment_artist_achievement_detector_test, all_time_moment_service_test | records (firsts) | reuse |
| `artistFirstThresholdAlbum` | Same, releases | zone | not told as own family (facts only, `moment_facts.dart`) | as above | E | chart_finalization_service_test | records | unchanged |
| `artistNthThresholdSong` | Artist's Nth Top 10 / Hot 100 song | ordinal in `milestone_value` | artistNthTop10 | as above | E | chart_moment_artist_achievement_detector_test | **numbers** (career count) | reuse |
| `artistNthThresholdAlbum` | Same, releases | ordinal | not told as own family | as above | E | chart_moment_artist_achievement_detector_test | numbers | unchanged |
| `artistHighestChartingSong` | Weekly: artist's new best-ever song peak | prev/current peak | **never told** (no family, no presentation reader) | artist key | E; local; weekly retired | chart_moment_artist_achievement_detector_test, chart_finalization_service_test | records | extend (candidate Sonus Base "career best" record) |
| `artistHighestChartingAlbum` | Same, albums | peaks | **never told** | artist key | E; local; weekly retired | same | records | extend |
| `artistFirstNumberOneSong` | Artist's first #1 song (all-time `careerNumberOne` 1; weekly detector) | artist | artistFirstNumberOne | `…|careerNumberOne|<entity>|` | E; atm | chart_moment_artist_achievement_detector_test, moment_editorial_test | records | reuse |
| `artistFirstNumberOneAlbum` | First #1 release | artist | artistFirstNumberOneRelease | same | E; atm | (no direct enum reference in tests; covered via moments_reachability_test family) | records | reuse |
| `artistNthNumberOneSong` | Nth #1 song | ordinal | artistNthNumberOne (all-time) / artistRepeatNumberOne (weekly) | same | E | chart_moment_artist_achievement_detector_test, chart_moment_feed_aggregator_test | **numbers** (career #1s) | reuse |
| `artistNthNumberOneAlbum` | Nth #1 release | ordinal | artistNthNumberOneRelease / artistRepeatNumberOneRelease | same | E | (no direct enum reference) | numbers | reuse |
| `artistReturnsToNumberOneSong` | Weekly: artist back at #1 | artist | **never told** (priority only) | artist key | E; local; weekly retired | chart_moment_artist_achievement_detector_test, charts_controller_test | battles | unchanged |
| `artistReturnsToNumberOneAlbum` | Same, albums | artist | **never told** | artist key | E; local | chart_moment_artist_achievement_detector_test | battles | unchanged |
| `artistSimultaneousThresholdSongs` | Weekly: artist has ≥2 songs in a zone (`milestone_value` = count). Also carrier for dominance (`dominance:` source) and joint control (`joint:` source) | zone, count, source_id | artistSimultaneous (roundup ≤ Top 10), artistChartSweep, artistTop10Presence, artistHot100Presence, artistJointControl | artist/dominance/joint keys | E; dominance/joint → me; rest local; weekly retired | chart_moment_artist_dominance_test, chart_moment_artist_joint_control_test, artist_dominance_story_test (+6) | **records, battles, numbers** | reuse (see 2.3) |
| `artistSimultaneousThresholdAlbums` | Same, albums | zone, count | artistSimultaneousReleases | artist key | E; local; weekly retired | chart_moment_artist_achievement_detector_test | numbers | reuse |
| `artistBecomesTopArtist` | Artist ranking: artist reaches #1 passing the previous leader (`numberOne`/`returnsToNumberOne` on the artist replay with a displaced artist) | artist, passed artist (related) | artistTopArtist | `alltime|artists|topArtist|<artist>|<playId>` | E; atm | moment_editorial_test, moment_story_page_test, moments_acceptance_test | **battles** | reuse |
| `artistStreamMilestone` | Artist qualified plays reach `artistStreamMilestones` | N | artistStreamMilestone | `alltime|artists|streamMilestone|<artist>|<N>` | E; atm | moment_credits_and_covers_test, moment_editorial_test | **numbers** | reuse |
| `editionTrackMilestone` | 1.5: an edition's (or Deluxe-exclusive set's) Nth track reaches N | edition, ordinal, track count, N | editionMilestone, deluxeExtras | `alltime|editions|(exclusive)TrackMilestone|<edition>|<N>|<ordinal>` | E; me | all_time_moment_service_milestone_records_test, milestone_record_archive_test, milestone_records_test, moments_milestones_render_test | records, numbers | reuse |
| `editionComplete` | 1.5: final track of the set reaches N | edition, track count, N | editionComplete, deluxeExtras | `alltime|editions|(exclusive)Complete|<edition>|<N>` | E; me | same | records | reuse |
| `artistFastestToStreams` | 1.5: song sets/breaks artist's fastest-to-N record | N, elapsed seconds, previous holder (related) | artistSpeedRecord | `alltime|artists|fastestToStreams|<artist>|<N>|<song>` | E; me | same + milestone_records_open_ended_test | **records, compare** | reuse |

### 2.2 Story families — `MomentFamily` (62 values, `presentation/editorial/moment_family.dart`)

Category = `MomentCategory.of(family)` (`moment_category.dart`). Account = `publisherFor` under refined rules (L under legacy unless noted). Dedup = story id `moment-feed:…#<kind>` over the listed events (keys in 2.1). Persist = E + W unless noted. "Lines" = catalog line ids in Appendix A.

#### Songs — entries

| Identifier | Trigger | Required data | Account | Category | Dedup (story kind) | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `songDebutNumberOne` | debut at #1 (weekly debut + firstNumberOne; all-time firstNumberOne with no prior rank/peak) | rank, rival | P (R) | numberOnes | `#entry`, mandatory | E W (+NR if new release) | moments_reachability_test, new_release_debut_headlines_test, goldens | battles (rival) | unchanged |
| `songDebutTop10` | debut at #2–10 | rank | P | entries | `#entry` mandatory | E W NR | moment_editorial_test, moments_acceptance_test, moments_reachability_test | — | unchanged |
| `songDebut` | debut #11–100 (all-time; weekly after device polish/refined) | rank | D | entries | `#entry`; tier notable if ≤40 else minor (cap `minorStoriesPerDay = 3` unless mandatory) | E W NR | moment_coverage_test, moment_editorial_test, new_release_debut_desk_test, headline_streak_fixtures | numbers | unchanged |
| `songBubblingUnderDebut` | debut #101–200 | rank | D | entries | `#entry`; minor tier | E W NR | bubbling_under_moments_test, legacy_rendering_golden_test, moment_coverage_test | — | unchanged |
| `songReentry` | reentry; weekly BU→Hot 100 return (`#hot-100`) | rank, prev peak | D | entries | `#entry` / `#hot-100` mandatory | E W | moment_coverage_test, refined_headline_catalog_test, bubbling_under_moments_test | — | unchanged |
| `songHot100Breakthrough` | first Hot 100 entry from BU (firstThresholdEntry 100 / rankRise BU→Hot 100) | rank, prev rank | P | peaks | `#entry` / `#hot-100` mandatory; excludes `fromBubblingUnderVariants` when off chart last week | E W | bubbling_under_moments_test, refined_hot100_arrival_copy_test, moments_acceptance_test | records (first) | unchanged |

#### Songs — number ones

| Identifier | Trigger | Required data | Account | Category | Dedup | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `songFirstNumberOne` | firstNumberOne, not a debut, no career #1 event, not self | rank 1, rival, prev rank | P | numberOnes | `#number-one` | E W | moment_editorial_test, moment_developing_stories_test, goldens | **battles** (rival dethroned) | reuse |
| `songReturnsToNumberOne` | returnToNumberOne | rival | P | numberOnes | `#number-one` | E W | moment_climb_wording_test, moments_reachability_test | battles | reuse |
| `songSelfReplacement` | #1 replaces same artist's song (`_sameArtist` true) | displaced entity | P | numberOnes | `#number-one` | E W | refined_self_replacement_copy_test, moment_editorial_test | battles/records | unchanged |
| `songNumberOneHold` | all-time daily #1 hold (rankSame `day:`) after chronicle start | consecutive days | D (chronicle `hold-1-*`, `hold-n-*`) | numberOnes | `#chronicle-hold`; Home collapses streaks | E W | moment_chronicle_test, music_headlines_streaks_test | **records, watch** (days at #1 vs record) | reuse / extend (record-watch needs "longest run" baseline) |

#### Songs — peaks, climbs, zones, falls, exits

| Identifier | Trigger | Required data | Account | Category | Dedup | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `songNewPeak` | newPeak without entry/#1/career/zone (weekly ≤10 unless polished) | rank, prev peak | P | peaks | `#peak` | E W | refined_completed_week_copy_test, moment_coverage_test | records | reuse |
| `songPeakMatch` | weekly climb back to peak in Top 10 | rank | D | peaks | `#peak-match` | E W; weekly retired | bubbling_under_moments_test, moments_reachability_test | records | unchanged |
| `songBigClimb` | all-time rankRise (≥15 into Top 100, any after polish); weekly climb (polish) / BU climb ≥20 (`#bu-climb`, mandatory) | places | P | peaks | `#climb` / `#bu-climb`; same-day repeats → developing story | E W (developing not kept) | moment_climb_wording_test, moment_developing_stories_test | numbers | unchanged |
| `songBiggestGainer` | week's largest climb ≥ `biggestGainerMinimumPlaces = 10` (excl. BU→Hot 100 under refined/polish) | places | P | peaks | `#gainer` | E W; weekly retired | refined_completed_week_copy_test, moment_editorial_test | **battles/compare** (beat every other climber) | unchanged |
| `songHot100MajorJump` | weekly Hot 100 climb ≥25 (`hot100MajorClimbMinimum`), unless gainer/#1/zone/peak already tells it; uncapped if ≤ #40 | places, ChartJumpFacts (week streams, gain) | P | peaks | `#hot-100-jump` | E W; weekly retired | refined_release_and_credit_copy_test, bubbling_under_moments_test | numbers (stream gain) | unchanged |
| `songHot100ClimbRun` | ≥3 consecutive weekly Hot 100 climbs totalling ≥30 | run weeks, total | D | peaks | `#hot-100-run`, mandatory; Home collapses | E W; weekly retired | music_headlines_weekly_streaks_test, refined_release_and_credit_copy_test | records (streak) | unchanged |
| `songFirstThreshold` | first entry into one zone (Top 10 alone, or single other zone) | zone | D | peaks | `#top-10` / `#top-<N>` mandatory | E W | refined_first_zone_copy_test, top_20_top_15_moments_test | records | unchanged |
| `songThresholds` | several first zone entries in one move | zone list | D | peaks | `#thresholds` mandatory | E W | refined_multiple_zones_copy_test | records | unchanged |
| `songBubblingUnderFall` | weekly fall ≥30 within #101–200 | places | D | peaks | `#bu-fall`; minor | E W; weekly retired | refined_falls_and_exits_test, bubbling_under_moments_test | — | unchanged |
| `songHot100Exit` | weekly exit into BU after Top 40 peak or ≥5 Hot 100 weeks | prev peak, weeks | D | peaks | `#hot-100-exit`; mandatory if peak ≤40 | E W; weekly retired | refined_falls_and_exits_test | — | unchanged |
| `songChartMove` | all-time (chronicle) climb + new peak and/or first/return zone in `MomentChronicle.zones [3,5,10,15,20,25,50]` | places, rank, zone, peak | D or P (energetic) | peaks | `#chronicle-move`; replaces peak/zone/climb stories | E W | moment_chronicle_test, top_20_top_15_moments_test | numbers | unchanged |
| `songHot100Return` | all-time BU→Hot 100 having charted on it before | prev rank, zones | P | entries | `#chronicle-hot-100-return` | E W | moment_chronicle_test | — | unchanged |
| `songHot100Departure` | all-time pushed #100→#101 (≥1 completed day) | Hot 100 days | D | peaks | `#chronicle-hot-100-exit` | E W | moment_chronicle_test | numbers (days) | unchanged |
| `songChartDeparture` | all-time pushed out of Top 200 | chart days | D | peaks | `#chronicle-chart-exit` | E W | moment_chronicle_test | numbers | unchanged |

#### Songs — milestones

| Identifier | Trigger | Required data | Account | Category | Dedup | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `songStreamMilestone` | lifetimeStreamMilestone; own story when the play did nothing else or N ≥ `majorStreamMilestone = 1000` | N | **P from `milestoneCadenceFromUtc`**, else D (R) / L | milestones | `#milestone` | E W | moment_milestone_cadence_publisher_test, all_time_moment_service_milestone_cadence_test, music_headlines_streaks_test | **numbers** | reuse |
| `songWeeksMilestone` | weekly longevity in zones {1,10,100}, `worthWeeks` | weeks, zone, consecutive | D | milestones | `#weeks`; Home collapses consecutive runs | E W; weekly retired | music_headlines_weekly_streaks_test, moments_reachability_test | **records, watch, numbers** | reuse |

#### Artists

| Identifier | Trigger | Required data | Account | Category | Dedup | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `artistFirstHot100` | all-time artistFirstThresholdSong @100 (no #1) | artist, owner | D | artists | `#career` | E W | moments_acceptance_test, goldens | records (firsts) | unchanged |
| `artistFirstTop10` | all-time artistFirstThresholdSong @10 | artist | P | artists | `#career` | E W | moments_reachability_test | records | unchanged |
| `artistNthTop10` | all-time artistNthThresholdSong @10 | ordinal | D | artists | `#career` | E W | moments_reachability_test | **numbers** | reuse |
| `artistFirstNumberOne` | career #1 (first) with the #1 | rival | P | numberOnes | `#number-one` | E W | moment_editorial_test | records, battles | reuse |
| `artistNthNumberOne` | all-time Nth #1 | ordinal | D | numberOnes | `#number-one` | E W | moments_reachability_test | **numbers** | reuse |
| `artistRepeatNumberOne` | weekly Nth #1 counted on that chart | ordinal | D | numberOnes | `#number-one` | E W; weekly retired | refined_repeat_and_roundup_copy_test | numbers | unchanged |
| `artistTopArtist` | artistBecomesTopArtist | passed artist | P | artists | `#top-artist`; status rank shown as 1 | E W | moment_editorial_test, moments_acceptance_test, refined_catalog_validation_test | **battles** (overtakes) | reuse / extend (battle framing, margins) |
| `artistStreamMilestone` | artistStreamMilestone (own story if quiet play or N ≥1000) | N | D | milestones | `#milestone` | E W | moment_editorial_test, music_headlines_streaks_test | **numbers** | reuse |
| `artistSimultaneous` | weekly artist roundup, threshold ≤10 (`roundupThreshold`), no dominance story | count, zone | D | artists | `#roundup` | E W; weekly retired | artist_dominance_story_test, refined_completed_week_copy_test | numbers, records | unchanged |
| `artistSimultaneousReleases` | same, albums | count, zone | D | artists | `#roundup` | E W; weekly retired | refined_repeat_and_roundup_copy_test | numbers | unchanged |
| `artistChartSweep` | dominance kind `sweep` tiers 2–10 (Top 3+ solo sweep preferred) | tier, context | D | artists | `#dominance`; Home collapses streak contexts | E W; me; weekly retired | artist_dominance_story_test, charts_scope_dominance_gate_test, music_headlines_weekly_streaks_test | **records** (chartFirst/chartRecord/personalBest/streak) | reuse (retired source) |
| `artistTop10Presence` | dominance `top10` tiers 3,5,10 | count, context | D | artists | `#dominance` | E W; me; weekly retired | artist_dominance_story_test | records, numbers | reuse |
| `artistHot100Presence` | dominance `hot100` tiers 5,10,15,20 | count, context | D | artists | `#dominance` | E W; me; weekly retired | artist_dominance_story_test | records, numbers | reuse |
| `artistJointControl` | two artists hold #1..#N (N ≥4, each ≥2), new or larger than last week | positions, partner | D | artists | `#dominance` (told once, from artist holding #1) | E W; me; weekly retired | chart_moment_artist_joint_control_test, artist_dominance_story_test | **battles** | reuse |
| `artistSpeedRecord` | artistFastestToStreams (benchmark FR-d1 / broken FR-d2) | N, elapsed, previous holder | D (constant) | artists | `#record:<key>` | E W; me | milestone_record_stories_test, all_time_moment_service_milestone_records_test, charts_scope_milestone_records_test | **records, compare** | reuse |

#### Releases (Albums & EPs)

| Identifier | Trigger | Required data | Account | Category | Dedup | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `releaseDebutNumberOne` | release debut at #1 | rival | P | numberOnes | `#entry` | E W | moments_reachability_test | battles | unchanged |
| `releaseDebut` | release debut (weekly ≤10 legacy, any polished) | rank | D | entries | `#entry`; minor | E W | moment_coverage_test | — | unchanged |
| `releaseReachesNumberOne` | release first #1 (not debut) | rival | P | numberOnes | `#number-one` | E W | moments_reachability_test | battles | reuse |
| `releaseReturnsToNumberOne` | release #1 again | rival | P | numberOnes | `#number-one` | E W | moments_reachability_test | battles | reuse |
| `releaseSelfReplacement` | release replaces same artist's #1 | displaced | P | numberOnes | `#number-one` | E W | refined_self_replacement_copy_test | battles | unchanged |
| `releaseNewPeak` | release new peak | rank, prev peak | P | peaks | `#peak` | E W | moments_reachability_test | records | unchanged |
| `releaseClimb` | release climb (device polish; developing) | places | D | peaks | `#climb` / developing | E W | moment_developing_stories_test, refined_catalog_validation_test | numbers | unchanged |
| `releaseFirstThreshold` | release first zone entry | zone | D | peaks | `#top-<N>` | E W | refined_first_zone_copy_test, top_20_top_15_moments_test | records | unchanged |
| `releaseThresholds` | several zones | zones | D | peaks | `#thresholds` | E W | refined_multiple_zones_copy_test | records | unchanged |
| `releaseReentry` | release re-entry | rank | D | entries | `#entry` | E W | moments_reachability_test | — | unchanged |
| `releaseStreamMilestone` | release lifetimeStreamMilestone | N | D | milestones | `#milestone` | E W | moment_milestone_cadence_publisher_test, music_headlines_streaks_test | **numbers** | reuse |
| `releaseWeeksMilestone` | weekly release longevity | weeks | D | milestones | `#weeks` (legacy `MomentFamily.of` only; planner tells songs only) | E W; weekly retired | music_headlines_weekly_streaks_test | records | unchanged |
| `artistFirstNumberOneRelease` | career first #1 release | artist | P | numberOnes | `#number-one` | E W | moments_reachability_test | records | unchanged |
| `artistNthNumberOneRelease` | all-time Nth #1 release | ordinal | D | numberOnes | `#number-one` | E W | moments_reachability_test | numbers | reuse |
| `artistRepeatNumberOneRelease` | weekly Nth #1 release | ordinal | D | numberOnes | `#number-one` | E W; weekly retired | refined_repeat_and_roundup_copy_test | numbers | unchanged |
| `releaseChartMove` | chronicle move, releases | places, zone | D/P | peaks | `#chronicle-move` | E W | top_20_top_15_moments_test | — | unchanged |
| `releaseNumberOneHold` | release daily #1 hold | days | D | numberOnes | `#chronicle-hold` | E W | moment_chronicle_test, headline_streak_fixtures | records, watch | reuse |
| `releaseChartDeparture` | release pushed out of Top 200 | days | D | peaks | `#chronicle-chart-exit` | E W | **no test references this family** | — | unchanged (add test) |

#### Album editions (App Update 1.5 milestone records; `MilestoneRecordStories`)

| Identifier | Trigger | Required data | Account | Category | Dedup | Persistence | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|---|---|---|
| `editionMilestone` | edition's 1st..(n-1)th track reaches N (lines ED-d1, ED-d2) | edition name, ordinal, N | D | milestones | `#record:<key>` | E W; me | milestone_record_stories_test, all_time_moment_service_milestone_records_test | numbers | reuse |
| `editionComplete` | final edition track reaches N (EC-d1, EC-d2) | track count | D | milestones | `#record:<key>` | E W; me | same | records | reuse |
| `deluxeExtras` | Deluxe/non-Standard exclusive set ordinal or completion (EX-d1, EX-d2, EXC-d1) | label, release, track count | D | milestones | `#record:<key>` | E W; me | same | numbers | reuse |

### 2.3 Sub-scenarios encoded inside events/stories (every identifier)

| Identifier (enum.value) | Where | Meaning / trigger | Stored as | Tests | Sonus Base overlap | Rec. |
|---|---|---|---|---|---|---|
| `AllTimeAchievementType.debut` | all_time_history_replay.dart | first Top 200 entry | `debut` | all_time_history_replay_facts_test | — | unchanged |
| `.top100Entry` | same | first Top 100 entry after debuting below | `firstThresholdEntry` @100 | same | records | unchanged |
| `.reentry` | same | back after ≥7 days out | `reentry` | chart_live_week_reentry_test | — | unchanged |
| `.newPeak` | same | best rank reaching a new `peakZones` zone | `newPeak` @zone | same | records | reuse |
| `.numberOne` | same | first #1 (displaced in related) | `firstNumberOne` | same | battles | reuse |
| `.returnsToNumberOne` | same | #1 again | `returnToNumberOne` | same | battles | reuse |
| `.bigClimb` | same | ≥15 places into Top 100 (any climb from `everyClimbFromUtc`) | `rankRise` | same | numbers | unchanged |
| `.streamMilestone` | same | entity reaches stream milestone | `lifetimeStreamMilestone` / `artistStreamMilestone` | stream_milestone_cadence_test | numbers | reuse |
| `.careerNumberOne` | same | group's Nth #1 | `artistFirst/NthNumberOne{Song,Album}` | all_time_moment_service_test | numbers | reuse |
| `.careerTop10` | same | group's Nth Top 10 | `artistFirst/NthThreshold*` @10 | same | numbers | reuse |
| `.careerTop100` | same | group's Nth Top 100 | `artistFirst/NthThreshold*` @100 | same | numbers | reuse |
| `.thresholdEntry` | same | first entry to a `thresholdZones` zone | `firstThresholdEntry` @zone | top_20_top_15_moments_test | records | unchanged |
| `.thresholdReturn` | same (chronicle) | back into a `chronicleZones` zone | `thresholdReturn` @zone | moment_chronicle_test | — | unchanged |
| `.hot100Return` | same (chronicle) | BU→Hot 100 after charting on it | `thresholdReturn` @100 | same | — | unchanged |
| `.hot100Exit` | same (chronicle) | pushed #100→#101 | `thresholdExit` @100 | same | numbers | unchanged |
| `.chartExit` | same (chronicle) | pushed out of Top 200 | `chartExit` | same | numbers | unchanged |
| `.numberOneDay` | same (chronicle) | #1 at local midnight; consecutive & cumulative days | `rankSame` with `day:` source | moment_chronicle_test, all_time_moment_service_test | records, watch | reuse |
| `ArtistDominanceKind.sweep` | chart_moment_artist_dominance.dart | holds #1..#tier, tiers 2–10 | `artistSimultaneousThresholdSongs` + `dominance:sweep:<tier>:…` | chart_moment_artist_dominance_test | records | reuse |
| `ArtistDominanceKind.top10` | same | ≥ tier songs in Top 10 (3,5,10) | `dominance:top10:…` | same | records/numbers | reuse |
| `ArtistDominanceKind.hot100` | same | ≥ tier songs on Hot 100 (5,10,15,20) | `dominance:hot100:…` | same | numbers | reuse |
| `DominanceContextKind.none` | same | no verified history claim (token `-`) | in source token | same | — | reuse |
| `DominanceContextKind.chartFirst` | same | no artist did this before (`chart-first`, optional `@<windowStartMs>`) | token | same | **records** | reuse |
| `DominanceContextKind.chartRecord` | same | more songs in zone than anyone before | `chart-record` | same | **records** | reuse |
| `DominanceContextKind.chartRecordTie` | same | ties the record | `chart-record-tie` | same | **records/watch** | reuse |
| `DominanceContextKind.streak` | same | Nth straight week | `streak<N>` | same, music_headlines_weekly_streaks_test | records | reuse |
| `DominanceContextKind.artistFirst` | same | artist's first of this size | `artist-first` | same | records | reuse |
| `DominanceContextKind.personalBest` | same | artist's most in zone | `personal-best` | same | records | reuse |
| `DominanceContextKind.repeat` | same | artist's Nth separate sweep | `repeat<N>` | same | numbers | reuse |
| `ArtistJointControl` (`joint:`) | chart_moment_artist_joint_control.dart | `minimumPositions = 4`, `minimumEach = 2`, no collaboration | `artistSimultaneousThresholdSongs` + `joint:<N>:<partner>:<snapshot>` | chart_moment_artist_joint_control_test | battles | reuse |
| `MilestoneRecordKind.editionTrack` | milestone_record_fact.dart | edition ordinal | `editionTrackMilestone` | milestone_records_test | numbers | reuse |
| `MilestoneRecordKind.editionComplete` | same | edition completion | `editionComplete` | same | records | reuse |
| `MilestoneRecordKind.exclusiveTrack` | same | Deluxe-exclusive ordinal | `editionTrackMilestone` (`exclusiveTrackMilestone` key) | same | numbers | reuse |
| `MilestoneRecordKind.exclusiveComplete` | same | Deluxe-exclusive completion | `editionComplete` (`exclusiveComplete` key) | same | records | reuse |
| `MilestoneRecordKind.fastest` | same | speed record | `artistFastestToStreams` | same | records/compare | reuse |
| `EditionTrackSet.edition` / `.exclusive` | edition_milestone_detector.dart | which track set | key segment | milestone_records_test | — | unchanged |
| `NewReleaseDebutKind.single` | new_release_eligibility.dart | debut of a Single dated after cutoff | NR row, variant `new-release-single` | new_release_eligibility_test, new_release_proof_test, new_release_debut_desk_test | — | unchanged |
| `NewReleaseDebutKind.albumTrack` | same | debut of a track from a new album/EP | NR row, `new-release-albumTrack` | same | — | unchanged |
| `NewReleaseIneligibility.*` (notADebut, reentry, notSongChart, liveScope, noRank, priorChartHistory, entityMismatch, singleDateMissing, singleDateNotNew, albumMissing, releaseFormatUnconfirmed, releaseIsSingleFormat, releaseKindExcluded, albumTitleMissing, noStandardEdition, reissueEdition, editionDateMissing, albumDateNotNew, releaseDateNotProvenBeforeDebut, earlierHistoryUnproven, notRecordedHere) | same | fail-closed reasons a debut is not re-worded | not stored | new_release_debut_safeguards_test, new_release_eligibility_test | — | unchanged |
| Developing story (`moment-developing:` id) | moment_developing.dart, `_writeDeveloping` | ≥2 climbs of one entity/chart/local day | not kept in W | moment_developing_stories_test | — | unchanged |
| `GatedMomentKind.unapprovedCopy` | moment_story_planner.dart | planned family not in `MomentHeadlines.approvedFamilies` (held; `copyGated`) | not shown | moment_editorial_test | **gate a new Sonus Base family until approved** | reuse |
| `MomentTier.major/notable/minor` | moment_family.dart `tierFor` | daily cap for minor (3/day) unless mandatory or polished | — | moment_editorial_test | — | unchanged |
| `MomentStoryFormat.feature/spotlight/bulletin`, `MomentKind.feature/breakthrough/debut/bulletin/exit/hold/milestone` | news/moment_story_format.dart | card layout/label by family | — | moment_bulletin_layout_test, moment_post_card_semantics_test | card style for Sonus Base | extend |
| `MomentCategory.numberOnes/entries/peaks/milestones/artists` | moment_category.dart | feed filter | — | charts_page_test | a "Stats" category may be wanted | extend |

### 2.4 Things that look like scenarios but are not

- `magazine_headline_catalog.dart` / `cover_headline_library.dart` (373 cover-line ids `AR-…`, `SO-…`, `AL-…`): magazine covers from listening totals, not Moments.
- `ChartMomentLongevityCalculator`, `ChartMomentLifetimeStreamService`, `ChartMomentRankObservation`: inputs to detectors, not scenarios.
- `MomentChartJourneyService`: read-only replay for the story page journey; writes nothing.
- `chart_correction_effects` (CHART-ADMIN): retract/reinstate/revise existing Moments; not new scenarios.

---

## 3. Extension points for Sonus Base

### 3.1 Adding the account

1. `MomentPublisher` (`lib/features/charts/presentation/editorial/moment_publisher.dart`): add `sonusBase('Sonus Base', '@sonusbase')`. **Append** it; the enum `name` is persisted in `moment_story_wordings.publisher` and synced as `moment_wording`. Never rename `sonusDaily`/`pulsePop`. Update the doc comment "no other publisher exists".
2. Compile-time exhaustive switches over `MomentPublisher` that will break: `MomentPostCard` avatar icon (`news/moment_post_card.dart` ~l.326), `_publisherColor` (`homecoming/presentation/sections/music_headlines_section.dart` ~l.146).
3. Silent binary checks that must be revisited (no compile error): `MomentEditorialPalette.publisherColor` (`news/moment_story_format.dart` ~l.401: `== pulsePop ? purple : pink`), `MomentPublisherMark` (`news/moment_feed_cards.dart` ~l.662), `ArtistDominanceHeadlines` (`pulse = publisher == pulsePop`), `HomecomingSectionCopy.headlinesCaptionFor({required bool sonusDaily, required bool pulsePop})` and its caller (needs a `sonusBase` flag or a set-based signature + new copy strings), theme tokens for the third colour (contrast ≥ 4.5:1).
4. Do **not** touch the legacy split `_hash('<id>|publisher').isEven ? sonusDaily : pulsePop` in `MomentEditorialDesk._write` and `_writeDeveloping`, nor `MomentEditorialDesk.publisherFor` for existing families: changing either re-voices published stories (for stories without kept words, which is every story shown before the Stage 2 wording start on updated installs).
5. Filters/menus pick up the new value automatically (`charts_page.dart` uses `MomentPublisher.values`); check layout at 320 px.
6. Tests that iterate `MomentPublisher.values` and will fail until each family has lines in the new voice or the tests are scoped to the two existing voices: `moment_editorial_test.dart` (l.277 "six per publisher", l.382, l.611 "both publishers write"), `refined_catalog_validation_test.dart` (l.132 ≥6 texts per publisher), `refined_existing_copy_test.dart` (l.331), `refined_first_zone_copy_test.dart` (l.135), `refined_multiple_zones_copy_test.dart` (l.239), `artist_dominance_story_test.dart` (l.311), `moment_developing_stories_test.dart` (l.308 `expect(publishers, MomentPublisher.values.toSet())`), `charts_page_test.dart` (l.2557). Recommended: restrict those loops to `{sonusDaily, pulsePop}` (the voices the existing families are written in) and add separate Sonus Base tests.

### 3.2 Adding scenario types

Decide first whether a Sonus Base scenario is (a) a new **telling** of facts already persisted, or (b) a new **fact** that must be persisted.

**(a) New family over existing events (preferred; no schema/sync change).** Battles (`artistTopArtist`, #1 rival `relatedEntity`, `losesNumberOne`, joint control), records (dominance contexts, speed records, peaks, holds), numbers (stream/weeks milestones, career ordinals) can be re-told by Sonus Base from rows already stored. Touch:
- `MomentFamily` (append values; names are persisted in `moment_story_wordings.family` and in story ids are not, but renaming breaks kept words). Add predicates as needed (`isSonusBase`), and `tierFor`, `isRelease`, `isNumberOne` (default arms exist).
- Exhaustive `MomentFamily` switches (compile errors): `MomentCategory.of` (`moment_category.dart` l.16), `MomentEditorialDesk._status` (l.~795), `MomentEditorialDesk.publisherFor` (l.876).
- Non-exhaustive family sets to review: `MomentHeadlines.approvedFamilies` (fail-closed gate: a family not listed is held as `GatedMomentKind.unapprovedCopy`), `_kicker`, `rank:` switch in `_write`, `_supportingText` sets, `MomentClimb.families/headlineFamilies`, `MomentStoryFormat.of`/`MomentKind.of`, `MomentVisuals.select`, `MusicHeadlineQualifier._noChartClaim`, `HomeHeadlineStreaks._told`, `MomentChronicle._replacedByMove`, `NewReleaseDebutHeadlines.replacesFamilies`, `MomentStoryPlanner._toldMove`.
- Planning: today one group yields stories via `MomentStoryPlanner.plan` (refined), `MomentFamily.of` (legacy), `MomentChronicle.revise`, `MilestoneRecordStories.plan`. Sonus Base should be a **parallel, additive desk step** modelled on `MilestoneRecordStories` (split → plan → write with its own `previousVariant` chain, stories inserted beside the group's other stories) so existing stories, ids, variant rotation and kept words stay byte-identical. Story ids must be new suffixes (e.g. `#base-<kind>`) so they never collide with existing `#<kind>` ids or wording keys.
- Wording: a dedicated catalog (like `MilestoneRecordHeadlines` / `ArtistDominanceHeadlines`), **not** edits to `MomentHeadlines._library` (frozen; golden `legacy_moments_v1.json`, test "keeps its 384 headlines") or `RefinedHeadlineCatalog.standard` v1 (frozen; golden `refined_catalog_v1_moments.json`). If refined catalog lines are needed, add catalog **version 2** (`RefinedHeadlineCatalog.versions`, raise `ChartMomentRules.currentCatalogVersion`, new start `refined_catalog_v2`).
- Start gate: add a write-once start so nothing is backfilled: new store interface in `moment_rules_activation.dart` (pattern `MomentMilestoneRecordsStore` + `milestoneRecordsFrom()`), a field + `withX()` on `ChartMomentRules` (and propagate it through **every** existing `with…` copy method), a key in `SharedPreferencesMomentRulesActivationStore`, a name in `MomentRuleStartNames` + `known()` (+ `recordingOnly` if it only gates recording), the `_carriedStarts()` list used by `reconcileStarts`, and gating in `deviceMomentRulesActivation` behind an approval predicate (e.g. `MomentHeadlines.sonusBaseApproved()`).

**(b) New persisted fact.** Needed for forecasts / record watch (forward-looking, not a verified past achievement), head-to-head battle outcomes not derivable from one play, or comparisons over windows. Options, in order of safety:
1. Encode in an existing Sonus-1.0 type with a `source_id` prefix (the dominance/joint pattern) — only if the row is also *true* when read by an older build as that type (that was the condition for dominance). Usually not true for statistics → avoid.
2. New `ChartMomentEventType` values (append; persisted by `name`). Required: owner approval of a compatibility plan (comment block in `chart_moment_event_type.dart`); update `ChartMomentFeedAggregator._priority` (exhaustive, compile error) with a priority below existing facts so lead facts of existing groups don't change; update `all_time_moment_service_test.dart` ("no event type is added…"); keep them **out** of `MomentArchiveCompatibility.sonus10EventTypes` so they go to `moment_event` (needs `moment_records_v1`), never `all_time_moment`; ensure `MilestoneRecordFact.isRecord`-style split so they don't alter existing stories' `relatedEntity`; `threshold`/rank CHECKs (1..200) may force using `milestone_value`/`qualified_stream_count`; `moment_kind_label.dart` and `chart_correction_impact_view.dart` have default arms (review labels).
3. A separate table (e.g. `sonus_base_events`) with its own versioned migration, backup coverage (`BackupTableCoverage`, `SqliteRestoreExecutor`, `RecoveryDataCategory`), permanent-deletion handling and, if synced, a new `CloudArchiveKind` + server migration (the `sonus_archive_records_kind_check` constraint) + capability flag + `settings_data_coverage.dart` and `SqliteCloudArchiveStore` switches (both exhaustive over `CloudArchiveKind`). Best fit for **forecasts/record watch**, which should not live in an immutable "achievements" ledger and should not be presented with the same "verified fact" status (`MomentFacts` / headline rules forbid guessed claims).

Detectors: all-time facts belong in `AllTimeMomentService._replayer` (respect `_storiesFrom`, deletion cutoff, correction provenance guard, `restoreGeneration`, and `MomentRecordsHold` if the fact depends on full history); weekly facts in `ChartFinalizationService._detectFinalizedMoments` are **retired** from 2026-12-06 — any Sonus Base weekly statistic would need that retirement revisited or a new source (e.g. `Sonus100HistoryService` lifetime weekly records).

### 3.3 Tests to add/update

- New: family → category/status/publisher/kicker mapping; planner/desk output for each new family; publisher attribution (`publisherFor` returns `sonusBase` for new families only; existing families unchanged); legacy golden unchanged (`legacy_rendering_golden_test.dart`) and refined golden unchanged; kept-wording round trip with `publisher = 'sonusBase'` (`moment_records_schema_migration_test`, `MomentStoryWordings.told`); start activation write-once and reconcile (`moment_rules_activation_test`, `moment_rule_starts_reconcile_test`, `charts_scope_*_gate_test` pattern); Home caption/colour with three publishers (`heavy_and_headlines_sections_test`, `music_headlines_streaks_test`); card semantics (`moment_post_card_semantics_test`).
- If new event types: `all_time_moment_service_test` type-set lock, `milestone_record_archive_test`-style archive routing test, `cloud_archive_sync_service_test`, `backup_table_coverage_test`, `chart_moment_feed_aggregator_test` priority.
- Gap found: `releaseChartDeparture` has no test reference; `artistFirstNumberOneAlbum` / `artistNthNumberOneAlbum` have no direct enum reference in tests.

### 3.4 Pitfalls

- **Persisted enum names**: `chart_moment_events.event_type`, `scope`, `moment_story_wordings.family` / `publisher`, `new_release_debut_publications.kind`, `moment_rule_starts.name`, all cloud payloads. Append only; never rename or reorder-dependent logic (`values.first` is used in some test fixtures).
- **Sonus 1.0 strict reader**: any unknown `event_type` in `all_time_moment` breaks 1.0 feeds permanently; `sonus10EventTypes` must never grow.
- **Exhaustive switches**: `ChartMomentFeedAggregator._priority` (event types), `MomentCategory.of`, `MomentEditorialDesk._status`, `MomentEditorialDesk.publisherFor` (families), `MomentPostCard` / `_publisherColor` (publishers), `AllTimeMomentService._eventFor` and `AllTimeAchievement.deduplicationKey` (achievement types), `SqliteCloudArchiveStore` / `SettingsDataCoverage` (archive kinds).
- **Story stability**: headline choice hashes `'<storyId>|headline'` over the candidate list and avoids the previous story's variant; inserting Sonus Base stories into the same `previousVariant` chain re-words neighbours whose words were not yet kept. Use a separate chain (as milestone records do).
- **Variant ids must be globally unique** across families (`refined_catalog_validation_test` "refined line ids never repeat").
- **Fallback flips publisher**: if no line in the chosen voice fits, `_write` uses another publisher's line and the story's account changes. A Sonus Base family must have Sonus Base lines for every fact combination, or the fallback must be restricted.
- **Kept words override**: `MomentStoryWordings.told` keys on `storyId` + `family`; reusing an existing story id for a Sonus Base story would show the old account's words.
- **Starts are write-once and `recordingOnly` starts are never adopted** from other devices; a recording-only Sonus Base start means each device starts separately (by design: no backfill).
- **Weekly Moments retired** (2026-12-06) and **live scope dormant**: do not build Sonus Base on `finalized`/`live` producers without an explicit decision.
- **Sync contracts**: new kinds require a Supabase migration (kind CHECK + tombstone trigger), capability flag, gateway handling; `new_release_debut_publications` and non-dominance weekly rows are local-only today. The `localOnlyTypes` doc comments are stale (records are uploaded as `moment_event`).
- **Verified-facts principle**: every Moments headline states only recorded facts (`HeadlineVariant.requires` / `fits`). Forecasts and record watch are speculative by nature; label them distinctly and keep them out of `chart_moment_events`.

## Appendix A. Every headline/line identifier, by family

Generated by enumerating the catalogs on branch app-update-1.6 (no sampling). `d` = Sonus Daily line, `p` = PulsePop line, by convention of the id; the authoritative publisher is the `HeadlineVariant.publisher` field.

### A.1 Legacy SN-45 catalog: `MomentHeadlines._library` (lib/features/charts/presentation/editorial/moment_headlines.dart)

431 lines over 43 families. Never edited (golden: test/features/charts/presentation/editorial/goldens/legacy_moments_v1.json).

| Family | # | Line ids |
|---|---|---|
| `songDebutNumberOne` | 12 | `song-debut-1-d1`, `song-debut-1-d2`, `song-debut-1-d3`, `song-debut-1-d4`, `song-debut-1-d5`, `song-debut-1-d6`, `song-debut-1-p1`, `song-debut-1-p2`, `song-debut-1-p3`, `song-debut-1-p4`, `song-debut-1-p5`, `song-debut-1-p6` |
| `songDebutTop10` | 12 | `song-debut-10-d1`, `song-debut-10-d2`, `song-debut-10-d3`, `song-debut-10-d4`, `song-debut-10-d5`, `song-debut-10-d6`, `song-debut-10-p1`, `song-debut-10-p2`, `song-debut-10-p3`, `song-debut-10-p4`, `song-debut-10-p5`, `song-debut-10-p6` |
| `songDebut` | 12 | `song-debut-d1`, `song-debut-d2`, `song-debut-d3`, `song-debut-d4`, `song-debut-d5`, `song-debut-d6`, `song-debut-p1`, `song-debut-p2`, `song-debut-p3`, `song-debut-p4`, `song-debut-p5`, `song-debut-p6` |
| `songBubblingUnderDebut` | 12 | `song-bu-debut-d1`, `song-bu-debut-d2`, `song-bu-debut-d3`, `song-bu-debut-d4`, `song-bu-debut-d5`, `song-bu-debut-d6`, `song-bu-debut-p1`, `song-bu-debut-p2`, `song-bu-debut-p3`, `song-bu-debut-p4`, `song-bu-debut-p5`, `song-bu-debut-p6` |
| `songHot100Breakthrough` | 12 | `song-break-d1`, `song-break-d2`, `song-break-d3`, `song-break-d4`, `song-break-d5`, `song-break-d6`, `song-break-p1`, `song-break-p2`, `song-break-p3`, `song-break-p4`, `song-break-p5`, `song-break-p6` |
| `songFirstNumberOne` | 12 | `song-1-d1`, `song-1-d2`, `song-1-d3`, `song-1-d4`, `song-1-d5`, `song-1-d6`, `song-1-p1`, `song-1-p2`, `song-1-p3`, `song-1-p4`, `song-1-p5`, `song-1-p6` |
| `songReturnsToNumberOne` | 12 | `song-1-again-d1`, `song-1-again-d2`, `song-1-again-d3`, `song-1-again-d4`, `song-1-again-d5`, `song-1-again-d6`, `song-1-again-p1`, `song-1-again-p2`, `song-1-again-p3`, `song-1-again-p4`, `song-1-again-p5`, `song-1-again-p6` |
| `songNewPeak` | 12 | `song-peak-d1`, `song-peak-d2`, `song-peak-d3`, `song-peak-d4`, `song-peak-d5`, `song-peak-d6`, `song-peak-p1`, `song-peak-p2`, `song-peak-p3`, `song-peak-p4`, `song-peak-p5`, `song-peak-p6` |
| `songPeakMatch` | 12 | `song-repeak-d1`, `song-repeak-d2`, `song-repeak-d3`, `song-repeak-d4`, `song-repeak-d5`, `song-repeak-d6`, `song-repeak-p1`, `song-repeak-p2`, `song-repeak-p3`, `song-repeak-p4`, `song-repeak-p5`, `song-repeak-p6` |
| `songBigClimb` | 12 | `song-climb-d1`, `song-climb-d2`, `song-climb-d3`, `song-climb-d4`, `song-climb-d5`, `song-climb-d6`, `song-climb-p1`, `song-climb-p2`, `song-climb-p3`, `song-climb-p4`, `song-climb-p5`, `song-climb-p6` |
| `songBiggestGainer` | 12 | `song-gainer-d1`, `song-gainer-d2`, `song-gainer-d3`, `song-gainer-d4`, `song-gainer-d5`, `song-gainer-d6`, `song-gainer-p1`, `song-gainer-p2`, `song-gainer-p3`, `song-gainer-p4`, `song-gainer-p5`, `song-gainer-p6` |
| `songReentry` | 12 | `song-reentry-d1`, `song-reentry-d2`, `song-reentry-d3`, `song-reentry-d4`, `song-reentry-d5`, `song-reentry-d6`, `song-reentry-p1`, `song-reentry-p2`, `song-reentry-p3`, `song-reentry-p4`, `song-reentry-p5`, `song-reentry-p6` |
| `songStreamMilestone` | 12 | `song-streams-d1`, `song-streams-d2`, `song-streams-d3`, `song-streams-d4`, `song-streams-d5`, `song-streams-d6`, `song-streams-p1`, `song-streams-p2`, `song-streams-p3`, `song-streams-p4`, `song-streams-p5`, `song-streams-p6` |
| `songWeeksMilestone` | 12 | `song-weeks-d1`, `song-weeks-d2`, `song-weeks-d3`, `song-weeks-d4`, `song-weeks-d5`, `song-weeks-d6`, `song-weeks-p1`, `song-weeks-p2`, `song-weeks-p3`, `song-weeks-p4`, `song-weeks-p5`, `song-weeks-p6` |
| `artistFirstHot100` | 12 | `artist-hot100-d1`, `artist-hot100-d2`, `artist-hot100-d3`, `artist-hot100-d4`, `artist-hot100-d5`, `artist-hot100-d6`, `artist-hot100-p1`, `artist-hot100-p2`, `artist-hot100-p3`, `artist-hot100-p4`, `artist-hot100-p5`, `artist-hot100-p6` |
| `artistFirstTop10` | 12 | `artist-top10-d1`, `artist-top10-d2`, `artist-top10-d3`, `artist-top10-d4`, `artist-top10-d5`, `artist-top10-d6`, `artist-top10-p1`, `artist-top10-p2`, `artist-top10-p3`, `artist-top10-p4`, `artist-top10-p5`, `artist-top10-p6` |
| `artistNthTop10` | 12 | `artist-top10-n-d1`, `artist-top10-n-d2`, `artist-top10-n-d3`, `artist-top10-n-d4`, `artist-top10-n-d5`, `artist-top10-n-d6`, `artist-top10-n-p1`, `artist-top10-n-p2`, `artist-top10-n-p3`, `artist-top10-n-p4`, `artist-top10-n-p5`, `artist-top10-n-p6` |
| `artistFirstNumberOne` | 12 | `artist-1-d1`, `artist-1-d2`, `artist-1-d3`, `artist-1-d4`, `artist-1-d5`, `artist-1-d6`, `artist-1-p1`, `artist-1-p2`, `artist-1-p3`, `artist-1-p4`, `artist-1-p5`, `artist-1-p6` |
| `artistNthNumberOne` | 12 | `artist-1-n-d1`, `artist-1-n-d2`, `artist-1-n-d3`, `artist-1-n-d4`, `artist-1-n-d5`, `artist-1-n-d6`, `artist-1-n-p1`, `artist-1-n-p2`, `artist-1-n-p3`, `artist-1-n-p4`, `artist-1-n-p5`, `artist-1-n-p6` |
| `artistTopArtist` | 12 | `artist-top-d1`, `artist-top-d2`, `artist-top-d3`, `artist-top-d4`, `artist-top-d5`, `artist-top-d6`, `artist-top-p1`, `artist-top-p2`, `artist-top-p3`, `artist-top-p4`, `artist-top-p5`, `artist-top-p6` |
| `artistStreamMilestone` | 12 | `artist-streams-d1`, `artist-streams-d2`, `artist-streams-d3`, `artist-streams-d4`, `artist-streams-d5`, `artist-streams-d6`, `artist-streams-p1`, `artist-streams-p2`, `artist-streams-p3`, `artist-streams-p4`, `artist-streams-p5`, `artist-streams-p6` |
| `artistSimultaneous` | 12 | `artist-sim-d1`, `artist-sim-d2`, `artist-sim-d3`, `artist-sim-d4`, `artist-sim-d5`, `artist-sim-d6`, `artist-sim-p1`, `artist-sim-p2`, `artist-sim-p3`, `artist-sim-p4`, `artist-sim-p5`, `artist-sim-p6` |
| `releaseDebutNumberOne` | 12 | `release-debut-1-d1`, `release-debut-1-d2`, `release-debut-1-d3`, `release-debut-1-d4`, `release-debut-1-d5`, `release-debut-1-d6`, `release-debut-1-p1`, `release-debut-1-p2`, `release-debut-1-p3`, `release-debut-1-p4`, `release-debut-1-p5`, `release-debut-1-p6` |
| `releaseDebut` | 12 | `release-debut-d1`, `release-debut-d2`, `release-debut-d3`, `release-debut-d4`, `release-debut-d5`, `release-debut-d6`, `release-debut-p1`, `release-debut-p2`, `release-debut-p3`, `release-debut-p4`, `release-debut-p5`, `release-debut-p6` |
| `releaseReachesNumberOne` | 12 | `release-1-d1`, `release-1-d2`, `release-1-d3`, `release-1-d4`, `release-1-d5`, `release-1-d6`, `release-1-p1`, `release-1-p2`, `release-1-p3`, `release-1-p4`, `release-1-p5`, `release-1-p6` |
| `releaseReturnsToNumberOne` | 12 | `release-1-again-d1`, `release-1-again-d2`, `release-1-again-d3`, `release-1-again-d4`, `release-1-again-d5`, `release-1-again-d6`, `release-1-again-p1`, `release-1-again-p2`, `release-1-again-p3`, `release-1-again-p4`, `release-1-again-p5`, `release-1-again-p6` |
| `releaseNewPeak` | 12 | `release-peak-d1`, `release-peak-d2`, `release-peak-d3`, `release-peak-d4`, `release-peak-d5`, `release-peak-d6`, `release-peak-p1`, `release-peak-p2`, `release-peak-p3`, `release-peak-p4`, `release-peak-p5`, `release-peak-p6` |
| `releaseReentry` | 12 | `release-reentry-d1`, `release-reentry-d2`, `release-reentry-d3`, `release-reentry-d4`, `release-reentry-d5`, `release-reentry-d6`, `release-reentry-p1`, `release-reentry-p2`, `release-reentry-p3`, `release-reentry-p4`, `release-reentry-p5`, `release-reentry-p6` |
| `releaseStreamMilestone` | 12 | `release-streams-d1`, `release-streams-d2`, `release-streams-d3`, `release-streams-d4`, `release-streams-d5`, `release-streams-d6`, `release-streams-p1`, `release-streams-p2`, `release-streams-p3`, `release-streams-p4`, `release-streams-p5`, `release-streams-p6` |
| `releaseWeeksMilestone` | 12 | `release-weeks-d1`, `release-weeks-d2`, `release-weeks-d3`, `release-weeks-d4`, `release-weeks-d5`, `release-weeks-d6`, `release-weeks-p1`, `release-weeks-p2`, `release-weeks-p3`, `release-weeks-p4`, `release-weeks-p5`, `release-weeks-p6` |
| `artistFirstNumberOneRelease` | 12 | `artist-release-1-d1`, `artist-release-1-d2`, `artist-release-1-d3`, `artist-release-1-d4`, `artist-release-1-d5`, `artist-release-1-d6`, `artist-release-1-p1`, `artist-release-1-p2`, `artist-release-1-p3`, `artist-release-1-p4`, `artist-release-1-p5`, `artist-release-1-p6` |
| `artistNthNumberOneRelease` | 12 | `artist-release-1-n-d1`, `artist-release-1-n-d2`, `artist-release-1-n-d3`, `artist-release-1-n-d4`, `artist-release-1-n-d5`, `artist-release-1-n-d6`, `artist-release-1-n-p1`, `artist-release-1-n-p2`, `artist-release-1-n-p3`, `artist-release-1-n-p4`, `artist-release-1-n-p5`, `artist-release-1-n-p6` |
| `songSelfReplacement` | 4 | `song-self-1-d1`, `song-self-1-d2`, `song-self-1-p1`, `song-self-1-p2` |
| `releaseSelfReplacement` | 2 | `release-self-1-d1`, `release-self-1-p1` |
| `songFirstThreshold` | 4 | `song-zone-d1`, `song-zone-d2`, `song-zone-p1`, `song-zone-p2` |
| `releaseFirstThreshold` | 2 | `release-zone-d1`, `release-zone-p1` |
| `songThresholds` | 2 | `song-zones-d1`, `song-zones-p1` |
| `releaseThresholds` | 2 | `release-zones-d1`, `release-zones-p1` |
| `artistRepeatNumberOne` | 2 | `artist-repeat-1-d1`, `artist-repeat-1-p1` |
| `artistRepeatNumberOneRelease` | 2 | `artist-release-repeat-1-d1`, `artist-release-repeat-1-p1` |
| `artistSimultaneousReleases` | 3 | `artist-sim-release-d1`, `artist-sim-release-d2`, `artist-sim-release-p1` |
| `songHot100MajorJump` | 12 | `song-jump-d1`, `song-jump-d2`, `song-jump-d3`, `song-jump-d4`, `song-jump-d5`, `song-jump-d6`, `song-jump-p1`, `song-jump-p2`, `song-jump-p3`, `song-jump-p4`, `song-jump-p5`, `song-jump-p6` |
| `songHot100ClimbRun` | 12 | `song-run-d1`, `song-run-d2`, `song-run-d3`, `song-run-d4`, `song-run-d5`, `song-run-d6`, `song-run-p1`, `song-run-p2`, `song-run-p3`, `song-run-p4`, `song-run-p5`, `song-run-p6` |

### A.2 Refined catalog v1: `RefinedHeadlineCatalog.standard` (refined_headline_catalog.dart)

- **Overrides** (64; same id, new text for refined stories): `song-gainer-d6`, `song-gainer-p6`, `artist-sim-p4`, `artist-hot100-d5`, `artist-1-d6`, `artist-hot100-p4`, `artist-top-p3`, `artist-sim-p2`, `artist-1-d1`, `artist-1-n-d1`, `artist-release-1-d1`, `artist-release-1-n-d1`, `release-debut-1-d6`, `release-debut-1-p5`, `release-debut-1-p6`, `song-debut-10-p4`, `song-1-p4`, `song-debut-p6`, `release-debut-p3`, `release-debut-1-d1`, `release-debut-1-d3`, `release-debut-d1`, `release-debut-d3`, `release-1-d1`, `release-1-d2`, `release-1-d3`, `release-1-d4`, `release-1-again-d1`, `release-1-again-d2`, `release-1-again-p1`, `release-1-again-p5`, `release-peak-d1`, `release-peak-d4`, `release-peak-d5`, `release-peak-d6`, `release-peak-p1`, `release-peak-p5`, `release-reentry-d1`, `release-reentry-d2`, `release-reentry-d4`, `release-reentry-p1`, `release-streams-d1`, `release-streams-d3`, `release-streams-d6`, `release-streams-p1`, `release-streams-p5`, `song-weeks-p5`, `song-jump-d4`, `song-jump-d6`, `song-jump-p4`, `song-run-d3`, `song-run-d6`, `song-run-p4`, `song-break-p3`, `song-break-d2`, `song-zone-d2`, `song-zone-p1`, `song-zone-p2`, `release-zone-p1`, `release-self-1-d1`, `release-self-1-p1`, `artist-repeat-1-p1`, `artist-release-repeat-1-p1`, `song-zones-p1`
- **Exclusions** (20; legacy line withheld from refined stories, some conditionally): `song-debut-1-p4`, `song-debut-10-p6`, `song-debut-p2`, `song-bu-debut-p2`, `song-bu-debut-p5`, `song-break-d5`, `song-peak-p2`, `song-repeak-d5`, `song-climb-d5`, `song-gainer-d5`, `song-reentry-d5`, `song-streams-d4`, `song-streams-p6`, `artist-top10-d5`, `song-break-p4`, `song-break-p3`, `song-break-d2`, `song-zones-d1`, `song-zones-p1`, `release-zones-d1`
- **Additions** (115 in-file, plus `ArtistDominanceHeadlines.additions` below):

| Family | # | Added line ids |
|---|---|---|
| `songThresholds` | 10 | `song-zones-d2`, `song-zones-d3`, `song-zones-d4`, `song-zones-d5`, `song-zones-d6`, `song-zones-p2`, `song-zones-p3`, `song-zones-p4`, `song-zones-p5`, `song-zones-p6` |
| `releaseThresholds` | 10 | `release-zones-d2`, `release-zones-d3`, `release-zones-d4`, `release-zones-d5`, `release-zones-d6`, `release-zones-p2`, `release-zones-p3`, `release-zones-p4`, `release-zones-p5`, `release-zones-p6` |
| `artistRepeatNumberOne` | 10 | `artist-repeat-1-d2`, `artist-repeat-1-d3`, `artist-repeat-1-d4`, `artist-repeat-1-d5`, `artist-repeat-1-d6`, `artist-repeat-1-p2`, `artist-repeat-1-p3`, `artist-repeat-1-p4`, `artist-repeat-1-p5`, `artist-repeat-1-p6` |
| `artistRepeatNumberOneRelease` | 10 | `artist-release-repeat-1-d2`, `artist-release-repeat-1-d3`, `artist-release-repeat-1-d4`, `artist-release-repeat-1-d5`, `artist-release-repeat-1-d6`, `artist-release-repeat-1-p2`, `artist-release-repeat-1-p3`, `artist-release-repeat-1-p4`, `artist-release-repeat-1-p5`, `artist-release-repeat-1-p6` |
| `artistSimultaneousReleases` | 9 | `artist-sim-release-d3`, `artist-sim-release-d4`, `artist-sim-release-d5`, `artist-sim-release-d6`, `artist-sim-release-p2`, `artist-sim-release-p3`, `artist-sim-release-p4`, `artist-sim-release-p5`, `artist-sim-release-p6` |
| `songSelfReplacement` | 8 | `song-self-1-d3`, `song-self-1-d4`, `song-self-1-d5`, `song-self-1-d6`, `song-self-1-p3`, `song-self-1-p4`, `song-self-1-p5`, `song-self-1-p6` |
| `releaseSelfReplacement` | 10 | `release-self-1-d2`, `release-self-1-d3`, `release-self-1-d4`, `release-self-1-d5`, `release-self-1-d6`, `release-self-1-p2`, `release-self-1-p3`, `release-self-1-p4`, `release-self-1-p5`, `release-self-1-p6` |
| `songFirstThreshold` | 8 | `song-zone-d3`, `song-zone-d4`, `song-zone-d5`, `song-zone-d6`, `song-zone-p3`, `song-zone-p4`, `song-zone-p5`, `song-zone-p6` |
| `releaseFirstThreshold` | 10 | `release-zone-d2`, `release-zone-d3`, `release-zone-d4`, `release-zone-d5`, `release-zone-d6`, `release-zone-p2`, `release-zone-p3`, `release-zone-p4`, `release-zone-p5`, `release-zone-p6` |
| `songBubblingUnderFall` | 12 | `song-bu-fall-d1`, `song-bu-fall-d2`, `song-bu-fall-d3`, `song-bu-fall-d4`, `song-bu-fall-d5`, `song-bu-fall-d6`, `song-bu-fall-p1`, `song-bu-fall-p2`, `song-bu-fall-p3`, `song-bu-fall-p4`, `song-bu-fall-p5`, `song-bu-fall-p6` |
| `songHot100Exit` | 12 | `song-exit-d1`, `song-exit-d2`, `song-exit-d3`, `song-exit-d4`, `song-exit-d5`, `song-exit-d6`, `song-exit-p1`, `song-exit-p2`, `song-exit-p3`, `song-exit-p4`, `song-exit-p5`, `song-exit-p6` |
| `songHot100Breakthrough` | 6 | `song-break-d7`, `song-break-d8`, `song-break-d9`, `song-break-p7`, `song-break-p8`, `song-break-p9` |

### A.3 Artist dominance lines: `ArtistDominanceHeadlines` (artist_dominance_headlines.dart), appended to the refined catalog

| Family | # | Line ids |
|---|---|---|
| `artistHot100Presence` | 12 | `artist-hot100-count-d1`, `artist-hot100-count-d2`, `artist-hot100-count-d3`, `artist-hot100-count-d4`, `artist-hot100-count-d5`, `artist-hot100-count-d6`, `artist-hot100-count-p1`, `artist-hot100-count-p2`, `artist-hot100-count-p3`, `artist-hot100-count-p4`, `artist-hot100-count-p5`, `artist-hot100-count-p6` |
| `artistJointControl` | 12 | `artist-joint-d1`, `artist-joint-d2`, `artist-joint-d3`, `artist-joint-d4`, `artist-joint-d5`, `artist-joint-d6`, `artist-joint-p1`, `artist-joint-p2`, `artist-joint-p3`, `artist-joint-p4`, `artist-joint-p5`, `artist-joint-p6` |
| `artistChartSweep` | 12 | `artist-sweep-d1`, `artist-sweep-d2`, `artist-sweep-d3`, `artist-sweep-d4`, `artist-sweep-d5`, `artist-sweep-d6`, `artist-sweep-p1`, `artist-sweep-p2`, `artist-sweep-p3`, `artist-sweep-p4`, `artist-sweep-p5`, `artist-sweep-p6` |
| `artistTop10Presence` | 12 | `artist-top10-count-d1`, `artist-top10-count-d2`, `artist-top10-count-d3`, `artist-top10-count-d4`, `artist-top10-count-d5`, `artist-top10-count-d6`, `artist-top10-count-p1`, `artist-top10-count-p2`, `artist-top10-count-p3`, `artist-top10-count-p4`, `artist-top10-count-p5`, `artist-top10-count-p6` |

### A.4 Device-polish climb lines: `ClimbHeadlines` (moment_climb.dart), used by non-refined stories after `devicePolishFromUtc` for `MomentClimb.headlineFamilies`

`climb-big-d1`, `climb-big-d2`, `climb-big-p1`, `climb-big-p2`, `climb-first1-d1`, `climb-first1-p1`, `climb-gainer-d1`, `climb-gainer-p1`, `climb-match-d1`, `climb-match-p1`, `climb-peak-d1`, `climb-peak-p1`, `climb-release-d1`, `climb-release-d2`, `climb-release-p1`, `climb-release-p2`, `climb-return1-d1`, `climb-return1-p1`

### A.5 Chronicle lines: `MomentChronicle._tell` (moment_chronicle.dart)

`hold-1-d1`, `hold-1-d2`, `hold-n-d1`, `hold-n-d2`, `hold-n-d3`, `hot100-exit-d1`, `hot100-exit-d2`, `chart-exit-d1`, `chart-exit-d2`, `hot100-return-p1`, `hot100-return-p2`, `move-p1`, `move-p2`, `move-p3`, `move-d1`, `move-p0`

### A.6 Milestone record lines: `MilestoneRecordHeadlines.lines` (milestone_record_stories.dart), all Sonus Daily

`ED-d1` (editionMilestone), `ED-d2` (editionMilestone), `EC-d1` (editionComplete), `EC-d2` (editionComplete), `EX-d1` (deluxeExtras), `EX-d2` (deluxeExtras), `EXC-d1` (deluxeExtras), `FR-d1` (artistSpeedRecord), `FR-d2` (artistSpeedRecord)

### A.7 Generated / fixed variant ids

- `developing-d`, `developing-p`: developing climb stories (`MomentEditorialDesk._writeDeveloping`).
- `new-release-single`, `new-release-albumTrack`: `NewReleasePublication.variantId` (`new-release-${kind.name}`).
- `neutral-<family.name>`: plain fallback when no catalog line fits (`MomentEditorialDesk._write`).
- Planner variant guards: `MomentStoryPlanner.fromBubblingUnderVariants` = `song-break-d5`, `song-break-d6`, `song-break-p2`, `song-break-p4`; `misleadingArrivalVariants` (empty since Batch 4).
