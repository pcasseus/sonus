-- Read-only checks after applying 20261211000001 (intelligence records).
-- Expected: the probe returns
-- {permanent_deletion_v1,moment_records_v1,chart_audit_v1,chart_corrections_v2,intelligence_v1};
-- the kind check lists living_playlist, playlist_presentation,
-- playlist_exclusions and editorial_post with every earlier kind.
select public.sonus_capabilities() as capabilities;
select pg_get_constraintdef(oid) as kind_check
  from pg_constraint
  where conname = 'sonus_archive_records_kind_check';
select kind, count(*) as records, count(*) filter (where is_deleted) as removed
  from public.sonus_archive_records
  where kind in (
    'living_playlist', 'playlist_presentation', 'playlist_exclusions',
    'editorial_post'
  )
  group by kind
  order by kind;
-- Existing kinds are untouched: counts to compare with the pre-deploy
-- snapshot taken by the runbook.
select kind, count(*) as records
  from public.sonus_archive_records
  group by kind
  order by kind;
