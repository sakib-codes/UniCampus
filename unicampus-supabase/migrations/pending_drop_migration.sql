-- ============================================================================
-- UniCampus Pending DROP & Policy-Split Remediation Migration
-- Target Project: oafekkcbcauhsgtkudke
-- Parity Reference: unicampus-supabase/migrations/20261127_production_hardening_and_missing_sync.sql
--
-- Purpose:
--   Execute all remaining DROP-dependent statements that headless subagent
--   execution could not confirm:
--     1. Sections 3A-3C: class_routines day_of_week 0..6, drop legacy
--        student_grades_course_code_student_id_key, nullable payments.semester_name
--     2. Sections 4C-4I: replace legacy/overlapping RLS policies and split all
--        FOR ALL policies into single non-overlapping per-command policies
--        (eliminates all 22 multiple_permissive_policies performance warnings)
--     3. Section 6: unify storage.objects policies across all 5 buckets
--        (including dropping duplicate avatars_branding_admin_insert +
--        avatars_owner_write and any legacy policy names)
--
-- Execution:
--   Idempotent and atomic (BEGIN ... COMMIT). Safe to run via supabase_mcp
--   apply_migration or SQL Editor.
-- ============================================================================

BEGIN;

-- ============================================================================
-- 1. CONSTRAINTS & NULLABILITY FIXES (Sections 3A-3C)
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
-- 2. RLS HARDENING & POLICY SPLITS (Sections 4C-4I)
-- ============================================================================

-- 4C. profiles (single non-overlapping policy per action + initplan wrappers)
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

-- 4D. absent_alerts (canonical policy names + add DELETE policy + staff helper)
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

-- 4E. student_grades (canonical names + replace inline EXISTS teacher check)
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

-- 4F. notices (split FOR ALL notices_admin_write & notices_teacher_manage)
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

-- 4G. payments (split FOR ALL payments_admin_manage & drop payments_student_insert_own / payments_student_read_own)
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

-- 4H. id_card_requests (canonical insert policy name + add DELETE policy)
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

-- 4I. Split overlapping FOR ALL policies on existing tables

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

-- assignments (keeps existing assignments_authenticated_read SELECT policy)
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

-- class_routines (keeps existing class_routines_authenticated_read SELECT policy)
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

-- departments (keeps existing departments_anon_read & departments_authenticated_read SELECT policies)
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

-- gradebook_policies (keeps existing gradebook_policies_read SELECT policy)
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

-- semesters (keeps existing semesters_anon_read & semesters_authenticated_read SELECT policies)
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

-- subjects (keeps existing subjects_anon_read & subjects_authenticated_read SELECT policies)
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

-- ============================================================================
-- 3. STORAGE OBJECTS POLICY CLEANUP & UNIFICATION (Section 6)
-- ============================================================================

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

COMMIT;
