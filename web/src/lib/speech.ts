// Browser speech: Web Speech API stands in for Whisper (STT) and ElevenLabs (TTS).
import { useCallback, useEffect, useRef, useState } from "react";

export function speak(text: string, lang: string, rate = 0.9) {
  if (!("speechSynthesis" in window)) return;
  window.speechSynthesis.cancel();
  const u = new SpeechSynthesisUtterance(text.replace(/\//g, ", "));
  u.lang = lang;
  u.rate = rate;
  const voice = window.speechSynthesis.getVoices().find((v) => v.lang === lang) ?? window.speechSynthesis.getVoices().find((v) => v.lang.startsWith(lang.slice(0, 2)));
  if (voice) u.voice = voice;
  window.speechSynthesis.speak(u);
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
const Recognition: any = (window as any).SpeechRecognition ?? (window as any).webkitSpeechRecognition;
export const canListen = !!Recognition;

export interface Heard { text: string; confidence: number }

/** Hold-free mic: start() records one utterance, then resolves via onResult. */
export function useListener(lang: string, onResult: (h: Heard) => void) {
  const [listening, setListening] = useState(false);
  const [error, setError] = useState<string | null>(null); // localization key
  const rec = useRef<any>(null);
  const cb = useRef(onResult);
  cb.current = onResult;

  useEffect(() => () => rec.current?.abort?.(), []);

  const start = useCallback(() => {
    if (!Recognition) {
      setError("web.mic.unsupported");
      return;
    }
    setError(null);
    const r = new Recognition();
    r.lang = lang;
    r.interimResults = false;
    r.maxAlternatives = 1;
    r.onresult = (e: any) => {
      const alt = e.results[0][0];
      cb.current({ text: alt.transcript, confidence: alt.confidence || 0.8 });
    };
    r.onerror = (e: any) => setError(e.error === "not-allowed" ? "web.mic.blocked" : e.error === "no-speech" ? "cafe.error.transcription_failed" : "cafe.error.recording_failed");
    r.onend = () => setListening(false);
    rec.current = r;
    r.start();
    setListening(true);
  }, [lang]);

  const stop = useCallback(() => rec.current?.stop?.(), []);

  return { listening, error, start, stop };
}
