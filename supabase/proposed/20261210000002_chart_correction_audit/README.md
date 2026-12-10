# Moved: 20261210000002_chart_correction_audit

EXPR-1.5-FINAL (owner-approved integration 2026-12-10): this proposal was accepted into the repository's ordered cloud chain:

1. `20261208000001` (chart corrections)
2. `20261210000001` (Stage 2)
3. `20261210000002` (audit)
4. `20261210000003` (gate)

Its files now live here (moved with `git mv`, so `git log --follow` shows their history):

| Was | Now |
|---|---|
| `migration.sql` | `supabase/migrations/20261210000002_chart_correction_audit.sql` |
| `rollback.sql` | `supabase/deploy/20261210000002_rollback.sql` |
| `test.sql` | `supabase/tests/chart_correction_audit.sql` |
| `README.md` | `supabase/deploy/20261210000002_README.md` |

Not deployed. Deployment is the whole chain in ONE transaction (`supabase/deploy/20261210000003_CHAIN_RUNBOOK.md`), and needs the owner's separate production authorisation.
