-- Rollback for 20261210000002 (chart correction audit; in the ordered chain
-- since EXPR-1.5-FINAL, not deployed).
-- Restores the 20261210000001 (Stage 2) rules and probe; chart corrections
-- and Moments records stay as they are, and every row is kept.
--
-- Two paths, chosen automatically (as 20261210000001's rollback does):
-- - Before real use (no chart_correction_effect or chart_audit_standing
--   row exists): the kind check is narrowed back to the Stage 2 list.
-- - After real use: only the probe and the rules go back. The rows and the
--   kinds stay, so nothing is lost; clients stop sending and reading these
--   kinds as soon as the probe no longer returns chart_audit_v1 (each
--   device keeps its own effects locally and works them out as before).
begin;
create or replace function public.sonus_keep_tombstone_final()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_table_name = 'sonus_archive_records' then
    if new.kind not in (
      'listening_session', 'all_time_moment', 'library_deletion',
      'chart_correction', 'moment_event', 'moment_rule_start',
      'moment_wording'
    ) then
      return new;
    end if;
    if new.kind = 'library_deletion' and (
      new.is_deleted or new.payload is distinct from old.payload
    ) then
      raise exception 'A deletion record is permanent.'
        using errcode = '42501';
    end if;
    if new.kind = 'moment_rule_start' and (
      new.is_deleted or new.payload is distinct from old.payload
    ) then
      raise exception 'A Moments starting point is permanent.'
        using errcode = '42501';
    end if;
    if new.kind = 'chart_correction'
      and not old.is_deleted and not new.is_deleted
      and new.payload is distinct from old.payload then
      raise exception 'A chart correction cannot be changed.'
        using errcode = '42501';
    end if;
    if new.kind in ('moment_event', 'moment_wording')
      and not old.is_deleted and not new.is_deleted
      and new.payload is distinct from old.payload then
      raise exception 'A published Moment cannot be changed.'
        using errcode = '42501';
    end if;
    if old.is_deleted and not new.is_deleted then
      raise exception 'A deleted archive record cannot be restored.'
        using errcode = '42501';
    end if;
    if new.is_deleted and new.payload <> '{}'::jsonb then
      raise exception 'A deleted archive record keeps no content.'
        using errcode = '23514';
    end if;
  elsif old.deleted_at is not null and new.deleted_at is null then
    raise exception 'A deleted library record cannot be restored.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

revoke all on function public.sonus_keep_tombstone_final() from public;
create or replace function public.sonus_capabilities()
returns text[]
language sql
stable
set search_path = ''
as $function$
  select array[
    'permanent_deletion_v1', 'chart_corrections_v1', 'moment_records_v1'
  ]::text[];
$function$;
revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;
do $kinds$
begin
  if not exists (
    select 1 from public.sonus_archive_records
    where kind in ('chart_correction_effect', 'chart_audit_standing')
  ) then
    alter table public.sonus_archive_records
      drop constraint if exists sonus_archive_records_kind_check;
    alter table public.sonus_archive_records
      add constraint sonus_archive_records_kind_check
      check (kind in (
        'playlist', 'listening_session', 'lyrics', 'artwork_crop',
        'release_classification', 'project_assignment', 'all_time_moment',
        'library_deletion', 'chart_correction', 'moment_event',
        'moment_rule_start', 'moment_wording'
      ));
    raise notice 'Rolled back before real use: kinds narrowed.';
  else
    raise notice 'Rolled back after real use: probe and rules only; rows and kinds kept.';
  end if;
end;
$kinds$;
commit;
