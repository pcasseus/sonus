-- App Update 1.5 Expression (B7 release hardening): chart corrections
-- reach every device.
--
-- NOT DEPLOYED. Reviewed source only; applying it to production needs the
-- user's separate authorisation (see deploy/20261208000001_staging_runbook.md).
-- Requires 20261026000001 and 20261108000001 (both deployed).
--
-- Additive and idempotent. No existing row changes:
--
-- 1. A new archive kind, chart_correction: one record per entry of the
--    Chart Administration ledger (key: the correction id; payload: the
--    ledger row and, for a session removal, the ids of the plays it
--    excludes). An Undo is its own record naming the one it reverses; no
--    record is ever rewritten.
-- 2. A correction is permanent once written: its content can never change.
--    It can only be removed, emptied ('{}'), when the user permanently
--    deletes its song; that removal is final, like deleted listening
--    history (the 20261108000001 rules now cover this kind too).
-- 3. sonus_capabilities() also returns chart_corrections_v1. Sonus 1.5
--    allows Chart Administration changes on a signed-in device only
--    against a server that returns it.
--
-- Older clients (1.4 and earlier) never read or write the new kind: they
-- read only the kinds they know. Rows, RLS and grants are unchanged.

-- 1. The chart_correction kind.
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
    'chart_correction'
  ));

-- 2. Tombstones stay final and empty; a live correction never changes.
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

-- The triggers from 20261108000001 already call the function; nothing to
-- re-create.

-- 3. Capabilities.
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
