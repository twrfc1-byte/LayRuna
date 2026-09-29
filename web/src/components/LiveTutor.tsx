import { lazy, Suspense, useEffect, useId, useRef, useState } from "react";
import { supabase, previewMode } from "../lib/supabase";
import { setLiveAvatarSink } from "../lib/voice";
import { useStore } from "../lib/store";
import type { TutorAvatarProps } from "./TutorAvatar";

const TutorAvatar = lazy(() => import("./TutorAvatar"));

// 16 kHz × 16-bit mono = 32 000 bytes per second of speech.
const BYTES_PER_SECOND = 32_000;
const CHUNK = 16_000; // half a second per chunk

/**
 * The tutor on screen. Premium members get the Anam live avatar (a real-time video face
 * that speaks the tutor's ElevenLabs voice); everyone else, or any failure, gets the 3D
 * tutor. The 3D tutor shows while the live one connects, so there's never an empty frame.
 */
export default function LiveTutor(props: TutorAvatarProps) {
  const { state } = useStore();
  const videoId = `anam-${useId().replace(/:/g, "")}`;
  const [live, setLive] = useState<"off" | "connecting" | "on">(state.tier === "premium" && !previewMode ? "connecting" : "off");
  const client = useRef<{ stopStreaming(): Promise<void>; interruptPersona(): void } | null>(null);

  useEffect(() => {
    if (state.tier !== "premium" || previewMode) { setLive("off"); return; }
    let alive = true;
    setLive("connecting");
    (async () => {
      try {
        const { data, error } = await supabase.functions.invoke("anam-session-token", { body: { mode: "session", tutorId: props.personalityId } });
        if (error || !data?.sessionToken) throw error ?? new Error("no token");
        const { createClient, AnamEvent } = await import("@anam-ai/js-sdk");
        if (!alive) return;
        const c = createClient(data.sessionToken, { disableInputAudio: true });
        client.current = c;
        c.addListener(AnamEvent.CONNECTION_CLOSED, () => { if (alive) { setLiveAvatarSink(null); setLive("off"); } });
        c.addListener(AnamEvent.VIDEO_PLAY_STARTED, () => { if (alive) setLive("on"); });
        await c.streamToVideoElement(videoId);
        if (!alive) { c.stopStreaming(); return; }
        const input = c.createAgentAudioInputStream({ encoding: "pcm_s16le", sampleRate: 16000, channels: 1 });
        let timer = 0;
        let done: (() => void) | null = null;
        setLiveAvatarSink({
          play(pcm) {
            return new Promise<void>((resolve) => {
              for (let i = 0; i < pcm.byteLength; i += CHUNK) input.sendAudioChunk(pcm.slice(i, i + CHUNK));
              input.endSequence();
              done = resolve;
              // No "finished speaking" event in passthrough mode: wait for the audio's length plus stream latency.
              timer = window.setTimeout(() => { done = null; resolve(); }, (pcm.byteLength / BYTES_PER_SECOND) * 1000 + 400);
            });
          },
          stop() {
            window.clearTimeout(timer);
            if (done) { c.interruptPersona(); input.endSequence(); done(); done = null; }
          },
        });
      } catch (e) {
        console.info("[live tutor] using 3D tutor:", (e as Error)?.message ?? e);
        if (alive) setLive("off");
      }
    })();
    return () => {
      alive = false;
      setLiveAvatarSink(null);
      client.current?.stopStreaming().catch(() => {});
      client.current = null;
    };
  }, [state.tier, props.personalityId, videoId]);

  const h = props.height ?? 200;
  // The live avatar is a 3:2 video: give it its full frame (capped so the lesson stays visible).
  const frame = live === "off"
    ? { height: h }
    : { aspectRatio: "3 / 2", maxHeight: "min(52vh, 460px)", minHeight: h, height: "auto" as const };
  return (
    <div style={{ position: "relative", width: "100%", borderRadius: 20, overflow: "hidden", transition: "min-height .3s ease", ...frame, ...props.style }} className={props.className}>
      {live !== "on" && (
        <Suspense fallback={<div style={{ height: h }} />}>
          <TutorAvatar {...props} className={undefined} style={{ position: "absolute", inset: 0, height: "100%" }} />
        </Suspense>
      )}
      {live !== "off" && (
        <video id={videoId} autoPlay playsInline aria-label="Tutor"
          style={{ position: "absolute", inset: 0, width: "100%", height: "100%", objectFit: "cover", objectPosition: "center 25%", opacity: live === "on" ? 1 : 0, transition: "opacity .4s ease", background: "#1d1712" }} />
      )}
    </div>
  );
}
