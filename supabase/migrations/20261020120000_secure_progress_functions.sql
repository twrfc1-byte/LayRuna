-- SECURITY FIX (found while exporting the schema, Oct 2026).
-- These SECURITY DEFINER functions took a user id from the caller, never checked it against the
-- signed-in user, and were executable by `anon` (the public key shipped in both apps). Anyone who
-- knew a user's id could read, overwrite or wipe that user's progress without signing in.
--
-- Fix: functions the apps use now refuse any user id other than auth.uid() for app callers
-- (service role / admin SQL are unaffected), and lose EXECUTE for `anon`. Functions the apps never
-- call lose EXECUTE for `anon` and `authenticated` (internal calls from other definer functions still work).
-- Bodies below are the live definitions from `supabase db dump`, unchanged except the guard.

CREATE OR REPLACE FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer DEFAULT 20) RETURNS TABLE("id" "uuid", "front" "text", "back" "text", "deck_id" "uuid", "audio_url" "text")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") RETURNS TABLE("deck_id" "uuid", "deck_title" "text", "total_cards" bigint, "studied_cards" bigint, "due_cards" bigint, "new_cards" bigint, "progress" double precision)
    LANGUAGE "plpgsql" SECURITY DEFINER
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (get_decks_with_progress.user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_result JSONB;
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer DEFAULT 20) RETURNS TABLE("id" "uuid", "front" "text", "back" "text", "pronunciation" "text", "difficulty" integer, "deck_id" "uuid")
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
DECLARE
    v_ease DOUBLE PRECISION;
    v_interval INT;
    v_next_review TIMESTAMPTZ;
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") RETURNS "jsonb"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

CREATE OR REPLACE FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text" DEFAULT 'beginner'::"text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
BEGIN
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
  UPDATE user_progress
  SET fluency_score = least(100, greatest(0, p_score)),
      fluency_level = p_level,
      last_fluency_calculated_at = now()
  WHERE user_id = p_user_id;

  RETURN json_build_object('success', true, 'fluency_score', least(100, greatest(0, p_score)), 'fluency_level', p_level);
END;
$$;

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
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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
  IF coalesce(auth.role(), '') IN ('authenticated', 'anon')
     AND (auth.uid() IS NULL OR (p_user_id)::uuid IS DISTINCT FROM auth.uid()) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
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

-- Revoke anonymous access.
REVOKE ALL ON FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) FROM anon;
REVOKE ALL ON FUNCTION "public"."app_review_card"("p_user" "uuid", "p_card" "uuid", "p_correct" boolean) FROM authenticated;
REVOKE ALL ON FUNCTION "public"."complete_cafe_session"("p_user_id" "uuid", "p_layer_code" "text", "p_words_used" "text"[], "p_success_rate" numeric) FROM anon;
REVOKE ALL ON FUNCTION "public"."get_all_deck_cards"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."get_decks_with_progress"("user_id" "uuid") FROM anon;
REVOKE ALL ON FUNCTION "public"."get_layer_progress"("p_user_id" "uuid", "p_layer_code" "text") FROM anon;
REVOKE ALL ON FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."get_recent_sessions"("p_user_id" "uuid", "p_limit" integer) FROM authenticated;
REVOKE ALL ON FUNCTION "public"."get_user_progress"("p_user_id" "uuid") FROM anon;
REVOKE ALL ON FUNCTION "public"."get_user_progress"("p_user_id" "uuid") FROM authenticated;
REVOKE ALL ON FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."grade_and_get_next_as"("p_user" "uuid", "p_deck" "uuid", "p_card" "uuid", "p_is_correct" boolean, "p_limit" integer) FROM authenticated;
REVOKE ALL ON FUNCTION "public"."next_cards_for_deck"("p_user" "uuid", "p_deck" "uuid", "p_limit" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") FROM anon;
REVOKE ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid") FROM authenticated;
REVOKE ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") FROM anon;
REVOKE ALL ON FUNCTION "public"."recompute_deck_progress"("p_user" "uuid", "p_deck" "uuid") FROM authenticated;
REVOKE ALL ON FUNCTION "public"."record_card_review"("p_user" "uuid", "p_card" "uuid", "p_quality" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."reset_deck_progress"("p_user" "uuid", "p_deck" "uuid") FROM anon;
REVOKE ALL ON FUNCTION "public"."reset_user_progress"("p_user_id" "uuid") FROM anon;
REVOKE ALL ON FUNCTION "public"."save_fluency"("p_user_id" "uuid", "p_score" integer, "p_level" "text") FROM anon;
REVOKE ALL ON FUNCTION "public"."save_layer_progress"("p_user_id" "text", "p_layer_code" "text", "p_progress" "text", "p_card_index" "text", "p_cards_correct" "text", "p_cards_reviewed" "text", "p_struggling_words" "text") FROM anon;
REVOKE ALL ON FUNCTION "public"."save_study_session"("p_user_id" "text", "p_layer_code" "text", "p_cards_reviewed" "text", "p_cards_correct" "text", "p_xp_earned" "text", "p_duration_seconds" "text", "p_score" "text") FROM anon;
REVOKE ALL ON FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer, "p_cards_studied" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."update_user_stats"("p_user_id" "uuid", "p_xp_delta" integer, "p_cards_studied" integer) FROM authenticated;
REVOKE ALL ON FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer, "p_correct_cards" integer) FROM anon;
REVOKE ALL ON FUNCTION "public"."upsert_layer_progress"("p_user_id" "uuid", "p_layer_code" "text", "p_progress" numeric, "p_card_index" integer, "p_struggling_words" "text"[], "p_xp_earned" integer, "p_total_cards" integer, "p_correct_cards" integer) FROM authenticated;
