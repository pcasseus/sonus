-- CHART-ADMIN PHASE 3 (owner-authorised 2026-12-10, local development and
-- testing only): the old-client gate for chart corrections.
--
-- EXPR-1.5-FINAL (owner-approved integration 2026-12-10): moved from
-- supabase/proposed into the ordered chain 20261208000001 ->
-- 20261210000001 -> 20261210000002 -> 20261210000003. NOT DEPLOYED. The
-- four are applied together in ONE transaction, never one at a time and
-- never with `supabase db push` (which applies each file on its own): see
-- deploy/20261210000003_CHAIN_RUNBOOK.md. Production needs the owner's
-- separate authorisation.
--
-- THE HAZARD IT CLOSES. Sonus 1.5 (installed, 53492e2) already knows the
-- chart_correction kind:
--   - its pull (CloudArchiveSyncService._pull) reads EVERY kind it knows,
--     chart_correction included, whatever the probe says, and applies each
--     correction it reads (SqliteCloudArchiveStore.apply) with no effects
--     support: Moments the corrected history no longer supports stay
--     official on that device, and it can publish achievements the
--     corrected history does not have;
--   - with chart_corrections_v1 in the probe it also writes corrections.
-- So the moment a server holds a live chart_correction row, or advertises
-- chart_corrections_v1, a 1.5 device can apply or originate corrections
-- without effects. 20261208000001 alone does both.
--
-- WHAT THIS DOES (enforced by the server, not by client courtesy):
-- 1. A new ledger kind, chart_correction_v2, written and read only by
--    clients with effects support. 1.5 builds its reads from its own fixed
--    list of kinds (SupabaseCloudArchiveGateway._owned: kind in (...)), so
--    a v2 row can never reach it.
-- 2. A write gate (BEFORE INSERT trigger). It silently skips, and never
--    raises (a raise would fail a 1.5 device's whole sync pass, holding back
--    its listening history; a skipped insert returns no row, which 1.5
--    reads as "retried next sync"):
--    - every new live chart_correction (v1) row, from any client: no v1
--      correction can ever exist, so no 1.5 device can read one;
--    - a new live chart_correction_v2, chart_correction_effect or
--      chart_audit_standing row not marked by an effects-aware writer;
--    - a new live all_time_moment or moment_event row not marked by an
--      effects-aware writer, while the user has any live correction: an
--      older device then holds its Moments on the device (it cannot tell
--      which of them the corrected history supports) until it is updated.
--      Users with no correction are unaffected.
--    Tombstones (is_deleted, empty payload) always pass: permanent deletion
--    keeps working on every version.
-- 3. writer_capability: a new nullable column an effects-aware client sets
--    to 'chart_corrections_v2' on every row it writes. Older clients never
--    send it (null).
-- 4. sonus_capabilities() returns chart_corrections_v2 INSTEAD OF
--    chart_corrections_v1, so 1.5 sees corrections as unsupported: it
--    refuses Chart Administration changes while signed in, and never sends
--    or catches up corrections. The write gate (2) holds even if a later
--    mistake put chart_corrections_v1 back in the probe.
--
-- ORDER. Depends on 20261208000001, 20261210000001 and 20261210000002 (none
-- deployed). The guard refuses to run (changing nothing) unless the probe
-- returns chart_audit_v1, and refuses if any live v1 correction exists: the
-- window must never have opened. All four must be applied in ONE
-- transaction (psql --single-transaction, ON_ERROR_STOP), so no client ever
-- sees chart_corrections_v1 in the probe or a v1 row: inside the
-- transaction each guard sees its predecessor; outside it, nothing changes
-- until the gate is in place. Never apply 20261208000001 on its own (the
-- reviewed sn50_cc_migrate.ps1 does exactly that and must be retired).
--
-- Additive and idempotent. No existing row, RLS policy or grant changes.

-- 0. Guards.
do $guard$
begin
  if to_regprocedure('public.sonus_capabilities()') is null
     or not ('chart_audit_v1' = any (public.sonus_capabilities())) then
    raise exception
      '20261210000003 needs 20261210000002 (chart_audit_v1) applied first'
      using errcode = '55000';
  end if;
  if exists (
    select 1 from public.sonus_archive_records
    where kind = 'chart_correction' and not is_deleted
  ) then
    raise exception
      '20261210000003 refuses: live chart_correction (v1) records exist, so '
      'a Sonus 1.5 device may already have applied a correction without '
      'effects; reconcile them first'
      using errcode = '55000';
  end if;
end;
$guard$;

-- 1. The writer mark.
alter table public.sonus_archive_records
  add column if not exists writer_capability text;
alter table public.sonus_archive_records
  drop constraint if exists sonus_archive_records_writer_capability_check;
alter table public.sonus_archive_records
  add constraint sonus_archive_records_writer_capability_check
  check (writer_capability is null
    or writer_capability in ('chart_corrections_v2'));

-- 2. The kinds.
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

-- 3. Tombstones stay final and empty; live history never changes.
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

-- 4. The write gate.
create or replace function public.sonus_correction_write_gate()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if new.is_deleted then
    return new;
  end if;
  -- No client may originate a v1 correction: none can reach a 1.5 device.
  if new.kind = 'chart_correction' then
    return null;
  end if;
  if new.kind in (
    'chart_correction_v2', 'chart_correction_effect', 'chart_audit_standing'
  ) and new.writer_capability is distinct from 'chart_corrections_v2' then
    return null;
  end if;
  -- A Moment from a writer without effects support, once the user has a
  -- correction: held on that device, never published here.
  if new.kind in ('all_time_moment', 'moment_event')
    and new.writer_capability is distinct from 'chart_corrections_v2'
    and exists (
      select 1 from public.sonus_archive_records r
      where r.user_id = new.user_id
        and r.library_id = new.library_id
        and r.kind = 'chart_correction_v2'
        and not r.is_deleted
    ) then
    return null;
  end if;
  return new;
end;
$function$;

revoke all on function public.sonus_correction_write_gate() from public;

drop trigger if exists sonus_archive_records_correction_write_gate
  on public.sonus_archive_records;
create trigger sonus_archive_records_correction_write_gate
  before insert on public.sonus_archive_records
  for each row execute function public.sonus_correction_write_gate();

-- 5. Capabilities: chart_corrections_v2 replaces chart_corrections_v1.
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
