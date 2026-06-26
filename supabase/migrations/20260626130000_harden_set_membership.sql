-- LayRuna: harden set_membership so it can never silently "succeed" while updating zero rows.
-- The original returned a row built from its arguments regardless of whether the UPDATE matched a
-- profiles row. If a user had no profiles row (or RLS blocked the write), the caller saw success but
-- nothing changed. This version checks the affected row count and, if zero, inserts a minimal
-- profiles row (id + tier) so the grant always lands. It also returns the value actually stored.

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
  affected  integer;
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

  GET DIAGNOSTICS affected = ROW_COUNT;

  -- No existing profiles row for this user → create a minimal one so the grant still applies.
  IF affected = 0 THEN
    INSERT INTO public.profiles (id, subscription_tier, subscription_expires_at)
    VALUES (target_id, new_tier, expires_at)
    ON CONFLICT (id) DO UPDATE
      SET subscription_tier = excluded.subscription_tier,
          subscription_expires_at = excluded.subscription_expires_at;
  END IF;

  -- Return what is actually stored now, so the caller can trust the result.
  RETURN QUERY
  SELECT p.id, target_email, p.subscription_tier, p.subscription_expires_at
  FROM public.profiles p
  WHERE p.id = target_id;
END;
$$;

REVOKE ALL ON FUNCTION public.set_membership(text, text, timestamptz) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.set_membership(text, text, timestamptz) TO service_role;
