# Proposed cloud migration 20261210000003: the old-client gate for chart corrections

**Status: proposed, not deployed.** CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10, local development and testing only).

This folder sits outside `supabase/migrations`, like `20261210000002`. That keeps two safeguards in place:
- the deploy scripts' later-migration refusal still holds;
- `supabase db push` never sees it.

## The hazard

The installed Sonus 1.5 (`53492e2`) already knows the `chart_correction` kind, and two of its behaviours make that dangerous:

1. **Its pull reads every kind it knows, whatever the probe says.**
   - `CloudArchiveSyncService._pull` runs `readPage`, and `_owned()` filters on `kind in (<its kinds>)`, which includes `chart_correction`.
   - It applies every correction it reads (`SqliteCloudArchiveStore.apply` → `_applyCorrection`), with no effects support.
   - **Consequence:** a Moment the corrected history no longer supports stays official on that device, and it can publish achievements the corrected history does not have.
2. **With `chart_corrections_v1` in the probe, it also sends corrections.** It allows Chart Administration while signed in and uploads its ledger.

`20261208000001`, applied alone, does both: it creates the kind and advertises `chart_corrections_v1`. **From that moment, a 1.5 device can apply or originate corrections without effects.**

## The gate (server-enforced)

| Measure | What 1.5 can no longer do |
|---|---|
| New ledger kind `chart_correction_v2`. 1.5 builds every read from its own fixed kind list, so a v2 row never reaches it. | read (and so apply) any correction |
| BEFORE INSERT write gate: a new live `chart_correction` (v1) row is skipped, from any client. No v1 row can exist. | send a correction (and no other device can send one it would read) |
| The write gate also skips a live `chart_correction_v2`, `chart_correction_effect` or `chart_audit_standing` without the writer mark. | write audit records |
| The write gate also skips a live `all_time_moment` or `moment_event` without the writer mark, **while that account has a live correction**. | publish an achievement the corrected history may not have (its Moments wait on its device until it is updated) |
| `writer_capability` column, set to `chart_corrections_v2` by effects-aware clients | (marks the writer) |
| Probe: `chart_corrections_v2` replaces `chart_corrections_v1` | 1.5 sees corrections as unsupported: it refuses Chart Administration while signed in and sends and catches up none |

**Skipped, never raised.** A skipped insert returns no row. 1.5 reads that as a write that has not landed yet, and its `_resolve` finds no cloud copy and returns: "Retried next sync". Its sync pass carries on, so its listening history keeps uploading. A raised error would abort the pass and hold back its listening.

**Tombstones always pass.** Permanent deletion keeps working on every version.

**Unaffected:**
- accounts with no correction;
- listening history;
- playlists;
- lyrics and the other kinds.

## Order (what it implies for deployment)

`20261208000001` → `20261210000001` (Stage 2) → `20261210000002` (audit kinds) → **`20261210000003` (gate)**, all **in one transaction**.

- **Each guard depends on the previous migration.** Stage 2 needs `chart_corrections_v1`, `20261210000002` needs `moment_records_v1`, and the gate needs `chart_audit_v1`. So the gate can only come last, and Stage 2's guard means `chart_corrections_v1` must be advertised at some point.
- **One transaction keeps that point invisible.** No client ever observes the intermediate probe or could write a v1 row. This was tested on the local stack: a second session read the probe while the chain's transaction was held open, and saw only the old probe.
- **The gate's guard refuses to run if a live v1 correction exists.** That is the evidence the window was open, and the situation must be reconciled first.
- **Never apply `20261208000001` on its own.** The reviewed `staging/cs-local/deploy/sn50_cc_migrate.ps1` does exactly that. It, its runbook and the 19-file `Check-Repo` must be replaced before any deployment, which needs production authorisation.
- **If `20261208000001` is ever re-run by mistake after the gate**, the probe advertises `chart_corrections_v1` again, but the write gate still refuses every v1 correction (tested). Re-run the chain to restore the probe.

## Limits

- **The mark is not authentication.** A modified client could set the writer mark. The gate stops incompatible clients, not malicious ones; a malicious client is limited, as today, to its own account by RLS.
- **Older devices keep showing what they already have.** A 1.5 device keeps the Moments it told before any correction, and shows them as official on that device, because it never sees effects. They are corrected on every updated device. Nothing new reaches it, or comes from it, once the account has a correction.
- **A 1.5 device's Moments after a correction stay on that device** until it is updated. The updated build then judges them with the effects model and publishes them marked.
- **Cost on a 1.5 device:** each held Moment costs one skipped insert and one fetch per sync pass.

## Files

| File | Purpose |
|---|---|
| `migration.sql` | the gate |
| `rollback.sql` | **fails closed**: removes the write gate; the probe advertises no corrections capability at all, never `chart_corrections_v1`; rows kept; the kind check is narrowed only if no v2 row exists |
| `test.sql` | SQL gates as the owner and through RLS as the `authenticated` role, sending exactly what 1.5 and a Phase 3 client send |

Rehearsal: `C:/dev/sonus/test_runs/2026-12-10-chart-admin/phase3/cloud_gates/run_phase3_chain_gates.sh`. Run it on the isolated `sonus_cs_local` stack only (port 55722, marker checked).
