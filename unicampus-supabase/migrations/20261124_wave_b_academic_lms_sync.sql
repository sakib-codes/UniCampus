-- ============================================================================
-- UniCampus Wave B: Full Academic LMS Sync Migration (2026-11-24)
-- 1. public.course_materials + 'course-materials' Storage bucket
-- 2. public.attendance_sessions (Cross-device QR & 6-digit PIN live check-in)
-- 3. public.student_grades (Teacher Gradebook -> Student Academic Progress)
-- 4. Supabase Realtime publication for all 3 tables
-- ============================================================================

-- 1. Course Materials Table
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

CREATE INDEX IF NOT EXISTS idx_course_materials_course
  ON public.course_materials (course_code, created_at DESC);

ALTER TABLE public.course_materials ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "course_materials_read_all" ON public.course_materials;
CREATE POLICY "course_materials_read_all" ON public.course_materials
  FOR SELECT TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "course_materials_staff_manage" ON public.course_materials;
CREATE POLICY "course_materials_staff_manage" ON public.course_materials
  FOR ALL TO authenticated
  USING (public.is_verified_teacher() OR public.is_verified_admin())
  WITH CHECK (public.is_verified_teacher() OR public.is_verified_admin());

DROP POLICY IF EXISTS "course_materials_download_counter" ON public.course_materials;
CREATE POLICY "course_materials_download_counter" ON public.course_materials
  FOR UPDATE TO authenticated
  USING (TRUE)
  WITH CHECK (TRUE);

-- 2. Live Classroom Attendance Sessions Table (QR + PIN Check-In)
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

ALTER TABLE public.attendance_sessions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "attendance_sessions_read_all" ON public.attendance_sessions;
CREATE POLICY "attendance_sessions_read_all" ON public.attendance_sessions
  FOR SELECT TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS "attendance_sessions_checkin_update" ON public.attendance_sessions;
CREATE POLICY "attendance_sessions_checkin_update" ON public.attendance_sessions
  FOR UPDATE TO authenticated
  USING (TRUE)
  WITH CHECK (TRUE);

DROP POLICY IF EXISTS "attendance_sessions_staff_manage" ON public.attendance_sessions;
CREATE POLICY "attendance_sessions_staff_manage" ON public.attendance_sessions
  FOR ALL TO authenticated
  USING (public.is_verified_teacher() OR public.is_verified_admin())
  WITH CHECK (public.is_verified_teacher() OR public.is_verified_admin());

-- 3. Student Grades Table (Teacher Gradebook -> Student Progress & Transcript)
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
CREATE POLICY "student_grades_staff_manage" ON public.student_grades
  FOR ALL TO authenticated
  USING (public.is_verified_teacher() OR public.is_verified_admin())
  WITH CHECK (public.is_verified_teacher() OR public.is_verified_admin());

-- 4. Public 'course-materials' Storage Bucket
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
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
    'text/plain'
  ]
)
ON CONFLICT (id) DO UPDATE
SET public = TRUE,
    file_size_limit = EXCLUDED.file_size_limit;

DROP POLICY IF EXISTS "course_materials_bucket_public_read" ON storage.objects;
CREATE POLICY "course_materials_bucket_public_read" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'course-materials');

DROP POLICY IF EXISTS "course_materials_bucket_staff_write" ON storage.objects;
CREATE POLICY "course_materials_bucket_staff_write" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'course-materials'
    AND (public.is_verified_teacher() OR public.is_verified_admin())
  );

DROP POLICY IF EXISTS "course_materials_bucket_staff_delete" ON storage.objects;
CREATE POLICY "course_materials_bucket_staff_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'course-materials'
    AND (public.is_verified_teacher() OR public.is_verified_admin())
  );

-- 5. Enable Realtime safely
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY['course_materials', 'attendance_sessions', 'student_grades']
  LOOP
    BEGIN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', tbl);
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    WHEN undefined_table THEN
      NULL;
    END;
  END LOOP;
END $$;
