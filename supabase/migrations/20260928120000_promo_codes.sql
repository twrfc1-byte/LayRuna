-- LayRuna: friends & family promo codes.
-- A signed-in user redeems a code (web app) → their profiles.subscription_tier is raised.
-- Every client already reads that column with "highest wins" (iOS: max(StoreKit, server)).
--
-- Create codes from the Dashboard SQL editor, e.g.:
--   insert into public.promo_codes (code, tier, duration_days, max_redemptions, note)
--   values ('FAMILY2026', 'premium', null, 25, 'Friends & family — lifetime premium');
--   insert into public.promo_codes (code, tier, duration_days, max_redemptions, expires_at, note)
--   values ('SITGES90', 'premium', 90, 10, '2026-12-31', '90 days premium, redeem by year end');
-- See who used them:
--   select r.code, u.email, r.redeemed_at from public.promo_redemptions r join auth.users u on u.id = r.user_id order by r.redeemed_at desc;
-- Turn a code off:
--   update public.promo_codes set active = false where code = 'FAMILY2026';

-- 1) Tables — no RLS policies, so clients can't read or write them directly.
CREATE TABLE IF NOT EXISTS public.promo_codes (
  code             text PRIMARY KEY CHECK (code = upper(code) AND length(code) BETWEEN 4 AND 40),
  tier             text NOT NULL CHECK (tier IN ('pro', 'premium')),
  duration_days    integer CHECK (duration_days IS NULL OR duration_days > 0), -- NULL = never expires
  max_redemptions  integer CHECK (max_redemptions IS NULL OR max_redemptions > 0), -- NULL = unlimited
  redeemed_count   integer NOT NULL DEFAULT 0,
  expires_at       timestamptz,                                -- last moment the code can be redeemed
  active           boolean NOT NULL DEFAULT true,
  note             text,
  created_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.promo_redemptions (
  code         text NOT NULL REFERENCES public.promo_codes(code) ON DELETE CASCADE,
  user_id      uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  redeemed_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (code, user_id)
);

ALTER TABLE public.promo_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.promo_redemptions ENABLE ROW LEVEL SECURITY;

-- 2) Let the membership guard accept changes made by redeem_promo_code.
--    The flag is transaction-local and can only be set by server-side SQL (PostgREST
--    clients cannot call set_config), so users still can't PATCH their own tier.
CREATE OR REPLACE FUNCTION public.protect_subscription_tier()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF (NEW.subscription_tier IS DISTINCT FROM OLD.subscription_tier
      OR NEW.subscription_expires_at IS DISTINCT FROM OLD.subscription_expires_at)
     AND coalesce(auth.role(), '') <> 'service_role'
     AND coalesce(current_setting('layruna.promo_grant', true), '') <> 'on' THEN
    NEW.subscription_tier := OLD.subscription_tier;
    NEW.subscription_expires_at := OLD.subscription_expires_at;
  END IF;
  RETURN NEW;
END;
$$;

-- 3) Redeem. Returns {ok, tier, expires_at} or {ok:false, error}.
--    Never downgrades: a Pro code can't replace an active Premium grant; the same tier
--    keeps whichever expiry is later (NULL = forever wins).
CREATE OR REPLACE FUNCTION public.redeem_promo_code(p_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  uid        uuid := auth.uid();
  c          public.promo_codes%ROWTYPE;
  cur_tier   text;
  cur_exp    timestamptz;
  cur_rank   int;
  new_rank   int;
  grant_exp  timestamptz;
  final_tier text;
  final_exp  timestamptz;
BEGIN
  IF uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_signed_in');
  END IF;

  SELECT * INTO c FROM public.promo_codes
   WHERE code = upper(btrim(p_code))
   FOR UPDATE;

  IF NOT FOUND OR NOT c.active THEN
    RETURN jsonb_build_object('ok', false, 'error', 'invalid');
  END IF;
  IF c.expires_at IS NOT NULL AND c.expires_at < now() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'expired');
  END IF;
  IF EXISTS (SELECT 1 FROM public.promo_redemptions WHERE code = c.code AND user_id = uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_redeemed');
  END IF;
  IF c.max_redemptions IS NOT NULL AND c.redeemed_count >= c.max_redemptions THEN
    RETURN jsonb_build_object('ok', false, 'error', 'used_up');
  END IF;

  SELECT subscription_tier, subscription_expires_at INTO cur_tier, cur_exp
    FROM public.profiles WHERE id = uid;
  IF cur_tier IS NULL OR (cur_exp IS NOT NULL AND cur_exp < now()) THEN
    cur_tier := 'free'; cur_exp := NULL;
  END IF;

  cur_rank  := CASE cur_tier WHEN 'premium' THEN 2 WHEN 'pro' THEN 1 ELSE 0 END;
  new_rank  := CASE c.tier   WHEN 'premium' THEN 2 ELSE 1 END;
  grant_exp := CASE WHEN c.duration_days IS NULL THEN NULL ELSE now() + make_interval(days => c.duration_days) END;

  IF new_rank < cur_rank THEN
    RETURN jsonb_build_object('ok', false, 'error', 'already_higher', 'tier', cur_tier);
  ELSIF new_rank = cur_rank THEN
    final_tier := cur_tier;
    final_exp  := CASE WHEN cur_exp IS NULL OR grant_exp IS NULL THEN NULL ELSE greatest(cur_exp, grant_exp) END;
  ELSE
    final_tier := c.tier;
    final_exp  := grant_exp;
  END IF;

  PERFORM set_config('layruna.promo_grant', 'on', true);
  INSERT INTO public.profiles (id, subscription_tier, subscription_expires_at)
  VALUES (uid, final_tier, final_exp)
  ON CONFLICT (id) DO UPDATE
    SET subscription_tier = excluded.subscription_tier,
        subscription_expires_at = excluded.subscription_expires_at;
  PERFORM set_config('layruna.promo_grant', 'off', true);

  INSERT INTO public.promo_redemptions (code, user_id) VALUES (c.code, uid);
  UPDATE public.promo_codes SET redeemed_count = redeemed_count + 1 WHERE code = c.code;

  RETURN jsonb_build_object('ok', true, 'tier', final_tier, 'expires_at', final_exp);
END;
$$;

REVOKE ALL ON FUNCTION public.redeem_promo_code(text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.redeem_promo_code(text) TO authenticated;
