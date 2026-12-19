-- UniCampus Migration: Active Academic Year setting + DM / chat-attachments DELETE policy verification
-- Date: 2026-12-19

-- 1. Add optional active_academic_year override column to system_settings
--    Empty string / NULL means automatically use the current calendar year.
ALTER TABLE IF EXISTS public.system_settings
  ADD COLUMN IF NOT EXISTS active_academic_year TEXT DEFAULT '';

-- 2. Ensure senders can DELETE their own direct_messages rows
ALTER TABLE IF EXISTS public.direct_messages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "direct_messages_delete_sender" ON public.direct_messages;
CREATE POLICY "direct_messages_delete_sender"
  ON public.direct_messages
  FOR DELETE
  TO authenticated
  USING (sender_id = (SELECT auth.uid()));

-- 3. Ensure owners can DELETE their own files from the chat-attachments bucket
DROP POLICY IF EXISTS "Owners can delete own chat attachments" ON storage.objects;
CREATE POLICY "Owners can delete own chat attachments"
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'chat-attachments'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );
