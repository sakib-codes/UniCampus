-- ============================================================================
-- UniCampus Wave 6 Edge Function Scheduled Execution (pg_cron + pg_net + Vault)
-- File: unicampus-supabase/migrations/20261128_wave6_edge_function_cron_schedules.sql
--
-- Prerequisites in Supabase Vault (populated out-of-band, never committed):
--   - 'unicampus_project_url'      : Project base URL (https://<ref>.supabase.co)
--   - 'unicampus_edge_service_key' : Service role or secret credential
-- Both scheduled jobs are null-guarded and skip HTTP invocation if Vault
-- secrets have not been provisioned yet.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pg_cron;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

DO $$
DECLARE
  v_job_id BIGINT;
BEGIN
  SELECT jobid INTO v_job_id
  FROM cron.job
  WHERE jobname = 'unicampus-mark-overdue-invoices-daily'
  LIMIT 1;

  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;

  PERFORM cron.schedule(
    'unicampus-mark-overdue-invoices-daily',
    '5 18 * * *',
    $cron$
    SELECT net.http_post(
      url := rtrim(u.decrypted_secret, '/') || '/functions/v1/mark-overdue-invoices',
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

  SELECT jobid INTO v_job_id
  FROM cron.job
  WHERE jobname = 'unicampus-cleanup-ephemeral-tokens-hourly'
  LIMIT 1;

  IF v_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(v_job_id);
  END IF;

  PERFORM cron.schedule(
    'unicampus-cleanup-ephemeral-tokens-hourly',
    '15 * * * *',
    $cron$
    SELECT net.http_post(
      url := rtrim(u.decrypted_secret, '/') || '/functions/v1/cleanup-ephemeral-tokens',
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
END $$;
