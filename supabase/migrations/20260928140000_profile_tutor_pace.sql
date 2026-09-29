-- Sync the learner's tutor personality and learning pace across devices (iOS + web).
-- Previously these lived only in iOS UserDefaults ("tutorPersonalityId", "goal_station_pace"),
-- so switching device reset them. NULL = not chosen yet → clients use their defaults
-- (tutor "friendly"/Sofia, pace "committed" on web / "explorer" on iOS).
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS tutor_personality_id text
    CHECK (tutor_personality_id IS NULL OR tutor_personality_id IN ('friendly', 'direct', 'playful', 'calm', 'business')),
  ADD COLUMN IF NOT EXISTS learning_pace text
    CHECK (learning_pace IS NULL OR learning_pace IN ('explorer', 'committed', 'focused'));

COMMENT ON COLUMN public.profiles.tutor_personality_id IS 'Chosen tutor: friendly (Sofia) | direct (George) | playful (Kayla) | calm (Claudia) | business (Fred).';
COMMENT ON COLUMN public.profiles.learning_pace IS 'Goal Station pace: explorer | committed | focused.';
