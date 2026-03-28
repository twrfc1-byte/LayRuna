-- Fluency Tracking: add columns to user_progress and optional snapshot history
-- Run this in Supabase SQL Editor (Dashboard → SQL Editor) before or after deploying the app.
-- The app treats fluency columns as optional; if missing, it computes fluency locally and still works.

-- 1. Add fluency columns to user_progress (if your table already exists)
ALTER TABLE public.user_progress
  ADD COLUMN IF NOT EXISTS fluency_score integer DEFAULT 0,
  ADD COLUMN IF NOT EXISTS fluency_level text DEFAULT 'beginner',
  ADD COLUMN IF NOT EXISTS last_fluency_calculated_at timestamptz;

COMMENT ON COLUMN public.user_progress.fluency_score IS '0-100 fluency score, computed from placement + layers + accuracy + café';
COMMENT ON COLUMN public.user_progress.fluency_level IS 'Label: beginner, elementary, pre_intermediate, intermediate, upper_intermediate, advanced, fluent';
COMMENT ON COLUMN public.user_progress.last_fluency_calculated_at IS 'When fluency was last recomputed';

-- 2. Optional: fluency_snapshots for "fluency over time" (trend charts)
CREATE TABLE IF NOT EXISTS public.fluency_snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  score integer NOT NULL CHECK (score >= 0 AND score <= 100),
  level text,
  recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_fluency_snapshots_user_recorded
  ON public.fluency_snapshots (user_id, recorded_at DESC);

ALTER TABLE public.fluency_snapshots ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can read own fluency_snapshots"
  ON public.fluency_snapshots FOR SELECT
  USING (auth.uid() = user_id);

CREATE POLICY "Users can insert own fluency_snapshots"
  ON public.fluency_snapshots FOR INSERT
  WITH CHECK (auth.uid() = user_id);

-- 3. RPC: save fluency (app computes score; this just persists to user_progress)
-- App sends computed score; this only updates existing user_progress row.
CREATE OR REPLACE FUNCTION public.save_fluency(p_user_id uuid, p_score int, p_level text DEFAULT 'beginner')
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE user_progress
  SET fluency_score = least(100, greatest(0, p_score)),
      fluency_level = p_level,
      last_fluency_calculated_at = now()
  WHERE user_id = p_user_id;

  RETURN json_build_object('success', true, 'fluency_score', least(100, greatest(0, p_score)), 'fluency_level', p_level);
END;
$$;

GRANT EXECUTE ON FUNCTION public.save_fluency(uuid, int, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_fluency(uuid, int, text) TO service_role;
