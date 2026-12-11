-- Sonus App Update 1.6: Living Playlists, sleeve designs, hand exclusions
-- and Sonus Base's published posts reach every device.
--
-- NOT DEPLOYED. Reviewed source only; applying it to production needs the
-- owner's separate authorisation (see
-- deploy/20261211000001_staging_runbook.md).
--
-- DEPENDS ON the chain 20261208000001 -> 20261210000001 -> 20261210000002
-- -> 20261210000003 (none deployed). The guard refuses to run (and changes
-- nothing) unless the probe returns chart_corrections_v2, which only the
-- end of that chain advertises. It replaces the kind check, the tombstone
-- rules and the probe wholesale, so it carries everything that chain set,
-- unchanged, and adds only what is listed here.
--
-- Additive and idempotent. No existing row, kind, RLS policy, grant,
-- trigger or write gate changes:
--
-- 1. Four new archive kinds, read and written only by clients that see the
--    intelligence_v1 capability:
--    - living_playlist (editable): one Living Playlist's name and rules
--      (key: its id, 'living_...'; payload: the local row).
--    - playlist_presentation (editable): one playlist's sleeve design
--      (key: the playlist's id, a Living Playlist's id or a Made by Sonus
--      collection's key; payload: playlist_key, style_json, updated_at).
--    - playlist_exclusions (editable): the songs left out of one Living
--      Playlist or collection by hand (key: its playlist key; payload:
--      playlist_key and song_ids, a list).
--    - editorial_post (history): one published Sonus Base post (key: its
--      id; payload: the local row). Written once, the first copy stands,
--      a live post's content can never change.
-- 2. sonus_capabilities() also returns intelligence_v1.
--
-- Chart forecasts are not synced: each device publishes its own editions
-- from its own listening week (they are in device backups).
--
-- Older clients (1.5 and earlier) never read or write the new kinds: each
-- reads only the kinds it knows (kind in (...)), so these rows are
-- invisible to them, and the kinds they do read are unchanged. Playlists
-- themselves are untouched: no new playlist field is sent, so an older
-- device never overwrites one it cannot read.

-- 0. Dependency guard: the 20261210000003 chain must be applied and live.
do $guard$
begin
  if to_regprocedure('public.sonus_capabilities()') is null
     or not ('chart_corrections_v2' = any (public.sonus_capabilities())) then
    raise exception
      '20261211000001 needs the 20261210000003 chain (chart_corrections_v2) applied first'
      using errcode = '55000';
  end if;
end;
$guard$;

-- 1. The kinds.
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
    'chart_correction_v2',
    'living_playlist',
    'playlist_presentation',
    'playlist_exclusions',
    'editorial_post'
  ));

-- 2. Tombstones stay final and empty; live history never changes. As in
-- 20261210000003, with editorial_post added to the history kinds.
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
      'chart_correction_v2', 'editorial_post'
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
    if new.kind = 'editorial_post'
      and not old.is_deleted and not new.is_deleted
      and new.payload is distinct from old.payload then
      raise exception 'A published Sonus Base post cannot be changed.'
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

-- 3. Capabilities.
create or replace function public.sonus_capabilities()
returns text[]
language sql
stable
set search_path = ''
as $function$
  select array[
    'permanent_deletion_v1', 'moment_records_v1', 'chart_audit_v1',
    'chart_corrections_v2',
    'intelligence_v1'
  ]::text[];
$function$;

revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;
