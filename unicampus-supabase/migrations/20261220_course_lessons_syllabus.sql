-- UniCampus: Day-wise / Routine-wise Course Syllabus & Lesson Plans
-- Allows assigned teachers to author chronological modules/lessons per (course, section)
-- and students to read their enrolled subjects' syllabus & lesson timeline.

CREATE TABLE IF NOT EXISTS public.course_lessons (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  department_id UUID REFERENCES public.departments(id) ON DELETE CASCADE,
  semester_name TEXT,
  course_code TEXT NOT NULL,
  course_title TEXT NOT NULL,
  section TEXT NOT NULL DEFAULT 'Section A',
  teacher_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  teacher_name TEXT NOT NULL DEFAULT 'Department Faculty',
  routine_id UUID REFERENCES public.class_routines(id) ON DELETE SET NULL,
  lesson_number INT NOT NULL DEFAULT 1 CHECK (lesson_number >= 1),
  day_of_week INT CHECK (day_of_week IS NULL OR day_of_week BETWEEN 0 AND 6),
  scheduled_date DATE,
  module_title TEXT NOT NULL,
  topics TEXT NOT NULL DEFAULT '',
  homework_or_notes TEXT,
  status TEXT NOT NULL DEFAULT 'planned' CHECK (status IN ('planned', 'in_progress', 'completed')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_course_lessons_dept_course_section
  ON public.course_lessons (department_id, course_code, section, lesson_number);

CREATE INDEX IF NOT EXISTS idx_course_lessons_teacher_id
  ON public.course_lessons (teacher_id);

CREATE INDEX IF NOT EXISTS idx_course_lessons_routine_id
  ON public.course_lessons (routine_id);

CREATE INDEX IF NOT EXISTS idx_course_lessons_scheduled_date
  ON public.course_lessons (scheduled_date);

ALTER TABLE public.course_lessons ENABLE ROW LEVEL SECURITY;

-- Split per-command RLS policies (zero FOR ALL)
DROP POLICY IF EXISTS course_lessons_select_authenticated ON public.course_lessons;
CREATE POLICY course_lessons_select_authenticated
  ON public.course_lessons
  FOR SELECT
  TO authenticated
  USING (TRUE);

DROP POLICY IF EXISTS course_lessons_insert_teacher_or_admin ON public.course_lessons;
CREATE POLICY course_lessons_insert_teacher_or_admin
  ON public.course_lessons
  FOR INSERT
  TO authenticated
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND teacher_id = (SELECT auth.uid())
    )
  );

DROP POLICY IF EXISTS course_lessons_update_owner_or_admin ON public.course_lessons;
CREATE POLICY course_lessons_update_owner_or_admin
  ON public.course_lessons
  FOR UPDATE
  TO authenticated
  USING (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND teacher_id = (SELECT auth.uid())
    )
  )
  WITH CHECK (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND teacher_id = (SELECT auth.uid())
    )
  );

DROP POLICY IF EXISTS course_lessons_delete_owner_or_admin ON public.course_lessons;
CREATE POLICY course_lessons_delete_owner_or_admin
  ON public.course_lessons
  FOR DELETE
  TO authenticated
  USING (
    (SELECT public.is_verified_admin())
    OR (
      (SELECT public.is_verified_teacher())
      AND teacher_id = (SELECT auth.uid())
    )
  );

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.course_lessons;
EXCEPTION
  WHEN duplicate_object THEN NULL;
  WHEN undefined_object THEN NULL;
END $$;
