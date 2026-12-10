\set ON_ERROR_STOP on

-- 20261210000002 (chart correction audit). Run against an isolated local
-- stack with the whole chain applied (20261208000001 -> 20261210000001 ->
-- 20261210000002 -> 20261210000003); never staging or production. Each
-- block rolls back; the fake user exists only inside it.
-- EXPR-1.5-FINAL (owner-approved integration 2026-12-10): 20261210000002 is
-- only ever applied with the gate after it, so this runs in the chain's
-- final state: the final probe, corrections as chart_correction_v2, and
-- every record written as an effects-aware client writes it (marked).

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
    RAISE NOTICE 'PASS capabilities';

    INSERT INTO public.sonus_archive_records (
        user_id, kind, record_key, payload, client_updated_at,
        writer_capability
    ) VALUES
      (v_user, 'chart_correction_v2', 'c1',
       '{"correction":{"id":"c1","kind":"adjust"},"plays":[]}', now(),
       'chart_corrections_v2'),
      (v_user, 'chart_correction_effect', 'c1|retracted|m1',
       '{"id":"c1|retracted|m1","cause_id":"c1","kind":"retracted"}', now(),
       'chart_corrections_v2'),
      (v_user, 'chart_audit_standing', 'c1',
       '{"correction_id":"c1","rank_before":3,"rank_after":97}', now(),
       'chart_corrections_v2'),
      (v_user, 'moment_event', 'm2', '{"deduplication_key":"m2"}', now(),
       'chart_corrections_v2');
    IF (SELECT count(*) FROM public.sonus_archive_records
        WHERE user_id = v_user) <> 4 THEN
        RAISE EXCEPTION 'FAIL the four marked records were not all stored';
    END IF;
    RAISE NOTICE 'PASS chart_correction_effect and chart_audit_standing kinds (Stage 2 kinds still accepted)';

    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"id":"c1|retracted|m1","kind":"revised"}'
            WHERE user_id = v_user AND kind = 'chart_correction_effect';
        RAISE EXCEPTION 'FAIL effect rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS an effect is permanent';
    END;
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"correction_id":"c1","rank_after":4}'
            WHERE user_id = v_user AND kind = 'chart_audit_standing';
        RAISE EXCEPTION 'FAIL standing rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS a standing is permanent';
    END;
    BEGIN
        UPDATE public.sonus_archive_records
            SET payload = '{"correction":{"id":"c1","kind":"reset"}}'
            WHERE user_id = v_user AND kind = 'chart_correction_v2';
        RAISE EXCEPTION 'FAIL correction rewritten';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS a correction is still permanent';
    END;

    -- A permanent deletion empties them and they stay removed.
    UPDATE public.sonus_archive_records
        SET is_deleted = true, payload = '{}'::jsonb
        WHERE user_id = v_user
          AND kind IN ('chart_correction_effect', 'chart_audit_standing');
    RAISE NOTICE 'PASS emptied on deletion';
    BEGIN
        UPDATE public.sonus_archive_records
            SET is_deleted = false
            WHERE user_id = v_user AND kind = 'chart_audit_standing';
        RAISE EXCEPTION 'FAIL tombstone restored';
    EXCEPTION WHEN insufficient_privilege THEN
        RAISE NOTICE 'PASS a tombstone stays final';
    END;
    BEGIN
        INSERT INTO public.sonus_archive_records (
            user_id, kind, record_key, payload, client_updated_at
        ) VALUES (v_user, 'chart_audit_other', 'x', '{}', now());
        RAISE EXCEPTION 'FAIL unknown kind accepted';
    EXCEPTION WHEN check_violation THEN
        RAISE NOTICE 'PASS unknown kinds refused';
    END;
END;
$test$;

ROLLBACK;
