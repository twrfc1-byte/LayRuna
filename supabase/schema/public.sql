


SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE TYPE "public"."card_level" AS ENUM (
    'word',
    'phrase',
    'dialogue'
);


ALTER TYPE "public"."card_level" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."app_next_cards"("p_deck_slug" "text", "p_n" integer DEFAULT 12) RETURNS TABLE("card_id" "uuid", "front" "text", "back" "text", "layer_code" "text")
    LANGUAGE "sql" STABLE
    SET "search_path" TO 'public'
    AS $$
with d as (
  select id from public.decks where slug = p_deck_slug limit 1
),
ls as (
  select id, code from public.layers where deck_id = (select id from d)
),
counts as (
  select
    greatest(1, ceil(p_n * 0.40))::int as a_n,
    greatest(1, ceil(p_n * 0.35))::int as b_n,
    greatest(1, p_n - (ceil(p_n*0.40)+ceil(p_n*0.35)))::int as c_n
),
a_pick as (
  select c.id, c.front, c.back, 'A'::text as code
  from public.cards c
  where c.deck_id = (select id from d)
    and c.layer_id = (select id from ls where code='A')
  order by random()
  limit (select a_n from counts)
),
b_pick as (
  select c.id, c.front, c.back, 'B'::text as code
  from public.cards c
  where c.deck_id = (select id from d)
    and c.layer_id = (select id from ls where code='B')
  order by random()
  limit (select b_n from counts)
),
c_pick as (
  select c.id, c.front, c.back, 'C'::text as code
  from public.cards c
  where c.deck_id = (select id from d)
    and c.layer_id = (select id from ls where code='C')
  order by random()
  limit (select c_n from counts)
),
allp as (
  select * from a_pick
  union all
  select * from b_pick
  union all
  select * from c_pick
)
select id as card_id, front, back, code as layer_code
from allp
limit p_n;
$$;


ALTER FUNCTION "public"."app_next_cards"("p_deck_slug" "text", "p_n" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) RETURNS "void"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  insert into public.card_reviews (user_id, card_id, correct)
  values (p_user, p_card, p_correct);
$$;


ALTER FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cleanup_old_card_memory"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    -- Delete entries beyond the 10 most recent for this user+card combination
    DELETE FROM card_memory
    WHERE id IN (
        SELECT id FROM card_memory
        WHERE user_id = NEW.user_id AND card_id = NEW.card_id
        ORDER BY timestamp DESC
        OFFSET 10
    );
    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."cleanup_old_card_memory"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    -- Update layer progress
    UPDATE layer_progress SET
        cafe_completed = p_success_rate >= 0.9,
        updated_at = NOW()
    WHERE user_id = p_user_id AND layer_code = p_layer_code;
    
    -- Update the café session
    UPDATE cafe_sessions SET
        ended_at = NOW(),
        status = CASE WHEN p_success_rate >= 0.9 THEN 'completed' ELSE 'abandoned' END,
        words_used = p_words_used,
        success_rate = p_success_rate
    WHERE user_id = p_user_id 
      AND layer_code = p_layer_code 
      AND status = 'in_progress';
    
    RETURN jsonb_build_object(
        'success', true,
        'cafe_completed', p_success_rate >= 0.9,
        'success_rate', p_success_rate
    );
END;
$$;


ALTER FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."consume_quota"("p_kind" "text", "p_limit" integer, "p_amount" integer DEFAULT 1) RETURNS boolean
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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


ALTER FUNCTION "public"."consume_quota"("p_kind" "text", "p_limit" integer, "p_amount" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_layer_deck"("p_layer_code" "text", "p_title" "text", "p_sort_order" integer) RETURNS "uuid"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_deck_id UUID;
BEGIN
    -- Check if deck exists
    SELECT id INTO v_deck_id FROM decks WHERE layer_code = p_layer_code;
    
    IF v_deck_id IS NULL THEN
        -- Create new deck
        INSERT INTO decks (id, title, layer_code, sort_order, created_at)
        VALUES (uuid_generate_v4(), p_title, p_layer_code, p_sort_order, NOW())
        RETURNING id INTO v_deck_id;
    ELSE
        -- Update existing deck
        UPDATE decks SET title = p_title, sort_order = p_sort_order WHERE id = v_deck_id;
    END IF;
    
    RETURN v_deck_id;
END;
$$;


ALTER FUNCTION "public"."create_layer_deck"("p_layer_code" "text", "p_title" "text", "p_sort_order" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."ensure_progress_row"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  insert into public.user_progress (user_id, xp, streak_days, last_activity_date)
  values (new.id, 0, 0, now()::date)
  on conflict (user_id) do nothing;
  return new;
end; $$;


ALTER FUNCTION "public"."ensure_progress_row"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer DEFAULT 20) RETURNS TABLE("id" "uuid", "front" "text", "back" "text", "deck_id" "uuid", "audio_url" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    RETURN QUERY
    SELECT 
        c.id,
        c.front,
        c.back,
        c.deck_id,
        c.audio_url
    FROM cards c
    WHERE c.deck_id = p_deck
    ORDER BY c.sort_order NULLS LAST, c.created_at
    LIMIT p_limit;
END;
$$;


ALTER FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") RETURNS TABLE("deck_id" "uuid", "deck_title" "text", "total_cards" bigint, "studied_cards" bigint, "due_cards" bigint, "new_cards" bigint, "progress" double precision)
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
BEGIN
    RETURN QUERY
    SELECT 
        d.id AS deck_id,
        d.title AS deck_title,
        COUNT(DISTINCT c.id)::BIGINT AS total_cards,
        COUNT(DISTINCT CASE WHEN cr.card_id IS NOT NULL THEN c.id END)::BIGINT AS studied_cards,
        COUNT(DISTINCT CASE 
            WHEN cr.card_id IS NOT NULL AND cr.next_review <= NOW() 
            THEN c.id 
        END)::BIGINT AS due_cards,
        COUNT(DISTINCT CASE WHEN cr.card_id IS NULL THEN c.id END)::BIGINT AS new_cards,
        CASE 
            WHEN COUNT(DISTINCT c.id) > 0 
            THEN COUNT(DISTINCT CASE WHEN cr.card_id IS NOT NULL THEN c.id END)::DOUBLE PRECISION / COUNT(DISTINCT c.id)::DOUBLE PRECISION
            ELSE 0.0
        END AS progress
    FROM 
        decks d
    LEFT JOIN 
        cards c ON c.deck_id = d.id
    LEFT JOIN (
        SELECT DISTINCT ON (cr2.card_id) 
            cr2.card_id,
            cr2.next_review
        FROM card_reviews cr2
        WHERE cr2.user_id = get_decks_with_progress.user_id
        ORDER BY cr2.card_id, cr2.reviewed_at DESC
    ) cr ON cr.card_id = c.id
    WHERE 
        d.layer_code IS NOT NULL  -- Curriculum decks (visible to all)
        OR d.owner_id = get_decks_with_progress.user_id  -- User's own AI decks
    GROUP BY 
        d.id, d.title, d.sort_order
    ORDER BY 
        COALESCE(d.sort_order, 999), d.title;
END;
$$;


ALTER FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_result JSONB;
BEGIN
    SELECT jsonb_build_object(
        'layer_code', layer_code,
        'progress', COALESCE(progress, 0),
        'card_index', COALESCE(card_index, 0),
        'cards_correct', COALESCE(cards_correct, 0),
        'cards_reviewed', COALESCE(cards_reviewed, 0),
        'best_score', COALESCE(best_score, 0),
        'struggling_words', COALESCE(struggling_words, '{}'),
        'completed_at', completed_at,
        'cafe_unlocked', COALESCE(cafe_unlocked, false),
        'cafe_completed', COALESCE(cafe_completed, false)
    )
    INTO v_result
    FROM layer_progress
    WHERE user_id = p_user_id AND layer_code = p_layer_code;
    
    -- Return empty object if not found
    IF v_result IS NULL THEN
        v_result := jsonb_build_object(
            'layer_code', p_layer_code,
            'progress', 0,
            'card_index', 0,
            'cards_correct', 0,
            'cards_reviewed', 0,
            'best_score', 0,
            'struggling_words', '{}',
            'completed_at', NULL,
            'cafe_unlocked', false,
            'cafe_completed', false
        );
    END IF;
    
    RETURN v_result;
END;
$$;


ALTER FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_localized_strings"("lang" "text") RETURNS TABLE("key" "text", "value" "text")
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    RETURN QUERY
    SELECT s.key, s.value
    FROM app_strings s
    WHERE s.language_code = lang;
END;
$$;


ALTER FUNCTION "public"."get_localized_strings"("lang" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_next_cards"("p_deck" "uuid", "p_limit" integer DEFAULT 10) RETURNS TABLE("card_id" "uuid", "front" "text", "back" "text", "score" numeric, "reason" "text")
    LANGUAGE "sql" STABLE
    SET "search_path" TO 'public'
    AS $$
  select *
  from public.next_cards_for_deck(auth.uid(), p_deck, p_limit);
$$;


ALTER FUNCTION "public"."get_next_cards"("p_deck" "uuid", "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer DEFAULT 10) RETURNS TABLE("id" "uuid", "deck_id" "uuid", "cards_reviewed" integer, "cards_correct" integer, "xp_earned" integer, "duration_seconds" integer, "accuracy" numeric, "started_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    RETURN QUERY
    SELECT 
        s.id,
        s.deck_id,
        s.cards_reviewed,
        s.cards_correct,
        s.xp_earned,
        s.duration_seconds,
        s.accuracy,
        s.started_at
    FROM study_sessions s
    WHERE s.user_id = p_user_id
    ORDER BY s.started_at DESC
    LIMIT p_limit;
END;
$$;


ALTER FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."get_user_progress"("p_user_id" "uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_stats JSONB;
    v_layers JSONB;
BEGIN
    -- Ensure user_stats row exists
    INSERT INTO user_stats (user_id)
    VALUES (p_user_id)
    ON CONFLICT (user_id) DO NOTHING;
    
    -- Get user stats
    SELECT jsonb_build_object(
        'total_xp', COALESCE(total_xp, 0),
        'current_level', COALESCE(current_level, 1),
        'current_streak', COALESCE(current_streak, 0),
        'longest_streak', COALESCE(longest_streak, 0),
        'last_study_date', last_study_date,
        'total_cards_reviewed', COALESCE(total_cards_reviewed, 0),
        'total_cards_correct', COALESCE(total_cards_correct, 0),
        'total_sessions', COALESCE(total_sessions, 0),
        'total_study_time_seconds', COALESCE(total_study_time_seconds, 0),
        'placement_level', COALESCE(placement_level, 'L0'),
        'accuracy', CASE 
            WHEN COALESCE(total_cards_reviewed, 0) > 0 
            THEN ROUND((COALESCE(total_cards_correct, 0)::DECIMAL / total_cards_reviewed) * 100, 1)
            ELSE 0 
        END
    )
    INTO v_stats
    FROM user_stats
    WHERE user_id = p_user_id;
    
    -- Get all layer progress
    SELECT COALESCE(jsonb_agg(
        jsonb_build_object(
            'layer_code', layer_code,
            'progress', progress,
            'card_index', card_index,
            'best_score', best_score,
            'completed_at', completed_at,
            'cafe_unlocked', cafe_unlocked,
            'cafe_completed', cafe_completed
        )
    ), '[]'::jsonb)
    INTO v_layers
    FROM layer_progress
    WHERE user_id = p_user_id;
    
    RETURN jsonb_build_object(
        'stats', v_stats,
        'layers', v_layers
    );
END;
$$;


ALTER FUNCTION "public"."get_user_progress"("p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."grade_and_get_next"("p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer DEFAULT 10) RETURNS TABLE("card_id" "uuid", "front" "text", "back" "text", "score" numeric, "reason" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
  -- derive quality 5/1 from correctness to satisfy NOT NULL constraint
  insert into public.card_reviews (user_id, card_id, is_correct, quality, reviewed_at)
  values (auth.uid(), p_card, p_is_correct, case when p_is_correct then 5 else 1 end, now());

  return query
  select * from public.next_cards_for_deck(auth.uid(), p_deck, p_limit);
end;
$$;


ALTER FUNCTION "public"."grade_and_get_next"("p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer DEFAULT 10) RETURNS TABLE("card_id" "uuid", "front" "text", "back" "text", "score" numeric, "reason" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'pg_temp'
    AS $$
begin
  insert into public.card_reviews (user_id, card_id, is_correct, quality, reviewed_at)
  values (p_user, p_card, p_is_correct, case when p_is_correct then 5 else 1 end, now());

  return query
  select * from public.next_cards_for_deck(p_user, p_deck, p_limit);
end;
$$;


ALTER FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_new_user"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    INSERT INTO public.profiles (id, email, display_name, avatar_url)
    VALUES (
        NEW.id,
        NEW.email,
        COALESCE(NEW.raw_user_meta_data->>'display_name', NEW.raw_user_meta_data->>'full_name', ''),
        COALESCE(NEW.raw_user_meta_data->>'avatar_url', '')
    );
    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."handle_new_user"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."handle_profile_on_signup"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  insert into public.profiles (id, email, display_name)
  values (new.id, new.email, split_part(new.email, '@', 1))
  on conflict (id) do nothing;
  return new;
end; $$;


ALTER FUNCTION "public"."handle_profile_on_signup"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."initial_card_queue"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer DEFAULT 15) RETURNS TABLE("card_id" "uuid", "prompt" "text", "answer" "text", "audio_path" "text", "sort_order" integer)
    LANGUAGE "sql"
    SET "search_path" TO 'public'
    AS $$
  with stats as (
    select
      c.id as card_id,
      c.prompt,
      c.answer,
      c.audio_path,
      c.sort_order,
      count(cr.id) as seen_count,
      min(cr.reviewed_at) as first_seen_at
    from public.cards c
    left join public.card_reviews cr
      on cr.card_id = c.id and cr.user_id = p_user
    where c.deck_id = p_deck
    group by c.id, c.prompt, c.answer, c.audio_path, c.sort_order
  ),
  unseen as (
    select card_id, prompt, answer, audio_path, sort_order
    from stats
    where seen_count = 0
    order by sort_order asc
    limit p_limit
  ),
  topup as (
    select card_id, prompt, answer, audio_path, sort_order
    from stats
    where seen_count > 0
    order by seen_count asc, first_seen_at asc nulls first, sort_order asc
    limit greatest(p_limit - (select count(*) from unseen), 0)
  )
  select * from unseen
  union all
  select * from topup
  order by sort_order asc;
$$;


ALTER FUNCTION "public"."initial_card_queue"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."insert_layer_card"("p_layer_code" "text", "p_front" "text", "p_back" "text") RETURNS "void"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_deck_id UUID;
BEGIN
    SELECT id INTO v_deck_id FROM decks WHERE layer_code = p_layer_code;
    
    IF v_deck_id IS NOT NULL THEN
        INSERT INTO cards (id, front, back, deck_id, created_at)
        VALUES (uuid_generate_v4(), p_front, p_back, v_deck_id, NOW())
        ON CONFLICT DO NOTHING;
    END IF;
END;
$$;


ALTER FUNCTION "public"."insert_layer_card"("p_layer_code" "text", "p_front" "text", "p_back" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."membership_write_allowed"() RETURNS boolean
    LANGUAGE "sql" STABLE
    AS $$
  SELECT coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
      OR coalesce(current_setting('layruna.promo_grant', true), '') = 'on';
$$;


ALTER FUNCTION "public"."membership_write_allowed"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer DEFAULT 20) RETURNS TABLE("id" "uuid", "front" "text", "back" "text", "pronunciation" "text", "difficulty" integer, "deck_id" "uuid")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    RETURN QUERY
    SELECT 
        c.id,
        c.front,
        c.back,
        c.pronunciation,
        COALESCE(c.difficulty, 1) as difficulty,
        c.deck_id
    FROM cards c
    LEFT JOIN card_reviews cr ON cr.card_id = c.id AND cr.user_id = p_user
    WHERE c.deck_id = p_deck
    AND (
        cr.id IS NULL  -- Never reviewed (new card)
        OR cr.next_review <= NOW()  -- Due for review
    )
    ORDER BY 
        CASE WHEN cr.id IS NULL THEN 0 ELSE 1 END,
        cr.next_review ASC NULLS FIRST,
        COALESCE(c.sort_order, 0)
    LIMIT p_limit;
END;
$$;


ALTER FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."next_cards_for_user"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer DEFAULT 10) RETURNS TABLE("card_id" "uuid", "front" "text", "back" "text", "accuracy_rate" double precision, "last_reviewed_at" timestamp with time zone)
    LANGUAGE "sql" STABLE
    SET "search_path" TO 'public'
    AS $$
  select
    c.id as card_id,
    c.front,
    c.back,
    coalesce(s.accuracy_rate, 0) as accuracy_rate,
    s.last_reviewed_at
  from public.cards c
  left join public.user_card_review_stats s
    on s.card_id = c.id and s.user_id = p_user
  where c.deck_id = p_deck
  order by
    coalesce(s.accuracy_rate, 0) asc,      -- lowest accuracy first
    coalesce(s.last_reviewed_at, now() - interval '10 days') asc,  -- oldest reviews first
    random()                               -- randomize within ties
  limit p_limit;
$$;


ALTER FUNCTION "public"."next_cards_for_user"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."protect_subscription_tier"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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


ALTER FUNCTION "public"."protect_subscription_tier"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."protect_subscription_tier_insert"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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


ALTER FUNCTION "public"."protect_subscription_tier_insert"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."recompute_all_progress"("p_user" "uuid") RETURNS "void"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
declare r record;
begin
  for r in
    with deck_base as (
      select d.id,
             coalesce(d.order_index,
                      row_number() over (order by d.created_at nulls last, d.title nulls last, d.id)) as computed_order
      from public.decks d
    )
    select id from deck_base order by computed_order
  loop
    perform public.recompute_deck_progress(p_user => p_user, p_deck => r.id);
  end loop;

  -- ensure first deck unlocked
  with deck_base as (
    select d.id,
           coalesce(d.order_index,
                    row_number() over (order by d.created_at nulls last, d.title nulls last, d.id)) as computed_order
    from public.decks d
  ),
  first_deck as (
    select id from deck_base order by computed_order limit 1
  )
  update public.user_deck_progress udp
     set unlocked = true
    from first_deck fd
   where udp.user_id = p_user
     and udp.deck_id = fd.id;
end;
$$;


ALTER FUNCTION "public"."recompute_all_progress"("p_user" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") RETURNS "void"
    LANGUAGE "sql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  -- Placeholder: Progress is computed dynamically in get_decks_with_progress,
  -- so there is nothing to persist here yet.
  -- This exists so record_card_review() can safely call it.
  select 1;
$$;


ALTER FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") RETURNS "void"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
declare
  v_attempts int;
  v_correct int;
  v_avg numeric;
  v_total int;
  v_touched int;
  v_threshold numeric;
  v_unlocked bool;
begin
  select count(*),
         coalesce(sum(case when is_correct then 1 else 0 end),0),
         coalesce(avg(coalesce(score, case when is_correct then 1.0 else 0.0 end)),0)
    into v_attempts, v_correct, v_avg
  from public.card_reviews cr
  join public.cards ca on ca.id = cr.card_id
  where cr.user_id = p_user
    and ca.deck_id = p_deck;

  select total_cards into v_total
  from public.deck_card_counts where deck_id = p_deck;

  select count(distinct cr.card_id) into v_touched
  from public.card_reviews cr
  join public.cards ca on ca.id = cr.card_id
  where cr.user_id = p_user and ca.deck_id = p_deck;

  select unlock_threshold into v_threshold
  from public.decks where id = p_deck;

  v_unlocked := (v_avg >= coalesce(v_threshold, 0.80));

  insert into public.user_deck_progress (user_id, deck_id, attempts, correct, avg_score, completion_pct, unlocked, last_updated)
  values (p_user, p_deck, coalesce(v_attempts,0), coalesce(v_correct,0), coalesce(v_avg,0),
          case when coalesce(v_total,0) > 0 then (coalesce(v_touched,0)::numeric / v_total) else 0 end,
          v_unlocked, now())
  on conflict (user_id, deck_id) do update
    set attempts = excluded.attempts,
        correct = excluded.correct,
        avg_score = excluded.avg_score,
        completion_pct = excluded.completion_pct,
        unlocked = excluded.unlocked,
        last_updated = now();
end;
$$;


ALTER FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_ease DOUBLE PRECISION;
    v_interval INT;
    v_next_review TIMESTAMPTZ;
BEGIN
    -- Get existing values or use defaults
    SELECT COALESCE(cr.ease_factor, 2.5), COALESCE(cr.interval_days, 1)
    INTO v_ease, v_interval
    FROM card_reviews cr
    WHERE cr.user_id = p_user AND cr.card_id = p_card;
    
    IF NOT FOUND THEN
        v_ease := 2.5;
        v_interval := 1;
    END IF;
    
    -- SM-2 algorithm
    v_ease := v_ease + (0.1 - (5 - p_quality) * (0.08 + (5 - p_quality) * 0.02));
    IF v_ease < 1.3 THEN v_ease := 1.3; END IF;
    
    IF p_quality < 3 THEN
        v_interval := 1;
    ELSE
        IF v_interval = 1 THEN
            v_interval := 6;
        ELSE
            v_interval := CEIL(v_interval * v_ease)::INT;
        END IF;
    END IF;
    
    v_next_review := NOW() + (v_interval || ' days')::INTERVAL;
    
    -- Upsert the review
    INSERT INTO card_reviews (user_id, card_id, quality, reviewed_at, next_review, ease_factor, interval_days)
    VALUES (p_user, p_card, p_quality, NOW(), v_next_review, v_ease, v_interval)
    ON CONFLICT (user_id, card_id) DO UPDATE SET
        quality = p_quality,
        reviewed_at = NOW(),
        next_review = v_next_review,
        ease_factor = v_ease,
        interval_days = v_interval;
    
    RETURN json_build_object(
        'success', true,
        'next_review', v_next_review,
        'interval_days', v_interval
    );
END;
$$;


ALTER FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."redeem_promo_code"("p_code" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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


ALTER FUNCTION "public"."redeem_promo_code"("p_code" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    -- Delete all card reviews for this user and deck
    DELETE FROM card_reviews
    WHERE user_id = p_user
    AND card_id IN (
        SELECT id FROM cards WHERE deck_id = p_deck
    );
    
    -- Also reset user_deck_progress if that table exists
    -- This is wrapped in an exception handler in case the table doesn't exist
    BEGIN
        UPDATE user_deck_progress
        SET 
            cards_studied = 0,
            cards_mastered = 0,
            last_studied_at = NULL,
            updated_at = NOW()
        WHERE user_id = p_user AND deck_id = p_deck;
    EXCEPTION WHEN undefined_table THEN
        -- Table doesn't exist, skip
        NULL;
    END;
END;
$$;


ALTER FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
    -- Delete layer progress
    DELETE FROM layer_progress WHERE user_id = p_user_id;
    
    -- Delete café sessions
    DELETE FROM cafe_sessions WHERE user_id = p_user_id;
    
    -- Reset user stats
    UPDATE user_stats SET
        total_xp = 0,
        current_level = 1,
        current_streak = 0,
        longest_streak = 0,
        last_study_date = NULL,
        last_streak_date = NULL,
        total_cards_reviewed = 0,
        total_cards_correct = 0,
        total_sessions = 0,
        total_study_time_seconds = 0,
        placement_level = 'L0',
        updated_at = NOW()
    WHERE user_id = p_user_id;
    
    -- Clear sync queue
    DELETE FROM sync_queue WHERE user_id = p_user_id;
    
    RETURN jsonb_build_object('success', true, 'message', 'Progress reset successfully');
END;
$$;


ALTER FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."safe_jsonb"("p_text" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" IMMUTABLE
    SET "search_path" TO 'public'
    AS $$
begin
  return p_text::jsonb;
exception
  when others then
    return null;
end;
$$;


ALTER FUNCTION "public"."safe_jsonb"("p_text" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text" DEFAULT 'beginner'::"text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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


ALTER FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."save_layer_progress"("p_user_id" "text", "p_layer_code" "text", "p_progress" "text", "p_card_index" "text" DEFAULT '0'::"text", "p_cards_correct" "text" DEFAULT '0'::"text", "p_cards_reviewed" "text" DEFAULT '0'::"text", "p_struggling_words" "text" DEFAULT '{}'::"text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_user_id UUID;
    v_progress DECIMAL;
    v_card_index INT;
    v_cards_correct INT;
    v_cards_reviewed INT;
    v_struggling_words TEXT[];
BEGIN
    -- Convert TEXT to proper types
    v_user_id := p_user_id::UUID;
    v_progress := p_progress::DECIMAL;
    v_card_index := COALESCE(NULLIF(p_card_index, '')::INT, 0);
    v_cards_correct := COALESCE(NULLIF(p_cards_correct, '')::INT, 0);
    v_cards_reviewed := COALESCE(NULLIF(p_cards_reviewed, '')::INT, 0);
    
    -- Parse struggling_words array
    IF p_struggling_words IS NULL OR p_struggling_words = '' OR p_struggling_words = '{}' THEN
        v_struggling_words := '{}';
    ELSE
        v_struggling_words := string_to_array(trim(both '{}' from p_struggling_words), ',');
    END IF;
    
    -- Upsert layer progress
    INSERT INTO layer_progress (user_id, layer_code, progress, card_index, cards_correct, cards_reviewed, struggling_words, updated_at)
    VALUES (v_user_id, p_layer_code, v_progress, v_card_index, v_cards_correct, v_cards_reviewed, v_struggling_words, NOW())
    ON CONFLICT (user_id, layer_code) 
    DO UPDATE SET 
        progress = GREATEST(layer_progress.progress, EXCLUDED.progress),
        card_index = EXCLUDED.card_index,
        cards_correct = EXCLUDED.cards_correct,
        cards_reviewed = EXCLUDED.cards_reviewed,
        struggling_words = EXCLUDED.struggling_words,
        updated_at = NOW();
        
    RAISE NOTICE 'Layer progress saved: user=%, layer=%, progress=%', v_user_id, p_layer_code, v_progress;
END;
$$;


ALTER FUNCTION "public"."save_layer_progress"("p_user_id" "text", "p_layer_code" "text", "p_progress" "text", "p_card_index" "text", "p_cards_correct" "text", "p_cards_reviewed" "text", "p_struggling_words" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."save_study_session"("p_user_id" "text", "p_layer_code" "text", "p_cards_reviewed" "text", "p_cards_correct" "text", "p_xp_earned" "text", "p_duration_seconds" "text", "p_score" "text" DEFAULT '0'::"text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_user_id UUID;
    v_cards_reviewed INT;
    v_cards_correct INT;
    v_xp_earned INT;
    v_duration_seconds INT;
    v_score INT;
    v_total_xp INT;
    v_current_level INT;
    v_current_streak INT;
    v_longest_streak INT;
    v_last_study DATE;
BEGIN
    -- Convert TEXT to proper types
    v_user_id := p_user_id::UUID;
    v_cards_reviewed := COALESCE(NULLIF(p_cards_reviewed, '')::INT, 0);
    v_cards_correct := COALESCE(NULLIF(p_cards_correct, '')::INT, 0);
    v_xp_earned := COALESCE(NULLIF(p_xp_earned, '')::INT, 0);
    v_duration_seconds := COALESCE(NULLIF(p_duration_seconds, '')::INT, 0);
    v_score := COALESCE(NULLIF(p_score, '')::INT, 0);
    
    -- Get or create user progress
    INSERT INTO user_progress (user_id, total_xp, current_level, current_streak, longest_streak)
    VALUES (v_user_id, 0, 1, 0, 0)
    ON CONFLICT (user_id) DO NOTHING;
    
    -- Get current values
    SELECT total_xp, current_level, current_streak, longest_streak, last_study_date
    INTO v_total_xp, v_current_level, v_current_streak, v_longest_streak, v_last_study
    FROM user_progress WHERE user_id = v_user_id;
    
    -- Update XP
    v_total_xp := COALESCE(v_total_xp, 0) + v_xp_earned;
    
    -- Calculate level (100 XP per level)
    v_current_level := GREATEST(1, (v_total_xp / 100) + 1);
    
    -- Update streak
    IF v_last_study IS NULL OR v_last_study < CURRENT_DATE - INTERVAL '1 day' THEN
        v_current_streak := 1;
    ELSIF v_last_study < CURRENT_DATE THEN
        v_current_streak := COALESCE(v_current_streak, 0) + 1;
    END IF;
    
    v_longest_streak := GREATEST(COALESCE(v_longest_streak, 0), v_current_streak);
    
    -- Update user progress
    UPDATE user_progress SET
        total_xp = v_total_xp,
        current_level = v_current_level,
        current_streak = v_current_streak,
        longest_streak = v_longest_streak,
        last_study_date = CURRENT_DATE,
        total_cards_reviewed = COALESCE(total_cards_reviewed, 0) + v_cards_reviewed,
        total_cards_correct = COALESCE(total_cards_correct, 0) + v_cards_correct,
        total_sessions = COALESCE(total_sessions, 0) + 1,
        total_study_time_seconds = COALESCE(total_study_time_seconds, 0) + v_duration_seconds,
        updated_at = NOW()
    WHERE user_id = v_user_id;
    
    RAISE NOTICE 'Session saved: user=%, xp=%, level=%', v_user_id, v_total_xp, v_current_level;
    
    -- Return result
    RETURN json_build_object(
        'total_xp', v_total_xp,
        'current_level', v_current_level,
        'current_streak', v_current_streak,
        'longest_streak', v_longest_streak,
        'xp_earned_this_session', v_xp_earned
    );
END;
$$;


ALTER FUNCTION "public"."save_study_session"("p_user_id" "text", "p_layer_code" "text", "p_cards_reviewed" "text", "p_cards_correct" "text", "p_xp_earned" "text", "p_duration_seconds" "text", "p_score" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_membership"("target_email" "text", "new_tier" "text", "expires_at" timestamp with time zone DEFAULT NULL::timestamp with time zone) RETURNS TABLE("user_id" "uuid", "email" "text", "subscription_tier" "text", "subscription_expires_at" timestamp with time zone)
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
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


ALTER FUNCTION "public"."set_membership"("target_email" "text", "new_tier" "text", "expires_at" timestamp with time zone) OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_updated_at_column"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."update_updated_at_column"() OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."user_stats" (
    "user_id" "uuid" NOT NULL,
    "total_xp" integer DEFAULT 0,
    "streak_days" integer DEFAULT 0,
    "longest_streak" integer DEFAULT 0,
    "last_activity" timestamp with time zone,
    "last_streak_date" "date",
    "placement_level" "text" DEFAULT 'L0'::"text",
    "has_completed_placement" boolean DEFAULT false,
    "total_sessions" integer DEFAULT 0,
    "total_cards_studied" integer DEFAULT 0,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "user_stats_longest_streak_check" CHECK (("longest_streak" >= 0)),
    CONSTRAINT "user_stats_streak_days_check" CHECK (("streak_days" >= 0)),
    CONSTRAINT "user_stats_total_xp_check" CHECK (("total_xp" >= 0))
);


ALTER TABLE "public"."user_stats" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer DEFAULT 0, "p_cards_studied" integer DEFAULT 0) RETURNS "public"."user_stats"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    result user_stats;
    current_date_val DATE := CURRENT_DATE;
    last_date DATE;
    new_streak INT;
BEGIN
    -- Get current last_streak_date
    SELECT last_streak_date INTO last_date 
    FROM user_stats 
    WHERE user_id = p_user_id;
    
    -- Calculate new streak
    IF last_date IS NULL THEN
        new_streak := 1;
    ELSIF last_date = current_date_val THEN
        -- Same day, no change to streak
        new_streak := NULL; -- Will keep existing
    ELSIF last_date = current_date_val - INTERVAL '1 day' THEN
        -- Consecutive day, increment streak
        new_streak := -1; -- Signal to increment
    ELSE
        -- Streak broken, reset to 1
        new_streak := 1;
    END IF;
    
    INSERT INTO user_stats (
        user_id, total_xp, streak_days, last_activity, 
        last_streak_date, total_sessions, total_cards_studied
    )
    VALUES (
        p_user_id, p_xp_delta, 1, NOW(), 
        current_date_val, 1, p_cards_studied
    )
    ON CONFLICT (user_id) 
    DO UPDATE SET
        total_xp = user_stats.total_xp + p_xp_delta,
        streak_days = CASE 
            WHEN new_streak = -1 THEN user_stats.streak_days + 1
            WHEN new_streak IS NOT NULL THEN new_streak
            ELSE user_stats.streak_days
        END,
        longest_streak = GREATEST(
            user_stats.longest_streak,
            CASE 
                WHEN new_streak = -1 THEN user_stats.streak_days + 1
                WHEN new_streak IS NOT NULL THEN new_streak
                ELSE user_stats.streak_days
            END
        ),
        last_activity = NOW(),
        last_streak_date = current_date_val,
        total_sessions = user_stats.total_sessions + 1,
        total_cards_studied = user_stats.total_cards_studied + p_cards_studied
    RETURNING * INTO result;
    
    RETURN result;
END;
$$;


ALTER FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer, "p_cards_studied" integer) OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."layer_progress" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "layer_code" "text" NOT NULL,
    "progress" numeric DEFAULT 0,
    "card_index" integer DEFAULT 0,
    "struggling_words" "text"[] DEFAULT '{}'::"text"[],
    "xp_earned" integer DEFAULT 0,
    "total_cards" integer DEFAULT 0,
    "correct_cards" integer DEFAULT 0,
    "completed_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "cards_correct" integer DEFAULT 0,
    "cards_reviewed" integer DEFAULT 0,
    "cafe_completed" boolean DEFAULT false,
    "cafe_words_used" "text"[] DEFAULT '{}'::"text"[],
    "lesson_completed" boolean DEFAULT false NOT NULL,
    CONSTRAINT "layer_progress_card_index_check" CHECK (("card_index" >= 0)),
    CONSTRAINT "layer_progress_progress_check" CHECK ((("progress" >= (0)::numeric) AND ("progress" <= (1)::numeric))),
    CONSTRAINT "layer_progress_xp_earned_check" CHECK (("xp_earned" >= 0))
);


ALTER TABLE "public"."layer_progress" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer DEFAULT 0, "p_correct_cards" integer DEFAULT 0) RETURNS "public"."layer_progress"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    result layer_progress;
BEGIN
    INSERT INTO layer_progress (
        user_id, layer_code, progress, card_index, 
        struggling_words, xp_earned, total_cards, correct_cards,
        completed_at
    )
    VALUES (
        p_user_id, p_layer_code, p_progress, p_card_index,
        p_struggling_words, p_xp_earned, p_total_cards, p_correct_cards,
        CASE WHEN p_progress >= 0.9 THEN NOW() ELSE NULL END
    )
    ON CONFLICT (user_id, layer_code) 
    DO UPDATE SET
        progress = GREATEST(layer_progress.progress, EXCLUDED.progress),
        card_index = EXCLUDED.card_index,
        struggling_words = EXCLUDED.struggling_words,
        xp_earned = layer_progress.xp_earned + EXCLUDED.xp_earned,
        total_cards = EXCLUDED.total_cards,
        correct_cards = EXCLUDED.correct_cards,
        completed_at = CASE 
            WHEN EXCLUDED.progress >= 0.9 AND layer_progress.completed_at IS NULL 
            THEN NOW() 
            ELSE layer_progress.completed_at 
        END
    RETURNING * INTO result;
    
    RETURN result;
END;
$$;


ALTER FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer, "p_correct_cards" integer) OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."app_strings" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "key" "text" NOT NULL,
    "language_code" "text" NOT NULL,
    "value" "text" NOT NULL,
    "category" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."app_strings" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."assessment_translations" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "english_text" "text" NOT NULL,
    "language_code" "text" NOT NULL,
    "translated_text" "text" NOT NULL,
    "category" "text",
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."assessment_translations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."cafe_sessions" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "layer_code" "text" NOT NULL,
    "started_at" timestamp with time zone DEFAULT "now"(),
    "ended_at" timestamp with time zone,
    "words_required" "text"[] DEFAULT '{}'::"text"[],
    "words_used" "text"[] DEFAULT '{}'::"text"[],
    "words_helped" "text"[] DEFAULT '{}'::"text"[],
    "success_rate" numeric,
    "conversation_history" "jsonb" DEFAULT '[]'::"jsonb",
    "message_count" integer DEFAULT 0,
    "status" "text" DEFAULT 'in_progress'::"text",
    "tutor_feedback" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    CONSTRAINT "cafe_sessions_status_check" CHECK (("status" = ANY (ARRAY['in_progress'::"text", 'completed'::"text", 'abandoned'::"text", 'passed'::"text"]))),
    CONSTRAINT "cafe_sessions_success_rate_check" CHECK ((("success_rate" >= (0)::numeric) AND ("success_rate" <= (1)::numeric)))
);


ALTER TABLE "public"."cafe_sessions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."card_localizations" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "card_id" "uuid" NOT NULL,
    "language_id" "uuid" NOT NULL,
    "front" "jsonb" NOT NULL,
    "back" "jsonb" NOT NULL,
    "audio_urls" "jsonb" DEFAULT '[]'::"jsonb",
    "asr_hints" "jsonb" DEFAULT '[]'::"jsonb",
    "metadata" "jsonb" DEFAULT '{}'::"jsonb"
);


ALTER TABLE "public"."card_localizations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."card_memory" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "card_id" "text" NOT NULL,
    "layer_code" "text" NOT NULL,
    "target_phrase" "text" NOT NULL,
    "base_phrase" "text" NOT NULL,
    "tutor_final_score" numeric(5,4) DEFAULT 0 NOT NULL,
    "word_match_score" numeric(5,4) DEFAULT 0 NOT NULL,
    "pronunciation_score" numeric(5,4) DEFAULT 0 NOT NULL,
    "user_perceived_ease" "text" DEFAULT 'moderate'::"text" NOT NULL,
    "is_mastered" boolean DEFAULT false NOT NULL,
    "spoke_before_reveal" boolean DEFAULT false NOT NULL,
    "processing_time_ms" bigint DEFAULT 0 NOT NULL,
    "confidence_mismatch" "text",
    "timestamp" timestamp with time zone DEFAULT "now"() NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."card_memory" OWNER TO "postgres";


COMMENT ON TABLE "public"."card_memory" IS 'Stores card study history for tutor memory and progress persistence';



CREATE TABLE IF NOT EXISTS "public"."card_reviews" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "card_id" "uuid" NOT NULL,
    "quality" smallint DEFAULT 0,
    "ease_factor" numeric DEFAULT 2.5 NOT NULL,
    "interval_days" integer DEFAULT 1 NOT NULL,
    "due_date" "date" DEFAULT (("now"())::"date" + 1) NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "is_correct" boolean DEFAULT false NOT NULL,
    "reviewed_at" timestamp with time zone DEFAULT "now"(),
    "score" numeric,
    "pronunciation_score" numeric,
    "next_review" timestamp with time zone,
    CONSTRAINT "card_reviews_quality_check" CHECK ((("quality" >= 0) AND ("quality" <= 5)))
);


ALTER TABLE "public"."card_reviews" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."card_translations" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "card_id" "uuid" NOT NULL,
    "base_language_code" "text" NOT NULL,
    "translated_text" "text" NOT NULL,
    "confidence_score" numeric(3,2) DEFAULT 1.0,
    "is_verified" boolean DEFAULT false,
    "translation_source" "text" DEFAULT 'claude'::"text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."card_translations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."cards" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "deck_id" "uuid" NOT NULL,
    "owner_id" "uuid",
    "level" "public"."card_level" DEFAULT 'word'::"public"."card_level" NOT NULL,
    "front" "text" NOT NULL,
    "back" "text" NOT NULL,
    "audio_url" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "concept_id" "uuid",
    "is_template" boolean DEFAULT true,
    "layer_id" "uuid",
    "prompt" "text",
    "answer" "text",
    "audio_path" "text",
    "sort_order" integer DEFAULT 0,
    "layer" integer,
    "pronunciation" "text",
    "difficulty" integer DEFAULT 1
);


ALTER TABLE "public"."cards" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."concepts" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "base_key" "text" NOT NULL,
    "topic" "text",
    "metadata" "jsonb" DEFAULT '{}'::"jsonb",
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."concepts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."curriculum_layers" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "layer_code" "text" NOT NULL,
    "layer_name" "text" NOT NULL,
    "layer_description" "text",
    "layer_group" "text",
    "sort_order" integer NOT NULL,
    "prerequisite_layer" "text",
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."curriculum_layers" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."custom_phrases" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "front" "text" NOT NULL,
    "back" "text" NOT NULL,
    "added_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."custom_phrases" OWNER TO "postgres";


COMMENT ON TABLE "public"."custom_phrases" IS 'User-added phrases (front = base language, back = target). One row per phrase; scoped by user_id so each profile has its own list.';



CREATE TABLE IF NOT EXISTS "public"."decks" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "owner_id" "uuid",
    "language_code" "text" DEFAULT 'es'::"text" NOT NULL,
    "title" "text" NOT NULL,
    "description" "text",
    "is_public" boolean DEFAULT false NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "slug" "text",
    "name" "text",
    "order_index" integer,
    "code" "text",
    "unlock_threshold" numeric DEFAULT 0.80 NOT NULL,
    "base_lang" "text",
    "target_lang" "text",
    "is_generated" boolean DEFAULT false NOT NULL,
    "is_main_deck" boolean DEFAULT false,
    "level_code" "text",
    "track_id" "text",
    "order_in_track" integer,
    "sort_order" integer DEFAULT 0,
    "required_progress" double precision DEFAULT 0.9,
    "layer_code" "text",
    "base_language" "text",
    "target_language" "text"
);


ALTER TABLE "public"."decks" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."deck_card_counts" WITH ("security_invoker"='true') AS
 SELECT "d"."id" AS "deck_id",
    ("count"("c"."id"))::integer AS "total_cards"
   FROM ("public"."decks" "d"
     LEFT JOIN "public"."cards" "c" ON (("c"."deck_id" = "d"."id")))
  GROUP BY "d"."id";


ALTER VIEW "public"."deck_card_counts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."fluency_snapshots" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "score" integer NOT NULL,
    "level" "text",
    "recorded_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "fluency_snapshots_score_check" CHECK ((("score" >= 0) AND ("score" <= 100)))
);


ALTER TABLE "public"."fluency_snapshots" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."languages" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "code" "text" NOT NULL,
    "name" "text" NOT NULL,
    "script" "text",
    "rtl" boolean DEFAULT false,
    "tts_voice" "text",
    "asr_model" "text",
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."languages" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."layers" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "deck_id" "uuid" NOT NULL,
    "label" "text" NOT NULL,
    "order_index" integer DEFAULT 0 NOT NULL,
    "code" "text",
    "title" "text",
    "description" "text",
    "position" integer
);


ALTER TABLE "public"."layers" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."learner_profiles" (
    "user_id" "uuid" NOT NULL,
    "profile" "jsonb" DEFAULT '{}'::"jsonb" NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."learner_profiles" OWNER TO "postgres";


COMMENT ON TABLE "public"."learner_profiles" IS 'Per-user LearnerProfile (insights, style, immersion_level, pace, struggles, interests, stats). See supabase/functions/ai-tutor/CONTRACT.md.';



CREATE TABLE IF NOT EXISTS "public"."lesson_plans_cache" (
    "cache_key" "text" NOT NULL,
    "layer_code" "text",
    "base_lang" "text",
    "target_lang" "text",
    "region" "text",
    "immersion_bucket" integer,
    "plan" "jsonb",
    "verified" boolean,
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."lesson_plans_cache" OWNER TO "postgres";


COMMENT ON TABLE "public"."lesson_plans_cache" IS 'ai-tutor lesson_plan cache keyed by sha256(version|layer|base|target|region|bucket|cards hash|scenario). Service role only.';



CREATE TABLE IF NOT EXISTS "public"."placement_translations" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "english_text" "text" NOT NULL,
    "language_code" "text" NOT NULL,
    "translated_text" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."placement_translations" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "id" "uuid" NOT NULL,
    "email" "text",
    "display_name" "text",
    "avatar_url" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "level_code" "text",
    "track_id" "text",
    "age_profile" "text" DEFAULT 'adult'::"text",
    "has_completed_placement" boolean DEFAULT false,
    "placement_level" "text" DEFAULT '1a'::"text",
    "target_language" "text" DEFAULT 'es'::"text",
    "base_language" "text" DEFAULT 'en'::"text",
    "base_language_name" "text" DEFAULT 'English'::"text",
    "target_language_name" "text" DEFAULT 'Spanish'::"text",
    "subscription_tier" "text" DEFAULT 'free'::"text" NOT NULL,
    "subscription_expires_at" timestamp with time zone,
    "subscription_product_id" "text",
    "subscription_original_transaction_id" "text",
    "tutor_personality_id" "text",
    "learning_pace" "text",
    "store_tier" "text" DEFAULT 'free'::"text" NOT NULL,
    "store_expires_at" timestamp with time zone,
    "store_product_id" "text",
    "store_original_transaction_id" "text",
    "store_verified_at" timestamp with time zone,
    CONSTRAINT "profiles_learning_pace_check" CHECK ((("learning_pace" IS NULL) OR ("learning_pace" = ANY (ARRAY['explorer'::"text", 'committed'::"text", 'focused'::"text"])))),
    CONSTRAINT "profiles_store_tier_check" CHECK (("store_tier" = ANY (ARRAY['free'::"text", 'pro'::"text", 'premium'::"text"]))),
    CONSTRAINT "profiles_subscription_tier_check" CHECK (("subscription_tier" = ANY (ARRAY['free'::"text", 'pro'::"text", 'premium'::"text"]))),
    CONSTRAINT "profiles_tutor_personality_id_check" CHECK ((("tutor_personality_id" IS NULL) OR ("tutor_personality_id" = ANY (ARRAY['friendly'::"text", 'direct'::"text", 'playful'::"text", 'calm'::"text", 'business'::"text"]))))
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


COMMENT ON COLUMN "public"."profiles"."subscription_tier" IS 'Server-granted membership: free | pro | premium. App takes max(this, Apple purchase).';



COMMENT ON COLUMN "public"."profiles"."subscription_expires_at" IS 'Optional expiry for a server grant. NULL = never expires. Past = treated as free by set_membership reads.';



COMMENT ON COLUMN "public"."profiles"."tutor_personality_id" IS 'Chosen tutor: friendly (Sofia) | direct (George) | playful (Kayla) | calm (Claudia) | business (Fred).';



COMMENT ON COLUMN "public"."profiles"."learning_pace" IS 'Goal Station pace: explorer | committed | focused.';



COMMENT ON COLUMN "public"."profiles"."store_tier" IS 'Tier bought via the App Store, verified server-side (verify-purchase). Effective tier = max(subscription_tier, store_tier), each honouring its own expiry.';



CREATE TABLE IF NOT EXISTS "public"."promo_codes" (
    "code" "text" NOT NULL,
    "tier" "text" NOT NULL,
    "duration_days" integer,
    "max_redemptions" integer,
    "redeemed_count" integer DEFAULT 0 NOT NULL,
    "expires_at" timestamp with time zone,
    "active" boolean DEFAULT true NOT NULL,
    "note" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "promo_codes_code_check" CHECK ((("code" = "upper"("code")) AND (("length"("code") >= 4) AND ("length"("code") <= 40)))),
    CONSTRAINT "promo_codes_duration_days_check" CHECK ((("duration_days" IS NULL) OR ("duration_days" > 0))),
    CONSTRAINT "promo_codes_max_redemptions_check" CHECK ((("max_redemptions" IS NULL) OR ("max_redemptions" > 0))),
    CONSTRAINT "promo_codes_tier_check" CHECK (("tier" = ANY (ARRAY['pro'::"text", 'premium'::"text"])))
);


ALTER TABLE "public"."promo_codes" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."promo_redemptions" (
    "code" "text" NOT NULL,
    "user_id" "uuid" NOT NULL,
    "redeemed_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."promo_redemptions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."study_sessions" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "deck_id" "uuid",
    "cards_reviewed" integer DEFAULT 0 NOT NULL,
    "cards_correct" integer DEFAULT 0 NOT NULL,
    "xp_earned" integer DEFAULT 0 NOT NULL,
    "duration_seconds" integer DEFAULT 0 NOT NULL,
    "accuracy" numeric(5,4) GENERATED ALWAYS AS (
CASE
    WHEN ("cards_reviewed" > 0) THEN (("cards_correct")::numeric / ("cards_reviewed")::numeric)
    ELSE (0)::numeric
END) STORED,
    "started_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "ended_at" timestamp with time zone DEFAULT "now"(),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."study_sessions" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."sync_queue" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "operation_type" "text" NOT NULL,
    "payload" "jsonb" NOT NULL,
    "retry_count" integer DEFAULT 0,
    "last_error" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "processed_at" timestamp with time zone,
    CONSTRAINT "sync_queue_operation_type_check" CHECK (("operation_type" = ANY (ARRAY['layer_progress'::"text", 'user_stats'::"text", 'cafe_session'::"text"])))
);


ALTER TABLE "public"."sync_queue" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."tutor_memory" (
    "id" "uuid" DEFAULT "extensions"."uuid_generate_v4"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "student_name" "text",
    "interests" "text"[] DEFAULT '{}'::"text"[],
    "occupation" "text",
    "learning_goals" "text"[] DEFAULT '{}'::"text"[],
    "weak_areas" "text"[] DEFAULT '{}'::"text"[],
    "strong_areas" "text"[] DEFAULT '{}'::"text"[],
    "personal_notes" "jsonb" DEFAULT '{}'::"jsonb",
    "session_count" integer DEFAULT 0,
    "last_session_date" timestamp with time zone,
    "last_session_summary" "text",
    "preferred_topics" "text"[] DEFAULT '{}'::"text"[],
    "conversation_highlights" "text"[] DEFAULT '{}'::"text"[],
    "family_info" "text",
    "location" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"()
);


ALTER TABLE "public"."tutor_memory" OWNER TO "postgres";


COMMENT ON TABLE "public"."tutor_memory" IS 'Per-user tutor/Café memory; app upserts on conflict user_id.';



CREATE TABLE IF NOT EXISTS "public"."usage_daily" (
    "user_id" "uuid" NOT NULL,
    "day" "date" DEFAULT (("now"() AT TIME ZONE 'utc'::"text"))::"date" NOT NULL,
    "kind" "text" NOT NULL,
    "used" integer DEFAULT 0 NOT NULL
);


ALTER TABLE "public"."usage_daily" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."user_card_review_stats" WITH ("security_invoker"='true') AS
 SELECT "c"."id" AS "card_id",
    "c"."deck_id",
    "r"."user_id",
    "count"("r".*) AS "total_reviews",
    (("sum"(
        CASE
            WHEN "r"."is_correct" THEN 1
            ELSE 0
        END))::double precision / (GREATEST("count"("r".*), (1)::bigint))::double precision) AS "accuracy_rate",
    "max"("r"."created_at") AS "last_reviewed_at"
   FROM ("public"."cards" "c"
     LEFT JOIN "public"."card_reviews" "r" ON (("r"."card_id" = "c"."id")))
  GROUP BY "c"."id", "c"."deck_id", "r"."user_id";


ALTER VIEW "public"."user_card_review_stats" OWNER TO "postgres";


CREATE OR REPLACE VIEW "public"."user_card_stats" WITH ("security_invoker"='true') AS
 WITH "base" AS (
         SELECT "cr"."user_id",
            "cr"."card_id",
            ("count"(*))::integer AS "attempts",
            ("sum"(
                CASE
                    WHEN "cr"."is_correct" THEN 1
                    ELSE 0
                END))::integer AS "correct_count",
            ("sum"(
                CASE
                    WHEN "cr"."is_correct" THEN 0
                    ELSE 1
                END))::integer AS "incorrect_count",
            "max"("cr"."reviewed_at") AS "last_reviewed_at"
           FROM "public"."card_reviews" "cr"
          GROUP BY "cr"."user_id", "cr"."card_id"
        ), "recent" AS (
         SELECT "cr"."user_id",
            "cr"."card_id",
            "avg"(
                CASE
                    WHEN "cr"."is_correct" THEN 1.0
                    ELSE 0.0
                END) AS "last10_accuracy"
           FROM ( SELECT "cr_1"."id",
                    "cr_1"."user_id",
                    "cr_1"."card_id",
                    "cr_1"."quality",
                    "cr_1"."ease_factor",
                    "cr_1"."interval_days",
                    "cr_1"."due_date",
                    "cr_1"."created_at",
                    "cr_1"."is_correct",
                    "cr_1"."reviewed_at",
                    "row_number"() OVER (PARTITION BY "cr_1"."user_id", "cr_1"."card_id" ORDER BY "cr_1"."reviewed_at" DESC) AS "rn"
                   FROM "public"."card_reviews" "cr_1") "cr"
          WHERE ("cr"."rn" <= 10)
          GROUP BY "cr"."user_id", "cr"."card_id"
        ), "ema" AS (
         SELECT "x"."user_id",
            "x"."card_id",
            ("sum"((
                CASE
                    WHEN "x"."is_correct" THEN 1.0
                    ELSE 0.0
                END * "pow"(0.7, (("x"."rn" - 1))::numeric))) / NULLIF("sum"("pow"(0.7, (("x"."rn" - 1))::numeric)), (0)::numeric)) AS "ema_accuracy"
           FROM ( SELECT "cr"."id",
                    "cr"."user_id",
                    "cr"."card_id",
                    "cr"."quality",
                    "cr"."ease_factor",
                    "cr"."interval_days",
                    "cr"."due_date",
                    "cr"."created_at",
                    "cr"."is_correct",
                    "cr"."reviewed_at",
                    "row_number"() OVER (PARTITION BY "cr"."user_id", "cr"."card_id" ORDER BY "cr"."reviewed_at" DESC) AS "rn"
                   FROM "public"."card_reviews" "cr") "x"
          GROUP BY "x"."user_id", "x"."card_id"
        )
 SELECT "b"."user_id",
    "b"."card_id",
    "b"."attempts",
    "b"."correct_count",
    "b"."incorrect_count",
    "b"."last_reviewed_at",
    (EXTRACT(epoch FROM ("now"() - "b"."last_reviewed_at")) / 86400.0) AS "days_since_review",
    ((("b"."correct_count")::numeric / (NULLIF("b"."attempts", 0))::numeric))::double precision AS "lifetime_accuracy",
    COALESCE(("r"."last10_accuracy")::double precision, ((("b"."correct_count")::numeric / (NULLIF("b"."attempts", 0))::numeric))::double precision) AS "last10_accuracy",
    COALESCE(("e"."ema_accuracy")::double precision, ((("b"."correct_count")::numeric / (NULLIF("b"."attempts", 0))::numeric))::double precision) AS "ema_accuracy"
   FROM (("base" "b"
     LEFT JOIN "recent" "r" ON ((("r"."user_id" = "b"."user_id") AND ("r"."card_id" = "b"."card_id"))))
     LEFT JOIN "ema" "e" ON ((("e"."user_id" = "b"."user_id") AND ("e"."card_id" = "b"."card_id"))));


ALTER VIEW "public"."user_card_stats" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."user_card_stats_cache" (
    "user_id" "uuid" NOT NULL,
    "card_id" "uuid" NOT NULL,
    "attempts" integer DEFAULT 0 NOT NULL,
    "correct_count" integer DEFAULT 0 NOT NULL,
    "last_reviewed_at" timestamp with time zone,
    "ema_accuracy" double precision
);


ALTER TABLE "public"."user_card_stats_cache" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."user_deck_progress" (
    "user_id" "uuid" NOT NULL,
    "deck_id" "uuid" NOT NULL,
    "attempts" integer DEFAULT 0 NOT NULL,
    "correct" integer DEFAULT 0 NOT NULL,
    "avg_score" numeric DEFAULT 0 NOT NULL,
    "completion_pct" numeric DEFAULT 0 NOT NULL,
    "unlocked" boolean DEFAULT false NOT NULL,
    "last_updated" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."user_deck_progress" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."user_progress" (
    "user_id" "uuid" NOT NULL,
    "xp" integer DEFAULT 0 NOT NULL,
    "streak_days" integer DEFAULT 0 NOT NULL,
    "last_activity_date" "date",
    "badges" "jsonb" DEFAULT '[]'::"jsonb" NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "total_xp" integer DEFAULT 0 NOT NULL,
    "current_level" integer DEFAULT 1 NOT NULL,
    "current_streak" integer DEFAULT 0 NOT NULL,
    "longest_streak" integer DEFAULT 0 NOT NULL,
    "last_study_date" "date",
    "total_cards_reviewed" integer DEFAULT 0 NOT NULL,
    "total_cards_correct" integer DEFAULT 0 NOT NULL,
    "total_sessions" integer DEFAULT 0 NOT NULL,
    "total_study_time_seconds" integer DEFAULT 0 NOT NULL,
    "placement_level" "text" DEFAULT '1a'::"text",
    "fluency_score" integer DEFAULT 0,
    "fluency_level" "text" DEFAULT 'beginner'::"text",
    "last_fluency_calculated_at" timestamp with time zone
);


ALTER TABLE "public"."user_progress" OWNER TO "postgres";


COMMENT ON COLUMN "public"."user_progress"."fluency_score" IS '0-100 fluency score, computed from placement + layers + accuracy + café';



COMMENT ON COLUMN "public"."user_progress"."fluency_level" IS 'Label: beginner, elementary, pre_intermediate, intermediate, upper_intermediate, advanced, fluent';



COMMENT ON COLUMN "public"."user_progress"."last_fluency_calculated_at" IS 'When fluency was last recomputed';



CREATE OR REPLACE VIEW "public"."v_user_card_stats" WITH ("security_invoker"='true') AS
 SELECT "user_id",
    "card_id",
    ("count"(*))::integer AS "attempts",
    ("sum"(
        CASE
            WHEN "is_correct" THEN 1
            ELSE 0
        END))::integer AS "correct_count",
        CASE
            WHEN ("count"(*) > 0) THEN (("sum"(
            CASE
                WHEN "is_correct" THEN 1
                ELSE 0
            END))::double precision / ("count"(*))::double precision)
            ELSE NULL::double precision
        END AS "accuracy",
    "max"("created_at") AS "last_reviewed_at"
   FROM "public"."card_reviews" "r"
  GROUP BY "user_id", "card_id";


ALTER VIEW "public"."v_user_card_stats" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."vocabulary_progress" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "word_text" "text" NOT NULL,
    "base_text" "text",
    "layer_code" "text" NOT NULL,
    "first_used_at" timestamp with time zone DEFAULT "now"(),
    "last_used_at" timestamp with time zone DEFAULT "now"(),
    "times_used" integer DEFAULT 1,
    "last_session_id" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "times_practiced" integer DEFAULT 1,
    "last_practiced" timestamp with time zone,
    "session_id" "text",
    "was_used" boolean DEFAULT true
);


ALTER TABLE "public"."vocabulary_progress" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."xp_events" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "source" "text" NOT NULL,
    "amount" integer NOT NULL,
    "meta" "jsonb",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."xp_events" OWNER TO "postgres";


ALTER TABLE ONLY "public"."app_strings"
    ADD CONSTRAINT "app_strings_key_language_code_key" UNIQUE ("key", "language_code");



ALTER TABLE ONLY "public"."app_strings"
    ADD CONSTRAINT "app_strings_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."assessment_translations"
    ADD CONSTRAINT "assessment_translations_english_text_language_code_key" UNIQUE ("english_text", "language_code");



ALTER TABLE ONLY "public"."assessment_translations"
    ADD CONSTRAINT "assessment_translations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."cafe_sessions"
    ADD CONSTRAINT "cafe_sessions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."card_localizations"
    ADD CONSTRAINT "card_localizations_card_id_language_id_key" UNIQUE ("card_id", "language_id");



ALTER TABLE ONLY "public"."card_localizations"
    ADD CONSTRAINT "card_localizations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."card_memory"
    ADD CONSTRAINT "card_memory_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."card_reviews"
    ADD CONSTRAINT "card_reviews_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."card_reviews"
    ADD CONSTRAINT "card_reviews_user_card_unique" UNIQUE ("user_id", "card_id");



ALTER TABLE ONLY "public"."card_translations"
    ADD CONSTRAINT "card_translations_card_id_base_language_code_key" UNIQUE ("card_id", "base_language_code");



ALTER TABLE ONLY "public"."card_translations"
    ADD CONSTRAINT "card_translations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."cards"
    ADD CONSTRAINT "cards_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."concepts"
    ADD CONSTRAINT "concepts_base_key_key" UNIQUE ("base_key");



ALTER TABLE ONLY "public"."concepts"
    ADD CONSTRAINT "concepts_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."curriculum_layers"
    ADD CONSTRAINT "curriculum_layers_layer_code_key" UNIQUE ("layer_code");



ALTER TABLE ONLY "public"."curriculum_layers"
    ADD CONSTRAINT "curriculum_layers_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."custom_phrases"
    ADD CONSTRAINT "custom_phrases_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."decks"
    ADD CONSTRAINT "decks_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."fluency_snapshots"
    ADD CONSTRAINT "fluency_snapshots_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."languages"
    ADD CONSTRAINT "languages_code_key" UNIQUE ("code");



ALTER TABLE ONLY "public"."languages"
    ADD CONSTRAINT "languages_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."layer_progress"
    ADD CONSTRAINT "layer_progress_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."layer_progress"
    ADD CONSTRAINT "layer_progress_user_id_layer_code_key" UNIQUE ("user_id", "layer_code");



ALTER TABLE ONLY "public"."layer_progress"
    ADD CONSTRAINT "layer_progress_user_layer_unique" UNIQUE ("user_id", "layer_code");



ALTER TABLE ONLY "public"."layers"
    ADD CONSTRAINT "layers_deck_id_label_key" UNIQUE ("deck_id", "label");



ALTER TABLE ONLY "public"."layers"
    ADD CONSTRAINT "layers_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."learner_profiles"
    ADD CONSTRAINT "learner_profiles_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."lesson_plans_cache"
    ADD CONSTRAINT "lesson_plans_cache_pkey" PRIMARY KEY ("cache_key");



ALTER TABLE ONLY "public"."placement_translations"
    ADD CONSTRAINT "placement_translations_english_text_language_code_key" UNIQUE ("english_text", "language_code");



ALTER TABLE ONLY "public"."placement_translations"
    ADD CONSTRAINT "placement_translations_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_email_key" UNIQUE ("email");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."promo_codes"
    ADD CONSTRAINT "promo_codes_pkey" PRIMARY KEY ("code");



ALTER TABLE ONLY "public"."promo_redemptions"
    ADD CONSTRAINT "promo_redemptions_pkey" PRIMARY KEY ("code", "user_id");



ALTER TABLE ONLY "public"."study_sessions"
    ADD CONSTRAINT "study_sessions_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."sync_queue"
    ADD CONSTRAINT "sync_queue_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."tutor_memory"
    ADD CONSTRAINT "tutor_memory_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."tutor_memory"
    ADD CONSTRAINT "tutor_memory_user_id_key" UNIQUE ("user_id");



ALTER TABLE ONLY "public"."usage_daily"
    ADD CONSTRAINT "usage_daily_pkey" PRIMARY KEY ("user_id", "day", "kind");



ALTER TABLE ONLY "public"."user_card_stats_cache"
    ADD CONSTRAINT "user_card_stats_cache_pkey" PRIMARY KEY ("user_id", "card_id");



ALTER TABLE ONLY "public"."user_deck_progress"
    ADD CONSTRAINT "user_deck_progress_pkey" PRIMARY KEY ("user_id", "deck_id");



ALTER TABLE ONLY "public"."user_progress"
    ADD CONSTRAINT "user_progress_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."user_stats"
    ADD CONSTRAINT "user_stats_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."vocabulary_progress"
    ADD CONSTRAINT "vocabulary_progress_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."vocabulary_progress"
    ADD CONSTRAINT "vocabulary_progress_user_id_word_text_key" UNIQUE ("user_id", "word_text");



ALTER TABLE ONLY "public"."vocabulary_progress"
    ADD CONSTRAINT "vocabulary_progress_user_word_unique" UNIQUE ("user_id", "word_text");



ALTER TABLE ONLY "public"."xp_events"
    ADD CONSTRAINT "xp_events_pkey" PRIMARY KEY ("id");



CREATE INDEX "idx_app_strings_category" ON "public"."app_strings" USING "btree" ("category");



CREATE INDEX "idx_app_strings_key" ON "public"."app_strings" USING "btree" ("key");



CREATE INDEX "idx_app_strings_language" ON "public"."app_strings" USING "btree" ("language_code");



CREATE INDEX "idx_assessment_trans_lang" ON "public"."assessment_translations" USING "btree" ("language_code");



CREATE INDEX "idx_assessment_trans_text" ON "public"."assessment_translations" USING "btree" ("english_text");



CREATE INDEX "idx_cafe_sessions_layer_code" ON "public"."cafe_sessions" USING "btree" ("layer_code");



CREATE INDEX "idx_cafe_sessions_status" ON "public"."cafe_sessions" USING "btree" ("status");



CREATE INDEX "idx_cafe_sessions_user" ON "public"."cafe_sessions" USING "btree" ("user_id");



CREATE INDEX "idx_cafe_sessions_user_id" ON "public"."cafe_sessions" USING "btree" ("user_id");



CREATE INDEX "idx_card_memory_card_id" ON "public"."card_memory" USING "btree" ("card_id");



CREATE INDEX "idx_card_memory_layer_code" ON "public"."card_memory" USING "btree" ("layer_code");



CREATE INDEX "idx_card_memory_timestamp" ON "public"."card_memory" USING "btree" ("timestamp" DESC);



CREATE INDEX "idx_card_memory_user_card" ON "public"."card_memory" USING "btree" ("user_id", "card_id");



CREATE INDEX "idx_card_memory_user_id" ON "public"."card_memory" USING "btree" ("user_id");



CREATE INDEX "idx_card_reviews_card" ON "public"."card_reviews" USING "btree" ("card_id");



CREATE INDEX "idx_card_reviews_card_created" ON "public"."card_reviews" USING "btree" ("card_id", "created_at" DESC);



CREATE INDEX "idx_card_reviews_card_created_at" ON "public"."card_reviews" USING "btree" ("card_id", "created_at" DESC);



CREATE INDEX "idx_card_reviews_card_user" ON "public"."card_reviews" USING "btree" ("card_id", "user_id");



CREATE INDEX "idx_card_reviews_user_card" ON "public"."card_reviews" USING "btree" ("user_id", "card_id");



CREATE INDEX "idx_card_reviews_user_created_at" ON "public"."card_reviews" USING "btree" ("user_id", "created_at" DESC);



CREATE INDEX "idx_card_reviews_user_reviewed_at" ON "public"."card_reviews" USING "btree" ("user_id", "reviewed_at" DESC);



CREATE INDEX "idx_card_translations_lookup" ON "public"."card_translations" USING "btree" ("card_id", "base_language_code");



CREATE INDEX "idx_cards_deck" ON "public"."cards" USING "btree" ("deck_id");



CREATE INDEX "idx_cards_deck_layer" ON "public"."cards" USING "btree" ("deck_id", "layer_id");



CREATE INDEX "idx_curriculum_layers_sort" ON "public"."curriculum_layers" USING "btree" ("sort_order");



CREATE INDEX "idx_custom_phrases_user_id" ON "public"."custom_phrases" USING "btree" ("user_id");



CREATE INDEX "idx_decks_language_code" ON "public"."decks" USING "btree" ("language_code");



CREATE INDEX "idx_decks_languages" ON "public"."decks" USING "btree" ("layer_code", "target_language", "base_language");



CREATE INDEX "idx_decks_layer_code" ON "public"."decks" USING "btree" ("layer_code");



CREATE INDEX "idx_decks_layer_language" ON "public"."decks" USING "btree" ("layer_code", "language_code");



CREATE INDEX "idx_decks_sort_order" ON "public"."decks" USING "btree" ("sort_order");



CREATE INDEX "idx_fluency_snapshots_user_recorded" ON "public"."fluency_snapshots" USING "btree" ("user_id", "recorded_at" DESC);



CREATE INDEX "idx_layer_progress_code" ON "public"."layer_progress" USING "btree" ("layer_code");



CREATE INDEX "idx_layer_progress_layer_code" ON "public"."layer_progress" USING "btree" ("layer_code");



CREATE INDEX "idx_layer_progress_user" ON "public"."layer_progress" USING "btree" ("user_id");



CREATE INDEX "idx_layer_progress_user_id" ON "public"."layer_progress" USING "btree" ("user_id");



CREATE UNIQUE INDEX "idx_layers_deck_code" ON "public"."layers" USING "btree" ("deck_id", "code");



CREATE UNIQUE INDEX "idx_layers_deck_position" ON "public"."layers" USING "btree" ("deck_id", "position");



CREATE INDEX "idx_placement_language" ON "public"."placement_translations" USING "btree" ("language_code");



CREATE INDEX "idx_profiles_subscription_tier" ON "public"."profiles" USING "btree" ("subscription_tier") WHERE ("subscription_tier" <> 'free'::"text");



CREATE INDEX "idx_study_sessions_deck_id" ON "public"."study_sessions" USING "btree" ("deck_id");



CREATE INDEX "idx_study_sessions_started_at" ON "public"."study_sessions" USING "btree" ("started_at" DESC);



CREATE INDEX "idx_study_sessions_user_id" ON "public"."study_sessions" USING "btree" ("user_id");



CREATE INDEX "idx_sync_queue_user" ON "public"."sync_queue" USING "btree" ("user_id");



CREATE INDEX "idx_sync_queue_user_pending" ON "public"."sync_queue" USING "btree" ("user_id") WHERE ("processed_at" IS NULL);



CREATE INDEX "idx_tutor_memory_user_id" ON "public"."tutor_memory" USING "btree" ("user_id");



CREATE INDEX "idx_user_progress_user_id" ON "public"."user_progress" USING "btree" ("user_id");



CREATE INDEX "idx_vocab_progress_last_used" ON "public"."vocabulary_progress" USING "btree" ("last_used_at" DESC);



CREATE INDEX "idx_vocab_progress_user" ON "public"."vocabulary_progress" USING "btree" ("user_id");



CREATE INDEX "idx_vocab_progress_user_layer" ON "public"."vocabulary_progress" USING "btree" ("user_id", "layer_code");



CREATE INDEX "idx_vocabulary_progress_layer" ON "public"."vocabulary_progress" USING "btree" ("layer_code");



CREATE INDEX "idx_vocabulary_progress_user_id" ON "public"."vocabulary_progress" USING "btree" ("user_id");



CREATE INDEX "idx_vocabulary_progress_user_word" ON "public"."vocabulary_progress" USING "btree" ("user_id", "word_text");



CREATE UNIQUE INDEX "layers_deck_code_uniq" ON "public"."layers" USING "btree" ("deck_id", "code");



CREATE INDEX "layers_deck_position_idx" ON "public"."layers" USING "btree" ("deck_id", "position");



CREATE INDEX "lesson_plans_cache_lookup_idx" ON "public"."lesson_plans_cache" USING "btree" ("layer_code", "base_lang", "target_lang");



CREATE INDEX "profiles_email_idx" ON "public"."profiles" USING "btree" ("email");



CREATE OR REPLACE TRIGGER "on_profile_created" AFTER INSERT ON "public"."profiles" FOR EACH ROW EXECUTE FUNCTION "public"."ensure_progress_row"();



CREATE OR REPLACE TRIGGER "protect_subscription_tier" BEFORE UPDATE ON "public"."profiles" FOR EACH ROW EXECUTE FUNCTION "public"."protect_subscription_tier"();



CREATE OR REPLACE TRIGGER "protect_subscription_tier_insert" BEFORE INSERT ON "public"."profiles" FOR EACH ROW EXECUTE FUNCTION "public"."protect_subscription_tier_insert"();



CREATE OR REPLACE TRIGGER "trigger_cleanup_card_memory" AFTER INSERT ON "public"."card_memory" FOR EACH ROW EXECUTE FUNCTION "public"."cleanup_old_card_memory"();



CREATE OR REPLACE TRIGGER "update_app_strings_updated_at" BEFORE UPDATE ON "public"."app_strings" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();



CREATE OR REPLACE TRIGGER "update_layer_progress_updated_at" BEFORE UPDATE ON "public"."layer_progress" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();



CREATE OR REPLACE TRIGGER "update_user_stats_updated_at" BEFORE UPDATE ON "public"."user_stats" FOR EACH ROW EXECUTE FUNCTION "public"."update_updated_at_column"();



ALTER TABLE ONLY "public"."cafe_sessions"
    ADD CONSTRAINT "cafe_sessions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."card_localizations"
    ADD CONSTRAINT "card_localizations_card_id_fkey" FOREIGN KEY ("card_id") REFERENCES "public"."cards"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."card_localizations"
    ADD CONSTRAINT "card_localizations_language_id_fkey" FOREIGN KEY ("language_id") REFERENCES "public"."languages"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."card_memory"
    ADD CONSTRAINT "card_memory_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."card_reviews"
    ADD CONSTRAINT "card_reviews_card_fk" FOREIGN KEY ("card_id") REFERENCES "public"."cards"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."card_reviews"
    ADD CONSTRAINT "card_reviews_card_id_fkey" FOREIGN KEY ("card_id") REFERENCES "public"."cards"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."card_translations"
    ADD CONSTRAINT "card_translations_card_id_fkey" FOREIGN KEY ("card_id") REFERENCES "public"."cards"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."cards"
    ADD CONSTRAINT "cards_concept_id_fkey" FOREIGN KEY ("concept_id") REFERENCES "public"."concepts"("id");



ALTER TABLE ONLY "public"."cards"
    ADD CONSTRAINT "cards_deck_id_fkey" FOREIGN KEY ("deck_id") REFERENCES "public"."decks"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."cards"
    ADD CONSTRAINT "cards_layer_id_fkey" FOREIGN KEY ("layer_id") REFERENCES "public"."layers"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."cards"
    ADD CONSTRAINT "cards_owner_id_fkey" FOREIGN KEY ("owner_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."custom_phrases"
    ADD CONSTRAINT "custom_phrases_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."decks"
    ADD CONSTRAINT "decks_owner_id_fkey" FOREIGN KEY ("owner_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."fluency_snapshots"
    ADD CONSTRAINT "fluency_snapshots_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."layer_progress"
    ADD CONSTRAINT "layer_progress_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."layers"
    ADD CONSTRAINT "layers_deck_id_fkey" FOREIGN KEY ("deck_id") REFERENCES "public"."decks"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."learner_profiles"
    ADD CONSTRAINT "learner_profiles_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."promo_redemptions"
    ADD CONSTRAINT "promo_redemptions_code_fkey" FOREIGN KEY ("code") REFERENCES "public"."promo_codes"("code") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."promo_redemptions"
    ADD CONSTRAINT "promo_redemptions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."study_sessions"
    ADD CONSTRAINT "study_sessions_deck_id_fkey" FOREIGN KEY ("deck_id") REFERENCES "public"."decks"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."study_sessions"
    ADD CONSTRAINT "study_sessions_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."sync_queue"
    ADD CONSTRAINT "sync_queue_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."tutor_memory"
    ADD CONSTRAINT "tutor_memory_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."usage_daily"
    ADD CONSTRAINT "usage_daily_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."user_deck_progress"
    ADD CONSTRAINT "user_deck_progress_deck_id_fkey" FOREIGN KEY ("deck_id") REFERENCES "public"."decks"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."user_progress"
    ADD CONSTRAINT "user_progress_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."user_stats"
    ADD CONSTRAINT "user_stats_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."vocabulary_progress"
    ADD CONSTRAINT "vocabulary_progress_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."xp_events"
    ADD CONSTRAINT "xp_events_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;



CREATE POLICY "Admin write access" ON "public"."app_strings" USING ((("auth"."jwt"() ->> 'role'::"text") = 'admin'::"text"));



CREATE POLICY "Allow public read access to card_localizations" ON "public"."card_localizations" FOR SELECT TO "authenticated", "anon" USING (true);



CREATE POLICY "Allow public read access to cards" ON "public"."cards" FOR SELECT TO "authenticated", "anon" USING (true);



CREATE POLICY "Allow public read access to concepts" ON "public"."concepts" FOR SELECT TO "authenticated", "anon" USING (true);



CREATE POLICY "Allow public read access to curriculum_layers" ON "public"."curriculum_layers" FOR SELECT TO "authenticated", "anon" USING (true);



CREATE POLICY "Allow public read access to languages" ON "public"."languages" FOR SELECT TO "authenticated", "anon" USING (true);



CREATE POLICY "Allow public read access to layers" ON "public"."layers" FOR SELECT TO "authenticated", "anon" USING (true);



CREATE POLICY "Authenticated users can create decks" ON "public"."decks" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "owner_id"));



CREATE POLICY "Owners can insert cards" ON "public"."cards" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."decks" "d"
  WHERE (("d"."id" = "cards"."deck_id") AND (("d"."owner_id" = "auth"."uid"()) OR ("d"."is_public" = true))))));



CREATE POLICY "Public read access" ON "public"."app_strings" FOR SELECT USING (true);



CREATE POLICY "Public read access" ON "public"."assessment_translations" FOR SELECT USING (true);



CREATE POLICY "Public read access" ON "public"."placement_translations" FOR SELECT USING (true);



CREATE POLICY "Service role can manage translations" ON "public"."card_translations" TO "service_role" USING (true) WITH CHECK (true);



CREATE POLICY "Translations are viewable by all authenticated users" ON "public"."card_translations" FOR SELECT TO "authenticated" USING (true);



CREATE POLICY "Users can delete own card memory" ON "public"."card_memory" FOR DELETE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can delete own custom_phrases" ON "public"."custom_phrases" FOR DELETE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can delete own deck progress" ON "public"."user_deck_progress" FOR DELETE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own cafe sessions" ON "public"."cafe_sessions" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own cafe_sessions" ON "public"."cafe_sessions" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own card memory" ON "public"."card_memory" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own card stats cache" ON "public"."user_card_stats_cache" FOR INSERT TO "authenticated" WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own custom_phrases" ON "public"."custom_phrases" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own deck progress" ON "public"."user_deck_progress" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own fluency_snapshots" ON "public"."fluency_snapshots" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own layer progress" ON "public"."layer_progress" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own layer_progress" ON "public"."layer_progress" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own profile" ON "public"."profiles" FOR INSERT WITH CHECK (("auth"."uid"() = "id"));



CREATE POLICY "Users can insert own progress" ON "public"."user_progress" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own sessions" ON "public"."study_sessions" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own stats" ON "public"."user_stats" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own tutor memory" ON "public"."tutor_memory" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can insert own user_stats" ON "public"."user_stats" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can manage own sync queue" ON "public"."sync_queue" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can manage own sync_queue" ON "public"."sync_queue" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can manage their own reviews" ON "public"."card_reviews" TO "authenticated" USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can read own custom_phrases" ON "public"."custom_phrases" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can read own fluency_snapshots" ON "public"."fluency_snapshots" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can read own profile" ON "public"."profiles" FOR SELECT USING (("auth"."uid"() = "id"));



CREATE POLICY "Users can update own cafe sessions" ON "public"."cafe_sessions" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own cafe_sessions" ON "public"."cafe_sessions" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own card memory" ON "public"."card_memory" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own card stats cache" ON "public"."user_card_stats_cache" FOR UPDATE TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own custom_phrases" ON "public"."custom_phrases" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own deck progress" ON "public"."user_deck_progress" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own layer progress" ON "public"."layer_progress" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own layer_progress" ON "public"."layer_progress" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own profile" ON "public"."profiles" FOR UPDATE USING (("auth"."uid"() = "id"));



CREATE POLICY "Users can update own progress" ON "public"."user_progress" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own stats" ON "public"."user_stats" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own tutor memory" ON "public"."tutor_memory" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can update own user_stats" ON "public"."user_stats" FOR UPDATE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view curriculum and own decks" ON "public"."decks" FOR SELECT USING ((("layer_code" IS NOT NULL) OR (("owner_id")::"text" = ("auth"."uid"())::"text")));



CREATE POLICY "Users can view own cafe sessions" ON "public"."cafe_sessions" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own cafe_sessions" ON "public"."cafe_sessions" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own card memory" ON "public"."card_memory" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own card stats cache" ON "public"."user_card_stats_cache" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own deck progress" ON "public"."user_deck_progress" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own layer progress" ON "public"."layer_progress" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own layer_progress" ON "public"."layer_progress" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own profile" ON "public"."profiles" FOR SELECT USING (("auth"."uid"() = "id"));



CREATE POLICY "Users can view own progress" ON "public"."user_progress" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own sessions" ON "public"."study_sessions" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own stats" ON "public"."user_stats" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own tutor memory" ON "public"."tutor_memory" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users can view own user_stats" ON "public"."user_stats" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "Users own their vocabulary progress" ON "public"."vocabulary_progress" USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



ALTER TABLE "public"."app_strings" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."assessment_translations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."cafe_sessions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."card_localizations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."card_memory" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."card_reviews" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."card_translations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."cards" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "cards_owner_crud" ON "public"."cards" USING (("owner_id" = "auth"."uid"())) WITH CHECK (("owner_id" = "auth"."uid"()));



ALTER TABLE "public"."concepts" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."curriculum_layers" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."custom_phrases" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."decks" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "decks_owner_crud" ON "public"."decks" USING (("owner_id" = "auth"."uid"())) WITH CHECK (("owner_id" = "auth"."uid"()));



ALTER TABLE "public"."fluency_snapshots" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "insert own reviews" ON "public"."card_reviews" FOR INSERT TO "authenticated" WITH CHECK (("user_id" = "auth"."uid"()));



ALTER TABLE "public"."languages" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."layer_progress" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."layers" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."learner_profiles" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "learner_profiles_delete_own" ON "public"."learner_profiles" FOR DELETE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "learner_profiles_insert_own" ON "public"."learner_profiles" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "learner_profiles_select_own" ON "public"."learner_profiles" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "learner_profiles_update_own" ON "public"."learner_profiles" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



ALTER TABLE "public"."lesson_plans_cache" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."placement_translations" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "profiles_select_self" ON "public"."profiles" FOR SELECT USING (("id" = "auth"."uid"()));



CREATE POLICY "profiles_update_self" ON "public"."profiles" FOR UPDATE USING (("id" = "auth"."uid"()));



CREATE POLICY "progress_user_upsert" ON "public"."user_progress" USING (("user_id" = "auth"."uid"())) WITH CHECK (("user_id" = "auth"."uid"()));



ALTER TABLE "public"."promo_codes" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."promo_redemptions" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "reviews_user_crud" ON "public"."card_reviews" USING (("user_id" = "auth"."uid"())) WITH CHECK (("user_id" = "auth"."uid"()));



CREATE POLICY "select own reviews" ON "public"."card_reviews" FOR SELECT TO "authenticated" USING (("user_id" = "auth"."uid"()));



ALTER TABLE "public"."study_sessions" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."sync_queue" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."tutor_memory" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "tutor_memory_delete_own" ON "public"."tutor_memory" FOR DELETE USING (("auth"."uid"() = "user_id"));



CREATE POLICY "tutor_memory_insert_own" ON "public"."tutor_memory" FOR INSERT WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "tutor_memory_select_own" ON "public"."tutor_memory" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "tutor_memory_update_own" ON "public"."tutor_memory" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



ALTER TABLE "public"."usage_daily" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "usage_daily_select_own" ON "public"."usage_daily" FOR SELECT TO "authenticated" USING (("user_id" = "auth"."uid"()));



ALTER TABLE "public"."user_card_stats_cache" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."user_deck_progress" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."user_progress" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."user_stats" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."vocabulary_progress" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."xp_events" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "xp_events_user_crud" ON "public"."xp_events" USING (("user_id" = "auth"."uid"())) WITH CHECK (("user_id" = "auth"."uid"()));



GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



GRANT ALL ON FUNCTION "public"."app_next_cards"("p_deck_slug" "text", "p_n" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."app_next_cards"("p_deck_slug" "text", "p_n" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."app_next_cards"("p_deck_slug" "text", "p_n" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) TO "anon";
GRANT ALL ON FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) TO "service_role";



GRANT ALL ON FUNCTION "public"."cleanup_old_card_memory"() TO "anon";
GRANT ALL ON FUNCTION "public"."cleanup_old_card_memory"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."cleanup_old_card_memory"() TO "service_role";



GRANT ALL ON FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) TO "anon";
GRANT ALL ON FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) TO "service_role";



REVOKE ALL ON FUNCTION "public"."consume_quota"("p_kind" "text", "p_limit" integer, "p_amount" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."consume_quota"("p_kind" "text", "p_limit" integer, "p_amount" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."consume_quota"("p_kind" "text", "p_limit" integer, "p_amount" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."create_layer_deck"("p_layer_code" "text", "p_title" "text", "p_sort_order" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."create_layer_deck"("p_layer_code" "text", "p_title" "text", "p_sort_order" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_layer_deck"("p_layer_code" "text", "p_title" "text", "p_sort_order" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."ensure_progress_row"() TO "anon";
GRANT ALL ON FUNCTION "public"."ensure_progress_row"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."ensure_progress_row"() TO "service_role";



GRANT ALL ON FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."get_localized_strings"("lang" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."get_localized_strings"("lang" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_localized_strings"("lang" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."get_next_cards"("p_deck" "uuid", "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."get_next_cards"("p_deck" "uuid", "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_next_cards"("p_deck" "uuid", "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."get_user_progress"("p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."get_user_progress"("p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."get_user_progress"("p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."grade_and_get_next"("p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."grade_and_get_next"("p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."grade_and_get_next"("p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "anon";
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."handle_new_user"() TO "service_role";



GRANT ALL ON FUNCTION "public"."handle_profile_on_signup"() TO "anon";
GRANT ALL ON FUNCTION "public"."handle_profile_on_signup"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."handle_profile_on_signup"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."initial_card_queue"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."initial_card_queue"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."initial_card_queue"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."initial_card_queue"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."insert_layer_card"("p_layer_code" "text", "p_front" "text", "p_back" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."insert_layer_card"("p_layer_code" "text", "p_front" "text", "p_back" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."insert_layer_card"("p_layer_code" "text", "p_front" "text", "p_back" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."membership_write_allowed"() TO "anon";
GRANT ALL ON FUNCTION "public"."membership_write_allowed"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."membership_write_allowed"() TO "service_role";



GRANT ALL ON FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."next_cards_for_user"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."next_cards_for_user"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."next_cards_for_user"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) TO "service_role";



GRANT ALL ON FUNCTION "public"."protect_subscription_tier"() TO "anon";
GRANT ALL ON FUNCTION "public"."protect_subscription_tier"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."protect_subscription_tier"() TO "service_role";



GRANT ALL ON FUNCTION "public"."protect_subscription_tier_insert"() TO "anon";
GRANT ALL ON FUNCTION "public"."protect_subscription_tier_insert"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."protect_subscription_tier_insert"() TO "service_role";



GRANT ALL ON FUNCTION "public"."recompute_all_progress"("p_user" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."recompute_all_progress"("p_user" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."recompute_all_progress"("p_user" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) TO "service_role";



REVOKE ALL ON FUNCTION "public"."redeem_promo_code"("p_code" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."redeem_promo_code"("p_code" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."redeem_promo_code"("p_code" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."safe_jsonb"("p_text" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."safe_jsonb"("p_text" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."safe_jsonb"("p_text" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."save_layer_progress"("p_user_id" "text", "p_layer_code" "text", "p_progress" "text", "p_card_index" "text", "p_cards_correct" "text", "p_cards_reviewed" "text", "p_struggling_words" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."save_layer_progress"("p_user_id" "text", "p_layer_code" "text", "p_progress" "text", "p_card_index" "text", "p_cards_correct" "text", "p_cards_reviewed" "text", "p_struggling_words" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."save_layer_progress"("p_user_id" "text", "p_layer_code" "text", "p_progress" "text", "p_card_index" "text", "p_cards_correct" "text", "p_cards_reviewed" "text", "p_struggling_words" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."save_study_session"("p_user_id" "text", "p_layer_code" "text", "p_cards_reviewed" "text", "p_cards_correct" "text", "p_xp_earned" "text", "p_duration_seconds" "text", "p_score" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."save_study_session"("p_user_id" "text", "p_layer_code" "text", "p_cards_reviewed" "text", "p_cards_correct" "text", "p_xp_earned" "text", "p_duration_seconds" "text", "p_score" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."save_study_session"("p_user_id" "text", "p_layer_code" "text", "p_cards_reviewed" "text", "p_cards_correct" "text", "p_xp_earned" "text", "p_duration_seconds" "text", "p_score" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_membership"("target_email" "text", "new_tier" "text", "expires_at" timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_membership"("target_email" "text", "new_tier" "text", "expires_at" timestamp with time zone) TO "service_role";



GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "anon";
GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_updated_at_column"() TO "service_role";



GRANT ALL ON TABLE "public"."user_stats" TO "anon";
GRANT ALL ON TABLE "public"."user_stats" TO "authenticated";
GRANT ALL ON TABLE "public"."user_stats" TO "service_role";



GRANT ALL ON FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer, "p_cards_studied" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer, "p_cards_studied" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer, "p_cards_studied" integer) TO "service_role";



GRANT ALL ON TABLE "public"."layer_progress" TO "anon";
GRANT ALL ON TABLE "public"."layer_progress" TO "authenticated";
GRANT ALL ON TABLE "public"."layer_progress" TO "service_role";



GRANT ALL ON FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer, "p_correct_cards" integer) TO "anon";
GRANT ALL ON FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer, "p_correct_cards" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer, "p_correct_cards" integer) TO "service_role";



GRANT ALL ON TABLE "public"."app_strings" TO "anon";
GRANT ALL ON TABLE "public"."app_strings" TO "authenticated";
GRANT ALL ON TABLE "public"."app_strings" TO "service_role";



GRANT ALL ON TABLE "public"."assessment_translations" TO "anon";
GRANT ALL ON TABLE "public"."assessment_translations" TO "authenticated";
GRANT ALL ON TABLE "public"."assessment_translations" TO "service_role";



GRANT ALL ON TABLE "public"."cafe_sessions" TO "anon";
GRANT ALL ON TABLE "public"."cafe_sessions" TO "authenticated";
GRANT ALL ON TABLE "public"."cafe_sessions" TO "service_role";



GRANT ALL ON TABLE "public"."card_localizations" TO "anon";
GRANT ALL ON TABLE "public"."card_localizations" TO "authenticated";
GRANT ALL ON TABLE "public"."card_localizations" TO "service_role";



GRANT ALL ON TABLE "public"."card_memory" TO "anon";
GRANT ALL ON TABLE "public"."card_memory" TO "authenticated";
GRANT ALL ON TABLE "public"."card_memory" TO "service_role";



GRANT ALL ON TABLE "public"."card_reviews" TO "anon";
GRANT ALL ON TABLE "public"."card_reviews" TO "authenticated";
GRANT ALL ON TABLE "public"."card_reviews" TO "service_role";



GRANT ALL ON TABLE "public"."card_translations" TO "anon";
GRANT ALL ON TABLE "public"."card_translations" TO "authenticated";
GRANT ALL ON TABLE "public"."card_translations" TO "service_role";



GRANT ALL ON TABLE "public"."cards" TO "anon";
GRANT ALL ON TABLE "public"."cards" TO "authenticated";
GRANT ALL ON TABLE "public"."cards" TO "service_role";



GRANT ALL ON TABLE "public"."concepts" TO "anon";
GRANT ALL ON TABLE "public"."concepts" TO "authenticated";
GRANT ALL ON TABLE "public"."concepts" TO "service_role";



GRANT ALL ON TABLE "public"."curriculum_layers" TO "anon";
GRANT ALL ON TABLE "public"."curriculum_layers" TO "authenticated";
GRANT ALL ON TABLE "public"."curriculum_layers" TO "service_role";



GRANT ALL ON TABLE "public"."custom_phrases" TO "anon";
GRANT ALL ON TABLE "public"."custom_phrases" TO "authenticated";
GRANT ALL ON TABLE "public"."custom_phrases" TO "service_role";



GRANT ALL ON TABLE "public"."decks" TO "anon";
GRANT ALL ON TABLE "public"."decks" TO "authenticated";
GRANT ALL ON TABLE "public"."decks" TO "service_role";



GRANT ALL ON TABLE "public"."deck_card_counts" TO "anon";
GRANT ALL ON TABLE "public"."deck_card_counts" TO "authenticated";
GRANT ALL ON TABLE "public"."deck_card_counts" TO "service_role";



GRANT ALL ON TABLE "public"."fluency_snapshots" TO "anon";
GRANT ALL ON TABLE "public"."fluency_snapshots" TO "authenticated";
GRANT ALL ON TABLE "public"."fluency_snapshots" TO "service_role";



GRANT ALL ON TABLE "public"."languages" TO "anon";
GRANT ALL ON TABLE "public"."languages" TO "authenticated";
GRANT ALL ON TABLE "public"."languages" TO "service_role";



GRANT ALL ON TABLE "public"."layers" TO "anon";
GRANT ALL ON TABLE "public"."layers" TO "authenticated";
GRANT ALL ON TABLE "public"."layers" TO "service_role";



GRANT ALL ON TABLE "public"."learner_profiles" TO "anon";
GRANT ALL ON TABLE "public"."learner_profiles" TO "authenticated";
GRANT ALL ON TABLE "public"."learner_profiles" TO "service_role";



GRANT ALL ON TABLE "public"."lesson_plans_cache" TO "anon";
GRANT ALL ON TABLE "public"."lesson_plans_cache" TO "authenticated";
GRANT ALL ON TABLE "public"."lesson_plans_cache" TO "service_role";



GRANT ALL ON TABLE "public"."placement_translations" TO "anon";
GRANT ALL ON TABLE "public"."placement_translations" TO "authenticated";
GRANT ALL ON TABLE "public"."placement_translations" TO "service_role";



GRANT ALL ON TABLE "public"."profiles" TO "anon";
GRANT ALL ON TABLE "public"."profiles" TO "authenticated";
GRANT ALL ON TABLE "public"."profiles" TO "service_role";



GRANT ALL ON TABLE "public"."promo_codes" TO "anon";
GRANT ALL ON TABLE "public"."promo_codes" TO "authenticated";
GRANT ALL ON TABLE "public"."promo_codes" TO "service_role";



GRANT ALL ON TABLE "public"."promo_redemptions" TO "anon";
GRANT ALL ON TABLE "public"."promo_redemptions" TO "authenticated";
GRANT ALL ON TABLE "public"."promo_redemptions" TO "service_role";



GRANT ALL ON TABLE "public"."study_sessions" TO "anon";
GRANT ALL ON TABLE "public"."study_sessions" TO "authenticated";
GRANT ALL ON TABLE "public"."study_sessions" TO "service_role";



GRANT ALL ON TABLE "public"."sync_queue" TO "anon";
GRANT ALL ON TABLE "public"."sync_queue" TO "authenticated";
GRANT ALL ON TABLE "public"."sync_queue" TO "service_role";



GRANT ALL ON TABLE "public"."tutor_memory" TO "anon";
GRANT ALL ON TABLE "public"."tutor_memory" TO "authenticated";
GRANT ALL ON TABLE "public"."tutor_memory" TO "service_role";



GRANT ALL ON TABLE "public"."usage_daily" TO "anon";
GRANT ALL ON TABLE "public"."usage_daily" TO "authenticated";
GRANT ALL ON TABLE "public"."usage_daily" TO "service_role";



GRANT ALL ON TABLE "public"."user_card_review_stats" TO "anon";
GRANT ALL ON TABLE "public"."user_card_review_stats" TO "authenticated";
GRANT ALL ON TABLE "public"."user_card_review_stats" TO "service_role";



GRANT ALL ON TABLE "public"."user_card_stats" TO "anon";
GRANT ALL ON TABLE "public"."user_card_stats" TO "authenticated";
GRANT ALL ON TABLE "public"."user_card_stats" TO "service_role";



GRANT ALL ON TABLE "public"."user_card_stats_cache" TO "anon";
GRANT ALL ON TABLE "public"."user_card_stats_cache" TO "authenticated";
GRANT ALL ON TABLE "public"."user_card_stats_cache" TO "service_role";



GRANT ALL ON TABLE "public"."user_deck_progress" TO "anon";
GRANT ALL ON TABLE "public"."user_deck_progress" TO "authenticated";
GRANT ALL ON TABLE "public"."user_deck_progress" TO "service_role";



GRANT ALL ON TABLE "public"."user_progress" TO "anon";
GRANT ALL ON TABLE "public"."user_progress" TO "authenticated";
GRANT ALL ON TABLE "public"."user_progress" TO "service_role";



GRANT ALL ON TABLE "public"."v_user_card_stats" TO "anon";
GRANT ALL ON TABLE "public"."v_user_card_stats" TO "authenticated";
GRANT ALL ON TABLE "public"."v_user_card_stats" TO "service_role";



GRANT ALL ON TABLE "public"."vocabulary_progress" TO "anon";
GRANT ALL ON TABLE "public"."vocabulary_progress" TO "authenticated";
GRANT ALL ON TABLE "public"."vocabulary_progress" TO "service_role";



GRANT ALL ON TABLE "public"."xp_events" TO "anon";
GRANT ALL ON TABLE "public"."xp_events" TO "authenticated";
GRANT ALL ON TABLE "public"."xp_events" TO "service_role";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";







