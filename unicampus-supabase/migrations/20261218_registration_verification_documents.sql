-- =============================================================================
-- UniCampus: Registration Verification Documents & Placement Parity
-- =============================================================================
-- Additive, idempotent migration adding `verification_documents` JSONB column
-- to `public.profiles` for storing legal identity scans (student NID/birth cert,
-- father/mother NIDs), transfer certificates, board registration cards,
-- testimonials, undergrad certificates, and teacher NTRCA/B.Ed/experience docs.
-- =============================================================================

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS verification_documents JSONB NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS version_medium TEXT;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS shift_name TEXT;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS section_name TEXT;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS class_roll INTEGER;
