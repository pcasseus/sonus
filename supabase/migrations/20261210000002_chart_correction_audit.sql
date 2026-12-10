-- CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10): correction effects and
-- audit standings reach every device.
--
-- EXPR-1.5-FINAL (owner-approved integration 2026-12-10): moved from
-- supabase/proposed into the ordered chain 20261208000001 ->
-- 20261210000001 -> 20261210000002 -> 20261210000003. NOT DEPLOYED. The
-- four are applied together in ONE transaction, never one at a time and
-- never with `supabase db push` (which applies each file on its own): see
-- deploy/20261210000003_CHAIN_RUNBOOK.md. Production needs the owner's
-- separate authorisation.
--
-- DEPENDS ON 20261208000001 (chart corrections) and 20261210000001 (Stage 2
-- moment records), neither deployed. It refuses to run (and changes
-- nothing) unless the probe returns moment_records_v1. Like those two, it
-- replaces the kind check, the tombstone rules and the probe wholesale, so
-- it carries everything they added.
--
-- Additive and idempotent. No existing row, kind, RLS policy, grant or
-- trigger changes:
--
-- 1. Two new archive kinds, read and written only by clients that see the
--    chart_audit_v1 capability:
--    - chart_correction_effect: what one correction did to one published
--      Moment (retracted, revised, recognised, withdrawn, reinstated,
--      re-earned), with the facts as previously reported and as corrected.
--      Key: the effect id (correction id | kind | Moment). The first device
--      to work an effect out is authoritative: a Moment's provenance is
--      judged against the ledger as the device that told it knew it, so
--      other devices adopt the effect instead of re-deriving it against
--      their own arrival times.
--    - chart_audit_standing: the Sonus 100 rank and peak before and after,
--      as the review showed them on the device that made the correction.
--      Key: the correction id.
-- 2. Both are history: written once, the first copy stands, a live
--    record's content can never change. Both are emptied ('{}') and stay
--    removed when the user permanently deletes the song (the
--    20261108000001 rules), like the correction itself.
-- 3. sonus_capabilities() also returns chart_audit_v1.
--
-- Older clients (1.5 and Stage 2) never read or write the new kinds: each
-- reads only the kinds it knows, so these rows are invisible to them.

-- 0. Dependency guard: 20261210000001 must be applied and live.
do $guard$
begin
  if to_regprocedure('public.sonus_capabilities()') is null
     or not ('moment_records_v1' = any (public.sonus_capabilities())) then
    raise exception
      '20261210000002 needs 20261210000001 (moment_records_v1) applied first'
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
    'chart_audit_standing'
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
      'moment_wording', 'chart_correction_effect', 'chart_audit_standing'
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
    'permanent_deletion_v1', 'chart_corrections_v1', 'moment_records_v1',
    'chart_audit_v1'
  ]::text[];
$function$;

revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;
