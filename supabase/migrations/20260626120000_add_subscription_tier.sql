-- LayRuna: server-controlled membership tier on profiles.
-- Lets you grant Pro/Premium to a user (comps, testers, friends & family) independently
-- of Apple StoreKit. The app reads subscription_tier on sign-in and uses the HIGHER of
-- the Apple purchase and this server grant ("highest wins").
--
-- Run via: supabase db push   OR paste into Supabase Dashboard → SQL Editor → Run.

-- 1) Columns on profiles
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS subscription_tier text NOT NULL DEFAULT 'free',
  ADD COLUMN IF NOT EXISTS subscription_expires_at timestamptz;

-- Only valid tiers may be stored.
ALTER TABLE public.profiles
  DROP CONSTRAINT IF EXISTS profiles_subscription_tier_check;
ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_subscription_tier_check
  CHECK (subscription_tier IN ('free', 'pro', 'premium'));

COMMENT ON COLUMN public.profiles.subscription_tier IS
  'Server-granted membership: free | pro | premium. App takes max(this, Apple purchase).';
COMMENT ON COLUMN public.profiles.subscription_expires_at IS
  'Optional expiry for a server grant. NULL = never expires. Past = treated as free by set_membership reads.';

-- 2) RLS: users may READ their own tier, but never write it (only the function below, run as
--    table owner, can change it). Assumes profiles already has RLS enabled with a select-own policy;
--    we do NOT add any insert/update policy for subscription_tier, so the client cannot self-upgrade.
--    (Existing profile policies for other columns are unchanged.)

-- 2b) HARDENING: the app has an "update own profile" RLS policy that covers every column,
--     so without this a user could PATCH /profiles and set their own subscription_tier='premium'.
--     This trigger reverts any change to the membership columns unless the caller is the
--     service_role (Dashboard / service key / the SECURITY DEFINER function below).
CREATE OR REPLACE FUNCTION public.protect_subscription_tier()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF (NEW.subscription_tier IS DISTINCT FROM OLD.subscription_tier
      OR NEW.subscription_expires_at IS DISTINCT FROM OLD.subscription_expires_at)
     AND coalesce(auth.role(), '') <> 'service_role' THEN
    -- Silently keep the old membership; the rest of the UPDATE proceeds normally.
    NEW.subscription_tier := OLD.subscription_tier;
    NEW.subscription_expires_at := OLD.subscription_expires_at;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS protect_subscription_tier ON public.profiles;
CREATE TRIGGER protect_subscription_tier
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.protect_subscription_tier();

-- 3) Admin helper — call from the Dashboard SQL Editor:
--      select public.set_membership('user@example.com', 'premium');
--      select public.set_membership('user@example.com', 'pro', now() + interval '30 days');
--      select public.set_membership('user@example.com', 'free');   -- revoke
--
-- SECURITY DEFINER so it runs as the function owner and bypasses RLS. We restrict EXECUTE to
-- service_role only, so it can be called from the Dashboard / service-key contexts but NOT by
-- a signed-in app user via the anon/authenticated role.
CREATE OR REPLACE FUNCTION public.set_membership(
  target_email text,
  new_tier text,
  expires_at timestamptz DEFAULT NULL
)
RETURNS TABLE (user_id uuid, email text, subscription_tier text, subscription_expires_at timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  target_id uuid;
BEGIN
  IF new_tier NOT IN ('free', 'pro', 'premium') THEN
    RAISE EXCEPTION 'Invalid tier %, must be free | pro | premium', new_tier;
  END IF;

  SELECT u.id INTO target_id
  FROM auth.users u
  WHERE lower(u.email) = lower(target_email)
  LIMIT 1;

  IF target_id IS NULL THEN
    RAISE EXCEPTION 'No user found with email %', target_email;
  END IF;

  UPDATE public.profiles p
  SET subscription_tier = new_tier,
      subscription_expires_at = expires_at
  WHERE p.id = target_id;

  RETURN QUERY
  SELECT target_id, target_email, new_tier, expires_at;
END;
$$;

REVOKE ALL ON FUNCTION public.set_membership(text, text, timestamptz) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_membership(text, text, timestamptz) TO service_role;
