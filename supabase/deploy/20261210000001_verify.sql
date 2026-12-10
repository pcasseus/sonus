-- Read-only checks after applying 20261210000001 (moment records).
-- Expected: the probe returns
-- {permanent_deletion_v1,chart_corrections_v1,moment_records_v1}; the six
-- *_keep_tombstone_final triggers exist; the kind check lists
-- chart_correction, moment_event, moment_rule_start and moment_wording.
select public.sonus_capabilities() as capabilities;
select tgrelid::regclass as table_name, tgname
  from pg_trigger
  where tgname like '%_keep_tombstone_final'
  order by 1;
select pg_get_constraintdef(oid) as kind_check
  from pg_constraint
  where conname = 'sonus_archive_records_kind_check';
select kind, count(*) as records, count(*) filter (where is_deleted) as removed
  from public.sonus_archive_records
  where kind in ('moment_event', 'moment_rule_start', 'moment_wording')
  group by kind
  order by kind;
-- Existing kinds are untouched: counts to compare with the pre-deploy
-- snapshot taken by the runbook.
select kind, count(*) as records
  from public.sonus_archive_records
  group by kind
  order by kind;
