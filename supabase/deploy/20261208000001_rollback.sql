-- Rollback for 20261208000001_chart_corrections.sql. Restores the
-- 20261108000001 rules and probe; keeps every row. The kind check is
-- narrowed again only when no chart_correction row exists (verify first:
-- once corrections are in the cloud, roll back the probe only, so 1.5
-- clients stop writing them, and keep the kind).
begin;
create or replace function public.sonus_keep_tombstone_final()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_table_name = 'sonus_archive_records' then
    if new.kind not in (
      'listening_session', 'all_time_moment', 'library_deletion'
    ) then
      return new;
    end if;
    if new.kind = 'library_deletion' and (
      new.is_deleted or new.payload is distinct from old.payload
    ) then
      raise exception 'A deletion record is permanent.'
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
  select array['permanent_deletion_v1']::text[];
$function$;
revoke all on function public.sonus_capabilities() from public, anon;
grant execute on function public.sonus_capabilities() to authenticated;
do $kinds$
begin
  if not exists (
    select 1 from public.sonus_archive_records where kind = 'chart_correction'
  ) then
    alter table public.sonus_archive_records
      drop constraint if exists sonus_archive_records_kind_check;
    alter table public.sonus_archive_records
      add constraint sonus_archive_records_kind_check
      check (kind in (
        'playlist', 'listening_session', 'lyrics', 'artwork_crop',
        'release_classification', 'project_assignment', 'all_time_moment',
        'library_deletion'
      ));
  end if;
end;
$kinds$;
commit;
