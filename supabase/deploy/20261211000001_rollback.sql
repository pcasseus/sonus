-- Rollback for 20261211000001_intelligence_records.sql. Restores the
-- 20261210000003 rules and probe and keeps every row.
--
-- Two paths, chosen automatically:
-- - Before real use (no living_playlist, playlist_presentation,
--   playlist_exclusions or editorial_post row exists): the kind check is
--   narrowed back to the 20261210000003 list as well.
-- - After real use: only the probe and the rules go back. The rows and the
--   kinds stay, so nothing is lost; 1.6 clients stop sending and reading
--   these kinds as soon as the probe no longer returns intelligence_v1,
--   and every client keeps syncing. Rolling forward again later
--   re-enables them with every row intact.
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
      'moment_wording', 'chart_correction_effect', 'chart_audit_standing',
      'chart_correction_v2'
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
    if new.kind in ('chart_correction', 'chart_correction_v2')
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
    if new.kind in ('chart_correction_effect', 'chart_audit_standing')
      and not old.is_deleted and not new.is_deleted
      and new.payload is distinct from old.payload then
      raise exception 'A chart audit record cannot be changed.'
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
    'permanent_deletion_v1', 'moment_records_v1', 'chart_audit_v1',
    'chart_corrections_v2'
  ]::text[];
$function$;
revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;
do $kinds$
begin
  if not exists (
    select 1 from public.sonus_archive_records
    where kind in (
      'living_playlist', 'playlist_presentation', 'playlist_exclusions',
      'editorial_post'
    )
  ) then
    alter table public.sonus_archive_records
      drop constraint if exists sonus_archive_records_kind_check;
    alter table public.sonus_archive_records
      add constraint sonus_archive_records_kind_check
      check (kind in (
    'playlist',
    'listening_session',
    'lyrics',
    'artwork_crop',
    'release_classification',
    'project_assignment',
    'all_time_moment',
    'library_deletion',
    'chart_correction',
    'moment_event',
    'moment_rule_start',
    'moment_wording',
    'chart_correction_effect',
    'chart_audit_standing',
    'chart_correction_v2'
      ));
    raise notice 'Rolled back before real use: kinds narrowed.';
  else
    raise notice 'Rolled back after real use: probe and rules only; rows and kinds kept.';
  end if;
end;
$kinds$;
commit;
