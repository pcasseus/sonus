# Proposed cloud migration 20261210000002: chart correction audit

**Status: proposed, not deployed.** CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10).

This folder sits outside `supabase/migrations`. That keeps two safeguards in place:
- **The deploy scripts' later-migration refusal still holds.** `staging/cs-local/deploy/sn50_cc_migrate.ps1` `Check-Repo` refuses any migration after `20261208000001`.
- **`supabase db push` never sees it.**

Deploying it needs, in order: owner approval, the two migrations it depends on deployed and verified, a staging rehearsal, and a production decision.

## Depends on

| Migration | What it adds | State |
|---|---|---|
| `20261208000001_chart_corrections.sql` | `chart_correction` kind, `chart_corrections_v1` | not deployed |
| `20261210000001_moment_records.sql` (Stage 2, branch `stage2-moment-records`) | `moment_event`, `moment_rule_start`, `moment_wording`, `moment_records_v1` | not deployed |

The migration's guard refuses to run, and changes nothing, unless the probe returns `moment_records_v1`.

Like the other two, it replaces the kind check, the tombstone rules and the probe wholesale, so it carries every kind and rule they added.

## What it adds (`migration.sql`)

| Kind | Key | Payload | Rules |
|---|---|---|---|
| `chart_correction_effect` | the effect id (`correction id\|kind\|Moment`) | one row of the local `chart_correction_effects` (v53): kind, achievement key, Moment row, cause and its instants, recorded instant, facts as previously reported and as corrected | Written once; the first copy stands; a live record never changes. Emptied (`'{}'`) and final when the song is permanently deleted. |
| `chart_audit_standing` | the correction id | one row of the local `chart_audit_standings`: rank and peak before and after, as the review showed them | same |

Capability: `chart_audit_v1`.

## Why effects sync at all

Each device works effects out from the shared ledger, but against its **own** arrival times.

**The failure case:** a correction made on device B can reach device A after A has told a Moment. On A, the Moment is *revised*: its corrected occurrence came before the correction arrived. On B, the same Moment is *retracted*: on B the correction arrived when it was made.

**The fix:** the device that told the Moment is the one whose knowledge counts. It uploads the effect, and other devices adopt it.

**Client status:**
- **Not built yet** (Phase 3): a v53 client that adopts remote effects.
- **What Phase 2 ships locally:** derivation plus durable storage (patch).
- **Unaffected meanwhile:** totals, charts and the told/not-told decision never diverge.

## Older clients

**1.5 and Stage 2 builds** read only the kinds they know, so these rows are invisible to them. They keep showing retracted Moments as official, because they know no effects. That is a compatibility limitation, not data loss.

## Files

| File | Purpose |
|---|---|
| `migration.sql` | the proposed migration |
| `rollback.sql` | restores Stage 2's rules and probe and keeps every row. It narrows the kinds only if no effect or standing row exists (the same two-path design as `20261210000001_rollback.sql`) |
| `test.sql` | SQL gates for an isolated local stack: kinds accepted, permanence, tombstones, unknown kinds refused, the probe |

## Local rehearsal

Run it only on the isolated `sonus_cs_local` stack (ports 557xx), never staging or production. The stack must have both dependencies applied: its `supabase/migrations` already holds `20261208000001` and `20261210000001`. Steps:
1. Apply `migration.sql`, then `test.sql`.
2. Apply `migration.sql` again (idempotent).
3. Apply `rollback.sql`, then `migration.sql` again.

The results of the Phase 2 attempt are in `test_runs/2026-12-10-chart-admin/phase2/PHASE2_REPORT.md`.
