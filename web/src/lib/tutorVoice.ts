// One place to make the tutor talk on the practice screens (flashcards, games, onboarding,
// drills): her ElevenLabs voice via the elevenlabs-tts Edge Function, same voices as iOS.
// There is no browser-voice fallback (end-game spec #6): if her voice can't be fetched or
// played, the line is skipped silently and the screen carries on.
import { useCallback, useEffect } from "react";
import { speakTutorStrict, stopTutor } from "./voice";
import { supabase, previewMode } from "./supabase";
import { useStore } from "./store";

async function token() {
  if (previewMode) return undefined;
  const { data } = await supabase.auth.getSession();
  return data.session?.access_token;
}

/** `say(text)` in the current tutor's voice; never rejects; stops when the screen unmounts. */
export function useTutorVoice() {
  const { state } = useStore();
  useEffect(() => () => stopTutor(), []);
  return useCallback(
    async (text: string, fast = false) => {
      try {
        await speakTutorStrict(text, { personalityId: state.tutorId, targetLocale: state.targetLang.tts, rate: state.speechRate, accessToken: await token(), fast });
      } catch (e) {
        console.warn("[voice] tutor line skipped:", e);
      }
    },
    [state.tutorId, state.speechRate, state.targetLang.tts],
  );
}

export { stopTutor };
