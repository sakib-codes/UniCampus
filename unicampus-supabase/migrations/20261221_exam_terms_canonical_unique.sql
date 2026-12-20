-- ============================================================================
-- UniCampus — Canonical Exam Term Naming & Duplicate Prevention
-- Migration: 20261221_exam_terms_canonical_unique.sql
--
-- Purpose:
--   1. Deduplicate existing public.exam_terms rows sharing the same
--      (COALESCE(program_slug, ''), academic_year, exam_type).
--      Preserves the surviving term (preferring published terms, then terms
--      with the most student_grades rows, then earliest created_at) and
--      re-points student_grades.exam_term_id so zero marks are lost.
--   2. Normalize every exam_terms.name to the canonical format:
--        '<Canonical Label> <Academic Year>'
--      Matching Web (bdEducationService.ts) & Mobile (supabase_service.dart):
--        half_yearly    -> 'Half-Yearly Exam'
--        annual         -> 'Annual Exam'
--        pre_test       -> 'Pre-Test Exam'
--        test           -> 'Test Exam'
--        midterm        -> 'Midterm Exam'
--        semester_final -> 'Semester Final'
--   3. Sync student_grades.exam_term_name for linked rows.
--   4. Add idempotent UNIQUE indexes to prevent duplicate exam terms.
-- ============================================================================

DO $$
DECLARE
  v_dup RECORD;
BEGIN
  -- 1. Re-point student_grades from duplicate exam_terms to the surviving row
  FOR v_dup IN
    WITH ranked AS (
      SELECT
        et.id,
        FIRST_VALUE(et.id) OVER (
          PARTITION BY COALESCE(et.program_slug, ''), et.academic_year, et.exam_type
          ORDER BY
            et.is_published DESC,
            COALESCE(gc.grade_count, 0) DESC,
            et.created_at ASC,
            et.id ASC
        ) AS keep_id
      FROM public.exam_terms et
      LEFT JOIN (
        SELECT exam_term_id, COUNT(*)::int AS grade_count
        FROM public.student_grades
        WHERE exam_term_id IS NOT NULL
        GROUP BY exam_term_id
      ) gc ON gc.exam_term_id = et.id
    )
    SELECT id AS dup_id, keep_id
    FROM ranked
    WHERE id <> keep_id
  LOOP
    UPDATE public.student_grades
    SET exam_term_id = v_dup.keep_id
    WHERE exam_term_id = v_dup.dup_id;

    DELETE FROM public.exam_terms
    WHERE id = v_dup.dup_id;
  END LOOP;

  -- 2. Normalize surviving exam_terms.name to '<Canonical Label> <Academic Year>'
  UPDATE public.exam_terms
  SET name = (
    CASE exam_type
      WHEN 'half_yearly' THEN 'Half-Yearly Exam'
      WHEN 'annual' THEN 'Annual Exam'
      WHEN 'pre_test' THEN 'Pre-Test Exam'
      WHEN 'test' THEN 'Test Exam'
      WHEN 'midterm' THEN 'Midterm Exam'
      WHEN 'semester_final' THEN 'Semester Final'
      ELSE BTRIM(name)
    END
  ) || ' ' || BTRIM(academic_year),
  updated_at = NOW()
  WHERE exam_type IN (
    'half_yearly',
    'annual',
    'pre_test',
    'test',
    'midterm',
    'semester_final'
  )
  AND name IS DISTINCT FROM (
    CASE exam_type
      WHEN 'half_yearly' THEN 'Half-Yearly Exam'
      WHEN 'annual' THEN 'Annual Exam'
      WHEN 'pre_test' THEN 'Pre-Test Exam'
      WHEN 'test' THEN 'Test Exam'
      WHEN 'midterm' THEN 'Midterm Exam'
      WHEN 'semester_final' THEN 'Semester Final'
      ELSE BTRIM(name)
    END
  ) || ' ' || BTRIM(academic_year);

  -- 3. Sync student_grades.exam_term_name with linked canonical exam_terms.name
  UPDATE public.student_grades sg
  SET exam_term_name = et.name
  FROM public.exam_terms et
  WHERE sg.exam_term_id = et.id
    AND sg.exam_term_name IS DISTINCT FROM et.name;
END $$;

-- 4. Prevent future duplicates at the database level
CREATE UNIQUE INDEX IF NOT EXISTS uq_exam_terms_program_year_type
  ON public.exam_terms (COALESCE(program_slug, ''), academic_year, exam_type);

CREATE UNIQUE INDEX IF NOT EXISTS uq_exam_terms_program_year_name
  ON public.exam_terms (COALESCE(program_slug, ''), academic_year, LOWER(BTRIM(name)));
