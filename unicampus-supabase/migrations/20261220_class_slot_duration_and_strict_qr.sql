-- Migration: Configurable Class Slot Duration & Strict Class-Time QR Attendance Check-In
-- Project: UniCampus (oafekkcbcauhsgtkudke)
-- Idempotent: Safe to re-run in Supabase SQL Editor.

-- 1) Configurable single class slot duration (default 45 min; Lab = 2x = 90 min).
ALTER TABLE public.system_settings
  ADD COLUMN IF NOT EXISTS class_slot_duration_minutes INT NOT NULL DEFAULT 45;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'system_settings_class_slot_duration_check'
      AND conrelid = 'public.system_settings'::regclass
  ) THEN
    ALTER TABLE public.system_settings
      ADD CONSTRAINT system_settings_class_slot_duration_check
      CHECK (class_slot_duration_minutes BETWEEN 20 AND 180);
  END IF;
END $$;

-- 2) Harden submit_attendance_checkin:
--    - Reject stale/expired sessions (expires_at BIGINT epoch ms + 30s grace for rotation drift)
--    - Enforce subject/section enrollment (approved/submitted advising OR closed-credit dept/semester/section match)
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
  v_subject RECORD;
  v_clean_pin TEXT;
  v_clean_token TEXT;
  v_method TEXT;
  v_check_in_time TEXT;
  v_roster JSONB;
  v_updated_roster JSONB;
  v_found_in_roster BOOLEAN := FALSE;
  v_initials TEXT;
  v_now_ms BIGINT;
  v_course_code_norm TEXT;
  v_session_sec_norm TEXT;
  v_profile_sec_norm TEXT;
  v_enrolled_by_advising BOOLEAN := FALSE;
  v_enrolled_by_curriculum BOOLEAN := FALSE;
BEGIN
  v_uid := (SELECT auth.uid());
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  SELECT id, full_name, student_id, department_id, semester_id, section_name, role, is_approved, account_status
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

  -- Reject stale abandoned sessions whose token window expired (> 30s drift grace)
  v_now_ms := (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT;
  IF COALESCE(v_session.expires_at, 0) > 0 AND (v_session.expires_at + 30000) < v_now_ms THEN
    RETURN jsonb_build_object(
      'success', FALSE,
      'error', 'This attendance QR session has ended or expired.'
    );
  END IF;

  -- Strict subject & section enrollment guard for students
  IF LOWER(COALESCE(v_profile.role, 'student')) = 'student' THEN
    v_course_code_norm := UPPER(TRIM(COALESCE(v_session.course_code, '')));
    v_session_sec_norm := LOWER(REGEXP_REPLACE(COALESCE(v_session.section, ''), '^section\s+', '', 'i'));
    v_session_sec_norm := TRIM(REGEXP_REPLACE(v_session_sec_norm, '[^a-z0-9]+', '', 'g'));
    v_profile_sec_norm := LOWER(REGEXP_REPLACE(COALESCE(v_profile.section_name, ''), '^section\s+', '', 'i'));
    v_profile_sec_norm := TRIM(REGEXP_REPLACE(v_profile_sec_norm, '[^a-z0-9]+', '', 'g'));

    -- (a) Advising submission containing the course code
    SELECT EXISTS (
      SELECT 1
      FROM public.advising_submissions adv
      CROSS JOIN LATERAL jsonb_array_elements(
        CASE WHEN jsonb_typeof(adv.selected_courses) = 'array' THEN adv.selected_courses ELSE '[]'::jsonb END
      ) AS course_elem
      WHERE adv.student_profile_id = v_profile.id
        AND adv.status IN ('submitted', 'approved')
        AND (
          UPPER(TRIM(COALESCE(course_elem->>'code', ''))) = v_course_code_norm
          OR UPPER(TRIM(COALESCE(course_elem->>'course_code', ''))) = v_course_code_norm
          OR (jsonb_typeof(course_elem) = 'string' AND UPPER(TRIM(course_elem #>> '{}')) = v_course_code_norm)
        )
    ) INTO v_enrolled_by_advising;

    -- (b) Closed-credit curriculum match (department + semester + section when present)
    IF NOT v_enrolled_by_advising AND v_course_code_norm <> '' THEN
      SELECT id, department_id, semester_id
      INTO v_subject
      FROM public.subjects
      WHERE UPPER(TRIM(code)) = v_course_code_norm
        AND (v_session.department_id IS NULL OR department_id = v_session.department_id)
      LIMIT 1;

      IF FOUND
         AND v_profile.department_id IS NOT NULL
         AND v_profile.department_id = v_subject.department_id
         AND (v_subject.semester_id IS NULL OR v_profile.semester_id IS NULL OR v_profile.semester_id = v_subject.semester_id)
         AND (
           v_session_sec_norm = ''
           OR v_session_sec_norm IN ('all', 'gen', 'general', 'combined')
           OR v_profile_sec_norm = ''
           OR v_profile_sec_norm = v_session_sec_norm
         )
      THEN
        v_enrolled_by_curriculum := TRUE;
      END IF;
    END IF;

    IF NOT v_enrolled_by_advising AND NOT v_enrolled_by_curriculum THEN
      RETURN jsonb_build_object(
        'success', FALSE,
        'error', 'You are not enrolled in this subject or section.'
      );
    END IF;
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
    student_id = EXCLUDED.student_id,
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
            'studentId', COALESCE(v_profile.student_id, elem->>'studentId'),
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

GRANT EXECUTE ON FUNCTION public.submit_attendance_checkin(TEXT, TEXT, TEXT) TO authenticated;
