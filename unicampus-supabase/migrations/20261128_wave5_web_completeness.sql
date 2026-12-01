-- ============================================================================
-- UniCampus Wave 5 Web Completeness & Schema Sync Migration (2026-11-28)
-- File: unicampus-supabase/migrations/20261128_wave5_web_completeness.sql
-- ============================================================================

BEGIN;

-- ============================================================================
-- 1. COLUMN ADDITIONS ON EXISTING TABLES
-- ============================================================================

ALTER TABLE public.class_routines
  ADD COLUMN IF NOT EXISTS meeting_url TEXT;

ALTER TABLE public.subjects
  ADD COLUMN IF NOT EXISTS prerequisites TEXT[] NOT NULL DEFAULT '{}'::text[];

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS notification_preferences JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS base_salary NUMERIC(10,2);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conrelid = 'public.profiles'::regclass
      AND conname = 'profiles_base_salary_non_negative_check'
  ) THEN
    ALTER TABLE public.profiles
      ADD CONSTRAINT profiles_base_salary_non_negative_check
      CHECK (base_salary IS NULL OR base_salary >= 0);
  END IF;
END $$;

ALTER TABLE public.direct_messages
  ADD COLUMN IF NOT EXISTS reactions JSONB NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN NOT NULL DEFAULT FALSE;

CREATE INDEX IF NOT EXISTS idx_direct_messages_thread_pinned
  ON public.direct_messages (thread_id)
  WHERE is_pinned = TRUE;

-- ============================================================================
-- 2. GUARD profiles.base_salary IN guard_profile_privileged_columns()
--    (notification_preferences intentionally remains owner-editable)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.guard_profile_privileged_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_active_role TEXT;
  v_is_privileged_caller BOOLEAN := FALSE;
BEGIN
  v_active_role := COALESCE(NULLIF(NULLIF(current_setting('role', TRUE), 'none'), ''), session_user);

  v_is_privileged_caller := (
    v_active_role IN ('postgres', 'supabase_admin', 'supabase_auth_admin', 'service_role')
    OR COALESCE(current_setting('request.jwt.claim.role', TRUE), '') = 'service_role'
    OR public.is_verified_admin()
  );

  IF v_is_privileged_caller THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.role NOT IN ('student', 'teacher')
       OR NEW.admin_role IS NOT NULL
       OR COALESCE(NEW.is_approved, FALSE) IS TRUE
       OR COALESCE(NEW.account_status, 'pending') <> 'pending'
       OR COALESCE(NEW.academic_hold, FALSE) IS TRUE
       OR COALESCE(NEW.financial_hold, FALSE) IS TRUE
       OR COALESCE(NEW.waiver_type, 'none') <> 'none'
       OR COALESCE(NEW.waiver_percent, 0) <> 0
       OR COALESCE(NEW.test_exam_eligible, FALSE) IS TRUE
       OR NEW.base_salary IS NOT NULL
    THEN
      RAISE EXCEPTION 'Forbidden: only administrators may assign privileged account fields'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' THEN
    IF NEW.role IS DISTINCT FROM OLD.role
       OR NEW.admin_role IS DISTINCT FROM OLD.admin_role
       OR NEW.is_approved IS DISTINCT FROM OLD.is_approved
       OR NEW.account_status IS DISTINCT FROM OLD.account_status
       OR NEW.academic_hold IS DISTINCT FROM OLD.academic_hold
       OR NEW.financial_hold IS DISTINCT FROM OLD.financial_hold
       OR NEW.hold_reason IS DISTINCT FROM OLD.hold_reason
       OR NEW.waiver_type IS DISTINCT FROM OLD.waiver_type
       OR NEW.waiver_percent IS DISTINCT FROM OLD.waiver_percent
       OR NEW.test_exam_eligible IS DISTINCT FROM OLD.test_exam_eligible
       OR NEW.reviewed_at IS DISTINCT FROM OLD.reviewed_at
       OR NEW.reviewed_by IS DISTINCT FROM OLD.reviewed_by
       OR NEW.base_salary IS DISTINCT FROM OLD.base_salary
    THEN
      RAISE EXCEPTION 'Forbidden: only administrators may modify privileged account fields'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.guard_profile_privileged_columns() FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- 3. NEW TABLE: public.student_inquiries
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.student_inquiries (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  student_id TEXT,
  student_name TEXT NOT NULL,
  teacher_profile_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  teacher_name TEXT,
  course_code TEXT NOT NULL,
  subject TEXT NOT NULL DEFAULT 'Course Inquiry',
  message TEXT NOT NULL CHECK (length(TRIM(BOTH FROM message)) > 0),
  attachment_name TEXT,
  attachment_url TEXT,
  inquiry_type TEXT NOT NULL DEFAULT 'general'
    CHECK (inquiry_type IN ('general', 'medical', 'advising')),
  status TEXT NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'replied', 'approved', 'closed')),
  reply_text TEXT,
  replied_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_student_inquiries_student_profile_id
  ON public.student_inquiries (student_profile_id);
CREATE INDEX IF NOT EXISTS idx_student_inquiries_teacher_profile_id
  ON public.student_inquiries (teacher_profile_id);
CREATE INDEX IF NOT EXISTS idx_student_inquiries_status_created
  ON public.student_inquiries (status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_student_inquiries_course_code
  ON public.student_inquiries (course_code, created_at DESC);

ALTER TABLE public.student_inquiries ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_inquiries' AND policyname = 'student_inquiries_select'
  ) THEN
    ALTER POLICY "student_inquiries_select" ON public.student_inquiries
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_inquiries_select" ON public.student_inquiries
      FOR SELECT TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_inquiries' AND policyname = 'student_inquiries_insert'
  ) THEN
    ALTER POLICY "student_inquiries_insert" ON public.student_inquiries
      TO authenticated
      WITH CHECK (
        (
          student_profile_id = (SELECT auth.uid())
          AND status = 'open'
          AND reply_text IS NULL
          AND replied_at IS NULL
        )
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_inquiries_insert" ON public.student_inquiries
      FOR INSERT TO authenticated
      WITH CHECK (
        (
          student_profile_id = (SELECT auth.uid())
          AND status = 'open'
          AND reply_text IS NULL
          AND replied_at IS NULL
        )
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_inquiries' AND policyname = 'student_inquiries_update'
  ) THEN
    ALTER POLICY "student_inquiries_update" ON public.student_inquiries
      TO authenticated
      USING (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
        OR (student_profile_id = (SELECT auth.uid()) AND status = 'open')
      )
      WITH CHECK (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
        OR (
          student_profile_id = (SELECT auth.uid())
          AND status IN ('open', 'closed')
          AND reply_text IS NULL
          AND replied_at IS NULL
        )
      );
  ELSE
    CREATE POLICY "student_inquiries_update" ON public.student_inquiries
      FOR UPDATE TO authenticated
      USING (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
        OR (student_profile_id = (SELECT auth.uid()) AND status = 'open')
      )
      WITH CHECK (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
        OR (
          student_profile_id = (SELECT auth.uid())
          AND status IN ('open', 'closed')
          AND reply_text IS NULL
          AND replied_at IS NULL
        )
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_inquiries' AND policyname = 'student_inquiries_delete'
  ) THEN
    ALTER POLICY "student_inquiries_delete" ON public.student_inquiries
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()) AND status = 'open')
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_inquiries_delete" ON public.student_inquiries
      FOR DELETE TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()) AND status = 'open')
        OR (SELECT public.is_verified_admin())
      );
  END IF;
END $$;

-- ============================================================================
-- 4. NEW TABLE: public.section_swap_requests
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.section_swap_requests (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  student_id TEXT,
  student_name TEXT NOT NULL,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  course_code TEXT NOT NULL,
  current_section TEXT NOT NULL,
  requested_slot TEXT NOT NULL,
  reason TEXT NOT NULL CHECK (length(TRIM(BOTH FROM reason)) > 0),
  status TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewer_note TEXT,
  reviewed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_section_swap_requests_student_profile_id
  ON public.section_swap_requests (student_profile_id);
CREATE INDEX IF NOT EXISTS idx_section_swap_requests_department_id
  ON public.section_swap_requests (department_id);
CREATE INDEX IF NOT EXISTS idx_section_swap_requests_reviewed_by
  ON public.section_swap_requests (reviewed_by);
CREATE INDEX IF NOT EXISTS idx_section_swap_requests_status_created
  ON public.section_swap_requests (status, created_at DESC);

ALTER TABLE public.section_swap_requests ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'section_swap_requests' AND policyname = 'section_swap_requests_select'
  ) THEN
    ALTER POLICY "section_swap_requests_select" ON public.section_swap_requests
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "section_swap_requests_select" ON public.section_swap_requests
      FOR SELECT TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'section_swap_requests' AND policyname = 'section_swap_requests_insert'
  ) THEN
    ALTER POLICY "section_swap_requests_insert" ON public.section_swap_requests
      TO authenticated
      WITH CHECK (
        (
          student_profile_id = (SELECT auth.uid())
          AND status = 'pending'
          AND reviewed_by IS NULL
          AND reviewer_note IS NULL
          AND reviewed_at IS NULL
        )
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "section_swap_requests_insert" ON public.section_swap_requests
      FOR INSERT TO authenticated
      WITH CHECK (
        (
          student_profile_id = (SELECT auth.uid())
          AND status = 'pending'
          AND reviewed_by IS NULL
          AND reviewer_note IS NULL
          AND reviewed_at IS NULL
        )
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'section_swap_requests' AND policyname = 'section_swap_requests_update'
  ) THEN
    ALTER POLICY "section_swap_requests_update" ON public.section_swap_requests
      TO authenticated
      USING (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      )
      WITH CHECK (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "section_swap_requests_update" ON public.section_swap_requests
      FOR UPDATE TO authenticated
      USING (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      )
      WITH CHECK (
        (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'section_swap_requests' AND policyname = 'section_swap_requests_delete'
  ) THEN
    ALTER POLICY "section_swap_requests_delete" ON public.section_swap_requests
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()) AND status = 'pending')
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "section_swap_requests_delete" ON public.section_swap_requests
      FOR DELETE TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()) AND status = 'pending')
        OR (SELECT public.is_verified_admin())
      );
  END IF;
END $$;

-- ============================================================================
-- 5. NEW TABLE: public.student_affiliations
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.student_affiliations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  organization_name TEXT NOT NULL CHECK (length(TRIM(BOTH FROM organization_name)) > 0),
  role_title TEXT NOT NULL CHECK (length(TRIM(BOTH FROM role_title)) > 0),
  category TEXT NOT NULL DEFAULT 'club'
    CHECK (category IN ('club', 'society', 'lab', 'sports', 'volunteer')),
  start_date TEXT,
  status TEXT NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'alumni')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_student_affiliations_student_profile_id
  ON public.student_affiliations (student_profile_id, created_at DESC);

ALTER TABLE public.student_affiliations ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_affiliations' AND policyname = 'student_affiliations_select'
  ) THEN
    ALTER POLICY "student_affiliations_select" ON public.student_affiliations
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_affiliations_select" ON public.student_affiliations
      FOR SELECT TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_teacher())
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_affiliations' AND policyname = 'student_affiliations_insert'
  ) THEN
    ALTER POLICY "student_affiliations_insert" ON public.student_affiliations
      TO authenticated
      WITH CHECK (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_affiliations_insert" ON public.student_affiliations
      FOR INSERT TO authenticated
      WITH CHECK (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_affiliations' AND policyname = 'student_affiliations_update'
  ) THEN
    ALTER POLICY "student_affiliations_update" ON public.student_affiliations
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      )
      WITH CHECK (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_affiliations_update" ON public.student_affiliations
      FOR UPDATE TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      )
      WITH CHECK (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      );
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'student_affiliations' AND policyname = 'student_affiliations_delete'
  ) THEN
    ALTER POLICY "student_affiliations_delete" ON public.student_affiliations
      TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      );
  ELSE
    CREATE POLICY "student_affiliations_delete" ON public.student_affiliations
      FOR DELETE TO authenticated
      USING (
        (student_profile_id = (SELECT auth.uid()))
        OR (SELECT public.is_verified_admin())
      );
  END IF;
END $$;

-- ============================================================================
-- 6. REMEDIATE public.verification_otps (local migration parity + expiry index + RLS)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.verification_otps (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  channel TEXT NOT NULL CHECK (channel IN ('email', 'phone')),
  target TEXT NOT NULL,
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  max_attempts INTEGER NOT NULL DEFAULT 5,
  expires_at TIMESTAMPTZ NOT NULL,
  verified_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_verification_otps_lookup
  ON public.verification_otps (channel, target, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_verification_otps_expires
  ON public.verification_otps (expires_at);

ALTER TABLE public.verification_otps ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public' AND tablename = 'verification_otps' AND policyname = 'verification_otps_admin_read'
  ) THEN
    ALTER POLICY "verification_otps_admin_read" ON public.verification_otps
      TO authenticated
      USING ((SELECT public.is_verified_admin()));
  ELSE
    CREATE POLICY "verification_otps_admin_read" ON public.verification_otps
      FOR SELECT TO authenticated
      USING ((SELECT public.is_verified_admin()));
  END IF;
END $$;

-- ============================================================================
-- 7. SUPABASE REALTIME PUBLICATION (idempotent registration)
-- ============================================================================

DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'student_inquiries',
    'section_swap_requests',
    'student_affiliations'
  ]
  LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime'
        AND schemaname = 'public'
        AND tablename = tbl
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
    END IF;
  END LOOP;
END $$;

COMMIT;
