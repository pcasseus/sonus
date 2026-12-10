-- Rollback for 20261210000001_moment_records.sql. Restores the
-- 20261208000001 rules and probe (chart corrections stay as they are) and
-- keeps every row.
--
-- Two paths, chosen automatically:
-- - Before real use (no moment_event, moment_rule_start or moment_wording
--   row exists): the kind check is narrowed back to the 20261208000001
--   list as well.
-- - After real use (any such row exists): only the probe and the rules go
--   back. The rows and the kinds stay, so nothing is lost; clients built
--   for Stage 2 stop sending and reading these kinds as soon as the probe
--   no longer returns moment_records_v1, and every client keeps syncing.
--   Rolling forward again later re-enables them with every row intact.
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
      'chart_correction'
    ) then
      return new;
    end if;
    if new.kind = 'library_deletion' and (
      new.is_deleted or new.payload is distinct from old.payload
    ) then
      raise exception 'A deletion record is permanent.'
        using errcode = '42501';
    end if;
    if new.kind = 'chart_correction'
      and not old.is_deleted and not new.is_deleted
      and new.payload is distinct from old.payload then
      raise exception 'A chart correction cannot be changed.'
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
  select array['permanent_deletion_v1', 'chart_corrections_v1']::text[];
$function$;
revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;
do $kinds$
begin
  if not exists (
    select 1 from public.sonus_archive_records
    where kind in ('moment_event', 'moment_rule_start', 'moment_wording')
  ) then
    alter table public.sonus_archive_records
      drop constraint if exists sonus_archive_records_kind_check;
    alter table public.sonus_archive_records
      add constraint sonus_archive_records_kind_check
      check (kind in (
        'playlist', 'listening_session', 'lyrics', 'artwork_crop',
        'release_classification', 'project_assignment', 'all_time_moment',
        'library_deletion', 'chart_correction'
      ));
    raise notice 'Rolled back before real use: kinds narrowed.';
  else
    raise notice 'Rolled back after real use: probe and rules only; rows and kinds kept.';
  end if;
end;
$kinds$;
commit;
