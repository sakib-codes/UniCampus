-- ============================================================================
-- UniCampus Push Deduplication & 10-Min Pre-Class Reminder Infrastructure
-- File: unicampus-supabase/migrations/20261220_push_dedup_and_class_reminders.sql
-- ============================================================================

BEGIN;

-- 1. Atomic FCM token claiming RPC:
--    Deactivates any stale active row belonging to another user sharing the
--    same device FCM token, then activates/upserts the token for auth.uid().
CREATE OR REPLACE FUNCTION public.claim_fcm_token(
  p_fcm_token TEXT,
  p_platform TEXT DEFAULT 'android',
  p_device_label TEXT DEFAULT 'UniCampus Mobile'
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID;
  v_token TEXT;
  v_platform TEXT;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  v_token := NULLIF(TRIM(COALESCE(p_fcm_token, '')), '');
  IF v_token IS NULL THEN
    RETURN;
  END IF;

  v_platform := CASE WHEN LOWER(TRIM(COALESCE(p_platform, 'android'))) = 'ios' THEN 'ios' ELSE 'android' END;

  UPDATE public.push_subscriptions
  SET is_active = FALSE,
      updated_at = NOW()
  WHERE fcm_token = v_token
    AND user_id <> v_uid
    AND is_active = TRUE;

  INSERT INTO public.push_subscriptions (
    user_id,
    platform,
    fcm_token,
    device_label,
    is_active,
    updated_at
  ) VALUES (
    v_uid,
    v_platform,
    v_token,
    COALESCE(NULLIF(TRIM(p_device_label), ''), 'UniCampus Mobile'),
    TRUE,
    NOW()
  )
  ON CONFLICT (user_id, fcm_token)
  DO UPDATE SET
    platform = EXCLUDED.platform,
    device_label = EXCLUDED.device_label,
    is_active = TRUE,
    updated_at = NOW();
END;
$$;

REVOKE ALL ON FUNCTION public.claim_fcm_token(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_fcm_token(TEXT, TEXT, TEXT) TO authenticated;

-- 2. One-time cleanup: keep only the most recently updated active row per fcm_token
WITH ranked AS (
  SELECT
    id,
    ROW_NUMBER() OVER (
      PARTITION BY fcm_token
      ORDER BY updated_at DESC, created_at DESC, id DESC
    ) AS rn
  FROM public.push_subscriptions
  WHERE fcm_token IS NOT NULL
    AND is_active = TRUE
)
UPDATE public.push_subscriptions ps
SET is_active = FALSE,
    updated_at = NOW()
FROM ranked r
WHERE ps.id = r.id
  AND r.rn > 1;

-- 3. Idempotency log for 10-minute pre-class reminder push dispatches
CREATE TABLE IF NOT EXISTS public.class_reminder_dispatches (
  routine_id UUID NOT NULL REFERENCES public.class_routines(id) ON DELETE CASCADE,
  reminder_date DATE NOT NULL,
  sent_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (routine_id, reminder_date)
);

ALTER TABLE public.class_reminder_dispatches ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Approved admins read class reminder dispatches" ON public.class_reminder_dispatches;
CREATE POLICY "Approved admins read class reminder dispatches"
  ON public.class_reminder_dispatches
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
        AND p.role = 'admin'
        AND p.is_approved = TRUE
    )
  );

-- 4. pg_cron schedule every 5 minutes (Vault null-guarded, safe if unconfigured)
DO $$
DECLARE
  v_job_id BIGINT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    SELECT jobid INTO v_job_id
    FROM cron.job
    WHERE jobname = 'unicampus-class-reminder-push-5m'
    LIMIT 1;

    IF v_job_id IS NOT NULL THEN
      PERFORM cron.unschedule(v_job_id);
    END IF;

    PERFORM cron.schedule(
      'unicampus-class-reminder-push-5m',
      '*/5 * * * *',
      $cron$
      SELECT net.http_post(
        url := rtrim(u.decrypted_secret, '/') || '/functions/v1/class-reminder-push',
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'Authorization', 'Bearer ' || k.decrypted_secret
        ),
        body := jsonb_build_object('source', 'pg_cron', 'triggered_at', now()),
        timeout_milliseconds := 10000
      )
      FROM (
        SELECT decrypted_secret
        FROM vault.decrypted_secrets
        WHERE name = 'unicampus_project_url'
        LIMIT 1
      ) AS u
      CROSS JOIN (
        SELECT decrypted_secret
        FROM vault.decrypted_secrets
        WHERE name = 'unicampus_edge_service_key'
        LIMIT 1
      ) AS k
      WHERE u.decrypted_secret IS NOT NULL
        AND k.decrypted_secret IS NOT NULL;
      $cron$
    );
  END IF;
END $$;

COMMIT;
