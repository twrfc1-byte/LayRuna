-- Phase 1 (end-game spec): server-side fair-use limits and App Store membership.
--
-- 1) usage_daily + consume_quota(): every edge function charges the signed-in user's daily
--    allowance atomically, so limits hold across function instances (the old in-memory limiter didn't).
-- 2) store_tier / store_expires_at: the tier bought through the App Store, written only by the
--    verify-purchase edge function (service role) after it verifies Apple's signed transaction.
--    Kept separate from subscription_tier (comps, promo codes such as FAMILY2026) so an expired
--    App Store subscription can never wipe a lifetime grant. Effective tier = the higher of the two.

-- ---------- 1. Daily usage ----------
CREATE TABLE IF NOT EXISTS public.usage_daily (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  day date NOT NULL DEFAULT (now() AT TIME ZONE 'utc')::date,
  kind text NOT NULL,
  used integer NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, day, kind)
);
ALTER TABLE public.usage_daily ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS usage_daily_select_own ON public.usage_daily;
CREATE POLICY usage_daily_select_own ON public.usage_daily
  FOR SELECT TO authenticated USING (user_id = auth.uid());
-- No insert/update/delete policies: rows change only through consume_quota().

-- Charges `p_amount` against today's `p_kind` allowance for the calling user.
-- Returns true when the charge fit under `p_limit` (and records it), false when it would exceed it.
CREATE OR REPLACE FUNCTION public.consume_quota(p_kind text, p_limit integer, p_amount integer DEFAULT 1)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  uid uuid := auth.uid();
  today date := (now() AT TIME ZONE 'utc')::date;
  new_used integer;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;
  IF p_amount <= 0 THEN
    RETURN true;
  END IF;

  INSERT INTO public.usage_daily AS u (user_id, day, kind, used)
  VALUES (uid, today, left(p_kind, 40), p_amount)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET used = u.used + EXCLUDED.used
  WHERE u.used + EXCLUDED.used <= p_limit
  RETURNING used INTO new_used;

  -- First use of the day already over the limit (single huge request): undo and refuse.
  IF new_used IS NOT NULL AND new_used > p_limit THEN
    DELETE FROM public.usage_daily WHERE user_id = uid AND day = today AND kind = left(p_kind, 40) AND used = new_used;
    RETURN false;
  END IF;
  RETURN new_used IS NOT NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.consume_quota(text, integer, integer) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.consume_quota(text, integer, integer) TO authenticated;

-- ---------- 2. App Store membership ----------
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS store_tier text NOT NULL DEFAULT 'free',
  ADD COLUMN IF NOT EXISTS store_expires_at timestamptz,
  ADD COLUMN IF NOT EXISTS store_product_id text,
  ADD COLUMN IF NOT EXISTS store_original_transaction_id text,
  ADD COLUMN IF NOT EXISTS store_verified_at timestamptz;

ALTER TABLE public.profiles DROP CONSTRAINT IF EXISTS profiles_store_tier_check;
ALTER TABLE public.profiles
  ADD CONSTRAINT profiles_store_tier_check CHECK (store_tier IN ('free', 'pro', 'premium'));

COMMENT ON COLUMN public.profiles.store_tier IS
  'Tier bought via the App Store, verified server-side (verify-purchase). Effective tier = max(subscription_tier, store_tier), each honouring its own expiry.';

-- Extend the existing guard to the new columns. Only app clients (the `authenticated` / `anon`
-- roles) are blocked; the service role (edge functions), admin SQL and redeem_promo_code (which
-- sets the transaction-local `layruna.promo_grant` flag) can still change membership.
CREATE OR REPLACE FUNCTION public.membership_write_allowed()
RETURNS boolean
LANGUAGE sql
STABLE
AS $$
  SELECT coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR coalesce(current_setting('layruna.promo_grant', true), '') = 'on';
$$;

CREATE OR REPLACE FUNCTION public.protect_subscription_tier()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.membership_write_allowed() AND (
       NEW.subscription_tier IS DISTINCT FROM OLD.subscription_tier
    OR NEW.subscription_expires_at IS DISTINCT FROM OLD.subscription_expires_at
    OR NEW.store_tier IS DISTINCT FROM OLD.store_tier
    OR NEW.store_expires_at IS DISTINCT FROM OLD.store_expires_at
    OR NEW.store_product_id IS DISTINCT FROM OLD.store_product_id
    OR NEW.store_original_transaction_id IS DISTINCT FROM OLD.store_original_transaction_id
    OR NEW.store_verified_at IS DISTINCT FROM OLD.store_verified_at
  ) THEN
    NEW.subscription_tier := OLD.subscription_tier;
    NEW.subscription_expires_at := OLD.subscription_expires_at;
    NEW.store_tier := OLD.store_tier;
    NEW.store_expires_at := OLD.store_expires_at;
    NEW.store_product_id := OLD.store_product_id;
    NEW.store_original_transaction_id := OLD.store_original_transaction_id;
    NEW.store_verified_at := OLD.store_verified_at;
  END IF;
  RETURN NEW;
END;
$$;

-- Same protection on INSERT: an app client creating its own profile row can't start out paid.
CREATE OR REPLACE FUNCTION public.protect_subscription_tier_insert()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.membership_write_allowed() THEN
    NEW.subscription_tier := 'free';
    NEW.subscription_expires_at := NULL;
    NEW.store_tier := 'free';
    NEW.store_expires_at := NULL;
    NEW.store_product_id := NULL;
    NEW.store_original_transaction_id := NULL;
    NEW.store_verified_at := NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS protect_subscription_tier_insert ON public.profiles;
CREATE TRIGGER protect_subscription_tier_insert
  BEFORE INSERT ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.protect_subscription_tier_insert();
