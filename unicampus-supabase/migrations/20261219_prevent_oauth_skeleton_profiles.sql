-- Prevent Google OAuth / Supabase Auth sign-ins from auto-inserting empty
-- skeleton rows into public.profiles before the user completes registration.
-- Idempotent & safe to run on live Supabase databases.

DO $$
DECLARE
  r RECORD;
BEGIN
  -- 1. Drop known common trigger names on auth.users if present
  DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;

  -- 2. Inspect and drop any remaining AFTER INSERT trigger on auth.users whose
  --    function body inserts into public.profiles / profiles.
  FOR r IN
    SELECT
      t.tgname AS trigger_name,
      p.proname AS function_name,
      pg_get_functiondef(p.oid) AS fn_def
    FROM pg_trigger t
    JOIN pg_class c ON c.oid = t.tgrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_proc p ON p.oid = t.tgfoid
    WHERE n.nspname = 'auth'
      AND c.relname = 'users'
      AND NOT t.tgisinternal
      AND (t.tgtype & 4) <> 0  -- INSERT trigger
  LOOP
    IF r.fn_def ILIKE '%INSERT INTO%profiles%' THEN
      EXECUTE format('DROP TRIGGER IF EXISTS %I ON auth.users', r.trigger_name);
      RAISE NOTICE 'Dropped auto-profile trigger auth.users.% (fn: %)', r.trigger_name, r.function_name;
    END IF;
  END LOOP;
END;
$$;

-- 3. Remove any existing bare OAuth skeleton rows that were never actually
--    submitted through UniCampus registration (all dossier fields NULL/empty).
DELETE FROM public.profiles
WHERE COALESCE(is_approved, FALSE) = FALSE
  AND COALESCE(account_status, 'pending') = 'pending'
  AND role <> 'admin'
  AND NULLIF(TRIM(COALESCE(department_id::text, '')), '') IS NULL
  AND NULLIF(TRIM(COALESCE(student_id, '')), '') IS NULL
  AND NULLIF(TRIM(COALESCE(teacher_code, '')), '') IS NULL
  AND date_of_birth IS NULL
  AND NULLIF(TRIM(COALESCE(nid_or_birth_cert, '')), '') IS NULL
  AND NULLIF(TRIM(COALESCE(present_address, '')), '') IS NULL
  AND NULLIF(TRIM(COALESCE(father_name, '')), '') IS NULL
  AND (board_exams IS NULL OR board_exams::text IN ('[]', 'null', ''))
  AND (undergrad_dossier IS NULL OR undergrad_dossier::text IN ('{}', 'null', ''))
  AND (teacher_qualifications IS NULL OR teacher_qualifications::text IN ('{}', 'null', ''))
  AND (admission_payment IS NULL OR admission_payment::text IN ('{}', 'null', ''));
