-- ============================================================================
-- UniCampus Bangladesh Education System Deep ERP Extensions (2026-11-26)
-- File: 20261126_bd_education_erp_extensions.sql
-- Scope:
--   1. public.academic_sections (Shift, Section, Version/Medium, Class Teacher)
--   2. public.exam_terms (Half-Yearly, Annual, Pre-Test, Test, Semester Final)
--   3. Extend public.student_grades (exam_term_id, optional 4th subject, CQ/MCQ separate pass)
--   4. public.promotion_history (Annual class promotion & merit-based roll ledger)
--   5. public.issued_certificates (TC, Testimonial, Bonafide, Character)
--   6. public.absent_alerts (Guardian morning absent notifications)
--   7. Extend public.profiles (version_medium, class_roll, board_roll, board_registration_no,
--      board_exam_center, test_exam_eligible, waiver_type, waiver_percent)
-- Idempotent & zero-data-loss following supabase-postgres-best-practices.
-- ============================================================================

-- 1. Academic Sections (Shift + Section + Medium + Class Teacher)
CREATE TABLE IF NOT EXISTS public.academic_sections (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id UUID NOT NULL REFERENCES public.departments(id) ON DELETE CASCADE,
  term_name TEXT NOT NULL CHECK (length(trim(term_name)) > 0),
  shift_name TEXT NOT NULL DEFAULT 'Morning' CHECK (shift_name IN ('Morning', 'Day', 'Evening')),
  section_name TEXT NOT NULL DEFAULT 'Section A' CHECK (length(trim(section_name)) > 0),
  version_medium TEXT NOT NULL DEFAULT 'Bangla Version' CHECK (version_medium IN ('Bangla Version', 'English Version')),
  class_teacher_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  class_teacher_name TEXT,
  room_number TEXT DEFAULT 'Room 101',
  capacity INTEGER NOT NULL DEFAULT 45 CHECK (capacity BETWEEN 5 AND 300),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (department_id, term_name, shift_name, section_name)
);

CREATE INDEX IF NOT EXISTS idx_academic_sections_dept_term
  ON public.academic_sections (department_id, term_name);

CREATE INDEX IF NOT EXISTS idx_academic_sections_teacher
  ON public.academic_sections (class_teacher_id);

ALTER TABLE public.academic_sections ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "academic_sections_read_all" ON public.academic_sections;
CREATE POLICY "academic_sections_read_all" ON public.academic_sections
  FOR SELECT TO anon, authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "academic_sections_admin_insert" ON public.academic_sections;
CREATE POLICY "academic_sections_admin_insert" ON public.academic_sections
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "academic_sections_admin_update" ON public.academic_sections;
CREATE POLICY "academic_sections_admin_update" ON public.academic_sections
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "academic_sections_admin_delete" ON public.academic_sections;
CREATE POLICY "academic_sections_admin_delete" ON public.academic_sections
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 2. Exam Terms (Half-Yearly, Annual, Pre-Test, Test, Semester Final)
CREATE TABLE IF NOT EXISTS public.exam_terms (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  program_id UUID REFERENCES public.academic_programs(id) ON DELETE CASCADE,
  program_slug TEXT,
  academic_year TEXT NOT NULL DEFAULT '2026',
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  exam_type TEXT NOT NULL DEFAULT 'annual' CHECK (
    exam_type IN ('half_yearly', 'annual', 'pre_test', 'test', 'midterm', 'semester_final')
  ),
  weight_percent NUMERIC(5,2) NOT NULL DEFAULT 100,
  is_published BOOLEAN NOT NULL DEFAULT FALSE,
  is_locked BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_exam_terms_program_year
  ON public.exam_terms (program_id, academic_year);

ALTER TABLE public.exam_terms ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "exam_terms_read_authenticated" ON public.exam_terms;
CREATE POLICY "exam_terms_read_authenticated" ON public.exam_terms
  FOR SELECT TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "exam_terms_admin_insert" ON public.exam_terms;
CREATE POLICY "exam_terms_admin_insert" ON public.exam_terms
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "exam_terms_admin_update" ON public.exam_terms;
CREATE POLICY "exam_terms_admin_update" ON public.exam_terms
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "exam_terms_admin_delete" ON public.exam_terms;
CREATE POLICY "exam_terms_admin_delete" ON public.exam_terms
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 3. Extend student_grades for Exam Terms, 4th-Subject Optional & Separate CQ/MCQ Pass
ALTER TABLE public.student_grades
  ADD COLUMN IF NOT EXISTS exam_term_id UUID REFERENCES public.exam_terms(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS exam_term_name TEXT DEFAULT 'Annual Exam 2026',
  ADD COLUMN IF NOT EXISTS is_optional_subject BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS cq_passed BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS mcq_passed BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS practical_passed BOOLEAN NOT NULL DEFAULT TRUE;

CREATE INDEX IF NOT EXISTS idx_student_grades_exam_term
  ON public.student_grades (exam_term_id, department_id);

-- 4. Promotion History Ledger
CREATE TABLE IF NOT EXISTS public.promotion_history (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL,
  student_name TEXT NOT NULL,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  academic_year TEXT NOT NULL DEFAULT '2026',
  from_term TEXT NOT NULL,
  to_term TEXT NOT NULL,
  from_roll INTEGER,
  to_roll INTEGER,
  merit_position INTEGER,
  gpa NUMERIC(4,2) DEFAULT 0,
  total_marks NUMERIC(7,2) DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'promoted' CHECK (status IN ('promoted', 'retained', 'graduated', 'transferred')),
  promoted_by TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_promotion_history_student
  ON public.promotion_history (student_profile_id, created_at DESC);

ALTER TABLE public.promotion_history ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "promotion_history_read_authenticated" ON public.promotion_history;
CREATE POLICY "promotion_history_read_authenticated" ON public.promotion_history
  FOR SELECT TO authenticated
  USING (
    student_profile_id = (SELECT auth.uid())
    OR (SELECT public.is_verified_admin())
  );

DROP POLICY IF EXISTS "promotion_history_admin_insert" ON public.promotion_history;
CREATE POLICY "promotion_history_admin_insert" ON public.promotion_history
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

-- 5. Issued Official Certificates (TC, Testimonial, Bonafide, Character)
CREATE TABLE IF NOT EXISTS public.issued_certificates (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  certificate_no TEXT NOT NULL UNIQUE,
  student_profile_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  student_id TEXT NOT NULL,
  student_name TEXT NOT NULL,
  type TEXT NOT NULL CHECK (type IN ('tc', 'testimonial', 'bonafide', 'character')),
  issue_date DATE NOT NULL DEFAULT CURRENT_DATE,
  remarks TEXT,
  issued_by TEXT NOT NULL DEFAULT 'Institution Administration',
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_issued_certificates_student
  ON public.issued_certificates (student_profile_id, created_at DESC);

ALTER TABLE public.issued_certificates ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "issued_certificates_read_own_or_admin" ON public.issued_certificates;
CREATE POLICY "issued_certificates_read_own_or_admin" ON public.issued_certificates
  FOR SELECT TO authenticated
  USING (
    student_profile_id = (SELECT auth.uid())
    OR (SELECT public.is_verified_admin())
  );

DROP POLICY IF EXISTS "issued_certificates_admin_insert" ON public.issued_certificates;
CREATE POLICY "issued_certificates_admin_insert" ON public.issued_certificates
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "issued_certificates_admin_delete" ON public.issued_certificates;
CREATE POLICY "issued_certificates_admin_delete" ON public.issued_certificates
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- 6. Guardian Morning Absent Alerts
CREATE TABLE IF NOT EXISTS public.absent_alerts (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_profile_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL,
  student_name TEXT NOT NULL,
  guardian_phone TEXT,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  course_code TEXT NOT NULL,
  course_title TEXT,
  date_str TEXT NOT NULL,
  teacher_name TEXT,
  is_acknowledged BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_absent_alerts_phone_date
  ON public.absent_alerts (guardian_phone, created_at DESC);

ALTER TABLE public.absent_alerts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "absent_alerts_read_all" ON public.absent_alerts;
CREATE POLICY "absent_alerts_read_all" ON public.absent_alerts
  FOR SELECT TO anon, authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "absent_alerts_staff_insert" ON public.absent_alerts;
CREATE POLICY "absent_alerts_staff_insert" ON public.absent_alerts
  FOR INSERT TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = (SELECT auth.uid()) AND role = 'teacher' AND is_approved = TRUE
    )
  );

DROP POLICY IF EXISTS "absent_alerts_ack_update" ON public.absent_alerts;
CREATE POLICY "absent_alerts_ack_update" ON public.absent_alerts
  FOR UPDATE TO anon, authenticated
  USING (TRUE)
  WITH CHECK (TRUE);

-- 7. Extend profiles with BD School/Board & Waiver Columns
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS version_medium TEXT DEFAULT 'Bangla Version',
  ADD COLUMN IF NOT EXISTS class_roll INTEGER,
  ADD COLUMN IF NOT EXISTS board_roll TEXT,
  ADD COLUMN IF NOT EXISTS board_registration_no TEXT,
  ADD COLUMN IF NOT EXISTS board_exam_center TEXT,
  ADD COLUMN IF NOT EXISTS test_exam_eligible BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS waiver_type TEXT NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS waiver_percent NUMERIC(5,2) NOT NULL DEFAULT 0;

DO $$
BEGIN
  ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_waiver_type_check;
  ALTER TABLE public.profiles
    ADD CONSTRAINT profiles_waiver_type_check CHECK (
      waiver_type IN ('none', 'full_free', 'half_free', 'sibling', 'stipend', 'merit')
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- 8. Enable Supabase Realtime for new tables
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'academic_sections',
    'exam_terms',
    'promotion_history',
    'issued_certificates',
    'absent_alerts'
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
