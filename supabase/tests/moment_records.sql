\set ON_ERROR_STOP on

-- Stage 2 (migration 20261210000001, moment records). Run against a
-- throwaway database with every migration applied, never production.
-- Each block rolls back; the fake users exist only inside it.

-- 1. As the database owner: kinds, permanence, tombstones, probe.
BEGIN;

DO $test$
DECLARE
    v_user uuid := gen_random_uuid();
    v_caps text[];
BEGIN
    INSERT INTO auth.users (id) VALUES (v_user);

    SELECT public.sonus_capabilities() INTO v_caps;
    IF v_caps <> ARRAY['permanent_deletion_v1', 'chart_corrections_v1',
                       'moment_records_v1']::text[] THEN
        RAISE EXCEPTION 'FAIL capabilities %', v_caps;
    END IF;
    RAISE NOTICE 'PASS capabilities';

    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES
      (v_user, 'moment_event', 'moment:allTime:songs:1:fastest',
       '{"deduplication_key":"moment:allTime:songs:1:fastest",'
       '"event_type":"artistFastestToStreams","scope":"allTime"}', now()),
      (v_user, 'moment_rule_start', 'milestone_cadence_1_5',
       '{"name":"milestone_cadence_1_5","from_utc":"2026-10-20T05:41:13.579Z"}',
       now()),
      (v_user, 'moment_wording', 'w1:abc',
       '{"story_id":"moment-feed:x","headline":"Words","event_keys":["k"]}',
       now());
    RAISE NOTICE 'PASS moment_event, moment_rule_start and moment_wording kinds';

    -- A published Moment never changes.
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"event_type":"other"}'
            WHERE user_id = v_user AND kind = 'moment_event';
        RAISE EXCEPTION 'FAIL moment_event rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS moment_event is permanent';
    END;
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"headline":"Other words"}'
            WHERE user_id = v_user AND kind = 'moment_wording';
        RAISE EXCEPTION 'FAIL moment_wording rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS moment_wording is permanent';
    END;

    -- A starting point never changes and is never removed.
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"name":"milestone_cadence_1_5","from_utc":"2026-12-12T00:00:00Z"}'
            WHERE user_id = v_user AND kind = 'moment_rule_start';
        RAISE EXCEPTION 'FAIL starting point moved';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS starting point never moves';
    END;
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = true, payload = '{}'
            WHERE user_id = v_user AND kind = 'moment_rule_start';
        RAISE EXCEPTION 'FAIL starting point removed';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS starting point is never removed';
    END;

    -- Re-stamping without a content change is allowed (a lost response).
    UPDATE public.sonus_archive_records
        SET client_updated_at = now() + interval '1 second'
        WHERE user_id = v_user AND kind IN ('moment_event', 'moment_wording');
    RAISE NOTICE 'PASS same content may be re-sent';

    -- Removed with a permanently deleted subject: only emptied, and final.
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = true
            WHERE user_id = v_user AND kind = 'moment_wording';
        RAISE EXCEPTION 'FAIL deleted wording kept content';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS deleted wording keeps no content';
    END;
    UPDATE public.sonus_archive_records
        SET is_deleted = true, payload = '{}'
        WHERE user_id = v_user AND kind IN ('moment_event', 'moment_wording');
    RAISE NOTICE 'PASS moment_event and moment_wording removed, emptied';
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = false, payload = '{"headline":"Words"}'
            WHERE user_id = v_user AND kind = 'moment_wording';
        RAISE EXCEPTION 'FAIL wording revived';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS removed wording stays removed';
    END;

    -- Earlier kinds keep their rules.
    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES (v_user, 'playlist', 'p1', '{"name":"A"}', now()),
             (v_user, 'chart_correction', 'c1',
              '{"correction":{"id":"c1"},"plays":[]}', now());
    UPDATE public.sonus_archive_records
        SET payload = '{"name":"B"}'
        WHERE user_id = v_user AND record_key = 'p1';
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"correction":{"id":"c1","count_delta":-1}}'
            WHERE user_id = v_user AND record_key = 'c1';
        RAISE EXCEPTION 'FAIL correction rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS playlists and corrections keep their rules';
    END;

    -- An unknown kind is still refused.
    BEGIN
        INSERT INTO public.sonus_archive_records (
            user_id, kind, record_key, payload, client_updated_at
        ) VALUES (v_user, 'moment_unknown', 'x', '{}', now());
        RAISE EXCEPTION 'FAIL unknown kind accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS unknown kinds are refused';
    END;
END;
$test$;

ROLLBACK;

-- 2. As the app roles, through RLS and grants.
BEGIN;
INSERT INTO auth.users (id) VALUES
  ('22222222-2222-4222-8222-222222222222'),
  ('33333333-3333-4333-8333-333333333333');
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claims',
  '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub',
  '22222222-2222-4222-8222-222222222222', true);
DO $t$
BEGIN
    IF NOT ('moment_records_v1' = ANY (public.sonus_capabilities())) THEN
        RAISE EXCEPTION 'FAIL authenticated cannot see the capability';
    END IF;
    RAISE NOTICE 'PASS authenticated sees moment_records_v1';
    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES ('22222222-2222-4222-8222-222222222222', 'moment_rule_start',
              'chronicle_1_1',
              '{"name":"chronicle_1_1","from_utc":"2026-11-01T00:00:00Z"}', now());
    RAISE NOTICE 'PASS authenticated writes its own starting point';
    -- Insert-if-absent as the client sends it: a second copy changes nothing.
    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at
    ) VALUES ('22222222-2222-4222-8222-222222222222', 'moment_rule_start',
              'chronicle_1_1',
              '{"name":"chronicle_1_1","from_utc":"2026-12-12T00:00:00Z"}', now())
    ON CONFLICT (user_id, library_id, kind, record_key) DO NOTHING;
    IF (SELECT payload->>'from_utc' FROM public.sonus_archive_records
        WHERE record_key = 'chronicle_1_1') <> '2026-11-01T00:00:00Z' THEN
        RAISE EXCEPTION 'FAIL the first copy did not stand';
    END IF;
    RAISE NOTICE 'PASS the first copy stands';
    BEGIN
        INSERT INTO public.sonus_archive_records (
            user_id, kind, record_key, payload, client_updated_at
        ) VALUES ('33333333-3333-4333-8333-333333333333', 'moment_event',
                  'k', '{}', now());
        RAISE EXCEPTION 'FAIL wrote another user''s Moment';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS cannot write another user''s Moment';
    END;
END;
$t$;
SELECT set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
SELECT set_config('request.jwt.claim.sub',
  '33333333-3333-4333-8333-333333333333', true);
DO $t$
BEGIN
    IF EXISTS (SELECT 1 FROM public.sonus_archive_records
               WHERE kind = 'moment_rule_start') THEN
        RAISE EXCEPTION 'FAIL another user sees the starting point';
    END IF;
    RAISE NOTICE 'PASS another user sees none of it';
END;
$t$;
ROLLBACK;

BEGIN;
SET LOCAL ROLE anon;
DO $t$
BEGIN
    BEGIN
        PERFORM public.sonus_capabilities();
        RAISE EXCEPTION 'FAIL anon can probe';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS anon cannot probe';
    END;
END;
$t$;
ROLLBACK;
