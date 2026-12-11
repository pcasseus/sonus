\set ON_ERROR_STOP on

-- App Update 1.6 (migration 20261211000001, intelligence records). Run
-- against a throwaway database with every migration applied, never
-- production. Each block rolls back; the fake users exist only inside it.

BEGIN;

DO $test$
DECLARE
    v_user uuid := gen_random_uuid();
    v_caps text[];
BEGIN
    INSERT INTO auth.users (id) VALUES (v_user);

    SELECT public.sonus_capabilities() INTO v_caps;
    IF NOT ('intelligence_v1' = ANY (v_caps))
       OR NOT ('chart_corrections_v2' = ANY (v_caps)) THEN
        RAISE EXCEPTION 'FAIL capabilities %', v_caps;
    END IF;
    RAISE NOTICE 'PASS capabilities';

    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES
      (v_user, 'living_playlist', 'living_1',
       '{"id":"living_1","name":"Mine","rules_json":"{}"}', now()),
      (v_user, 'playlist_presentation', 'sonus:deep_cuts',
       '{"playlist_key":"sonus:deep_cuts","style_json":"{}"}', now()),
      (v_user, 'playlist_exclusions', 'sonus:deep_cuts',
       '{"playlist_key":"sonus:deep_cuts","song_ids":["s1"]}', now()),
      (v_user, 'editorial_post', 'base:week:1:byTheNumbers',
       '{"post_id":"base:week:1:byTheNumbers","publisher":"sonusBase"}',
       now());
    RAISE NOTICE 'PASS the four kinds';

    -- Editable kinds can change.
    UPDATE public.sonus_archive_records
        SET payload = '{"id":"living_1","name":"Renamed","rules_json":"{}"}'
        WHERE user_id = v_user AND kind = 'living_playlist';
    UPDATE public.sonus_archive_records
        SET payload = '{"playlist_key":"sonus:deep_cuts","song_ids":[]}'
        WHERE user_id = v_user AND kind = 'playlist_exclusions';
    RAISE NOTICE 'PASS editable kinds change';

    -- A published post never changes.
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"post_id":"base:week:1:byTheNumbers","headline":"Other"}'
            WHERE user_id = v_user AND kind = 'editorial_post';
        RAISE EXCEPTION 'FAIL editorial_post rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS editorial_post is permanent';
    END;

    -- A removed post keeps no content and is never restored.
    UPDATE public.sonus_archive_records
        SET is_deleted = true, payload = '{}'
        WHERE user_id = v_user AND kind = 'editorial_post';
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = false
            WHERE user_id = v_user AND kind = 'editorial_post';
        RAISE EXCEPTION 'FAIL editorial_post restored';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS a removed post stays removed';
    END;

    -- Unknown kinds are still refused.
    BEGIN
        INSERT INTO public.sonus_archive_records (
            user_id, kind, record_key, payload, client_updated_at
        ) VALUES (v_user, 'chart_forecast', 'x', '{}', now());
        RAISE EXCEPTION 'FAIL chart_forecast accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS forecasts are not an archive kind';
    END;
END;
$test$;

ROLLBACK;
