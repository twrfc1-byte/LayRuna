import { useCallback, useEffect, useRef, useState } from "react";
import { useStore } from "../../lib/store";
import { useTutorVoice } from "../../lib/tutorVoice";
import { speakTutor } from "../../lib/voice";
import { supabase, previewMode } from "../../lib/supabase";
import type { GameCard } from "../../screens/games/useGameVocab";
import type { GameBestKey } from "./catalog";
import { saveLevelResult } from "./progress";

/** prefers-reduced-motion, live. */
export function useReducedMotion() {
  const q = typeof window !== "undefined" && window.matchMedia ? window.matchMedia("(prefers-reduced-motion: reduce)") : null;
  const [reduced, setReduced] = useState(!!q?.matches);
  useEffect(() => {
    if (!q) return;
    const on = () => setReduced(q.matches);
    q.addEventListener?.("change", on);
    return () => q.removeEventListener?.("change", on);
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  return reduced;
}

/**
 * Speak target-language text in the tutor's voice. `slow` drops the rate
 * (used after a miss so the learner can really hear it).
 */
export function useGameSpeech() {
  const { state } = useStore();
  const say = useTutorVoice();
  return useCallback(
    (text: string, opts: { slow?: boolean } = {}) => {
      const lang = state.targetLang.tts;
      const run = opts.slow
        ? (async () => {
            const token = previewMode ? undefined : (await supabase.auth.getSession()).data.session?.access_token;
            return speakTutor(text, { lang, personalityId: state.tutorId, rate: Math.max(0.5, state.speechRate - 0.3), accessToken: token });
          })()
        : say(text, lang, true);
      return run.catch(() => undefined);
    },
    [say, state.targetLang.tts, state.tutorId, state.speechRate],
  );
}

/**
 * Feed game misses into the shared review history (card_memory) as "hard",
 * not mastered, so the Smart Review queue brings them back the same day.
 * Each card is recorded at most once per round.
 */
export function useMissRecorder() {
  const { recordCardReview } = useStore();
  const recorded = useRef(new Set<string>());
  const miss = useCallback(
    (card: GameCard, matchScore = 0, spoke = false) => {
      if (recorded.current.has(card.id)) return;
      recorded.current.add(card.id);
      recordCardReview({
        card_id: card.id,
        layer_code: card.layer_code || "game",
        target_phrase: card.back,
        base_phrase: card.front,
        tutor_final_score: matchScore,
        word_match_score: matchScore,
        pronunciation_score: spoke ? matchScore : 0,
        user_perceived_ease: "hard",
        is_mastered: false,
        spoke_before_reveal: spoke,
        processing_time_ms: 0,
        confidence_mismatch: null,
        timestamp: new Date().toISOString(),
      });
    },
    [recordCardReview],
  );
  const reset = useCallback(() => recorded.current.clear(), []);
  return { miss, reset };
}

export interface GameResult { level: number; stars: number; score: number; unlockedNext: boolean; newBest: boolean }

/** Record a finished level: high score (state.gameBest), stars, next-level unlock. */
export function useFinishGame(game: GameBestKey) {
  const { state, finishGame } = useStore();
  return useCallback(
    (level: number, stars: number, score: number): GameResult => {
      const newBest = score > 0 && score > (state.gameBest[game] ?? 0);
      finishGame(game, score);
      const { unlockedNext } = saveLevelResult(game, state.userId, level, stars, score);
      return { level, stars, score, unlockedNext, newBest };
    },
    [game, state.gameBest, state.userId, finishGame],
  );
}
