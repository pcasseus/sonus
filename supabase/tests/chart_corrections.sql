\set ON_ERROR_STOP on

-- App Update 1.5 (migration 20261208000001). Run against a throwaway
-- database with every migration applied, never production. Each block
-- rolls back.

BEGIN;

DO $test$
DECLARE
    v_user uuid := gen_random_uuid();
    v_caps text[];
BEGIN
    INSERT INTO auth.users (id) VALUES (v_user);

    SELECT public.sonus_capabilities() INTO v_caps;
    IF NOT ('chart_corrections_v1' = ANY (v_caps))
       OR NOT ('permanent_deletion_v1' = ANY (v_caps)) THEN
        RAISE EXCEPTION 'FAIL capabilities %', v_caps;
    END IF;
    RAISE NOTICE 'PASS capabilities';

    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (
        v_user, 'chart_correction', 'c1',
        '{"correction":{"id":"c1","kind":"adjust","count_delta":-2},'
        '"plays":[]}', now()
    );
    RAISE NOTICE 'PASS chart_correction kind';

    -- A live correction never changes.
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"correction":{"id":"c1","count_delta":-9}}'
            WHERE user_id = v_user AND record_key = 'c1';
        RAISE EXCEPTION 'FAIL correction rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS correction is permanent';
    END;

    -- Re-stamping without a content change is allowed (a lost response).
    UPDATE public.sonus_archive_records
        SET client_updated_at = now() + interval '1 second'
        WHERE user_id = v_user AND record_key = 'c1';
    RAISE NOTICE 'PASS same content may be re-sent';

    -- Removed with its song: only emptied.
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = true
            WHERE user_id = v_user AND record_key = 'c1';
        RAISE EXCEPTION 'FAIL deleted correction kept content';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS deleted correction keeps no content';
    END;
    UPDATE public.sonus_archive_records
        SET is_deleted = true, payload = '{}'
        WHERE user_id = v_user AND record_key = 'c1';
    RAISE NOTICE 'PASS correction removed, emptied';

    -- And stays removed.
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = false,
                payload = '{"correction":{"id":"c1"}}'
            WHERE user_id = v_user AND record_key = 'c1';
        RAISE EXCEPTION 'FAIL correction revived';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS removed correction stays removed';
    END;

    -- Mutable kinds keep their rules.
    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'playlist', 'p1', '{"name":"A"}', now());
    UPDATE public.sonus_archive_records
        SET payload = '{"name":"B"}'
        WHERE user_id = v_user AND record_key = 'p1';
    RAISE NOTICE 'PASS playlists unchanged';
END;
$test$;

ROLLBACK;
