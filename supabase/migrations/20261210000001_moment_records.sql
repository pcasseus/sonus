-- Stage 2 (Moments compatibility migration): published Moments, their
-- starting points and their words reach every device.
--
-- NOT DEPLOYED. Reviewed source only; applying it to production needs the
-- owner's separate authorisation (see deploy/20261210000001_staging_runbook.md).
--
-- DEPENDS ON 20261208000001 (chart corrections), which is not deployed
-- either. This migration refuses to run (and changes nothing) unless that
-- one is applied and live: its probe must return chart_corrections_v1.
-- Deploy 20261208000001 first, verify it, then this one. Both replace the
-- kind check, the tombstone rules and the probe wholesale, so this one
-- carries everything 20261208000001 added; it never re-enables chart
-- corrections on a server that rolled them back (the guard refuses).
--
-- Additive and idempotent. No existing row, kind, RLS policy, grant or
-- trigger changes:
--
-- 1. Three new archive kinds, read and written only by clients that see
--    the moment_records_v1 capability:
--    - moment_event: one stored Moment that Sonus 1.0 cannot read (an
--      all-time Moment of a type 1.0 does not know: album-edition and
--      Deluxe-exclusive milestones, artist speed records, any later type)
--      or that no older version ever uploaded (weekly artist-dominance and
--      joint chart control stories). Key: the Moment's deduplication key;
--      payload: the whole local row.
--    - moment_rule_start: the instant one Moments rule started on the
--      first device that recorded it (key: the rule's name, for example
--      milestone_cadence_1_5; payload {"name", "from_utc"}).
--    - moment_wording: the exact words of one published story, as first
--      shown (key: 'w1:' and a hash of the story id; payload: headline,
--      byline, body, badges and the Moments it tells).
-- 2. All three are history: written once, the first copy stands, a live
--    record's content can never change. A moment_event or moment_wording
--    of something the user permanently deleted is emptied ('{}') and stays
--    removed (the 20261108000001 rules). A rule start is never removed.
-- 3. sonus_capabilities() also returns moment_records_v1.
--
-- Older clients (Sonus 1.0 to 1.5 before Stage 2) never read or write the
-- new kinds: each reads only the kinds it knows (kind in (...)), so these
-- rows are invisible to them, and the kinds they do read are unchanged.

-- 0. Dependency guard: 20261208000001 must be applied and live.
do $guard$
begin
  if to_regprocedure('public.sonus_capabilities()') is null
     or not ('chart_corrections_v1' = any (public.sonus_capabilities())) then
    raise exception
      '20261210000001 needs 20261208000001 (chart_corrections_v1) applied first'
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
    'moment_wording'
  ));

-- 2. Tombstones stay final and empty; live history never changes.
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

-- The triggers from 20261108000001 already call the function; nothing to
-- re-create.

-- 3. Capabilities.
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
