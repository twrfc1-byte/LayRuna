-- LayRuna: tutor_memory — per-user data for Café / tutor personalization (synced from TutorMemoryService).
-- Run via: supabase db push   OR paste into Supabase Dashboard → SQL Editor → Run.
-- If the table already exists, skip this file or adjust (policies use IF NOT EXISTS pattern where possible).

-- 1) Table
CREATE TABLE IF NOT EXISTS public.tutor_memory (
  user_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  student_name text,
  interests text[] NOT NULL DEFAULT '{}',
  occupation text,
  learning_goals text[] NOT NULL DEFAULT '{}',
  weak_areas text[] NOT NULL DEFAULT '{}',
  strong_areas text[] NOT NULL DEFAULT '{}',
  personal_notes text NOT NULL DEFAULT '{}',
  session_count integer NOT NULL DEFAULT 0,
  last_session_date text,
  last_session_summary text,
  preferred_topics text[] NOT NULL DEFAULT '{}',
  conversation_highlights text[] NOT NULL DEFAULT '{}',
  family_info text,
  location text,
  updated_at timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.tutor_memory IS 'Per-user tutor/Café memory; app upserts on conflict user_id.';

-- 2) RLS
ALTER TABLE public.tutor_memory ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "tutor_memory_select_own" ON public.tutor_memory;
CREATE POLICY "tutor_memory_select_own"
  ON public.tutor_memory FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "tutor_memory_insert_own" ON public.tutor_memory;
CREATE POLICY "tutor_memory_insert_own"
  ON public.tutor_memory FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "tutor_memory_update_own" ON public.tutor_memory;
CREATE POLICY "tutor_memory_update_own"
  ON public.tutor_memory FOR UPDATE
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "tutor_memory_delete_own" ON public.tutor_memory;
CREATE POLICY "tutor_memory_delete_own"
  ON public.tutor_memory FOR DELETE
  USING (auth.uid() = user_id);
