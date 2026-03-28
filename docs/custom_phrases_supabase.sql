-- Custom Phrases: per-user storage in Supabase so each profile has its own phrases.
-- Run this in Supabase SQL Editor (Dashboard → SQL Editor) so custom phrases sync to the cloud
-- and don't mix between accounts on the same device.

-- 1. Create custom_phrases table
CREATE TABLE IF NOT EXISTS public.custom_phrases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  front text NOT NULL,
  back text NOT NULL,
  added_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_custom_phrases_user_id
  ON public.custom_phrases (user_id);

COMMENT ON TABLE public.custom_phrases IS 'User-added phrases (front = base language, back = target). One row per phrase; scoped by user_id so each profile has its own list.';

-- 2. Row Level Security: users can only read/write their own rows
ALTER TABLE public.custom_phrases ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can read own custom_phrases"
  ON public.custom_phrases FOR SELECT
  USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own custom_phrases"
  ON public.custom_phrases FOR INSERT
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update own custom_phrases"
  ON public.custom_phrases FOR UPDATE
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can delete own custom_phrases"
  ON public.custom_phrases FOR DELETE
  USING (auth.uid() = user_id);
