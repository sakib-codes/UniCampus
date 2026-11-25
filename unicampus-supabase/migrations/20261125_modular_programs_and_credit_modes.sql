-- ============================================================================
-- UniCampus Modular Programs & Credit ERP Migration (2026-11-25)
-- File: 20261125_modular_programs_and_credit_modes.sql
-- Scope:
--   1. public.academic_programs table + 5 built-in Bangladesh programs + RLS + Realtime
--   2. Extend public.departments with program_id, credit_mode, credit bounds & billing model
--   3. Extend public.subjects with credit_mode & is_optional_subject
--   4. Relax rigid '1st..12th Semester' CHECK constraints across term-scoped tables
--   5. Extend public.profiles with program_id, academic_group, section_name, shift_name, undergrad_dossier
--   6. Extend public.student_grades (BD Board GPA 5.00 + UGC CGPA 4.00 components)
--   7. Extend public.payments (monthly/per-credit billing metadata)
--   8. Extend public.system_settings (white-label institution branding & academic ID formats)
-- Idempotent & zero-data-loss migration following supabase-postgres-best-practices.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. ACADEMIC PROGRAMS TABLE, SEED DATA, RLS & REALTIME
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.academic_programs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  short_label TEXT NOT NULL,
  tier_category TEXT NOT NULL CHECK (
    tier_category IN ('primary', 'secondary', 'higher_secondary', 'undergraduate', 'postgraduate', 'custom')
  ),
  is_built_in BOOLEAN NOT NULL DEFAULT FALSE,
  is_enabled BOOLEAN NOT NULL DEFAULT FALSE,
  term_type TEXT NOT NULL DEFAULT 'semester' CHECK (
    term_type IN ('class', 'year', 'semester')
  ),
  term_labels JSONB NOT NULL DEFAULT '[]'::jsonb,
  default_credit_mode TEXT NOT NULL DEFAULT 'closed' CHECK (
    default_credit_mode IN ('closed', 'open', 'hybrid')
  ),
  min_credits NUMERIC(4,1) NOT NULL DEFAULT 0,
  max_credits NUMERIC(4,1) NOT NULL DEFAULT 0,
  honor_max_credits NUMERIC(4,1) NOT NULL DEFAULT 0,
  grading_scale TEXT NOT NULL DEFAULT 'cgpa_4' CHECK (
    grading_scale IN ('gpa_5', 'cgpa_4')
  ),
  board_exam_name TEXT,
  required_prior_exams JSONB NOT NULL DEFAULT '[]'::jsonb,
  billing_model TEXT NOT NULL DEFAULT 'fixed_term' CHECK (
    billing_model IN ('monthly', 'fixed_term', 'per_credit')
  ),
  default_tuition_amount NUMERIC(10,2) NOT NULL DEFAULT 0,
  per_credit_rate NUMERIC(10,2) NOT NULL DEFAULT 0,
  base_term_fee NUMERIC(10,2) NOT NULL DEFAULT 0,
  terminology JSONB NOT NULL DEFAULT '{}'::jsonb,
  sort_order INTEGER NOT NULL DEFAULT 10,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_academic_programs_enabled_sort
  ON public.academic_programs (is_enabled, sort_order);

-- Seed 5 built-in Bangladesh education tiers (existing university tiers enabled by default)
INSERT INTO public.academic_programs (
  slug,
  name,
  short_label,
  tier_category,
  is_built_in,
  is_enabled,
  term_type,
  term_labels,
  default_credit_mode,
  min_credits,
  max_credits,
  honor_max_credits,
  grading_scale,
  board_exam_name,
  required_prior_exams,
  billing_model,
  default_tuition_amount,
  per_credit_rate,
  base_term_fee,
  terminology,
  sort_order
)
VALUES
  (
    'primary',
    'Primary School',
    'Primary',
    'primary',
    TRUE,
    FALSE,
    'class',
    '["Play", "Nursery", "KG", "Class 1", "Class 2", "Class 3", "Class 4", "Class 5"]'::jsonb,
    'closed',
    0,
    0,
    0,
    'gpa_5',
    'Primary Assessment',
    '[]'::jsonb,
    'monthly',
    2500.00,
    0,
    1500.00,
    '{"term":"Class","terms":"Classes","unit":"Wing / Class","units":"Classes & Wings","faculty":"Teachers","studentId":"Roll No.","gradeLabel":"GPA","coursesNav":"My Subjects"}'::jsonb,
    1
  ),
  (
    'secondary_ssc',
    'Secondary / High School (SSC)',
    'Secondary (SSC)',
    'secondary',
    TRUE,
    FALSE,
    'class',
    '["Class 6", "Class 7", "Class 8", "Class 9", "Class 10"]'::jsonb,
    'closed',
    0,
    0,
    0,
    'gpa_5',
    'SSC',
    '[]'::jsonb,
    'monthly',
    3200.00,
    0,
    2000.00,
    '{"term":"Class","terms":"Classes","unit":"Group / Class","units":"Classes & Groups","faculty":"Teachers","studentId":"Roll No.","gradeLabel":"GPA","coursesNav":"My Subjects"}'::jsonb,
    2
  ),
  (
    'hsc',
    'Higher Secondary College (HSC)',
    'HSC',
    'higher_secondary',
    TRUE,
    FALSE,
    'year',
    '["HSC 1st Year", "HSC 2nd Year"]'::jsonb,
    'closed',
    0,
    0,
    0,
    'gpa_5',
    'HSC',
    '["SSC"]'::jsonb,
    'monthly',
    4500.00,
    0,
    3500.00,
    '{"term":"Year","terms":"Years","unit":"Group","units":"Groups","faculty":"Teachers","studentId":"Roll No.","gradeLabel":"GPA","coursesNav":"My Subjects"}'::jsonb,
    3
  ),
  (
    'undergraduate',
    'Undergraduate (B.Sc. / B.A. / BBA / Honours)',
    'Undergraduate',
    'undergraduate',
    TRUE,
    TRUE,
    'semester',
    '["1st Semester", "2nd Semester", "3rd Semester", "4th Semester", "5th Semester", "6th Semester", "7th Semester", "8th Semester", "9th Semester", "10th Semester", "11th Semester", "12th Semester"]'::jsonb,
    'hybrid',
    12.0,
    18.0,
    21.0,
    'cgpa_4',
    NULL,
    '["SSC", "HSC"]'::jsonb,
    'fixed_term',
    45000.00,
    4500.00,
    8000.00,
    '{"term":"Semester","terms":"Semesters","unit":"Department","units":"Departments","faculty":"Faculty","studentId":"Student ID","gradeLabel":"CGPA","coursesNav":"My Courses"}'::jsonb,
    4
  ),
  (
    'postgraduate',
    'Postgraduate (M.Sc. / M.A. / MBA / Masters)',
    'Postgraduate',
    'postgraduate',
    TRUE,
    TRUE,
    'semester',
    '["1st Semester", "2nd Semester", "3rd Semester", "4th Semester"]'::jsonb,
    'open',
    9.0,
    15.0,
    18.0,
    'cgpa_4',
    NULL,
    '["SSC", "HSC", "UNDERGRAD"]'::jsonb,
    'per_credit',
    52000.00,
    5500.00,
    10000.00,
    '{"term":"Semester","terms":"Semesters","unit":"Department","units":"Departments","faculty":"Faculty","studentId":"Student ID","gradeLabel":"CGPA","coursesNav":"My Courses"}'::jsonb,
    5
  )
ON CONFLICT (slug) DO NOTHING;

-- Row Level Security (scalar-subquery wrapped admin check; zero overlapping SELECT policies)
ALTER TABLE public.academic_programs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "academic_programs_read_all" ON public.academic_programs;
CREATE POLICY "academic_programs_read_all" ON public.academic_programs
  FOR SELECT TO anon, authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "academic_programs_admin_write" ON public.academic_programs;
DROP POLICY IF EXISTS "academic_programs_admin_insert" ON public.academic_programs;
CREATE POLICY "academic_programs_admin_insert" ON public.academic_programs
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "academic_programs_admin_update" ON public.academic_programs;
CREATE POLICY "academic_programs_admin_update" ON public.academic_programs
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "academic_programs_admin_delete" ON public.academic_programs;
CREATE POLICY "academic_programs_admin_delete" ON public.academic_programs
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

-- Add public.academic_programs to Supabase Realtime publication
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'academic_programs'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.academic_programs;
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 2. EXTEND public.departments (PROGRAM LINK, CREDIT MODE & BILLING OVERRIDES)
-- ----------------------------------------------------------------------------

ALTER TABLE public.departments
  ADD COLUMN IF NOT EXISTS program_id UUID REFERENCES public.academic_programs(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS credit_mode TEXT NOT NULL DEFAULT 'inherit',
  ADD COLUMN IF NOT EXISTS min_credits NUMERIC(4,1),
  ADD COLUMN IF NOT EXISTS max_credits NUMERIC(4,1),
  ADD COLUMN IF NOT EXISTS billing_model TEXT NOT NULL DEFAULT 'inherit',
  ADD COLUMN IF NOT EXISTS monthly_tuition_fee NUMERIC(10,2),
  ADD COLUMN IF NOT EXISTS per_credit_rate NUMERIC(10,2),
  ADD COLUMN IF NOT EXISTS base_term_fee NUMERIC(10,2);

ALTER TABLE public.departments
  DROP CONSTRAINT IF EXISTS departments_credit_mode_check,
  DROP CONSTRAINT IF EXISTS departments_billing_model_check;

ALTER TABLE public.departments
  ADD CONSTRAINT departments_credit_mode_check CHECK (
    credit_mode IN ('inherit', 'closed', 'open', 'hybrid')
  ),
  ADD CONSTRAINT departments_billing_model_check CHECK (
    billing_model IN ('inherit', 'monthly', 'fixed_term', 'per_credit')
  );

CREATE INDEX IF NOT EXISTS idx_departments_program_id
  ON public.departments (program_id);

-- Backfill existing university departments to the built-in undergraduate program
UPDATE public.departments
SET program_id = (
  SELECT id FROM public.academic_programs WHERE slug = 'undergraduate' LIMIT 1
)
WHERE program_id IS NULL;

-- ----------------------------------------------------------------------------
-- 3. EXTEND public.subjects (PER-COURSE CREDIT MODE & OPTIONAL/4TH SUBJECT)
-- ----------------------------------------------------------------------------

ALTER TABLE public.subjects
  ADD COLUMN IF NOT EXISTS credit_mode TEXT NOT NULL DEFAULT 'closed',
  ADD COLUMN IF NOT EXISTS is_optional_subject BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE public.subjects
  DROP CONSTRAINT IF EXISTS subjects_credit_mode_check;

ALTER TABLE public.subjects
  ADD CONSTRAINT subjects_credit_mode_check CHECK (
    credit_mode IN ('closed', 'open')
  );

CREATE INDEX IF NOT EXISTS idx_subjects_dept_sem_credit_mode
  ON public.subjects (department_id, semester_id, credit_mode);

-- ----------------------------------------------------------------------------
-- 4. RELAX RIGID '1st..12th Semester' CHECK CONSTRAINTS FOR ALL TIERS
-- ----------------------------------------------------------------------------

ALTER TABLE public.semesters
  DROP CONSTRAINT IF EXISTS semesters_name_check,
  DROP CONSTRAINT IF EXISTS semesters_order_index_check;

ALTER TABLE public.semesters
  ADD CONSTRAINT semesters_name_check CHECK (length(trim(name)) > 0),
  ADD CONSTRAINT semesters_order_index_check CHECK (order_index BETWEEN 1 AND 20);

ALTER TABLE public.class_routines
  DROP CONSTRAINT IF EXISTS class_routines_semester_name_check;

ALTER TABLE public.class_routines
  ADD CONSTRAINT class_routines_semester_name_check CHECK (
    semester_name IS NULL OR length(trim(semester_name)) > 0
  );

ALTER TABLE public.payments
  DROP CONSTRAINT IF EXISTS payments_semester_name_check;

ALTER TABLE public.payments
  ADD CONSTRAINT payments_semester_name_check CHECK (
    semester_name IS NULL OR length(trim(semester_name)) > 0
  );

DO $$
BEGIN
  IF to_regclass('public.advising_submissions') IS NOT NULL THEN
    ALTER TABLE public.advising_submissions
      DROP CONSTRAINT IF EXISTS advising_submissions_semester_name_check;
    ALTER TABLE public.advising_submissions
      ADD CONSTRAINT advising_submissions_semester_name_check CHECK (
        length(trim(semester_name)) > 0
      );
  END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 5. EXTEND public.profiles (PROGRAM, ACADEMIC GROUP, SECTION, SHIFT, DOSSIER)
-- ----------------------------------------------------------------------------

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS program_id UUID REFERENCES public.academic_programs(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS academic_group TEXT,
  ADD COLUMN IF NOT EXISTS section_name TEXT DEFAULT 'Section A',
  ADD COLUMN IF NOT EXISTS shift_name TEXT DEFAULT 'Morning',
  ADD COLUMN IF NOT EXISTS undergrad_dossier JSONB;

CREATE INDEX IF NOT EXISTS idx_profiles_program_id
  ON public.profiles (program_id);

-- Backfill profiles.program_id from their linked department
UPDATE public.profiles p
SET program_id = d.program_id
FROM public.departments d
WHERE p.department_id = d.id
  AND p.program_id IS NULL
  AND d.program_id IS NOT NULL;

-- ----------------------------------------------------------------------------
-- 6. ENSURE & EXTEND public.student_grades (BD BOARD GPA 5.00 + UGC CGPA 4.00)
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.student_grades (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id TEXT NOT NULL,
  student_profile_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  student_name TEXT NOT NULL,
  department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  semester_name TEXT NOT NULL DEFAULT '1st Semester',
  course_code TEXT NOT NULL,
  course_title TEXT NOT NULL,
  credits NUMERIC(4,2) NOT NULL DEFAULT 3.0,
  section TEXT NOT NULL DEFAULT 'Section A',
  instructor_name TEXT NOT NULL DEFAULT 'Department Faculty',
  attendance NUMERIC(5,2) NOT NULL DEFAULT 0,
  quiz NUMERIC(5,2) NOT NULL DEFAULT 0,
  midterm NUMERIC(5,2) NOT NULL DEFAULT 0,
  lab NUMERIC(5,2) NOT NULL DEFAULT 0,
  final_exam NUMERIC(5,2) NOT NULL DEFAULT 0,
  total NUMERIC(5,2) NOT NULL DEFAULT 0,
  gpa NUMERIC(4,2) NOT NULL DEFAULT 0,
  letter_grade TEXT NOT NULL DEFAULT 'F',
  is_submitted BOOLEAN NOT NULL DEFAULT FALSE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (course_code, student_id)
);

CREATE INDEX IF NOT EXISTS idx_student_grades_student
  ON public.student_grades (student_id, semester_name);

CREATE INDEX IF NOT EXISTS idx_student_grades_course
  ON public.student_grades (course_code);

ALTER TABLE public.student_grades ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "student_grades_read_authenticated" ON public.student_grades;
CREATE POLICY "student_grades_read_authenticated" ON public.student_grades
  FOR SELECT TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "student_grades_staff_manage" ON public.student_grades;
DROP POLICY IF EXISTS "student_grades_staff_insert" ON public.student_grades;
CREATE POLICY "student_grades_staff_insert" ON public.student_grades
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()) OR EXISTS (SELECT 1 FROM public.profiles WHERE id = (SELECT auth.uid()) AND role = 'teacher' AND is_approved = TRUE));

DROP POLICY IF EXISTS "student_grades_staff_update" ON public.student_grades;
CREATE POLICY "student_grades_staff_update" ON public.student_grades
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()) OR EXISTS (SELECT 1 FROM public.profiles WHERE id = (SELECT auth.uid()) AND role = 'teacher' AND is_approved = TRUE))
  WITH CHECK ((SELECT public.is_verified_admin()) OR EXISTS (SELECT 1 FROM public.profiles WHERE id = (SELECT auth.uid()) AND role = 'teacher' AND is_approved = TRUE));

DROP POLICY IF EXISTS "student_grades_staff_delete" ON public.student_grades;
CREATE POLICY "student_grades_staff_delete" ON public.student_grades
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()) OR EXISTS (SELECT 1 FROM public.profiles WHERE id = (SELECT auth.uid()) AND role = 'teacher' AND is_approved = TRUE));

ALTER TABLE public.student_grades
  ADD COLUMN IF NOT EXISTS grading_scale TEXT NOT NULL DEFAULT 'cgpa_4',
  ADD COLUMN IF NOT EXISTS cq_marks NUMERIC(5,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS mcq_marks NUMERIC(5,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS practical_marks NUMERIC(5,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS class_test_marks NUMERIC(5,2) NOT NULL DEFAULT 0;

ALTER TABLE public.student_grades
  DROP CONSTRAINT IF EXISTS student_grades_grading_scale_check;

ALTER TABLE public.student_grades
  ADD CONSTRAINT student_grades_grading_scale_check CHECK (
    grading_scale IN ('gpa_5', 'cgpa_4')
  );

-- ----------------------------------------------------------------------------
-- 7. EXTEND public.payments (MONTHLY & PER-CREDIT BILLING METADATA)
-- ----------------------------------------------------------------------------

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS billing_period TEXT,
  ADD COLUMN IF NOT EXISTS enrolled_credits NUMERIC(4,1),
  ADD COLUMN IF NOT EXISTS per_credit_rate NUMERIC(10,2);

-- ----------------------------------------------------------------------------
-- 8. ENSURE & EXTEND public.system_settings (WHITE-LABEL BRANDING & ID FORMATS)
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.system_settings (
  id TEXT PRIMARY KEY DEFAULT 'global',
  high_density_table BOOLEAN NOT NULL DEFAULT TRUE,
  push_notifications BOOLEAN NOT NULL DEFAULT TRUE,
  session_timeout_minutes INTEGER NOT NULL DEFAULT 45 CHECK (session_timeout_minutes BETWEEN 5 AND 1440),
  maintenance_mode BOOLEAN NOT NULL DEFAULT FALSE,
  maintenance_reason TEXT NOT NULL DEFAULT 'Scheduled term-end grade synchronization & maintenance',
  weekly_holidays JSONB NOT NULL DEFAULT '["Fri", "Sat"]'::jsonb,
  updated_by TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.system_settings (id)
VALUES ('global')
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.system_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "system_settings_read_all" ON public.system_settings;
CREATE POLICY "system_settings_read_all" ON public.system_settings
  FOR SELECT TO anon, authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "system_settings_admin_write" ON public.system_settings;
DROP POLICY IF EXISTS "system_settings_admin_insert" ON public.system_settings;
CREATE POLICY "system_settings_admin_insert" ON public.system_settings
  FOR INSERT TO authenticated
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "system_settings_admin_update" ON public.system_settings;
CREATE POLICY "system_settings_admin_update" ON public.system_settings
  FOR UPDATE TO authenticated
  USING ((SELECT public.is_verified_admin()))
  WITH CHECK ((SELECT public.is_verified_admin()));

DROP POLICY IF EXISTS "system_settings_admin_delete" ON public.system_settings;
CREATE POLICY "system_settings_admin_delete" ON public.system_settings
  FOR DELETE TO authenticated
  USING ((SELECT public.is_verified_admin()));

ALTER TABLE public.system_settings
  ADD COLUMN IF NOT EXISTS institution_name TEXT NOT NULL DEFAULT 'UniCampus',
  ADD COLUMN IF NOT EXISTS institution_short_name TEXT NOT NULL DEFAULT 'UC',
  ADD COLUMN IF NOT EXISTS institution_tagline TEXT NOT NULL DEFAULT 'Modular Academic ERP',
  ADD COLUMN IF NOT EXISTS institution_logo_url TEXT,
  ADD COLUMN IF NOT EXISTS institution_preset TEXT NOT NULL DEFAULT 'university',
  ADD COLUMN IF NOT EXISTS academic_id_formats JSONB NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS active_student_id_format_id TEXT,
  ADD COLUMN IF NOT EXISTS active_teacher_id_format_id TEXT;

DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY['student_grades', 'system_settings']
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
