\set ON_ERROR_STOP on

-- CHART-ADMIN PHASE 3: rollback for the gate 20261210000003 (in the ordered
-- chain since EXPR-1.5-FINAL, not deployed).
--
-- FAILS CLOSED. It never puts chart_corrections_v1 back in the probe (that
-- would reopen the hazard for Sonus 1.5); after it, no corrections
-- capability is advertised at all, so no build sends or catches up
-- corrections, and Chart Administration is refused while signed in on
-- every version. Rows are kept: no correction, effect or Moment is lost.
--
-- - the write gate (trigger and function) is removed;
-- - the probe returns permanent_deletion_v1, moment_records_v1 and
--   chart_audit_v1 only;
-- - chart_correction_v2 stays an allowed, permanent kind when any such row
--   exists (narrowing the kind check would fail on it); otherwise the kind
--   check and the tombstone rules return to 20261210000002's;
-- - the writer_capability column is kept (additive, harmless; a later
--   re-apply needs it).

begin;

drop trigger if exists sonus_archive_records_correction_write_gate
  on public.sonus_archive_records;
drop function if exists public.sonus_correction_write_gate();

create or replace function public.sonus_capabilities()
returns text[]
language sql
stable
set search_path = ''
as $function$
  select array[
    'permanent_deletion_v1', 'moment_records_v1', 'chart_audit_v1'
  ]::text[];
$function$;

revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;

do $narrow$
begin
  if exists (
    select 1 from public.sonus_archive_records
    where kind = 'chart_correction_v2'
  ) then
    raise notice 'chart_correction_v2 rows exist: kind and permanence kept';
    return;
  end if;
  alter table public.sonus_archive_records
    drop constraint if exists sonus_archive_records_kind_check;
  alter table public.sonus_archive_records
    add constraint sonus_archive_records_kind_check
    check (kind in (
      'playlist', 'listening_session', 'lyrics', 'artwork_crop',
      'release_classification', 'project_assignment', 'all_time_moment',
      'library_deletion', 'chart_correction', 'moment_event',
      'moment_rule_start', 'moment_wording', 'chart_correction_effect',
      'chart_audit_standing'
    ));
  raise notice 'no chart_correction_v2 rows: kind check narrowed';
end;
$narrow$;

commit;
