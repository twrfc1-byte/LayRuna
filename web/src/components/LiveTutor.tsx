import { useEffect, useId, useRef, useState } from "react";
import { supabase, previewMode } from "../lib/supabase";
import { setLiveAvatarSink } from "../lib/voice";
import { useStore } from "../lib/store";
import { useT } from "../lib/i18n";
import { tutorById } from "../data/content";
import TutorPortrait from "./TutorPortrait";

export type TutorMood = "neutral" | "happy" | "thinking" | "concerned" | "encouraging" | "listening";

export interface LiveTutorProps {
  /** Personality id: friendly | direct | playful | calm | business. */
  personalityId: string;
  /** What the screen wants her to look like. Not rendered yet: the portrait and live video have no expressions. */
  mood?: TutorMood;
  /** Height in px of the portrait frame (and the minimum height of the live video). */
  height?: number;
  className?: string;
  style?: React.CSSProperties;
}

// 16 kHz × 16-bit mono = 32 000 bytes per second of speech.
const BYTES_PER_SECOND = 32_000;
const CHUNK = 16_000; // half a second per chunk
const IMAGE_KEY = (tutor: string) => `layruna.liveTutorImage.${tutor}`;

// Keep a handle on Anam's peer connections so we can read the tutor's audio level from WebRTC stats
// (nothing is added to the audio path). Installed once, before the SDK creates its connection.
const peerConnections: RTCPeerConnection[] = [];
if (typeof window !== "undefined" && window.RTCPeerConnection && !(window as unknown as { __lrPc?: boolean }).__lrPc) {
  const Original = window.RTCPeerConnection;
  const Wrapped = function (this: unknown, config?: RTCConfiguration) {
    const pc = new Original(config);
    peerConnections.push(pc);
    return pc;
  } as unknown as typeof RTCPeerConnection;
  Wrapped.prototype = Original.prototype;
  Object.setPrototypeOf(Wrapped, Original);
  window.RTCPeerConnection = Wrapped;
  (window as unknown as { __lrPc?: boolean }).__lrPc = true;
}

let lastEnergy: { e: number; d: number } | null = null;
/** Tutor audio level 0..1 from WebRTC stats, or -1 when the browser doesn't report it. */
async function tutorLevel(): Promise<number> {
  for (const pc of peerConnections) {
    if (pc.connectionState === "closed") continue;
    for (const r of pc.getReceivers()) {
      if (r.track?.kind !== "audio") continue;
      const sources = r.getSynchronizationSources?.() ?? [];
      if (sources.length && typeof sources[0].audioLevel === "number") return sources[0].audioLevel;
      let found = -1;
      (await r.getStats()).forEach((st: Record<string, number | string>) => {
        if (st.type !== "inbound-rtp") return;
        if (typeof st.totalAudioEnergy === "number" && typeof st.totalSamplesDuration === "number") {
          const d = st.totalSamplesDuration;
          found = lastEnergy && d > lastEnergy.d ? Math.sqrt((st.totalAudioEnergy - lastEnergy.e) / (d - lastEnergy.d)) : 0;
          lastEnergy = { e: st.totalAudioEnergy, d };
        } else if (typeof st.audioLevel === "number") found = st.audioLevel;
      });
      if (found >= 0) return found;
    }
  }
  return -1;
}

/** Resolves when the tutor has actually finished saying a clip of `durMs` (Anam has no "done" event). */
function waitForSpeechEnd(durMs: number, cancelled: () => boolean): Promise<void> {
  const t0 = Date.now();
  let heard = false, quietSince = 0;
  return new Promise((resolve) => {
    const tick = async () => {
      if (cancelled()) return resolve();
      const now = Date.now(), lvl = await tutorLevel();
      if (lvl < 0) { if (now - t0 >= durMs + 1300) return resolve(); }          // no levels: timing
      else if (lvl > 0.012) { heard = true; quietSince = 0; }
      else if (heard) {
        if (!quietSince) quietSince = now;
        if (now - quietSince > 500 && now - t0 > durMs * 0.6) return resolve();
      } else if (now - t0 >= durMs + 1500) return resolve();                     // levels stuck at 0
      if (now - t0 > durMs + 6000) return resolve();
      window.setTimeout(tick, 80);
    };
    tick();
  });
}

/**
 * The tutor on screen. Premium members get the Anam live avatar (a real-time video face that
 * speaks the tutor's ElevenLabs voice); everyone else, or any failure, gets her portrait (the
 * retired 3D tutors are never shown). While the live one connects we show "<tutor> will be with
 * you shortly" over a softened picture of her.
 */
export default function LiveTutor(props: LiveTutorProps) {
  const { state } = useStore();
  const t = useT();
  const videoId = `anam-${useId().replace(/:/g, "")}`;
  const wantsLive = state.tier === "premium" && !previewMode;
  const [live, setLive] = useState<"off" | "connecting" | "on">(wantsLive ? "connecting" : "off");
  const [still, setStill] = useState<string | null>(() => {
    try { return localStorage.getItem(IMAGE_KEY(props.personalityId)); } catch { return null; }
  });
  const client = useRef<{ stopStreaming(): Promise<void>; interruptPersona(): void } | null>(null);

  useEffect(() => {
    if (!wantsLive) { setLive("off"); return; }
    let alive = true;
    setLive("connecting");

    // Lines spoken while connecting wait (up to 8 s) for the live tutor instead of playing elsewhere.
    let markReady: (sink: { play(pcm: ArrayBuffer): Promise<void>; stop(): void } | null) => void = () => {};
    const ready = new Promise<{ play(pcm: ArrayBuffer): Promise<void>; stop(): void } | null>((r) => { markReady = r; });
    const timeout = new Promise<null>((r) => window.setTimeout(() => r(null), 8000));
    setLiveAvatarSink({
      async play(pcm) {
        const sink = await Promise.race([ready, timeout]);
        if (!sink) throw new Error("live tutor not ready");
        return sink.play(pcm);
      },
      stop() { /* nothing playing yet */ },
    });

    // Anam allows one session at a time on the current plan; the previous one (screen just closed,
    // or React re-running the effect) takes a few seconds to release. Retry instead of giving up.
    const isBusy = (e: unknown) => /concurrency/i.test(String((e as Error)?.message ?? e));
    (async () => {
      for (let attempt = 0; ; attempt++) {
      try {
        const { data, error } = await supabase.functions.invoke("anam-session-token", { body: { mode: "session", tutorId: props.personalityId } });
        if (error || !data?.sessionToken) throw error ?? new Error("no token");
        if (data.image) {
          setStill(data.image);
          try { localStorage.setItem(IMAGE_KEY(props.personalityId), data.image); } catch { /* ignore */ }
        }
        const { createClient, AnamEvent } = await import("@anam-ai/js-sdk");
        if (!alive) return;
        const c = createClient(data.sessionToken, { disableInputAudio: true });
        client.current = c;
        c.addListener(AnamEvent.CONNECTION_CLOSED, () => { if (alive && client.current === c) { setLiveAvatarSink(null); setLive("off"); } });
        c.addListener(AnamEvent.VIDEO_PLAY_STARTED, () => { if (alive) setLive("on"); });
        await c.streamToVideoElement(videoId);
        if (!alive) { c.stopStreaming(); return; }
        const input = c.createAgentAudioInputStream({ encoding: "pcm_s16le", sampleRate: 16000, channels: 1 });
        let turn = 0;
        const sink = {
          async play(pcm: ArrayBuffer) {
            const mine = ++turn;
            for (let i = 0; i < pcm.byteLength; i += CHUNK) input.sendAudioChunk(pcm.slice(i, i + CHUNK));
            input.endSequence();
            await waitForSpeechEnd((pcm.byteLength / BYTES_PER_SECOND) * 1000, () => mine !== turn || !alive);
          },
          stop() {
            turn++;
            c.interruptPersona();
            input.endSequence();
          },
        };
        setLiveAvatarSink(sink);
        markReady(sink);
        return;
      } catch (e) {
        client.current?.stopStreaming().catch(() => {});
        client.current = null;
        if (alive && isBusy(e) && attempt < 4) {
          console.info("[live tutor] previous session still closing — retrying in 3 s");
          setLive("connecting");
          await new Promise((r) => window.setTimeout(r, 3000));
          if (!alive) return;
          continue;
        }
        console.info("[live tutor] showing her portrait:", (e as Error)?.message ?? e);
        markReady(null);
        if (alive) { setLiveAvatarSink(null); setLive("off"); }
        return;
      }
      }
    })();
    return () => {
      alive = false;
      markReady(null);
      setLiveAvatarSink(null);
      client.current?.stopStreaming().catch(() => {});
      client.current = null;
    };
  }, [wantsLive, props.personalityId, videoId]);

  const h = props.height ?? 200;
  // The live avatar is a 3:2 video: give it its full frame (capped so the lesson stays visible).
  const frame = live === "off"
    ? { height: h }
    : { aspectRatio: "3 / 2", maxHeight: "min(52vh, 460px)", minHeight: h, height: "auto" as const };
  return (
    <div style={{ position: "relative", width: "100%", borderRadius: 20, overflow: "hidden", ...frame, ...props.style }} className={props.className}>
      {live === "off" && <TutorPortrait personalityId={props.personalityId} />}
      {live === "connecting" && (
        <div className="live-wait" role="status">
          {still && <img src={still} alt="" aria-hidden />}
          <div className="live-wait-msg">
            <span className="spinner" aria-hidden />
            <span>{t("live_tutor.waiting", { name: tutorById(props.personalityId).name })}</span>
          </div>
        </div>
      )}
      {live !== "off" && (
        <video id={videoId} autoPlay playsInline aria-label="Tutor"
          style={{ position: "absolute", inset: 0, width: "100%", height: "100%", objectFit: "cover", objectPosition: "center 25%", opacity: live === "on" ? 1 : 0, transition: "opacity .4s ease" }} />
      )}
    </div>
  );
}
