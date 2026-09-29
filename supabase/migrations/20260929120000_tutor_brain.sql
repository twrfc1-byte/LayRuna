-- LayRuna tutor brain (ai-tutor v2): learner profiles + shared lesson-plan cache.
-- Apply with `supabase db push` (or paste into the SQL editor).

-- 1) learner_profiles — one row per user; read/edited by the clients ("What my tutor knows about me"),
--    written by the ai-tutor function (profile_update) with the caller's JWT.
CREATE TABLE IF NOT EXISTS public.learner_profiles (
  user_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  profile jsonb NOT NULL DEFAULT '{}'::jsonb,
  updated_at timestamptz DEFAULT now()
);

COMMENT ON TABLE public.learner_profiles IS 'Per-user LearnerProfile (insights, style, immersion_level, pace, struggles, interests, stats). See supabase/functions/ai-tutor/CONTRACT.md.';

ALTER TABLE public.learner_profiles ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "learner_profiles_select_own" ON public.learner_profiles;
CREATE POLICY "learner_profiles_select_own"
  ON public.learner_profiles FOR SELECT
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "learner_profiles_insert_own" ON public.learner_profiles;
CREATE POLICY "learner_profiles_insert_own"
  ON public.learner_profiles FOR INSERT
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "learner_profiles_update_own" ON public.learner_profiles;
CREATE POLICY "learner_profiles_update_own"
  ON public.learner_profiles FOR UPDATE
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "learner_profiles_delete_own" ON public.learner_profiles;
CREATE POLICY "learner_profiles_delete_own"
  ON public.learner_profiles FOR DELETE
  USING (auth.uid() = user_id);

-- 2) lesson_plans_cache — shared, non-personal lesson plans. RLS on with NO policies:
--    only the service role (the ai-tutor function) can read/write it.
CREATE TABLE IF NOT EXISTS public.lesson_plans_cache (
  cache_key text PRIMARY KEY,
  layer_code text,
  base_lang text,
  target_lang text,
  region text,
  immersion_bucket int,
  plan jsonb,
  verified boolean,
  created_at timestamptz DEFAULT now()
);

COMMENT ON TABLE public.lesson_plans_cache IS 'ai-tutor lesson_plan cache keyed by sha256(version|layer|base|target|region|bucket|cards hash|scenario). Service role only.';

CREATE INDEX IF NOT EXISTS lesson_plans_cache_lookup_idx
  ON public.lesson_plans_cache (layer_code, base_lang, target_lang);

ALTER TABLE public.lesson_plans_cache ENABLE ROW LEVEL SECURITY;
