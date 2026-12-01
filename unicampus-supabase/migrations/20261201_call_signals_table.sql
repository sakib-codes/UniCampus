-- UniCampus Cross-Platform WebRTC Call Signaling Table
-- Uses the same proven supabase_realtime postgres_changes pipeline as direct_messages.

CREATE TABLE IF NOT EXISTS public.call_signals (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  call_id TEXT NOT NULL,
  thread_id TEXT NOT NULL DEFAULT '',
  sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  sender_name TEXT NOT NULL DEFAULT 'Campus Member',
  recipient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  signal_type TEXT NOT NULL, -- invite, cancel, accept, reject, offer, answer, ice, screen_state, hangup
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_call_signals_recipient_created
  ON public.call_signals(recipient_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_call_signals_call_id
  ON public.call_signals(call_id, created_at ASC);

ALTER TABLE public.call_signals ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can read own call signals" ON public.call_signals;
CREATE POLICY "Users can read own call signals"
  ON public.call_signals
  FOR SELECT
  TO authenticated
  USING (auth.uid() = sender_id OR auth.uid() = recipient_id);

DROP POLICY IF EXISTS "Users can send own call signals" ON public.call_signals;
CREATE POLICY "Users can send own call signals"
  ON public.call_signals
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = sender_id);

DROP POLICY IF EXISTS "Users can delete own call signals" ON public.call_signals;
CREATE POLICY "Users can delete own call signals"
  ON public.call_signals
  FOR DELETE
  TO authenticated
  USING (auth.uid() = sender_id OR auth.uid() = recipient_id);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime'
      AND schemaname = 'public'
      AND tablename = 'call_signals'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.call_signals;
  END IF;
END $$;
