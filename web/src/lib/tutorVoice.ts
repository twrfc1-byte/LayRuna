// One place to make the tutor talk: ElevenLabs (via the elevenlabs-tts Edge
// Function, same voices as iOS) with browser speech as the fallback. The 3D
// avatar lip-syncs to whatever this plays.
import { useCallback, useEffect } from "react";
import { speakTutor, stopTutor } from "./voice";
import { supabase, previewMode } from "./supabase";
import { useStore } from "./store";

async function token() {
  if (previewMode) return undefined;
  const { data } = await supabase.auth.getSession();
  return data.session?.access_token;
}

/** `say(text, lang)` in the current tutor's voice; stops when the screen unmounts. */
export function useTutorVoice() {
  const { state } = useStore();
  useEffect(() => () => stopTutor(), []);
  return useCallback(
    async (text: string, lang: string, fast = false) =>
      speakTutor(text, { lang, personalityId: state.tutorId, targetLocale: state.targetLang.tts, rate: state.speechRate, accessToken: await token(), fast }),
    [state.tutorId, state.speechRate, state.targetLang.tts],
  );
}

export { stopTutor };
