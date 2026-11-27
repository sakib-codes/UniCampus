-- ============================================================================
-- UniCampus Production Hardening & Missing Live-Sync Migration (2026-11-27)
-- File: 20261127_production_hardening_and_missing_sync.sql
-- Scope (Wave 1 / M1):
--   1. Missing profiles columns (6) + notices.author_id
--   2. Missing tables: course_materials, attendance_sessions, attendance_records,
--      direct_messages, student_invoices + payments.invoice_id
--   3. Constraint fixes: class_routines day_of_week 0..6, student_grades per-term
--      unique index, nullable payments.semester_name
--   4. RLS hardening, guard_profile_privileged_columns() trigger, revoke
--      rls_auto_enable(), eliminate all 22 multiple_permissive_policies warnings
--   5. 3 SECURITY DEFINER RPCs: get_campus_directory(),
--      increment_material_download(UUID), submit_attendance_checkin(TEXT, TEXT, TEXT)
--   6. Storage buckets (notices, course-materials, avatars, academic-documents,
--      assignment-submissions) & folder-aligned RLS policies
--   7. Supabase Realtime publication for all missing tables + 25+ FK indexes
-- ============================================================================

-- ============================================================================
-- 1. PROFILES & NOTICES COLUMNS
-- ============================================================================
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS bio TEXT,
  ADD COLUMN IF NOT EXISTS availability_status TEXT DEFAULT 'In Office',
  ADD COLUMN IF NOT EXISTS office_room TEXT,
  ADD COLUMN IF NOT EXISTS office_hours TEXT,
  ADD COLUMN IF NOT EXISTS social_links JSONB DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS payout_preferences JSONB DEFAULT '{}'::jsonb;

ALTER TABLE public.notices
  ADD COLUMN IF NOT EXISTS author_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL DEFAULT auth.uid();

-- ============================================================================
-- 2. MISSING TABLES (course_materials, attendance_sessions, attendance_records,
--    direct_messages, student_invoices) & PAYMENTS LINKAGE
-- ============================================================================

-- 2A. Course Materials
CREATE TABLE IF NOT EXISTS public.course_materials (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  course_code TEXT NOT NULL,
  course_title TEXT NOT NULL,
  title TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'Slides' CHECK (type IN ('Slides', 'Lab Manual', 'Syllabus', 'Assignment')),
  format TEXT NOT NULL DEFAULT 'PDF' CHECK (format IN ('PDF', 'ZIP', 'PPTX', 'SQL')),
  module_tag TEXT NOT NULL DEFAULT 'Course Resource',
  file_size TEXT NOT NULL DEFAULT '2.4 MB',
  file_url TEXT,
  instructor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  instructor_name TEXT NOT NULL DEFAULT 'Department Faculty',
  downloads INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2B. Attendance Sessions (supports 'active' or '${courseCode}::${section}')
CREATE TABLE IF NOT EXISTS public.attendance_sessions (
  id TEXT PRIMARY KEY DEFAULT 'active',
  session_id TEXT NOT NULL,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  course_code TEXT NOT NULL,
  course_title TEXT NOT NULL,
  section TEXT NOT NULL DEFAULT 'Section A',
  room TEXT NOT NULL DEFAULT 'Room 402',
  instructor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  instructor_name TEXT NOT NULL,
  topic TEXT NOT NULL,
  date_str TEXT NOT NULL,
  current_token TEXT NOT NULL,
  current_pin TEXT NOT NULL,
  valid_tokens JSONB NOT NULL DEFAULT '[]'::jsonb,
  rotation_count INTEGER NOT NULL DEFAULT 1,
  expires_at BIGINT NOT NULL DEFAULT 0,
  total_seconds INTEGER NOT NULL DEFAULT 15,
  is_rotating BOOLEAN NOT NULL DEFAULT TRUE,
  is_live BOOLEAN NOT NULL DEFAULT TRUE,
  total_enrolled INTEGER NOT NULL DEFAULT 0,
  roster JSONB NOT NULL DEFAULT '[]'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2C. Attendance Records (normalized per-student check-in & historical log)
CREATE TABLE IF NOT EXISTS public.attendance_records (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id TEXT NOT NULL REFERENCES public.attendance_sessions(id) ON DELETE CASCADE,
  session_run_id TEXT,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  course_code TEXT NOT NULL,
  course_title TEXT,
  section TEXT NOT NULL DEFAULT 'Section A',
  date_str TEXT NOT NULL,
  attendance_date DATE NOT NULL DEFAULT CURRENT_DATE,
  student_profile_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  student_id TEXT,
  student_name TEXT,
  status TEXT NOT NULL DEFAULT 'present' CHECK (status IN ('present', 'late', 'absent', 'excused', 'unscanned')),
  check_in_method TEXT NOT NULL DEFAULT '--' CHECK (check_in_method IN ('QR', 'PIN', 'MANUAL', '--')),
  check_in_time TEXT DEFAULT '--:--:--',
  recorded_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  checked_in_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (session_id, student_profile_id)
);

-- 2D. Direct Messages
CREATE TABLE IF NOT EXISTS public.direct_messages (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  thread_id TEXT NOT NULL,
  sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  sender_name TEXT NOT NULL,
  recipient_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  recipient_name TEXT NOT NULL,
  body TEXT NOT NULL,
  attachment_url TEXT,
  is_read BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2E. Student Invoices
CREATE TABLE IF NOT EXISTS public.student_invoices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_no TEXT NOT NULL UNIQUE,
  student_profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL,
  student_name TEXT NOT NULL,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  department_name TEXT NOT NULL,
  semester_name TEXT NOT NULL,
  term_label TEXT NOT NULL,
  invoice_type TEXT NOT NULL DEFAULT 'tuition' CHECK (invoice_type IN ('tuition', 'monthly', 'per_credit', 'custom', 'late_fine')),
  billing_model TEXT NOT NULL DEFAULT 'fixed_term' CHECK (billing_model IN ('monthly', 'fixed_term', 'per_credit')),
  billing_period TEXT,
  enrolled_credits NUMERIC(5,2),
  per_credit_rate NUMERIC(10,2),
  base_term_fee NUMERIC(10,2),
  due_date TEXT NOT NULL,
  line_items JSONB NOT NULL DEFAULT '[]'::jsonb,
  total_amount NUMERIC(10,2) NOT NULL DEFAULT 0,
  paid_amount NUMERIC(10,2) NOT NULL DEFAULT 0,
  due_amount NUMERIC(10,2) NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'Pending' CHECK (status IN ('Paid', 'Pending', 'Overdue')),
  payment_id UUID REFERENCES public.payments(id) ON DELETE SET NULL,
  transaction_id TEXT,
  receipt_number TEXT,
  last_paid_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2F. Payments -> Student Invoice bidirectional FK
ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS invoice_id UUID REFERENCES public.student_invoices(id) ON DELETE SET NULL;

-- ============================================================================
-- 3. CONSTRAINTS & NULLABILITY FIXES
-- ============================================================================

-- 3A. Widen class_routines.day_of_week from 0..4 to 0..6 (Sun..Sat)
ALTER TABLE public.class_routines
  DROP CONSTRAINT IF EXISTS class_routines_day_of_week_check;
ALTER TABLE public.class_routines
  ADD CONSTRAINT class_routines_day_of_week_check CHECK (day_of_week BETWEEN 0 AND 6);

-- 3B. Replace student_grades 2-column unique constraint with per-exam-term unique index
ALTER TABLE public.student_grades
  DROP CONSTRAINT IF EXISTS student_grades_course_code_student_id_key;

CREATE UNIQUE INDEX IF NOT EXISTS idx_student_grades_course_student_term
  ON public.student_grades (
    course_code,
    student_id,
    COALESCE(exam_term_id, '00000000-0000-0000-0000-000000000000'::uuid)
  );

-- 3C. Allow nullable payments.semester_name (while preserving non-empty check when non-null)
ALTER TABLE public.payments
  ALTER COLUMN semester_name DROP NOT NULL;

-- ============================================================================
-- 4. SECURITY FUNCTIONS, PROFILE PRIVILEGE TRIGGER & RLS HARDENING
-- ============================================================================

-- 4A. Revoke public/anon/authenticated execution on event trigger helper
REVOKE ALL ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated;

-- 4B. Profile privileged-column guard trigger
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

DROP TRIGGER IF EXISTS trg_guard_profile_privileged_columns ON public.profiles;
CREATE TRIGGER trg_guard_profile_privileged_columns
  BEFORE INSERT OR UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.guard_profile_privileged_columns();

-- 4C. Harden profiles RLS (single non-overlapping policy per action)
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "profiles_insert_own" ON public.profiles;
DROP POLICY IF EXISTS "profiles_insert_own_or_admin" ON public.profiles;
DROP POLICY IF EXISTS "profiles_admin_insert_all" ON public.profiles;
DROP POLICY IF EXISTS "profiles_read_own_or_staff" ON public.profiles;
DROP POLICY IF EXISTS "profiles_update_own_or_admin" ON public.profiles;
DROP POLICY IF EXISTS "profiles_admin_update_all" ON public.profiles;
DROP POLICY IF EXISTS "profiles_admin_delete" ON public.profiles;

CREATE POLICY "profiles_insert_own_or_admin" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (
    (id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "profiles_read_own_or_staff" ON public.profiles
  FOR SELECT TO authenticated
  USING (
    (id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
    OR (SELECT public.is_verified_teacher())
  );

CREATE POLICY "profiles_update_own_or_admin" ON public.profiles
  FOR UPDATE TO authenticated
  USING (
    (id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "profiles_admin_delete" ON public.profiles
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 4D. Harden absent_alerts RLS (remove anon PII read/update)
ALTER TABLE public.absent_alerts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "absent_alerts_read_all" ON public.absent_alerts;
DROP POLICY IF EXISTS "absent_alerts_ack_update" ON public.absent_alerts;
DROP POLICY IF EXISTS "absent_alerts_staff_insert" ON public.absent_alerts;
DROP POLICY IF EXISTS "absent_alerts_read_own_or_staff" ON public.absent_alerts;
DROP POLICY IF EXISTS "absent_alerts_staff_update" ON public.absent_alerts;
DROP POLICY IF EXISTS "absent_alerts_staff_delete" ON public.absent_alerts;

CREATE POLICY "absent_alerts_read_own_or_staff" ON public.absent_alerts
  FOR SELECT TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "absent_alerts_staff_insert" ON public.absent_alerts
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "absent_alerts_staff_update" ON public.absent_alerts
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "absent_alerts_staff_delete" ON public.absent_alerts
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- 4E. Harden student_grades RLS (remove USING (TRUE) cross-student read leak)
ALTER TABLE public.student_grades ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "student_grades_read_authenticated" ON public.student_grades;
DROP POLICY IF EXISTS "student_grades_read_own_or_staff" ON public.student_grades;
DROP POLICY IF EXISTS "student_grades_staff_manage" ON public.student_grades;
DROP POLICY IF EXISTS "student_grades_staff_insert" ON public.student_grades;
DROP POLICY IF EXISTS "student_grades_staff_update" ON public.student_grades;
DROP POLICY IF EXISTS "student_grades_staff_delete" ON public.student_grades;

CREATE POLICY "student_grades_read_own_or_staff" ON public.student_grades
  FOR SELECT TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "student_grades_staff_insert" ON public.student_grades
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "student_grades_staff_update" ON public.student_grades
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "student_grades_staff_delete" ON public.student_grades
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- 4F. Harden notices RLS (admin full + teacher scoped to own/same-dept non-Campus Wide non-admin)
ALTER TABLE public.notices ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "notices_authenticated_read" ON public.notices;
DROP POLICY IF EXISTS "notices_admin_write" ON public.notices;
DROP POLICY IF EXISTS "notices_teacher_manage" ON public.notices;
DROP POLICY IF EXISTS "notices_staff_insert" ON public.notices;
DROP POLICY IF EXISTS "notices_staff_update" ON public.notices;
DROP POLICY IF EXISTS "notices_staff_delete" ON public.notices;

CREATE POLICY "notices_authenticated_read" ON public.notices
  FOR SELECT TO authenticated
  USING (TRUE);

CREATE POLICY "notices_staff_insert" ON public.notices
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND department_id IS NOT NULL
      AND department_id = (SELECT p.department_id FROM public.profiles p WHERE p.id = (SELECT auth.uid()))
      AND COALESCE(department_name, '') <> 'Campus Wide'
      AND COALESCE(target_role, 'all') <> 'admin'
      AND (author_id IS NULL OR author_id = (SELECT auth.uid()))
    )
  );

CREATE POLICY "notices_staff_update" ON public.notices
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND author_id = (SELECT auth.uid())
      AND department_id IS NOT NULL
      AND department_id = (SELECT p.department_id FROM public.profiles p WHERE p.id = (SELECT auth.uid()))
      AND COALESCE(department_name, '') <> 'Campus Wide'
    )
  )
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND author_id = (SELECT auth.uid())
      AND department_id IS NOT NULL
      AND department_id = (SELECT p.department_id FROM public.profiles p WHERE p.id = (SELECT auth.uid()))
      AND COALESCE(department_name, '') <> 'Campus Wide'
      AND COALESCE(target_role, 'all') <> 'admin'
    )
  );

CREATE POLICY "notices_staff_delete" ON public.notices
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND author_id = (SELECT auth.uid())
      AND department_id IS NOT NULL
      AND department_id = (SELECT p.department_id FROM public.profiles p WHERE p.id = (SELECT auth.uid()))
      AND COALESCE(department_name, '') <> 'Campus Wide'
    )
  );

-- 4G. Harden payments RLS (drop student self-insert hole; admin write + student own SELECT)
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "payments_admin_manage" ON public.payments;
DROP POLICY IF EXISTS "payments_student_read_own" ON public.payments;
DROP POLICY IF EXISTS "payments_student_insert_own" ON public.payments;
DROP POLICY IF EXISTS "payments_read_own_or_admin" ON public.payments;
DROP POLICY IF EXISTS "payments_admin_insert" ON public.payments;
DROP POLICY IF EXISTS "payments_admin_update" ON public.payments;
DROP POLICY IF EXISTS "payments_admin_delete" ON public.payments;

CREATE POLICY "payments_read_own_or_admin" ON public.payments
  FOR SELECT TO authenticated
  USING (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "payments_admin_insert" ON public.payments
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "payments_admin_update" ON public.payments
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "payments_admin_delete" ON public.payments
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 4H. Harden id_card_requests RLS (require is_verified_admin() instead of unapproved role='admin')
ALTER TABLE public.id_card_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "id_card_requests_select_own_or_admin" ON public.id_card_requests;
DROP POLICY IF EXISTS "id_card_requests_insert_own" ON public.id_card_requests;
DROP POLICY IF EXISTS "id_card_requests_insert_own_or_admin" ON public.id_card_requests;
DROP POLICY IF EXISTS "id_card_requests_update_admin" ON public.id_card_requests;
DROP POLICY IF EXISTS "id_card_requests_delete_admin" ON public.id_card_requests;

CREATE POLICY "id_card_requests_select_own_or_admin" ON public.id_card_requests
  FOR SELECT TO authenticated
  USING (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "id_card_requests_insert_own_or_admin" ON public.id_card_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "id_card_requests_update_admin" ON public.id_card_requests
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "id_card_requests_delete_admin" ON public.id_card_requests
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 4I. Split overlapping FOR ALL policies on existing tables (eliminate remaining multiple_permissive_policies)

-- advising_submissions
DROP POLICY IF EXISTS "advising_faculty_admin_manage" ON public.advising_submissions;
DROP POLICY IF EXISTS "advising_student_own" ON public.advising_submissions;
DROP POLICY IF EXISTS "advising_submissions_select" ON public.advising_submissions;
DROP POLICY IF EXISTS "advising_submissions_insert" ON public.advising_submissions;
DROP POLICY IF EXISTS "advising_submissions_update" ON public.advising_submissions;
DROP POLICY IF EXISTS "advising_submissions_delete" ON public.advising_submissions;

CREATE POLICY "advising_submissions_select" ON public.advising_submissions
  FOR SELECT TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "advising_submissions_insert" ON public.advising_submissions
  FOR INSERT TO authenticated
  WITH CHECK (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "advising_submissions_update" ON public.advising_submissions
  FOR UPDATE TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "advising_submissions_delete" ON public.advising_submissions
  FOR DELETE TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- assignment_submissions
DROP POLICY IF EXISTS "submissions_student_own" ON public.assignment_submissions;
DROP POLICY IF EXISTS "submissions_teacher_admin_grade" ON public.assignment_submissions;
DROP POLICY IF EXISTS "assignment_submissions_select" ON public.assignment_submissions;
DROP POLICY IF EXISTS "assignment_submissions_insert" ON public.assignment_submissions;
DROP POLICY IF EXISTS "assignment_submissions_update" ON public.assignment_submissions;
DROP POLICY IF EXISTS "assignment_submissions_delete" ON public.assignment_submissions;

CREATE POLICY "assignment_submissions_select" ON public.assignment_submissions
  FOR SELECT TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "assignment_submissions_insert" ON public.assignment_submissions
  FOR INSERT TO authenticated
  WITH CHECK (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "assignment_submissions_update" ON public.assignment_submissions
  FOR UPDATE TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "assignment_submissions_delete" ON public.assignment_submissions
  FOR DELETE TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- assignments
DROP POLICY IF EXISTS "assignments_teacher_admin_write" ON public.assignments;
DROP POLICY IF EXISTS "assignments_teacher_admin_insert" ON public.assignments;
DROP POLICY IF EXISTS "assignments_teacher_admin_update" ON public.assignments;
DROP POLICY IF EXISTS "assignments_teacher_admin_delete" ON public.assignments;

CREATE POLICY "assignments_teacher_admin_insert" ON public.assignments
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "assignments_teacher_admin_update" ON public.assignments
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "assignments_teacher_admin_delete" ON public.assignments
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- class_routines
DROP POLICY IF EXISTS "class_routines_admin_write" ON public.class_routines;
DROP POLICY IF EXISTS "class_routines_admin_insert" ON public.class_routines;
DROP POLICY IF EXISTS "class_routines_admin_update" ON public.class_routines;
DROP POLICY IF EXISTS "class_routines_admin_delete" ON public.class_routines;

CREATE POLICY "class_routines_admin_insert" ON public.class_routines
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "class_routines_admin_update" ON public.class_routines
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "class_routines_admin_delete" ON public.class_routines
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- departments
DROP POLICY IF EXISTS "departments_admin_write" ON public.departments;
DROP POLICY IF EXISTS "departments_admin_insert" ON public.departments;
DROP POLICY IF EXISTS "departments_admin_update" ON public.departments;
DROP POLICY IF EXISTS "departments_admin_delete" ON public.departments;

CREATE POLICY "departments_admin_insert" ON public.departments
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "departments_admin_update" ON public.departments
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "departments_admin_delete" ON public.departments
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- gradebook_policies
DROP POLICY IF EXISTS "gradebook_policies_admin_write" ON public.gradebook_policies;
DROP POLICY IF EXISTS "gradebook_policies_admin_insert" ON public.gradebook_policies;
DROP POLICY IF EXISTS "gradebook_policies_admin_update" ON public.gradebook_policies;
DROP POLICY IF EXISTS "gradebook_policies_admin_delete" ON public.gradebook_policies;

CREATE POLICY "gradebook_policies_admin_insert" ON public.gradebook_policies
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "gradebook_policies_admin_update" ON public.gradebook_policies
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "gradebook_policies_admin_delete" ON public.gradebook_policies
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- semesters
DROP POLICY IF EXISTS "semesters_admin_write" ON public.semesters;
DROP POLICY IF EXISTS "semesters_admin_insert" ON public.semesters;
DROP POLICY IF EXISTS "semesters_admin_update" ON public.semesters;
DROP POLICY IF EXISTS "semesters_admin_delete" ON public.semesters;

CREATE POLICY "semesters_admin_insert" ON public.semesters
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "semesters_admin_update" ON public.semesters
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "semesters_admin_delete" ON public.semesters
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- subjects
DROP POLICY IF EXISTS "subjects_admin_write" ON public.subjects;
DROP POLICY IF EXISTS "subjects_admin_insert" ON public.subjects;
DROP POLICY IF EXISTS "subjects_admin_update" ON public.subjects;
DROP POLICY IF EXISTS "subjects_admin_delete" ON public.subjects;

CREATE POLICY "subjects_admin_insert" ON public.subjects
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "subjects_admin_update" ON public.subjects
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "subjects_admin_delete" ON public.subjects
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- teacher_wages
DROP POLICY IF EXISTS "teacher_wages_admin_manage" ON public.teacher_wages;
DROP POLICY IF EXISTS "teacher_wages_teacher_read_own" ON public.teacher_wages;
DROP POLICY IF EXISTS "teacher_wages_read_own_or_admin" ON public.teacher_wages;
DROP POLICY IF EXISTS "teacher_wages_admin_insert" ON public.teacher_wages;
DROP POLICY IF EXISTS "teacher_wages_admin_update" ON public.teacher_wages;
DROP POLICY IF EXISTS "teacher_wages_admin_delete" ON public.teacher_wages;

CREATE POLICY "teacher_wages_read_own_or_admin" ON public.teacher_wages
  FOR SELECT TO authenticated
  USING (
    (teacher_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "teacher_wages_admin_insert" ON public.teacher_wages
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "teacher_wages_admin_update" ON public.teacher_wages
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "teacher_wages_admin_delete" ON public.teacher_wages
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- user_roles
DROP POLICY IF EXISTS "user_roles_admin_manage" ON public.user_roles;
DROP POLICY IF EXISTS "user_roles_read_own_or_admin" ON public.user_roles;
DROP POLICY IF EXISTS "user_roles_admin_insert" ON public.user_roles;
DROP POLICY IF EXISTS "user_roles_admin_update" ON public.user_roles;
DROP POLICY IF EXISTS "user_roles_admin_delete" ON public.user_roles;

CREATE POLICY "user_roles_read_own_or_admin" ON public.user_roles
  FOR SELECT TO authenticated
  USING (
    (user_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "user_roles_admin_insert" ON public.user_roles
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "user_roles_admin_update" ON public.user_roles
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

CREATE POLICY "user_roles_admin_delete" ON public.user_roles
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 4J. Strict RLS on the 5 new tables (NO open FOR UPDATE USING (TRUE))

-- course_materials
ALTER TABLE public.course_materials ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "course_materials_read_all" ON public.course_materials;
DROP POLICY IF EXISTS "course_materials_read_authenticated" ON public.course_materials;
DROP POLICY IF EXISTS "course_materials_staff_manage" ON public.course_materials;
DROP POLICY IF EXISTS "course_materials_download_counter" ON public.course_materials;
DROP POLICY IF EXISTS "course_materials_staff_insert" ON public.course_materials;
DROP POLICY IF EXISTS "course_materials_staff_update" ON public.course_materials;
DROP POLICY IF EXISTS "course_materials_staff_delete" ON public.course_materials;

CREATE POLICY "course_materials_read_authenticated" ON public.course_materials
  FOR SELECT TO authenticated
  USING (TRUE);

CREATE POLICY "course_materials_staff_insert" ON public.course_materials
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "course_materials_staff_update" ON public.course_materials
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "course_materials_staff_delete" ON public.course_materials
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- attendance_sessions
ALTER TABLE public.attendance_sessions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "attendance_sessions_read_all" ON public.attendance_sessions;
DROP POLICY IF EXISTS "attendance_sessions_read_authenticated" ON public.attendance_sessions;
DROP POLICY IF EXISTS "attendance_sessions_checkin_update" ON public.attendance_sessions;
DROP POLICY IF EXISTS "attendance_sessions_staff_manage" ON public.attendance_sessions;
DROP POLICY IF EXISTS "attendance_sessions_staff_insert" ON public.attendance_sessions;
DROP POLICY IF EXISTS "attendance_sessions_staff_update" ON public.attendance_sessions;
DROP POLICY IF EXISTS "attendance_sessions_staff_delete" ON public.attendance_sessions;

CREATE POLICY "attendance_sessions_read_authenticated" ON public.attendance_sessions
  FOR SELECT TO authenticated
  USING (TRUE);

CREATE POLICY "attendance_sessions_staff_insert" ON public.attendance_sessions
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "attendance_sessions_staff_update" ON public.attendance_sessions
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "attendance_sessions_staff_delete" ON public.attendance_sessions
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- attendance_records
ALTER TABLE public.attendance_records ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "attendance_records_read_own_or_staff" ON public.attendance_records;
DROP POLICY IF EXISTS "attendance_records_staff_insert" ON public.attendance_records;
DROP POLICY IF EXISTS "attendance_records_staff_update" ON public.attendance_records;
DROP POLICY IF EXISTS "attendance_records_staff_delete" ON public.attendance_records;

CREATE POLICY "attendance_records_read_own_or_staff" ON public.attendance_records
  FOR SELECT TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "attendance_records_staff_insert" ON public.attendance_records
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "attendance_records_staff_update" ON public.attendance_records
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  )
  WITH CHECK (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "attendance_records_staff_delete" ON public.attendance_records
  FOR DELETE TO authenticated
  USING (
    (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

-- direct_messages
ALTER TABLE public.direct_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Authenticated users can read own direct messages" ON public.direct_messages;
DROP POLICY IF EXISTS "Authenticated users can send direct messages" ON public.direct_messages;
DROP POLICY IF EXISTS "Recipients can mark messages read" ON public.direct_messages;
DROP POLICY IF EXISTS "direct_messages_read_participants" ON public.direct_messages;
DROP POLICY IF EXISTS "direct_messages_insert_sender" ON public.direct_messages;
DROP POLICY IF EXISTS "direct_messages_update_participants" ON public.direct_messages;
DROP POLICY IF EXISTS "direct_messages_delete_sender" ON public.direct_messages;

CREATE POLICY "direct_messages_read_participants" ON public.direct_messages
  FOR SELECT TO authenticated
  USING (
    (sender_id = (SELECT auth.uid()))
    OR (recipient_id = (SELECT auth.uid()))
  );

CREATE POLICY "direct_messages_insert_sender" ON public.direct_messages
  FOR INSERT TO authenticated
  WITH CHECK (sender_id = (SELECT auth.uid()));

CREATE POLICY "direct_messages_update_participants" ON public.direct_messages
  FOR UPDATE TO authenticated
  USING (
    (sender_id = (SELECT auth.uid()))
    OR (recipient_id = (SELECT auth.uid()))
  )
  WITH CHECK (
    (sender_id = (SELECT auth.uid()))
    OR (recipient_id = (SELECT auth.uid()))
  );

CREATE POLICY "direct_messages_delete_sender" ON public.direct_messages
  FOR DELETE TO authenticated
  USING (sender_id = (SELECT auth.uid()));

-- student_invoices
ALTER TABLE public.student_invoices ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "student_invoices_select" ON public.student_invoices;
DROP POLICY IF EXISTS "student_invoices_insert" ON public.student_invoices;
DROP POLICY IF EXISTS "student_invoices_update" ON public.student_invoices;
DROP POLICY IF EXISTS "student_invoices_delete" ON public.student_invoices;

CREATE POLICY "student_invoices_select" ON public.student_invoices
  FOR SELECT TO authenticated
  USING (
    (student_profile_id = (SELECT auth.uid()))
    OR (SELECT public.is_verified_teacher())
    OR (SELECT public.is_verified_admin())
  );

CREATE POLICY "student_invoices_insert" ON public.student_invoices
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND invoice_type = 'per_credit'
      AND billing_model = 'per_credit'
      AND COALESCE(paid_amount, 0) = 0
      AND status IN ('Pending', 'Overdue')
      AND payment_id IS NULL
    )
  );

CREATE POLICY "student_invoices_update" ON public.student_invoices
  FOR UPDATE TO authenticated
  USING (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND invoice_type = 'per_credit'
      AND billing_model = 'per_credit'
      AND COALESCE(paid_amount, 0) = 0
      AND status IN ('Pending', 'Overdue')
    )
  )
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND invoice_type = 'per_credit'
      AND billing_model = 'per_credit'
      AND COALESCE(paid_amount, 0) = 0
      AND status IN ('Pending', 'Overdue')
      AND payment_id IS NULL
    )
  );

CREATE POLICY "student_invoices_delete" ON public.student_invoices
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- ============================================================================
-- 5. THREE SECURITY DEFINER RPCs (authenticated-only, search_path = public)
-- ============================================================================

-- 5A. Campus Directory (non-sensitive approved active profiles joined with dept & semester)
CREATE OR REPLACE FUNCTION public.get_campus_directory()
RETURNS TABLE (
  id UUID,
  full_name TEXT,
  role TEXT,
  admin_role TEXT,
  student_id TEXT,
  teacher_code TEXT,
  department_id UUID,
  department_name TEXT,
  semester_name TEXT,
  program_id UUID,
  program_name TEXT,
  academic_group TEXT,
  avatar_url TEXT,
  email TEXT,
  availability_status TEXT,
  office_room TEXT,
  office_hours TEXT,
  bio TEXT,
  is_approved BOOLEAN,
  account_status TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT
    p.id,
    p.full_name,
    p.role,
    p.admin_role,
    p.student_id,
    p.teacher_code,
    p.department_id,
    d.name AS department_name,
    s.name AS semester_name,
    p.program_id,
    p.program_name,
    p.academic_group,
    p.avatar_url,
    p.email,
    p.availability_status,
    p.office_room,
    p.office_hours,
    p.bio,
    p.is_approved,
    p.account_status
  FROM public.profiles p
  LEFT JOIN public.departments d ON d.id = p.department_id
  LEFT JOIN public.semesters s ON s.id = p.semester_id
  WHERE p.is_approved = TRUE
    AND COALESCE(p.account_status, 'active') = 'active'
  ORDER BY p.full_name ASC;
END;
$$;

REVOKE ALL ON FUNCTION public.get_campus_directory() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_campus_directory() TO authenticated;

-- 5B. Atomic Course Material Download Counter
CREATE OR REPLACE FUNCTION public.increment_material_download(p_material_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_downloads INTEGER;
BEGIN
  IF (SELECT auth.uid()) IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  UPDATE public.course_materials
  SET downloads = COALESCE(downloads, 0) + 1
  WHERE id = p_material_id
  RETURNING downloads INTO v_downloads;

  RETURN COALESCE(v_downloads, 0);
END;
$$;

REVOKE ALL ON FUNCTION public.increment_material_download(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.increment_material_download(UUID) TO authenticated;

-- 5C. Atomic Attendance Check-In (QR Token or 6-Digit PIN -> attendance_records + roster)
CREATE OR REPLACE FUNCTION public.submit_attendance_checkin(
  p_session_id TEXT,
  p_token TEXT DEFAULT NULL,
  p_pin TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID;
  v_profile RECORD;
  v_session RECORD;
  v_clean_pin TEXT;
  v_clean_token TEXT;
  v_method TEXT;
  v_check_in_time TEXT;
  v_roster JSONB;
  v_updated_roster JSONB;
  v_found_in_roster BOOLEAN := FALSE;
  v_initials TEXT;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT id, full_name, student_id, department_id, is_approved, account_status
  INTO v_profile
  FROM public.profiles
  WHERE id = v_uid;

  IF NOT FOUND
     OR COALESCE(v_profile.is_approved, FALSE) IS NOT TRUE
     OR COALESCE(v_profile.account_status, 'pending') <> 'active'
  THEN
    RETURN jsonb_build_object(
      'success', FALSE,
      'error', 'Only approved active profiles can submit attendance check-ins.'
    );
  END IF;

  SELECT *
  INTO v_session
  FROM public.attendance_sessions
  WHERE id = COALESCE(NULLIF(TRIM(p_session_id), ''), 'active')
    AND is_live = TRUE
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object(
      'success', FALSE,
      'error', 'No live attendance session is active for this course.'
    );
  END IF;

  v_clean_pin := NULLIF(TRIM(COALESCE(p_pin, '')), '');
  v_clean_token := NULLIF(TRIM(COALESCE(p_token, '')), '');

  IF v_clean_token IS NOT NULL AND LEFT(v_clean_token, 1) = '{' THEN
    BEGIN
      v_clean_token := NULLIF(TRIM(COALESCE((v_clean_token::jsonb ->> 'token'), '')), '');
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  IF v_clean_pin IS NOT NULL AND v_clean_pin = v_session.current_pin THEN
    v_method := 'PIN';
  ELSIF v_clean_token IS NOT NULL AND (
    v_clean_token = v_session.current_token
    OR (jsonb_typeof(v_session.valid_tokens) = 'array' AND v_session.valid_tokens ? v_clean_token)
  ) THEN
    v_method := 'QR';
  ELSE
    RETURN jsonb_build_object(
      'success', FALSE,
      'error', 'Invalid or expired attendance QR token or PIN.'
    );
  END IF;

  v_check_in_time := to_char(NOW() AT TIME ZONE 'Asia/Dhaka', 'HH24:MI:SS');

  INSERT INTO public.attendance_records (
    session_id,
    session_run_id,
    department_id,
    course_code,
    course_title,
    section,
    date_str,
    attendance_date,
    student_profile_id,
    student_id,
    student_name,
    status,
    check_in_method,
    check_in_time,
    recorded_by,
    checked_in_at,
    updated_at
  ) VALUES (
    v_session.id,
    v_session.session_id,
    COALESCE(v_session.department_id, v_profile.department_id),
    v_session.course_code,
    v_session.course_title,
    v_session.section,
    v_session.date_str,
    CURRENT_DATE,
    v_profile.id,
    COALESCE(v_profile.student_id, v_profile.id::text),
    v_profile.full_name,
    'present',
    v_method,
    v_check_in_time,
    v_profile.id,
    NOW(),
    NOW()
  )
  ON CONFLICT (session_id, student_profile_id)
  DO UPDATE SET
    session_run_id = EXCLUDED.session_run_id,
    status = 'present',
    check_in_method = EXCLUDED.check_in_method,
    check_in_time = EXCLUDED.check_in_time,
    checked_in_at = NOW(),
    updated_at = NOW();

  v_roster := COALESCE(v_session.roster, '[]'::jsonb);
  IF jsonb_typeof(v_roster) <> 'array' THEN
    v_roster := '[]'::jsonb;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(v_roster) AS elem
    WHERE elem->>'id' = v_profile.id::text
       OR (v_profile.student_id IS NOT NULL AND elem->>'studentId' = v_profile.student_id)
  ) INTO v_found_in_roster;

  IF v_found_in_roster THEN
    SELECT COALESCE(
      jsonb_agg(
        CASE
          WHEN elem->>'id' = v_profile.id::text
            OR (v_profile.student_id IS NOT NULL AND elem->>'studentId' = v_profile.student_id)
          THEN elem || jsonb_build_object(
            'status', 'present',
            'checkInMethod', v_method,
            'checkInTime', v_check_in_time
          )
          ELSE elem
        END
      ),
      '[]'::jsonb
    )
    INTO v_updated_roster
    FROM jsonb_array_elements(v_roster) AS elem;
  ELSE
    v_initials := UPPER(LEFT(REGEXP_REPLACE(COALESCE(v_profile.full_name, 'ST'), '[^A-Za-z]', '', 'g'), 2));
    IF length(v_initials) = 0 THEN
      v_initials := 'ST';
    END IF;

    v_updated_roster := v_roster || jsonb_build_array(
      jsonb_build_object(
        'id', v_profile.id::text,
        'name', v_profile.full_name,
        'studentId', COALESCE(v_profile.student_id, v_profile.id::text),
        'avatarText', v_initials,
        'avatarBg', '#EEF2FF',
        'avatarTextCol', '#4F46E5',
        'rankBadge', 'Student',
        'checkInTime', v_check_in_time,
        'checkInMethod', v_method,
        'status', 'present'
      )
    );
  END IF;

  UPDATE public.attendance_sessions
  SET roster = v_updated_roster,
      updated_at = NOW()
  WHERE id = v_session.id;

  RETURN jsonb_build_object(
    'success', TRUE,
    'method', v_method,
    'check_in_time', v_check_in_time,
    'session_id', v_session.id,
    'course_code', v_session.course_code,
    'student_id', COALESCE(v_profile.student_id, v_profile.id::text),
    'student_name', v_profile.full_name
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_attendance_checkin(TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_attendance_checkin(TEXT, TEXT, TEXT) TO authenticated;

-- ============================================================================
-- 6. STORAGE BUCKETS & FOLDER-ALIGNED RLS POLICIES
-- ============================================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  (
    'avatars',
    'avatars',
    TRUE,
    5242880,
    ARRAY['image/jpeg', 'image/png', 'image/webp']
  ),
  (
    'academic-documents',
    'academic-documents',
    FALSE,
    10485760,
    ARRAY['application/pdf', 'image/jpeg', 'image/png']
  ),
  (
    'assignment-submissions',
    'assignment-submissions',
    FALSE,
    26214400,
    ARRAY[
      'application/pdf',
      'application/zip',
      'application/x-zip-compressed',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'image/png',
      'image/jpeg'
    ]
  ),
  (
    'notices',
    'notices',
    TRUE,
    10485760,
    ARRAY['application/pdf', 'image/png', 'image/jpeg', 'image/webp']
  ),
  (
    'course-materials',
    'course-materials',
    TRUE,
    26214400,
    ARRAY[
      'application/pdf',
      'application/zip',
      'application/x-zip-compressed',
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'text/plain',
      'application/sql'
    ]
  )
ON CONFLICT (id) DO UPDATE
SET public = EXCLUDED.public,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Clean up old storage policies before recreating unified ones
DROP POLICY IF EXISTS "avatars_public_read" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_write" ON storage.objects;
DROP POLICY IF EXISTS "avatars_branding_admin_insert" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_or_branding_insert" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_or_branding_update" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_or_branding_delete" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can upload avatars" ON storage.objects;
DROP POLICY IF EXISTS "Public read avatars" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can update avatars" ON storage.objects;

DROP POLICY IF EXISTS "academic_docs_owner_or_admin_read" ON storage.objects;
DROP POLICY IF EXISTS "academic_docs_owner_upload" ON storage.objects;
DROP POLICY IF EXISTS "academic_docs_owner_update" ON storage.objects;
DROP POLICY IF EXISTS "academic_docs_owner_delete" ON storage.objects;

DROP POLICY IF EXISTS "assignment_subs_owner_or_staff_read" ON storage.objects;
DROP POLICY IF EXISTS "assignment_subs_owner_upload" ON storage.objects;
DROP POLICY IF EXISTS "assignment_subs_owner_update" ON storage.objects;
DROP POLICY IF EXISTS "assignment_subs_owner_delete" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can upload assignment submissions" ON storage.objects;
DROP POLICY IF EXISTS "Authenticated users can read assignment submissions" ON storage.objects;

DROP POLICY IF EXISTS "notices_bucket_public_read" ON storage.objects;
DROP POLICY IF EXISTS "notices_bucket_staff_insert" ON storage.objects;
DROP POLICY IF EXISTS "notices_bucket_staff_update" ON storage.objects;
DROP POLICY IF EXISTS "notices_bucket_staff_delete" ON storage.objects;

DROP POLICY IF EXISTS "course_materials_bucket_public_read" ON storage.objects;
DROP POLICY IF EXISTS "course_materials_bucket_staff_write" ON storage.objects;
DROP POLICY IF EXISTS "course_materials_bucket_staff_insert" ON storage.objects;
DROP POLICY IF EXISTS "course_materials_bucket_staff_update" ON storage.objects;
DROP POLICY IF EXISTS "course_materials_bucket_staff_delete" ON storage.objects;

-- avatars policies (owner ${uid}/... + admin branding/...)
CREATE POLICY "avatars_public_read" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'avatars');

CREATE POLICY "avatars_owner_or_branding_insert" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (
      ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
      OR ((storage.foldername(name))[1] = 'branding' AND (SELECT public.is_verified_admin()))
    )
  );

CREATE POLICY "avatars_owner_or_branding_update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
      OR ((storage.foldername(name))[1] = 'branding' AND (SELECT public.is_verified_admin()))
    )
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND (
      ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
      OR ((storage.foldername(name))[1] = 'branding' AND (SELECT public.is_verified_admin()))
    )
  );

CREATE POLICY "avatars_owner_or_branding_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (
      ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
      OR ((storage.foldername(name))[1] = 'branding' AND (SELECT public.is_verified_admin()))
    )
  );

-- academic-documents policies (private: owner ${uid}/... + admin read)
CREATE POLICY "academic_docs_owner_or_admin_read" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'academic-documents'
    AND (
      ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
      OR (SELECT public.is_verified_admin())
    )
  );

CREATE POLICY "academic_docs_owner_upload" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'academic-documents'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  );

CREATE POLICY "academic_docs_owner_update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'academic-documents'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  )
  WITH CHECK (
    bucket_id = 'academic-documents'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  );

CREATE POLICY "academic_docs_owner_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'academic-documents'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  );

-- assignment-submissions policies (private: owner ${uid}/... + staff read)
CREATE POLICY "assignment_subs_owner_or_staff_read" ON storage.objects
  FOR SELECT TO authenticated
  USING (
    bucket_id = 'assignment-submissions'
    AND (
      ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
      OR (SELECT public.is_verified_teacher())
      OR (SELECT public.is_verified_admin())
    )
  );

CREATE POLICY "assignment_subs_owner_upload" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'assignment-submissions'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  );

CREATE POLICY "assignment_subs_owner_update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'assignment-submissions'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  )
  WITH CHECK (
    bucket_id = 'assignment-submissions'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  );

CREATE POLICY "assignment_subs_owner_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'assignment-submissions'
    AND ((storage.foldername(name))[1] = ((SELECT auth.uid()))::text)
  );

-- notices policies (public read + staff INSERT/UPDATE/DELETE)
CREATE POLICY "notices_bucket_public_read" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'notices');

CREATE POLICY "notices_bucket_staff_insert" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'notices'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  );

CREATE POLICY "notices_bucket_staff_update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'notices'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  )
  WITH CHECK (
    bucket_id = 'notices'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  );

CREATE POLICY "notices_bucket_staff_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'notices'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  );

-- course-materials policies (public read + staff INSERT/UPDATE/DELETE)
CREATE POLICY "course_materials_bucket_public_read" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'course-materials');

CREATE POLICY "course_materials_bucket_staff_insert" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'course-materials'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  );

CREATE POLICY "course_materials_bucket_staff_update" ON storage.objects
  FOR UPDATE TO authenticated
  USING (
    bucket_id = 'course-materials'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  )
  WITH CHECK (
    bucket_id = 'course-materials'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  );

CREATE POLICY "course_materials_bucket_staff_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'course-materials'
    AND ((SELECT public.is_verified_teacher()) OR (SELECT public.is_verified_admin()))
  );

-- ============================================================================
-- 7. COVERING FOREIGN KEY & QUERY INDEXES (23 advisor FKs + new columns/tables)
-- ============================================================================

-- 23 existing unindexed_foreign_keys
CREATE INDEX IF NOT EXISTS idx_absent_alerts_department_id ON public.absent_alerts (department_id);
CREATE INDEX IF NOT EXISTS idx_absent_alerts_student_profile_id ON public.absent_alerts (student_profile_id);
CREATE INDEX IF NOT EXISTS idx_advising_submissions_advisor_id ON public.advising_submissions (advisor_id);
CREATE INDEX IF NOT EXISTS idx_advising_submissions_department_id ON public.advising_submissions (department_id);
CREATE INDEX IF NOT EXISTS idx_advising_submissions_student_profile_id ON public.advising_submissions (student_profile_id);
CREATE INDEX IF NOT EXISTS idx_assignment_submissions_student_profile_id ON public.assignment_submissions (student_profile_id);
CREATE INDEX IF NOT EXISTS idx_assignments_department_id ON public.assignments (department_id);
CREATE INDEX IF NOT EXISTS idx_assignments_instructor_id ON public.assignments (instructor_id);
CREATE INDEX IF NOT EXISTS idx_audit_logs_actor_id ON public.audit_logs (actor_id);
CREATE INDEX IF NOT EXISTS idx_class_routines_teacher_id ON public.class_routines (teacher_id);
CREATE INDEX IF NOT EXISTS idx_departments_dept_admin_id ON public.departments (dept_admin_id);
CREATE INDEX IF NOT EXISTS idx_departments_head_teacher_id ON public.departments (head_teacher_id);
CREATE INDEX IF NOT EXISTS idx_gradebook_policies_department_id ON public.gradebook_policies (department_id);
CREATE INDEX IF NOT EXISTS idx_notices_department_id ON public.notices (department_id);
CREATE INDEX IF NOT EXISTS idx_payments_user_id ON public.payments (user_id);
CREATE INDEX IF NOT EXISTS idx_profiles_semester_id ON public.profiles (semester_id);
CREATE INDEX IF NOT EXISTS idx_promotion_history_department_id ON public.promotion_history (department_id);
CREATE INDEX IF NOT EXISTS idx_student_grades_department_id ON public.student_grades (department_id);
CREATE INDEX IF NOT EXISTS idx_student_grades_student_profile_id ON public.student_grades (student_profile_id);
CREATE INDEX IF NOT EXISTS idx_subjects_semester_id ON public.subjects (semester_id);
CREATE INDEX IF NOT EXISTS idx_teacher_wages_teacher_id ON public.teacher_wages (teacher_id);
CREATE INDEX IF NOT EXISTS idx_teacher_wages_transaction_id ON public.teacher_wages (transaction_id);
CREATE INDEX IF NOT EXISTS idx_user_roles_user_id ON public.user_roles (user_id);

-- New FK & query indexes on altered/new tables
CREATE INDEX IF NOT EXISTS idx_notices_author_id ON public.notices (author_id);
CREATE INDEX IF NOT EXISTS idx_payments_invoice_id ON public.payments (invoice_id);

CREATE INDEX IF NOT EXISTS idx_course_materials_course ON public.course_materials (course_code, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_course_materials_department_id ON public.course_materials (department_id);
CREATE INDEX IF NOT EXISTS idx_course_materials_instructor_id ON public.course_materials (instructor_id);

CREATE INDEX IF NOT EXISTS idx_attendance_sessions_department_id ON public.attendance_sessions (department_id);
CREATE INDEX IF NOT EXISTS idx_attendance_sessions_instructor_id ON public.attendance_sessions (instructor_id);
CREATE INDEX IF NOT EXISTS idx_attendance_sessions_course_live ON public.attendance_sessions (course_code, is_live);

CREATE INDEX IF NOT EXISTS idx_attendance_records_student_date ON public.attendance_records (student_profile_id, attendance_date DESC);
CREATE INDEX IF NOT EXISTS idx_attendance_records_department_id ON public.attendance_records (department_id);
CREATE INDEX IF NOT EXISTS idx_attendance_records_recorded_by ON public.attendance_records (recorded_by);
CREATE INDEX IF NOT EXISTS idx_attendance_records_course_date ON public.attendance_records (course_code, date_str);

CREATE INDEX IF NOT EXISTS idx_direct_messages_thread_id ON public.direct_messages (thread_id, created_at ASC);
CREATE INDEX IF NOT EXISTS idx_direct_messages_sender_id ON public.direct_messages (sender_id);
CREATE INDEX IF NOT EXISTS idx_direct_messages_recipient_id ON public.direct_messages (recipient_id);

CREATE INDEX IF NOT EXISTS idx_student_invoices_student_status ON public.student_invoices (student_profile_id, status);
CREATE INDEX IF NOT EXISTS idx_student_invoices_department_id ON public.student_invoices (department_id);
CREATE INDEX IF NOT EXISTS idx_student_invoices_payment_id ON public.student_invoices (payment_id);
CREATE INDEX IF NOT EXISTS idx_student_invoices_student_semester ON public.student_invoices (student_id, semester_name);

-- ============================================================================
-- 8. SUPABASE REALTIME PUBLICATION (idempotent add for all missing tables)
-- ============================================================================
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'departments',
    'semesters',
    'subjects',
    'profiles',
    'notices',
    'class_routines',
    'payments',
    'teacher_wages',
    'gradebook_policies',
    'assignments',
    'assignment_submissions',
    'advising_submissions',
    'course_materials',
    'attendance_sessions',
    'attendance_records',
    'direct_messages',
    'student_invoices'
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
