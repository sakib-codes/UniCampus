-- Optional migration: add edited_at timestamp column to direct_messages
-- for WhatsApp/Messenger-style "Edited" message indicator.
-- Note: direct_messages_update_participants RLS policy already allows senders to UPDATE own messages.

ALTER TABLE IF EXISTS public.direct_messages
  ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;
