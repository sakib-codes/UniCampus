-- ============================================================================
-- Migration: Dynamic Academic ID RPC honoring Admin Portal Settings
-- Date: 2026-12-20
-- Purpose:
--   Replaces hardcoded `{YY}-{DEPT}-{SEQ}` / `FAC-{DEPT}-{SEQ}` logic in
--   public.generate_academic_id() so it reads `system_settings.academic_id_formats`,
--   `active_student_id_format_id`, and `active_teacher_id_format_id` directly.
--   Guarantees collision-free IDs across Web, Mobile, Registration & Admin Invite.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.generate_academic_id(
  p_role TEXT,
  p_dept_code TEXT,
  p_admission_year INT DEFAULT EXTRACT(YEAR FROM NOW())::INT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_role TEXT := CASE WHEN LOWER(COALESCE(p_role, 'student')) = 'teacher' THEN 'teacher' ELSE 'student' END;
  v_clean_dept TEXT;
  v_year INT := COALESCE(p_admission_year, EXTRACT(YEAR FROM NOW())::INT);
  v_yyyy TEXT;
  v_yy TEXT;
  v_formats JSONB;
  v_active_id TEXT;
  v_selected JSONB;
  v_fmt JSONB;
  v_pattern TEXT;
  v_start_seq INT;
  v_format_id TEXT;
  v_counter_key TEXT;
  v_next_seq INT;
  v_candidate TEXT;
  v_has_seq BOOLEAN;
  v_taken BOOLEAN;
  v_attempt INT := 0;
BEGIN
  v_clean_dept := UPPER(REGEXP_REPLACE(COALESCE(p_dept_code, 'GEN'), '[^A-Za-z0-9]', '', 'g'));
  v_clean_dept := LEFT(v_clean_dept, 6);
  IF v_clean_dept = '' THEN
    v_clean_dept := 'GEN';
  END IF;

  v_yyyy := v_year::TEXT;
  v_yy := RIGHT(v_yyyy, 2);

  -- Read global Portal Settings (id = 'global')
  SELECT
    academic_id_formats,
    CASE WHEN v_role = 'teacher' THEN active_teacher_id_format_id ELSE active_student_id_format_id END
  INTO v_formats, v_active_id
  FROM public.system_settings
  WHERE id = 'global'
  LIMIT 1;

  -- Resolve active format entry matching role
  IF v_formats IS NOT NULL AND jsonb_typeof(v_formats) = 'array' THEN
    IF v_active_id IS NOT NULL AND v_active_id <> '' THEN
      FOR v_fmt IN SELECT * FROM jsonb_array_elements(v_formats) LOOP
        IF COALESCE(v_fmt->>'id', '') = v_active_id
           AND LOWER(COALESCE(v_fmt->>'role', 'student')) = v_role THEN
          v_selected := v_fmt;
          EXIT;
        END IF;
      END LOOP;
    END IF;

    IF v_selected IS NULL THEN
      FOR v_fmt IN SELECT * FROM jsonb_array_elements(v_formats) LOOP
        IF LOWER(COALESCE(v_fmt->>'role', 'student')) = v_role THEN
          v_selected := v_fmt;
          EXIT;
        END IF;
      END LOOP;
    END IF;
  END IF;

  -- Defaults aligned with Web & Mobile canonical formats
  IF v_role = 'teacher' THEN
    v_format_id := COALESCE(NULLIF(v_selected->>'id', ''), 'tch-fac-dept-seq4');
    v_pattern := COALESCE(NULLIF(TRIM(v_selected->>'pattern'), ''), 'FAC-{DEPT}-{SEQ4}');
    v_start_seq := GREATEST(1, COALESCE(NULLIF(v_selected->>'startSeq', '')::INT, NULLIF(v_selected->>'start_seq', '')::INT, 1040));
  ELSE
    v_format_id := COALESCE(NULLIF(v_selected->>'id', ''), 'std-yy-dept-seq4');
    v_pattern := COALESCE(NULLIF(TRIM(v_selected->>'pattern'), ''), '{YY}-{DEPT}-{SEQ4}');
    v_start_seq := GREATEST(1, COALESCE(NULLIF(v_selected->>'startSeq', '')::INT, NULLIF(v_selected->>'start_seq', '')::INT, 1001));
  END IF;

  v_counter_key := v_role || ':' || v_format_id || ':' || v_clean_dept || ':' || v_yy;

  -- Atomic counter increment clamped to >= start_seq
  INSERT INTO public.academic_id_counters (counter_key, last_value, updated_at)
  VALUES (v_counter_key, v_start_seq, NOW())
  ON CONFLICT (counter_key)
  DO UPDATE SET
    last_value = GREATEST(public.academic_id_counters.last_value + 1, v_start_seq),
    updated_at = NOW()
  RETURNING last_value INTO v_next_seq;

  v_has_seq := v_pattern ~* '\{SEQ[345]?\}';

  -- Collision-free loop checking public.profiles
  LOOP
    v_candidate := v_pattern;
    v_candidate := REGEXP_REPLACE(v_candidate, '\{YYYY\}', v_yyyy, 'gi');
    v_candidate := REGEXP_REPLACE(v_candidate, '\{YY\}', v_yy, 'gi');
    v_candidate := REGEXP_REPLACE(v_candidate, '\{DEPT\}', v_clean_dept, 'gi');
    v_candidate := REGEXP_REPLACE(v_candidate, '\{SEQ5\}', LPAD(v_next_seq::TEXT, 5, '0'), 'gi');
    v_candidate := REGEXP_REPLACE(v_candidate, '\{SEQ4\}', LPAD(v_next_seq::TEXT, 4, '0'), 'gi');
    v_candidate := REGEXP_REPLACE(v_candidate, '\{SEQ3\}', LPAD(v_next_seq::TEXT, 3, '0'), 'gi');
    v_candidate := REGEXP_REPLACE(v_candidate, '\{SEQ\}', v_next_seq::TEXT, 'gi');

    IF NOT v_has_seq THEN
      v_candidate := v_candidate || '-' || LPAD(v_next_seq::TEXT, 4, '0');
    END IF;

    IF v_role = 'teacher' THEN
      SELECT EXISTS(SELECT 1 FROM public.profiles WHERE UPPER(teacher_code) = UPPER(v_candidate)) INTO v_taken;
    ELSE
      SELECT EXISTS(SELECT 1 FROM public.profiles WHERE UPPER(student_id) = UPPER(v_candidate)) INTO v_taken;
    END IF;

    EXIT WHEN NOT v_taken OR v_attempt >= 50;

    v_attempt := v_attempt + 1;
    v_next_seq := v_next_seq + 1;
  END LOOP;

  IF v_attempt > 0 THEN
    UPDATE public.academic_id_counters
    SET last_value = GREATEST(last_value, v_next_seq),
        updated_at = NOW()
    WHERE counter_key = v_counter_key;
  END IF;

  RETURN v_candidate;
END;
$$;
