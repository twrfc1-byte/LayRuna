// Tutor voice: ElevenLabs (via the Supabase `elevenlabs-tts` edge function).
// `speakTutorStrict` (Classroom / Café, via lib/conversation.ts) has NO fallback: a failure throws
// and the conversation engine shows "reconnecting" and retries (CONTRACT.md "Phase 3").
// `speakTutor` (practice screens: games, flashcards, onboarding) still has a Web Speech fallback,
// mirroring the iOS ElevenLabsService behaviour:
//   - app speech rate 0.5–1.2 → ElevenLabs speed 0.8–1.1
//   - after 3 consecutive ElevenLabs failures, stop trying for the session
// Audio is routed through a shared AudioContext + AnalyserNode so the avatar can
// lip-sync to real levels (getMouthLevel / getMouthBands). For speechSynthesis the
// level is simulated so the avatar still talks.

import type { Bands } from "./lipsync";

export interface SpeakTutorOptions {
  /** Locale being learned (e.g. "es-ES"): the server picks the tutor's native voice for that dialect. */
  targetLocale?: string;
  /** BCP-47, e.g. "es-ES". Used for the speechSynthesis fallback voice. */
  lang: string;
  /** Tutor personality id: friendly | direct | playful | calm | business. */
  personalityId: string;
  /** App speech-rate setting (0.5–1.2). */
  rate: number;
  /** Supabase session access token (supabase.auth.getSession()). Without it → fallback TTS. */
  accessToken?: string;
  /** Defaults to import.meta.env.VITE_SUPABASE_URL. */
  supabaseUrl?: string;
  /** Defaults to import.meta.env.VITE_SUPABASE_ANON_KEY. */
  anonKey?: string;
  /** Ask the edge function for the low-latency model (it retries with the quality model). */
  fast?: boolean;
}

const MAX_CONSECUTIVE_FAILURES = 3;
const MAX_TEXT = 2000; // edge function limit
const CACHE_LIMIT = 50;
const FETCH_TIMEOUT_MS = 15000;

let consecutiveFailures = 0;
let elevenDisabled = false;

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** iOS mapping: speed = 0.8 + ((clamp(rate,0.5,1.2) − 0.5) / 0.7) × 0.3. */
export function elevenLabsSpeed(rate: number): number {
  const r = clamp(Number.isFinite(rate) ? rate : 0.9, 0.5, 1.2);
  return Math.round((0.8 + ((r - 0.5) / 0.7) * 0.3) * 100) / 100;
}

// ---------- Audio graph ----------

let ctx: AudioContext | null = null;
let analyser: AnalyserNode | null = null;
let timeBuf: Float32Array | null = null;
let freqBuf: Uint8Array | null = null;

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
    freqBuf = new Uint8Array(analyser.frequencyBinCount);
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

/** Call from a user gesture to satisfy autoplay policies (also done automatically on first gesture). */
export function unlockAudio(): void {
  void resumeContext(1000);
}

if (typeof window !== "undefined") {
  const events = ["pointerdown", "keydown", "touchend"] as const;
  const onGesture = () => {
    void resumeContext(1000).then((ok) => {
      if (ok) events.forEach((e) => window.removeEventListener(e, onGesture, true));
    });
  };
  events.forEach((e) => window.addEventListener(e, onGesture, true));
}

// ---------- Voices (fallback) ----------

let voices: SpeechSynthesisVoice[] = [];
function loadVoices() {
  if (typeof window === "undefined" || !("speechSynthesis" in window)) return;
  voices = window.speechSynthesis.getVoices();
}
if (typeof window !== "undefined" && "speechSynthesis" in window) {
  loadVoices();
  window.speechSynthesis.addEventListener?.("voiceschanged", loadVoices);
}

function pickVoice(lang: string): SpeechSynthesisVoice | undefined {
  if (!voices.length) loadVoices();
  const norm = (s: string) => s.replace("_", "-").toLowerCase();
  const want = norm(lang);
  const base = want.slice(0, 2);
  const exact = voices.filter((v) => norm(v.lang) === want);
  const loose = voices.filter((v) => norm(v.lang).startsWith(base));
  const pool = exact.length ? exact : loose;
  // Prefer higher-quality local voices when several match.
  return pool.find((v) => /premium|enhanced|natural|neural/i.test(v.name)) ?? pool.find((v) => v.localService) ?? pool[0];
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

type Mode = "none" | "audio" | "simulated";
interface Current {
  mode: Mode;
  el?: HTMLAudioElement;
  src?: MediaElementAudioSourceNode;
  objectUrl?: string;
  utter?: SpeechSynthesisUtterance;
  abort?: AbortController;
  finish?: () => void;
  watchdog?: number;
  simStart: number; // performance.now() when sound started; 0 = not yet
  lastBoundary: number;
}
let current: Current = { mode: "none", simStart: 0, lastBoundary: 0 };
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
  current = { mode: "none", simStart: 0, lastBoundary: 0 };
  c.abort?.abort();
  if (c.watchdog) window.clearInterval(c.watchdog);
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
  if (c.utter && "speechSynthesis" in window) window.speechSynthesis.cancel();
  c.finish?.();
}

/** Stop any tutor speech immediately. Pending speakTutor() promises resolve. */
export function stopTutor(): void {
  generation++;
  liveSink?.stop();
  teardown();
  setSpeaking(false);
}

export function isTutorSpeaking(): boolean {
  return speaking;
}

/** Subscribe to speaking start/stop. Returns an unsubscribe function. */
export function onSpeaking(cb: (speaking: boolean) => void): () => void {
  listeners.add(cb);
  return () => {
    listeners.delete(cb);
  };
}

/** True once ElevenLabs has failed 3× in a row this session (fallback TTS only). */
export function isPremiumVoiceDisabled(): boolean {
  return elevenDisabled;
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
    current = { mode: src ? "audio" : "simulated", el, src, objectUrl, finish: resolve, simStart: 0, lastBoundary: 0 };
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

// ---------- speechSynthesis fallback ----------

function speakFallback(text: string, lang: string, rate: number, gen: number): Promise<void> {
  if (!("speechSynthesis" in window) || gen !== generation) {
    setSpeaking(false);
    return Promise.resolve();
  }
  const synth = window.speechSynthesis;
  return new Promise<void>((resolve) => {
    synth.cancel();
    const u = new SpeechSynthesisUtterance(text);
    u.lang = lang;
    u.rate = clamp(rate, 0.5, 1.2);
    const v = pickVoice(lang);
    if (v) u.voice = v;
    const done = () => {
      if (current.utter === u) {
        current.utter = undefined; // already finished; don't cancel() a later utterance
        teardown();
        setSpeaking(false);
      }
      resolve();
    };
    u.onstart = () => {
      if (current.utter === u) current.simStart = performance.now();
    };
    u.onboundary = () => {
      if (current.utter === u) current.lastBoundary = performance.now();
    };
    u.onend = done;
    u.onerror = done;
    const startedAt = performance.now();
    // Some browsers occasionally never fire onend; poll as a safety net.
    const watchdog = window.setInterval(() => {
      if (current.utter !== u) return;
      if (!synth.speaking && !synth.pending && performance.now() - startedAt > 1200) done();
    }, 400);
    current = { mode: "simulated", utter: u, finish: resolve, watchdog, simStart: 0, lastBoundary: 0 };
    setSpeaking(true);
    synth.speak(u);
  });
}

// ---------- Public: speak ----------

/**
 * Speak as the tutor. Resolves when playback ends (or is stopped). Never rejects:
 * any ElevenLabs problem falls back to speechSynthesis.
 */
export async function speakTutor(text: string, opts: SpeakTutorOptions): Promise<void> {
  stopTutor();
  const gen = ++generation;
  const clean = text.replace(/\//g, ", ").replace(/\s+/g, " ").trim();
  if (!clean) return;

  const url = opts.supabaseUrl ?? (import.meta.env.VITE_SUPABASE_URL as string | undefined);
  const anonKey = opts.anonKey ?? (import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined);
  const speed = elevenLabsSpeed(opts.rate);

  if (!elevenDisabled && opts.accessToken && url && anonKey && clean.length <= MAX_TEXT) {
    const abort = new AbortController();
    current = { mode: "none", abort, simStart: 0, lastBoundary: 0 };
    setSpeaking(true); // show the tutor "about to talk" while fetching
    let blob: Blob | null = null;
    const sink = liveSink;
    if (sink) {
      try {
        const pcm = await fetchAudio(clean, opts, url, anonKey, speed, abort, true);
        if (gen !== generation) return;
        consecutiveFailures = 0;
        await sink.play(await pcm.arrayBuffer());
        if (gen === generation) setSpeaking(false);
        return;
      } catch (e) {
        if (gen !== generation) return;
        console.warn("[voice] live avatar failed, playing audio locally:", e);
      }
    }
    try {
      blob = await fetchAudio(clean, opts, url, anonKey, speed, abort);
      consecutiveFailures = 0;
    } catch (e) {
      if (gen !== generation) return; // stopped / superseded
      consecutiveFailures++;
      if (consecutiveFailures >= MAX_CONSECUTIVE_FAILURES) {
        elevenDisabled = true;
        console.warn("[voice] ElevenLabs disabled for this session after repeated failures");
      }
      console.warn("[voice] ElevenLabs failed, using browser voice:", e);
    }
    if (gen !== generation) return;
    if (blob) {
      try {
        await playBlob(blob, gen);
        return;
      } catch (e) {
        if (gen !== generation) return;
        console.warn("[voice] audio playback failed, using browser voice:", e);
      }
    }
    if (gen !== generation) return;
    current = { mode: "none", simStart: 0, lastBoundary: 0 };
  }
  await speakFallback(clean, opts.lang, opts.rate, gen);
}

// ---------- Public: speak (no fallback) ----------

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
    current = { mode: "none", abort, simStart: 0, lastBoundary: 0 };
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
  // Syllable rhythm (~4.6 Hz) with slow wobble, phrase envelope, and brief dips at word boundaries.
  const syl = 0.5 + 0.5 * Math.sin(TAU * 4.6 * t + 1.7 * Math.sin(TAU * 0.9 * t));
  const phrase = 0.72 + 0.28 * Math.sin(TAU * 0.37 * t + 0.6);
  const sinceBoundary = current.lastBoundary ? now - current.lastBoundary : 1e9;
  const gap = sinceBoundary < 70 ? 0.35 : 1;
  return clamp((0.12 + 0.8 * Math.pow(syl, 1.3) * phrase) * gap, 0, 1);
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

/** Mouth openness 0..1: smoothed RMS of the playing audio, or simulated for browser TTS. */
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

/**
 * Relative spectral energy (low 80–500 Hz, mid 500–2000 Hz, high 2–7 kHz), summing to 1,
 * weighted so typical speech isn't always "low". Null when there's no real audio (fallback TTS).
 */
export function getMouthBands(): Bands | null {
  if (!speaking || current.mode !== "audio" || !analyser || !freqBuf || !ctx) return null;
  analyser.getByteFrequencyData(freqBuf as Uint8Array<ArrayBuffer>);
  const hz = ctx.sampleRate / analyser.fftSize;
  const band = (lo: number, hi: number) => {
    const a = Math.max(1, Math.floor(lo / hz));
    const b = Math.min(freqBuf!.length - 1, Math.ceil(hi / hz));
    let s = 0;
    for (let i = a; i <= b; i++) s += freqBuf![i];
    return s / Math.max(1, b - a + 1) / 255;
  };
  const low = band(80, 500) * 1.0;
  const mid = band(500, 2000) * 1.5;
  const high = band(2000, 7000) * 3.2;
  const sum = low + mid + high;
  if (sum < 0.02) return null;
  return { low: low / sum, mid: mid / sum, high: high / sum };
}
