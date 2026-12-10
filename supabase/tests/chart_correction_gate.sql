\set ON_ERROR_STOP on

-- CHART-ADMIN PHASE 3: SQL gates for the PROPOSED old-client gate
-- 20261210000003, on the isolated local stack only (all four migrations
-- applied). Each block rolls back; the fake users exist only inside it.
--
-- "1.5" below sends exactly what Sonus 1.5 (53492e2) sends through
-- PostgREST: an upsert with on conflict do nothing, returning
-- server_revision (SupabaseCloudArchiveGateway.insertIfAbsent), never the
-- writer_capability column; and reads filtered by its own kinds
-- (SupabaseCloudArchiveGateway._owned). "Phase 3" also sends
-- writer_capability = 'chart_corrections_v2'.

-- 1. As the database owner: probe, kinds, permanence.
BEGIN;
DO $test$
DECLARE
    v_user uuid := gen_random_uuid();
    v_caps text[];
BEGIN
    INSERT INTO auth.users (id) VALUES (v_user);
    SELECT public.sonus_capabilities() INTO v_caps;
    IF v_caps <> ARRAY['permanent_deletion_v1', 'moment_records_v1',
                       'chart_audit_v1', 'chart_corrections_v2']::text[] THEN
        RAISE EXCEPTION 'FAIL capabilities %', v_caps;
    END IF;
    IF 'chart_corrections_v1' = ANY (v_caps) THEN
        RAISE EXCEPTION 'FAIL chart_corrections_v1 still advertised';
    END IF;
    RAISE NOTICE 'PASS probe: chart_corrections_v2 replaces chart_corrections_v1';

    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at,
        writer_capability
    ) VALUES (v_user, 'chart_correction_v2', 'c1',
              '{"correction":{"id":"c1"},"plays":[]}', now(),
              'chart_corrections_v2');
    BEGIN
        UPDATE public.sonus_archive_records
        SET payload = '{"correction":{"id":"c1","kind":"x"},"plays":[]}'
        WHERE user_id = v_user AND kind = 'chart_correction_v2';
        RAISE EXCEPTION 'FAIL a v2 correction changed';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS a v2 correction never changes';
    END;
    UPDATE public.sonus_archive_records
    SET payload = '{}', is_deleted = true
    WHERE user_id = v_user AND kind = 'chart_correction_v2';
    RAISE NOTICE 'PASS a v2 correction can be emptied (permanent deletion)';
    BEGIN
        UPDATE public.sonus_archive_records SET is_deleted = false
        WHERE user_id = v_user AND kind = 'chart_correction_v2';
        RAISE EXCEPTION 'FAIL an emptied v2 correction came back';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS an emptied v2 correction stays removed';
    END;
    BEGIN
        INSERT INTO public.sonus_archive_records (
            user_id, kind, record_key, payload, client_updated_at,
            writer_capability
        ) VALUES (v_user, 'all_time_moment', 'x', '{}', now(), 'other');
        RAISE EXCEPTION 'FAIL an unknown writer mark was accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS an unknown writer mark is refused';
    END;
END;
$test$;
ROLLBACK;

-- 2. Through RLS, as the app's authenticated role: one account, a 1.5
--    device and a Phase 3 device.
BEGIN;
INSERT INTO auth.users (id) VALUES ('22222222-2222-2222-2222-222222222222');
INSERT INTO auth.users (id) VALUES ('33333333-3333-3333-3333-333333333333');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub',
  '22222222-2222-2222-2222-222222222222', true);

DO $test$
DECLARE
    v_user uuid := '22222222-2222-2222-2222-222222222222';
    v_rev bigint;
    v_n int;
    v_caps text[];
    -- Sonus 1.5's own kinds, the filter of every read it makes.
    v_15_kinds text[] := ARRAY['playlist', 'listening_session', 'lyrics',
        'artwork_crop', 'release_classification', 'project_assignment',
        'all_time_moment', 'library_deletion', 'chart_correction'];
BEGIN
    SELECT public.sonus_capabilities() INTO v_caps;
    IF 'chart_corrections_v1' = ANY (v_caps) THEN
        RAISE EXCEPTION 'FAIL 1.5 sees chart_corrections_v1';
    END IF;
    RAISE NOTICE 'PASS 1.5 sees no chart_corrections_v1: it refuses Chart Administration while signed in and sends no correction';

    -- 1.5 before any correction: its Moments publish as always.
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'all_time_moment', 'm-before', '{"k":"m-before"}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    IF v_rev IS NULL THEN
        RAISE EXCEPTION 'FAIL a 1.5 Moment was held with no correction';
    END IF;
    RAISE NOTICE 'PASS with no correction, a 1.5 Moment publishes as before';

    -- 1.5 tries to send a v1 correction (as it would with the old probe).
    v_rev := NULL;
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'chart_correction', 'c-15',
              '{"correction":{"id":"c-15"},"plays":[]}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    SELECT count(*) INTO v_n FROM public.sonus_archive_records
    WHERE user_id = v_user AND kind = 'chart_correction';
    IF v_rev IS NOT NULL OR v_n <> 0 THEN
        RAISE EXCEPTION 'FAIL a v1 correction was stored';
    END IF;
    RAISE NOTICE 'PASS a v1 correction is never stored (no row returned: 1.5 retries it next sync, no error)';

    -- A Phase 3 device without the writer mark (a misconfigured build).
    v_rev := NULL;
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'chart_correction_v2', 'c-unmarked', '{}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    IF v_rev IS NOT NULL THEN
        RAISE EXCEPTION 'FAIL an unmarked v2 correction was stored';
    END IF;
    RAISE NOTICE 'PASS an unmarked v2 correction is never stored';

    -- The Phase 3 device makes a correction, with its effects.
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at,
        writer_capability
    ) VALUES
      (v_user, 'chart_correction_v2', 'c1',
       '{"correction":{"id":"c1"},"plays":[]}', now(), 'chart_corrections_v2'),
      (v_user, 'chart_correction_effect', 'c1|m:m-before',
       '{"id":"c1|m:m-before","kind":"retracted"}', now(),
       'chart_corrections_v2'),
      (v_user, 'chart_audit_standing', 'c1', '{"correction_id":"c1"}', now(),
       'chart_corrections_v2')
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING;
    SELECT count(*) INTO v_n FROM public.sonus_archive_records
    WHERE user_id = v_user AND kind IN ('chart_correction_v2',
        'chart_correction_effect', 'chart_audit_standing');
    IF v_n <> 3 THEN
        RAISE EXCEPTION 'FAIL the Phase 3 correction was not stored (%)', v_n;
    END IF;
    RAISE NOTICE 'PASS a marked v2 correction, its effect and standing are stored';

    -- What 1.5 can read: never a v2 correction, an effect or a standing.
    SELECT count(*) INTO v_n FROM public.sonus_archive_records
    WHERE user_id = v_user AND library_id = 'main'
      AND kind = ANY (v_15_kinds)
      AND kind IN ('chart_correction', 'chart_correction_v2',
                   'chart_correction_effect', 'chart_audit_standing');
    IF v_n <> 0 THEN
        RAISE EXCEPTION 'FAIL 1.5 can read % correction rows', v_n;
    END IF;
    RAISE NOTICE 'PASS 1.5 can read no correction of any kind (it cannot apply one)';

    -- 1.5 after the correction: a new Moment is held on its device.
    v_rev := NULL;
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'all_time_moment', 'm-after', '{"k":"m-after"}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    SELECT count(*) INTO v_n FROM public.sonus_archive_records
    WHERE user_id = v_user AND record_key = 'm-after';
    IF v_rev IS NOT NULL OR v_n <> 0 THEN
        RAISE EXCEPTION 'FAIL a 1.5 Moment published after a correction';
    END IF;
    RAISE NOTICE 'PASS after a correction, a 1.5 Moment is held (it cannot publish an obsolete achievement)';

    -- 1.5's listening still uploads: history is never held.
    v_rev := NULL;
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'listening_session', 's1', '{"id":"s1"}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    IF v_rev IS NULL THEN
        RAISE EXCEPTION 'FAIL 1.5 listening was held';
    END IF;
    RAISE NOTICE 'PASS 1.5 listening still uploads after a correction';

    -- The Phase 3 device's Moment, marked, publishes.
    v_rev := NULL;
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at,
        writer_capability
    ) VALUES (v_user, 'all_time_moment', 'm-p3', '{"k":"m-p3"}', now(),
              'chart_corrections_v2')
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    IF v_rev IS NULL THEN
        RAISE EXCEPTION 'FAIL a Phase 3 Moment was held';
    END IF;
    RAISE NOTICE 'PASS a Phase 3 Moment publishes after a correction';

    -- A 1.5 device emptying one of its own Moments (permanent deletion)
    -- still works: tombstones always pass.
    UPDATE public.sonus_archive_records
    SET payload = '{}', is_deleted = true,
        client_updated_at = now()
    WHERE user_id = v_user AND kind = 'all_time_moment'
      AND record_key = 'm-before';
    GET DIAGNOSTICS v_n = ROW_COUNT;
    IF v_n <> 1 THEN
        RAISE EXCEPTION 'FAIL a 1.5 permanent deletion was refused';
    END IF;
    RAISE NOTICE 'PASS a 1.5 permanent deletion still empties its Moment';
END;
$test$;

-- Another account's corrections are invisible and do not hold this
-- account's Moments (the gate looks at the writer's own rows only).
SELECT set_config('request.jwt.claims',
  '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub',
  '33333333-3333-3333-3333-333333333333', true);
DO $test$
DECLARE
    v_rev bigint;
    v_n int;
BEGIN
    SELECT count(*) INTO v_n FROM public.sonus_archive_records;
    IF v_n <> 0 THEN
        RAISE EXCEPTION 'FAIL another account sees % rows', v_n;
    END IF;
    INSERT INTO public.sonus_archive_records AS r (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES ('33333333-3333-3333-3333-333333333333', 'all_time_moment',
              'm-other', '{"k":"m-other"}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING
    RETURNING r.server_revision INTO v_rev;
    IF v_rev IS NULL THEN
        RAISE EXCEPTION 'FAIL another account''s 1.5 Moment was held';
    END IF;
    RAISE NOTICE 'PASS another account is unaffected (RLS; its own rows only)';
END;
$test$;
ROLLBACK;
