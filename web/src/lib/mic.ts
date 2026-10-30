// The learner's microphone for spoken turns — the web twin of iOS `Core/AudioEngine.swift`
// (listening part) and its VoiceActivityDetector. CONTRACT.md "Phase 3" → Turn-taking:
//
//   speech starts after 120 ms above max(3 × adaptive noise floor, 0.012)
//   the turn ends after 1.8 s below max(2 × floor, 0.008) — 2.2 s while under 1.5 s has been said
//   (learners pause to find the next word); a turn is capped at 20 s
//   turns shorter than 0.3 s are ignored; 300 ms of pre-roll is kept
//
// Levels use the same RMS → 0…1 mapping as iOS (`AudioDecoding.rms`), so the thresholds mean the
// same thing on both apps. Audio is downsampled to 16 kHz mono s16 as it arrives; a finished turn
// is handed over as PCM and wrapped as WAV for Azure.

export interface Utterance {
  /** 16 kHz mono s16 */
  pcm: Int16Array;
  seconds: number;
}

export class MicError extends Error {
  constructor(readonly code: "denied" | "unsupported" | "failed", message?: string) {
    super(message ?? code);
    this.name = "MicError";
  }
}

export interface ListenOptions {
  /** true: VAD ends the turn on silence. false (tap-to-talk): records from the first sample until finish(). */
  handsFree: boolean;
  onSpeechStart?: () => void;
  onUtterance: (u: Utterance) => void;
  /** A turn that was too short (< 0.3 s) — VAD keeps listening (hands-free). */
  onDiscard?: () => void;
}

const OUT_RATE = 16000;
const START_AFTER_MS = 120;
const END_AFTER_SILENCE_MS = 1800;
const END_AFTER_SILENCE_SHORT_TURN_MS = 2200;
const SHORT_TURN_S = 1.5;
const MIN_SPEECH_S = 0.3;
const MAX_SPEECH_S = 20;
const PRE_ROLL_SAMPLES = 4800; // 300 ms at 16 kHz

/** iOS AudioDecoding.rms: RMS mapped to 0…1. */
function level(f: Float32Array): number {
  if (!f.length) return 0;
  let sum = 0;
  for (let i = 0; i < f.length; i++) sum += f[i] * f[i];
  const rms = Math.sqrt(sum / f.length);
  return Math.min(1, Math.max(0, (rms - 0.003) * 6));
}

/** Streaming box-filter downsampler (input rate → 16 kHz), float → s16. */
class Downsampler {
  private carry: number[] = [];
  constructor(private ratio: number) {}
  reset() { this.carry = []; }
  push(input: Float32Array): Int16Array {
    const src = this.carry.length ? Float32Array.from([...this.carry, ...input]) : input;
    const n = Math.floor(src.length / this.ratio);
    const out = new Int16Array(n);
    for (let i = 0; i < n; i++) {
      const a = Math.floor(i * this.ratio);
      const b = Math.max(a + 1, Math.floor((i + 1) * this.ratio));
      let s = 0;
      for (let j = a; j < b; j++) s += src[j];
      const v = Math.max(-1, Math.min(1, s / (b - a)));
      out[i] = v < 0 ? v * 0x8000 : v * 0x7fff;
    }
    const used = Math.floor(n * this.ratio);
    this.carry = Array.from(src.subarray(used));
    return out;
  }
}

/** Energy VAD with an adaptive noise floor (port of iOS VoiceActivityDetector). */
class VoiceActivityDetector {
  private handsFree = true;
  private noiseFloor = 0.004;
  private speaking = false;
  private aboveMs = 0;
  private belowMs = 0;
  private captured: Int16Array[] = [];
  private capturedLen = 0;
  private preRoll: Int16Array[] = [];
  private preRollLen = 0;
  lastLevel = 0;

  reset(handsFree: boolean) {
    this.handsFree = handsFree;
    this.speaking = false; this.aboveMs = 0; this.belowMs = 0;
    this.captured = []; this.capturedLen = 0; this.preRoll = []; this.preRollLen = 0;
    // Tap-to-talk: the learner chose to speak, so record from the first sample.
    if (!handsFree) this.speaking = true;
  }

  get isSpeaking() { return this.speaking; }

  /** Returns events for this chunk: "start", an utterance, or "discard". */
  process(raw: Float32Array, sampleRate: number, pcm: Int16Array): Array<"start" | "discard" | Utterance> {
    const lvl = level(raw);
    this.lastLevel = lvl;
    const ms = (raw.length / sampleRate) * 1000;
    const events: Array<"start" | "discard" | Utterance> = [];
    const startThreshold = Math.max(this.noiseFloor * 3, 0.012);
    const endThreshold = Math.max(this.noiseFloor * 2, 0.008);

    if (!this.speaking) {
      this.noiseFloor = this.noiseFloor * 0.95 + Math.min(lvl, 0.05) * 0.05;
      this.preRoll.push(pcm); this.preRollLen += pcm.length;
      while (this.preRoll.length > 1 && this.preRollLen - this.preRoll[0].length >= PRE_ROLL_SAMPLES) {
        this.preRollLen -= this.preRoll.shift()!.length;
      }
      this.aboveMs = lvl > startThreshold ? this.aboveMs + ms : 0;
      if (this.aboveMs >= START_AFTER_MS) {
        this.speaking = true; this.belowMs = 0;
        this.captured = this.trimmedPreRoll(); this.capturedLen = this.captured.reduce((n, c) => n + c.length, 0);
        this.preRoll = []; this.preRollLen = 0;
        events.push("start");
      }
      return events;
    }

    this.captured.push(pcm); this.capturedLen += pcm.length;
    const seconds = this.capturedLen / OUT_RATE;
    if (this.handsFree) {
      this.belowMs = lvl < endThreshold ? this.belowMs + ms : 0;
      const needed = seconds - this.belowMs / 1000 < SHORT_TURN_S ? END_AFTER_SILENCE_SHORT_TURN_MS : END_AFTER_SILENCE_MS;
      if (this.belowMs >= needed || seconds >= MAX_SPEECH_S) events.push(this.finish());
    } else if (seconds >= MAX_SPEECH_S) {
      events.push(this.finish());
    }
    return events;
  }

  private trimmedPreRoll(): Int16Array[] {
    const extra = this.preRollLen - PRE_ROLL_SAMPLES;
    if (extra <= 0 || !this.preRoll.length) return this.preRoll;
    return [this.preRoll[0].subarray(extra), ...this.preRoll.slice(1)];
  }

  /** Ends the current turn (tap-to-talk) and returns it, or null if nothing was being recorded. */
  flush(): Utterance | "discard" | null {
    if (!this.speaking && !this.capturedLen) return null;
    return this.finish();
  }

  private finish(): Utterance | "discard" {
    const pcm = new Int16Array(this.capturedLen);
    let o = 0;
    for (const c of this.captured) { pcm.set(c, o); o += c.length; }
    this.captured = []; this.capturedLen = 0; this.preRoll = []; this.preRollLen = 0;
    this.speaking = false; this.aboveMs = 0; this.belowMs = 0;
    const seconds = pcm.length / OUT_RATE;
    return seconds >= MIN_SPEECH_S ? { pcm, seconds } : "discard";
  }
}

/** 16 kHz mono s16 PCM → WAV blob. */
export function wav(pcm: Int16Array, rate = OUT_RATE): Blob {
  const buf = new ArrayBuffer(44 + pcm.length * 2);
  const v = new DataView(buf);
  const str = (o: number, s: string) => { for (let i = 0; i < s.length; i++) v.setUint8(o + i, s.charCodeAt(i)); };
  str(0, "RIFF"); v.setUint32(4, 36 + pcm.length * 2, true); str(8, "WAVE");
  str(12, "fmt "); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
  v.setUint32(24, rate, true); v.setUint32(28, rate * 2, true); v.setUint16(32, 2, true); v.setUint16(34, 16, true);
  str(36, "data"); v.setUint32(40, pcm.length * 2, true);
  new Int16Array(buf, 44).set(pcm);
  return new Blob([buf], { type: "audio/wav" });
}

// Collects ~1024-sample chunks on the audio thread and posts them to the page.
const WORKLET = `
class LrCapture extends AudioWorkletProcessor {
  constructor() { super(); this.buf = new Float32Array(1024); this.n = 0; }
  process(inputs) {
    const ch = inputs[0] && inputs[0][0];
    if (ch) {
      for (let i = 0; i < ch.length; i++) {
        this.buf[this.n++] = ch[i];
        if (this.n === this.buf.length) { this.port.postMessage(this.buf.slice(0)); this.n = 0; }
      }
    }
    return true;
  }
}
registerProcessor("lr-capture", LrCapture);
`;

class Microphone {
  private stream: MediaStream | null = null;
  private ctx: AudioContext | null = null;
  private source: MediaStreamAudioSourceNode | null = null;
  private node: AudioNode | null = null;
  private sink: GainNode | null = null;
  private down: Downsampler | null = null;
  private vad = new VoiceActivityDetector();
  private opts: ListenOptions | null = null;
  private opening: Promise<void> | null = null;
  private muted = false;
  private levelListeners = new Set<(l: number) => void>();
  /** True while a turn is being listened for. */
  listening = false;

  get supported(): boolean {
    return typeof navigator !== "undefined" && !!navigator.mediaDevices?.getUserMedia && typeof window !== "undefined" && !!(window.AudioContext ?? (window as unknown as { webkitAudioContext?: unknown }).webkitAudioContext);
  }

  /** Whether the browser's echo cancellation is on for the open mic (needed for barge-in). */
  echoCancellation(): boolean {
    const track = this.stream?.getAudioTracks()[0];
    if (!track || track.readyState !== "live") return false;
    return track.getSettings?.().echoCancellation === true;
  }

  get isOpen() { return !!this.stream && this.stream.getAudioTracks().some((t) => t.readyState === "live"); }

  /** Learner is talking right now (VAD) — or recording, in tap-to-talk. */
  get isSpeaking() { return this.listening && this.vad.isSpeaking; }

  onLevel(cb: (l: number) => void): () => void {
    this.levelListeners.add(cb);
    return () => { this.levelListeners.delete(cb); };
  }

  /** Opens the mic (asks permission the first time). Kept open between turns until release(). */
  async open(): Promise<void> {
    if (this.isOpen && this.ctx) {
      if (this.ctx.state !== "running") await this.ctx.resume().catch(() => {});
      return;
    }
    if (this.opening) return this.opening;
    this.opening = this.doOpen().finally(() => { this.opening = null; });
    return this.opening;
  }

  private async doOpen() {
    if (!this.supported) throw new MicError("unsupported");
    this.release();
    try {
      this.stream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 },
      });
    } catch (e) {
      const name = (e as { name?: string })?.name;
      if (name === "NotAllowedError" || name === "SecurityError" || name === "PermissionDeniedError") throw new MicError("denied", String(e));
      throw new MicError("failed", String(e));
    }
    const AC: typeof AudioContext = window.AudioContext ?? (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    const ctx = new AC();
    this.ctx = ctx;
    if (ctx.state !== "running") await ctx.resume().catch(() => {});
    this.source = ctx.createMediaStreamSource(this.stream);
    this.sink = ctx.createGain();
    this.sink.gain.value = 0; // keep the graph pulled without playing the mic back
    this.sink.connect(ctx.destination);
    this.down = new Downsampler(ctx.sampleRate / OUT_RATE);
    const rate = ctx.sampleRate;
    let worklet = false;
    if (ctx.audioWorklet && typeof AudioWorkletNode !== "undefined") {
      try {
        const url = URL.createObjectURL(new Blob([WORKLET], { type: "application/javascript" }));
        await ctx.audioWorklet.addModule(url);
        URL.revokeObjectURL(url);
        const n = new AudioWorkletNode(ctx, "lr-capture", { numberOfInputs: 1, numberOfOutputs: 1, channelCount: 1 });
        n.port.onmessage = (e: MessageEvent<Float32Array>) => this.handle(e.data, rate);
        this.node = n;
        worklet = true;
      } catch (e) {
        console.info("[mic] AudioWorklet unavailable, using ScriptProcessor:", e);
      }
    }
    if (!worklet) {
      const sp = ctx.createScriptProcessor(1024, 1, 1);
      sp.onaudioprocess = (e) => this.handle(new Float32Array(e.inputBuffer.getChannelData(0)), rate);
      this.node = sp;
    }
    this.source.connect(this.node!);
    this.node!.connect(this.sink);
    this.stream.getAudioTracks()[0]?.addEventListener("ended", () => { this.listening = false; });
  }

  private handle(chunk: Float32Array, rate: number) {
    if (!this.listening || !this.down || !this.opts) return;
    if (this.muted) { this.down.reset(); return; }
    const pcm = this.down.push(chunk);
    const events = this.vad.process(chunk, rate, pcm);
    const l = this.vad.lastLevel;
    this.levelListeners.forEach((cb) => cb(l));
    const opts = this.opts;
    for (const e of events) {
      if (e === "start") opts.onSpeechStart?.();
      else if (e === "discard") opts.onDiscard?.();
      else opts.onUtterance(e);
    }
  }

  /** Starts listening for one or more turns (opens the mic first if needed). */
  async start(opts: ListenOptions): Promise<void> {
    await this.open();
    this.stop();
    this.vad.reset(opts.handsFree);
    this.down?.reset();
    this.opts = opts;
    this.muted = false;
    this.listening = true;
    if (!opts.handsFree) opts.onSpeechStart?.();
  }

  /** Tap-to-talk: end the turn now and deliver what was said (or a discard). */
  finish(): void {
    if (!this.listening || !this.opts) return;
    const r = this.vad.flush();
    const opts = this.opts;
    if (r === "discard" || r === null) opts.onDiscard?.();
    else opts.onUtterance(r);
  }

  /** Ignore the mic for a moment (e.g. while a phrase is replayed) without closing it. */
  setMuted(m: boolean) {
    this.muted = m;
    if (m && this.listening) this.vad.reset(this.opts?.handsFree ?? true);
  }

  /** Stops listening without delivering a turn. The mic stays open for the next turn. */
  stop(): void {
    this.listening = false;
    this.opts = null;
    this.vad.reset(true);
    this.levelListeners.forEach((cb) => cb(0));
  }

  /** Closes the mic completely (screen closed). */
  release(): void {
    this.stop();
    try { this.source?.disconnect(); this.node?.disconnect(); this.sink?.disconnect(); } catch { /* ignore */ }
    this.stream?.getTracks().forEach((t) => t.stop());
    this.ctx?.close().catch(() => {});
    this.stream = null; this.ctx = null; this.source = null; this.node = null; this.sink = null; this.down = null;
  }
}

/** The one microphone owner for spoken turns (like iOS AudioEngine.shared). */
export const mic = new Microphone();
