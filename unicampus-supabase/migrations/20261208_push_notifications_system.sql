-- =============================================================================
-- UniCampus Push Notification System (Web Push + Mobile FCM + Supabase Realtime)
-- Supports: single user ('user'), explicit user list ('users'), group ('role',
-- 'department', 'semester'), and broadcast ('all').
-- =============================================================================

-- 1. Device / Browser Push Subscriptions
CREATE TABLE IF NOT EXISTS public.push_subscriptions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  platform TEXT NOT NULL CHECK (platform IN ('web', 'android', 'ios')),
  endpoint TEXT,
  p256dh TEXT,
  auth TEXT,
  fcm_token TEXT,
  device_label TEXT,
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT push_subscriptions_channel_check CHECK (
    (platform = 'web' AND endpoint IS NOT NULL AND p256dh IS NOT NULL AND auth IS NOT NULL)
    OR (platform IN ('android', 'ios') AND fcm_token IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_push_subscriptions_user_endpoint
  ON public.push_subscriptions (user_id, endpoint)
  WHERE endpoint IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_push_subscriptions_user_fcm_token
  ON public.push_subscriptions (user_id, fcm_token)
  WHERE fcm_token IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_push_subscriptions_user_active
  ON public.push_subscriptions (user_id, is_active);

ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage own push subscriptions" ON public.push_subscriptions;
CREATE POLICY "Users manage own push subscriptions"
  ON public.push_subscriptions
  FOR ALL
  TO authenticated
  USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS "Approved admins view all push subscriptions" ON public.push_subscriptions;
CREATE POLICY "Approved admins view all push subscriptions"
  ON public.push_subscriptions
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
        AND p.role = 'admin'
        AND p.is_approved = TRUE
    )
  );

-- 2. Durable Push Notifications Log & Realtime Fan-Out Table
CREATE TABLE IF NOT EXISTS public.push_notifications (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  category TEXT NOT NULL DEFAULT 'general'
    CHECK (category IN ('general', 'notice', 'message', 'academic', 'finance', 'attendance', 'call', 'system')),
  action_url TEXT,
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  target_type TEXT NOT NULL
    CHECK (target_type IN ('all', 'role', 'department', 'semester', 'user', 'users')),
  target_role TEXT CHECK (target_role IS NULL OR target_role IN ('student', 'teacher', 'admin')),
  target_department_id UUID REFERENCES public.departments(id) ON DELETE SET NULL,
  target_semester_id UUID REFERENCES public.semesters(id) ON DELETE SET NULL,
  target_user_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
  target_user_ids UUID[] NOT NULL DEFAULT '{}'::uuid[],
  sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
  delivered_count INT NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_push_notifications_created_at
  ON public.push_notifications (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_push_notifications_target_user
  ON public.push_notifications (target_user_id)
  WHERE target_user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_push_notifications_target_user_ids
  ON public.push_notifications USING GIN (target_user_ids);

CREATE INDEX IF NOT EXISTS idx_push_notifications_target_group
  ON public.push_notifications (target_type, target_role, target_department_id, target_semester_id);

ALTER TABLE public.push_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users read targeted push notifications" ON public.push_notifications;
CREATE POLICY "Users read targeted push notifications"
  ON public.push_notifications
  FOR SELECT
  TO authenticated
  USING (
    target_type = 'all'
    OR target_user_id = (SELECT auth.uid())
    OR (SELECT auth.uid()) = ANY(target_user_ids)
    OR sender_id = (SELECT auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      WHERE p.id = (SELECT auth.uid())
        AND (
          (p.role = 'admin' AND p.is_approved = TRUE)
          OR (target_type = 'role' AND p.role = target_role)
          OR (
            target_type = 'department'
            AND p.department_id = target_department_id
            AND (target_role IS NULL OR p.role = target_role)
          )
          OR (
            target_type = 'semester'
            AND p.semester_id = target_semester_id
            AND (target_department_id IS NULL OR p.department_id = target_department_id)
          )
        )
    )
  );

DROP POLICY IF EXISTS "Staff and users insert scoped push notifications" ON public.push_notifications;
CREATE POLICY "Staff and users insert scoped push notifications"
  ON public.push_notifications
  FOR INSERT
  TO authenticated
  WITH CHECK (
    sender_id = (SELECT auth.uid())
    AND (
      -- Any authenticated user can trigger a single-user notification (e.g. DM or self-test)
      target_type = 'user'
      OR EXISTS (
        SELECT 1 FROM public.profiles p
        WHERE p.id = (SELECT auth.uid())
          AND p.is_approved = TRUE
          AND p.role IN ('admin', 'teacher')
      )
    )
  );

-- 3. Per-User Read Receipts (supports group & broadcast notifications)
CREATE TABLE IF NOT EXISTS public.push_notification_reads (
  notification_id UUID NOT NULL REFERENCES public.push_notifications(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  read_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (notification_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_push_notification_reads_user
  ON public.push_notification_reads (user_id, read_at DESC);

ALTER TABLE public.push_notification_reads ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users manage own notification reads" ON public.push_notification_reads;
CREATE POLICY "Users manage own notification reads"
  ON public.push_notification_reads
  FOR ALL
  TO authenticated
  USING ((SELECT auth.uid()) = user_id)
  WITH CHECK ((SELECT auth.uid()) = user_id);

-- 4. Recipient Resolution Helper (used by send-push Edge Function & Next.js API)
CREATE OR REPLACE FUNCTION public.resolve_push_recipients(
  p_target_type TEXT,
  p_target_role TEXT DEFAULT NULL,
  p_target_department_id UUID DEFAULT NULL,
  p_target_semester_id UUID DEFAULT NULL,
  p_target_user_id UUID DEFAULT NULL,
  p_target_user_ids UUID[] DEFAULT NULL
)
RETURNS TABLE(user_id UUID)
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT p.id AS user_id
  FROM public.profiles p
  WHERE
    CASE p_target_type
      WHEN 'all' THEN TRUE
      WHEN 'user' THEN p.id = p_target_user_id
      WHEN 'users' THEN p.id = ANY(COALESCE(p_target_user_ids, '{}'::uuid[]))
      WHEN 'role' THEN p.role = p_target_role
      WHEN 'department' THEN
        p.department_id = p_target_department_id
        AND (p_target_role IS NULL OR p.role = p_target_role)
      WHEN 'semester' THEN
        p.semester_id = p_target_semester_id
        AND (p_target_department_id IS NULL OR p.department_id = p_target_department_id)
      ELSE FALSE
    END;
$$;

-- 5. Enable Supabase Realtime for Instant In-App & Local Push Delivery
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'push_notifications'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.push_notifications;
  END IF;
END $$;
