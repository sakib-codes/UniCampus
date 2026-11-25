-- ============================================================================
-- UniCampus Admin Panel Full Live Sync Migration (2026-11-24)
-- 1. Department governance columns (office, status, dept_admin_email, head_teacher_name)
-- 2. Expand class_routines.day_of_week CHECK to 0..6 (Sun..Sat)
-- 3. Global system_settings table for cross-device Maintenance Mode & Holidays
-- 4. Public 'notices' Storage bucket + RLS policies for circular attachments
-- ============================================================================

-- 1. Department Governance Metadata Columns
ALTER TABLE public.departments
  ADD COLUMN IF NOT EXISTS head_teacher_name TEXT,
  ADD COLUMN IF NOT EXISTS dept_admin_email TEXT,
  ADD COLUMN IF NOT EXISTS office TEXT DEFAULT 'Academic Wing',
  ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'Accredited • Active',
  ADD COLUMN IF NOT EXISTS total_semesters INTEGER NOT NULL DEFAULT 8;

-- 2. Allow all 7 weekdays (0 = Sunday .. 6 = Saturday) in class_routines
ALTER TABLE public.class_routines
  DROP CONSTRAINT IF EXISTS class_routines_day_of_week_check;

ALTER TABLE public.class_routines
  ADD CONSTRAINT class_routines_day_of_week_check CHECK (day_of_week BETWEEN 0 AND 6);

-- 3. Global Institutional Settings Table (cross-device Maintenance Mode & Working Days)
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
CREATE POLICY "system_settings_admin_write" ON public.system_settings
  FOR ALL TO authenticated
  USING (public.is_verified_admin())
  WITH CHECK (public.is_verified_admin());

-- Ensure Admins can insert or update any profile row (invite, role, department, semester, holds)
DROP POLICY IF EXISTS "profiles_admin_insert_all" ON public.profiles;
CREATE POLICY "profiles_admin_insert_all" ON public.profiles
  FOR INSERT TO authenticated
  WITH CHECK (public.is_verified_admin());

DROP POLICY IF EXISTS "profiles_admin_update_all" ON public.profiles;
CREATE POLICY "profiles_admin_update_all" ON public.profiles
  FOR UPDATE TO authenticated
  USING (public.is_verified_admin())
  WITH CHECK (public.is_verified_admin());

-- Ensure Admins can insert/update teacher_wages and payments
DROP POLICY IF EXISTS "teacher_wages_admin_manage" ON public.teacher_wages;
CREATE POLICY "teacher_wages_admin_manage" ON public.teacher_wages
  FOR ALL TO authenticated
  USING (public.is_verified_admin())
  WITH CHECK (public.is_verified_admin());

DROP POLICY IF EXISTS "payments_admin_manage" ON public.payments;
CREATE POLICY "payments_admin_manage" ON public.payments
  FOR ALL TO authenticated
  USING (public.is_verified_admin())
  WITH CHECK (public.is_verified_admin());

-- 4. Public 'notices' Storage Bucket for Circular PDF/Image Attachments
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'notices',
  'notices',
  TRUE,
  10485760,
  ARRAY['application/pdf', 'image/png', 'image/jpeg', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = TRUE,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "notices_bucket_public_read" ON storage.objects;
CREATE POLICY "notices_bucket_public_read" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id = 'notices');

DROP POLICY IF EXISTS "notices_bucket_staff_write" ON storage.objects;
CREATE POLICY "notices_bucket_staff_write" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'notices'
    AND (public.is_verified_admin() OR public.is_verified_teacher())
  );

DROP POLICY IF EXISTS "notices_bucket_staff_delete" ON storage.objects;
CREATE POLICY "notices_bucket_staff_delete" ON storage.objects
  FOR DELETE TO authenticated
  USING (
    bucket_id = 'notices'
    AND (public.is_verified_admin() OR public.is_verified_teacher())
  );

-- 5. Enable Realtime safely on system_settings and profiles
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY['system_settings', 'profiles', 'semesters']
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
