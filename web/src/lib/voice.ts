// Tutor voice: ElevenLabs (via the Supabase `elevenlabs-tts` edge function), her native voice only.
// There is no browser / system TTS fallback (end-game spec #6, CONTRACT.md "Phase 3"):
// `speakTutorStrict` throws on failure. The Classroom and Café (lib/conversation.ts) then show
// "reconnecting" and retry; the practice screens (lib/tutorVoice.ts) skip the line silently.
// App speech rate 0.5–1.2 → ElevenLabs speed 0.8–1.1, as on iOS (ElevenLabsService).
// Audio is routed through a shared AudioContext + AnalyserNode so the portrait can follow
// her real level (getMouthLevel).

export interface SpeakTutorOptions {
  /** Locale being learned (e.g. "es-ES"): the server picks the tutor's native voice for that dialect. */
  targetLocale?: string;
  /** Tutor personality id: friendly | direct | playful | calm | business. */
  personalityId: string;
  /** App speech-rate setting (0.5–1.2). */
  rate: number;
  /** Supabase session access token (supabase.auth.getSession()). Without it the line can't be voiced. */
  accessToken?: string;
  /** Defaults to import.meta.env.VITE_SUPABASE_URL. */
  supabaseUrl?: string;
  /** Defaults to import.meta.env.VITE_SUPABASE_ANON_KEY. */
  anonKey?: string;
  /** Ask the edge function for the low-latency model (it retries with the quality model). */
  fast?: boolean;
}

const MAX_TEXT = 2000; // edge function limit
const CACHE_LIMIT = 50;
const FETCH_TIMEOUT_MS = 15000;

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** iOS mapping: speed = 0.8 + ((clamp(rate,0.5,1.2) − 0.5) / 0.7) × 0.3. */
function elevenLabsSpeed(rate: number): number {
  const r = clamp(Number.isFinite(rate) ? rate : 0.9, 0.5, 1.2);
  return Math.round((0.8 + ((r - 0.5) / 0.7) * 0.3) * 100) / 100;
}

// ---------- Audio graph ----------

let ctx: AudioContext | null = null;
let analyser: AnalyserNode | null = null;
let timeBuf: Float32Array | null = null;

function ensureContext(): AudioContext | null {
  if (ctx) return ctx;
  const AC: typeof AudioContext | undefined = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
  if (!AC) return null;
  try {
    ctx = new AC();
    analyser = ctx.createAnalyser();
    analyser.fftSize = 1024;
    analyser.smoothingTimeConstant = 0.55;
    analyser.connect(ctx.destination);
    timeBuf = new Float32Array(analyser.fftSize);
  } catch {
    ctx = null;
    analyser = null;
  }
  return ctx;
}

/** Resume the AudioContext; resolves quickly even if the browser keeps it suspended (no gesture yet). */
async function resumeContext(timeoutMs = 200): Promise<boolean> {
  const c = ensureContext();
  if (!c) return false;
  if (c.state === "running") return true;
  try {
    await Promise.race([c.resume(), new Promise((r) => setTimeout(r, timeoutMs))]);
  } catch {
    /* ignore */
  }
  return (c.state as AudioContextState) === "running";
}

// Unlock audio on the first user gesture (autoplay policies).
if (typeof window !== "undefined") {
  const events = ["pointerdown", "keydown", "touchend"] as const;
  const onGesture = () => {
    void resumeContext(1000).then((ok) => {
      if (ok) events.forEach((e) => window.removeEventListener(e, onGesture, true));
    });
  };
  events.forEach((e) => window.addEventListener(e, onGesture, true));
}

// ---------- Cache (LRU) ----------

const cache = new Map<string, Blob>();
function cacheGet(k: string): Blob | undefined {
  const b = cache.get(k);
  if (b) {
    cache.delete(k);
    cache.set(k, b);
  }
  return b;
}
function cachePut(k: string, b: Blob) {
  cache.delete(k);
  cache.set(k, b);
  while (cache.size > CACHE_LIMIT) cache.delete(cache.keys().next().value as string);
}

// ---------- Playback state ----------

// "simulated": playing, but the audio element couldn't be routed through the analyser.
type Mode = "none" | "audio" | "simulated";
interface Current {
  mode: Mode;
  el?: HTMLAudioElement;
  src?: MediaElementAudioSourceNode;
  objectUrl?: string;
  abort?: AbortController;
  finish?: () => void;
  simStart: number; // performance.now() when sound started; 0 = not yet
}
let current: Current = { mode: "none", simStart: 0 };
let generation = 0;
let speaking = false;
const listeners = new Set<(speaking: boolean) => void>();

function setSpeaking(v: boolean) {
  if (speaking === v) return;
  speaking = v;
  listeners.forEach((cb) => {
    try {
      cb(v);
    } catch (e) {
      console.error(e);
    }
  });
}

class PlaybackError extends Error {
  /** The browser refused to start audio without a user gesture (autoplay policy). */
  autoplay = false;
}

/** A tutor line could not be voiced. `status` is the edge function's HTTP status when there was one. */
export class VoiceError extends Error {
  constructor(message: string, readonly status?: number, readonly code?: string) {
    super(message);
    this.name = "VoiceError";
  }
}

/** True for a playback failure caused by the browser's autoplay policy (needs a tap first). */
export function isAutoplayBlocked(e: unknown): boolean {
  return e instanceof PlaybackError && e.autoplay;
}

function teardown() {
  const c = current;
  current = { mode: "none", simStart: 0 };
  c.abort?.abort();
  if (c.el) {
    c.el.onended = c.el.onerror = c.el.onplaying = null;
    try {
      c.el.pause();
    } catch {
      /* ignore */
    }
    c.el.removeAttribute("src");
  }
  try {
    c.src?.disconnect();
  } catch {
    /* ignore */
  }
  if (c.objectUrl) URL.revokeObjectURL(c.objectUrl);
  c.finish?.();
}

/** Stop any tutor speech immediately. Pending speakTutorStrict() promises resolve. */
export function stopTutor(): void {
  generation++;
  liveSink?.stop();
  teardown();
  setSpeaking(false);
}

/** Subscribe to speaking start/stop. Returns an unsubscribe function. */
export function onSpeaking(cb: (speaking: boolean) => void): () => void {
  listeners.add(cb);
  return () => {
    listeners.delete(cb);
  };
}

// ---------- Live avatar (Anam) ----------

/** While a live avatar is on screen, the tutor's ElevenLabs audio goes to it (it speaks and lip-syncs). */
export interface LiveAvatarSink {
  /** Plays 16 kHz mono 16-bit PCM; resolves when the avatar has finished saying it. */
  play(pcm: ArrayBuffer): Promise<void>;
  stop(): void;
}
let liveSink: LiveAvatarSink | null = null;
export function setLiveAvatarSink(sink: LiveAvatarSink | null): void {
  liveSink?.stop();
  liveSink = sink;
}

/** True while a live (Anam) tutor is on screen or connecting: her voice then plays through WebRTC. */
export function isLiveAvatarOn(): boolean {
  return liveSink !== null;
}

// ---------- ElevenLabs ----------

async function fetchAudio(text: string, o: SpeakTutorOptions, url: string, anonKey: string, speed: number, abort: AbortController, pcm = false): Promise<Blob> {
  const key = `${pcm ? "pcm|" : ""}${o.personalityId}|${o.targetLocale ?? ""}|${o.fast ? "f" : "q"}|${speed}|${text}`;
  const hit = cacheGet(key);
  if (hit) return hit;
  const pending = inflight.get(key);
  if (pending) return pending;
  const p = fetchAudioUncached(key, text, o, url, anonKey, speed, abort, pcm);
  inflight.set(key, p);
  p.then(() => inflight.delete(key), () => inflight.delete(key));
  return p;
}

const inflight = new Map<string, Promise<Blob>>();

async function fetchAudioUncached(key: string, text: string, o: SpeakTutorOptions, url: string, anonKey: string, speed: number, abort: AbortController, pcm: boolean): Promise<Blob> {
  const timer = window.setTimeout(() => abort.abort(), FETCH_TIMEOUT_MS);
  try {
    const res = await fetch(`${url.replace(/\/$/, "")}/functions/v1/elevenlabs-tts`, {
      method: "POST",
      headers: { Authorization: `Bearer ${o.accessToken}`, apikey: anonKey, "Content-Type": "application/json" },
      body: JSON.stringify({ text, personalityId: o.personalityId, speed, ...(o.targetLocale ? { targetLocale: o.targetLocale } : {}), ...(o.fast ? { model: "fast" } : {}), ...(pcm ? { format: "pcm16" } : {}) }),
      signal: abort.signal,
    });
    if (!res.ok) {
      const detail = await res.text().catch(() => "");
      let code: string | undefined;
      try { code = (JSON.parse(detail) as { code?: string }).code; } catch { /* not JSON */ }
      throw new VoiceError(`elevenlabs-tts ${res.status}: ${detail.slice(0, 200)}`, res.status, code);
    }
    const type = res.headers.get("Content-Type") ?? "";
    if (!type.startsWith("audio/")) throw new Error(`elevenlabs-tts returned ${type || "no content type"}`);
    const blob = await res.blob();
    if (blob.size < 256) throw new Error("elevenlabs-tts returned empty audio");
    cachePut(key, blob);
    return blob;
  } finally {
    window.clearTimeout(timer);
  }
}

async function playBlob(blob: Blob, gen: number): Promise<void> {
  const running = await resumeContext();
  if (gen !== generation) return;
  const el = new Audio();
  el.preload = "auto";
  const objectUrl = URL.createObjectURL(blob);
  el.src = objectUrl;
  let src: MediaElementAudioSourceNode | undefined;
  if (running && ctx && analyser) {
    try {
      src = ctx.createMediaElementSource(el);
      src.connect(analyser);
    } catch {
      src = undefined;
    }
  }
  return new Promise<void>((resolve, reject) => {
    current = { mode: src ? "audio" : "simulated", el, src, objectUrl, finish: resolve, simStart: 0 };
    el.onplaying = () => {
      if (!current.simStart) current.simStart = performance.now();
    };
    el.onended = () => {
      if (current.el === el) {
        teardown();
        setSpeaking(false);
      }
      resolve();
    };
    el.onerror = () => {
      if (current.el === el) teardown();
      reject(new PlaybackError("audio element error"));
    };
    setSpeaking(true);
    el.play().catch((err) => {
      if (current.el === el) teardown();
      const pe = new PlaybackError(String(err));
      pe.autoplay = (err as { name?: string })?.name === "NotAllowedError";
      reject(pe);
    });
  });
}

// ---------- Public: speak ----------

function endpoint(opts: SpeakTutorOptions) {
  const url = opts.supabaseUrl ?? (import.meta.env.VITE_SUPABASE_URL as string | undefined);
  const anonKey = opts.anonKey ?? (import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined);
  return { url, anonKey };
}

/** Splits text longer than the edge-function limit at sentence boundaries. */
function chunks(clean: string): string[] {
  if (clean.length <= MAX_TEXT) return [clean];
  const out: string[] = [];
  let cur = "";
  for (const s of clean.split(/(?<=[.!?…。！？])\s+/)) {
    if ((cur + " " + s).trim().length > MAX_TEXT && cur) { out.push(cur.trim()); cur = ""; }
    cur += " " + s;
  }
  if (cur.trim()) out.push(cur.trim());
  return out.flatMap((c) => (c.length <= MAX_TEXT ? [c] : c.match(new RegExp(`[\\s\\S]{1,${MAX_TEXT}}`, "g")) ?? []));
}

/**
 * The tutor's native voice only (CONTRACT.md "Phase 3": no browser or system TTS fallback).
 * Resolves when she has finished or was stopped (stopTutor / barge-in). Rejects with a
 * `VoiceError` (or a playback error) so the conversation engine can show "reconnecting" and retry.
 * Live avatar on screen → her audio goes to the video; if the video fails, the voice plays here.
 */
export async function speakTutorStrict(text: string, opts: SpeakTutorOptions): Promise<void> {
  stopTutor();
  const gen = ++generation;
  const clean = text.replace(/\//g, ", ").replace(/\s+/g, " ").trim();
  if (!clean) return;
  const { url, anonKey } = endpoint(opts);
  if (!url || !anonKey) throw new VoiceError("voice not configured", 400);
  if (!opts.accessToken) throw new VoiceError("not signed in", 401);
  const speed = elevenLabsSpeed(opts.rate);

  for (const part of chunks(clean)) {
    if (gen !== generation) return;
    const abort = new AbortController();
    current = { mode: "none", abort, simStart: 0 };
    setSpeaking(true); // "about to talk" while fetching
    const sink = liveSink;
    if (sink) {
      let pcm: Blob;
      try {
        pcm = await fetchAudio(part, opts, url, anonKey, speed, abort, true);
      } catch (e) {
        if (gen !== generation) return;
        setSpeaking(false);
        throw e instanceof VoiceError ? e : new VoiceError(String(e));
      }
      if (gen !== generation) return;
      try {
        await sink.play(await pcm.arrayBuffer());
        if (gen !== generation) return;
        continue;
      } catch (e) {
        if (gen !== generation) return;
        console.warn("[voice] live avatar failed, playing her voice locally:", e);
      }
    }
    let blob: Blob;
    try {
      blob = await fetchAudio(part, opts, url, anonKey, speed, abort);
    } catch (e) {
      if (gen !== generation) return;
      setSpeaking(false);
      throw e instanceof VoiceError ? e : new VoiceError(String(e));
    }
    if (gen !== generation) return;
    try {
      await playBlob(blob, gen);
    } catch (e) {
      if (gen === generation) setSpeaking(false);
      if (gen !== generation) return;
      throw e;
    }
  }
  if (gen === generation) setSpeaking(false);
}

/** Starts fetching lines that are about to be said, so they play without a gap. Never throws. */
export function prefetchTutor(lines: string[], opts: SpeakTutorOptions): void {
  const { url, anonKey } = endpoint(opts);
  if (!url || !anonKey || !opts.accessToken) return;
  const speed = elevenLabsSpeed(opts.rate);
  const pcm = liveSink !== null;
  for (const l of lines) {
    const clean = l.replace(/\//g, ", ").replace(/\s+/g, " ").trim();
    if (!clean || clean.length > MAX_TEXT) continue;
    fetchAudio(clean, opts, url, anonKey, speed, new AbortController(), pcm).catch(() => {});
  }
}

// ---------- Levels for lip-sync ----------

let smoothLevel = 0;
let lastLevelAt = 0;

function simulatedLevel(now: number): number {
  if (!current.simStart) return 0;
  const t = (now - current.simStart) / 1000;
  const TAU = Math.PI * 2;
  // Syllable rhythm (~4.6 Hz) with slow wobble and a phrase envelope.
  const syl = 0.5 + 0.5 * Math.sin(TAU * 4.6 * t + 1.7 * Math.sin(TAU * 0.9 * t));
  const phrase = 0.72 + 0.28 * Math.sin(TAU * 0.37 * t + 0.6);
  return clamp(0.12 + 0.8 * Math.pow(syl, 1.3) * phrase, 0, 1);
}

function analyserLevel(): number {
  if (!analyser || !timeBuf) return 0;
  analyser.getFloatTimeDomainData(timeBuf as Float32Array<ArrayBuffer>);
  let sum = 0;
  for (let i = 0; i < timeBuf.length; i++) sum += timeBuf[i] * timeBuf[i];
  const rms = Math.sqrt(sum / timeBuf.length);
  // Soft-knee normalisation: speech RMS ≈ 0.05–0.25 → ~0.35–0.9.
  return clamp(1 - Math.exp(-Math.max(0, rms - 0.006) * 9), 0, 1);
}

/** Mouth openness 0..1: smoothed RMS of the playing audio, or simulated when there is no analyser. */
export function getMouthLevel(): number {
  const now = performance.now();
  if (now - lastLevelAt < 8) return smoothLevel; // several avatars in one frame share the value
  const dt = lastLevelAt ? Math.min(0.1, (now - lastLevelAt) / 1000) : 1 / 60;
  lastLevelAt = now;
  let raw = 0;
  if (speaking) {
    if (current.mode === "audio" && current.el && !current.el.paused) raw = analyserLevel();
    else if (current.mode === "simulated" && (!current.el || !current.el.paused)) raw = simulatedLevel(now);
  }
  const k = 1 - Math.pow(1 - (raw > smoothLevel ? 0.6 : 0.3), dt * 60);
  smoothLevel += (raw - smoothLevel) * k;
  if (smoothLevel < 0.001) smoothLevel = 0;
  return smoothLevel;
}
