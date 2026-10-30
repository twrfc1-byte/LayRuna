// The spoken call between tutor and learner, shared by the Classroom and Café screens — the web
// twin of iOS `Core/ConversationEngine.swift` (CONTRACT.md "Phase 3"). Screens decide WHAT is
// said; the engine handles HOW:
//
//  • Tutor lines: her native ElevenLabs voice (no browser TTS), captioned, through the live video
//    when it is on screen.
//  • Learner turns: hands-free — the mic opens when she finishes and closes on silence. Tap-to-talk
//    and typing are always available. Barge-in only where the mic can't hear her: the browser's
//    echo cancellation is on AND the live video tutor isn't playing (WebRTC audio).
//  • Honest pause and retry: a voice, speech or brain failure shows `voice.connection_lost` and
//    retries the same step with backoff (1, 2, 4, 8, 8… s) until it works or the screen closes.
//    400/401/403/429 and a denied mic are not retried.
import { useEffect, useRef, useSyncExternalStore } from "react";
import { isAutoplayBlocked, isLiveAvatarOn, prefetchTutor, speakTutorStrict, stopTutor, VoiceError, type SpeakTutorOptions } from "./voice";
import { recognize, scoreAgainst, SpeechError, type PronunciationScore } from "./azureSpeech";
import { mic, MicError, wav, type Utterance } from "./mic";

export type Phase =
  | { kind: "idle" }
  | { kind: "tutorSpeaking" }
  | { kind: "listening" }       // mic open, waiting for the learner
  | { kind: "learnerSpeaking" } // VAD heard speech (or recording, in tap-to-talk)
  | { kind: "thinking" }        // recognising / waiting on the brain
  | { kind: "reconnecting"; attempt: number };

export interface Caption {
  id: string;
  speaker: "tutor" | "learner";
  text: string;
  translation?: string;
  pronunciation?: PronunciationScore;
}

export interface LearnerAnswer {
  /** Spoken words (lexical form) or the typed text — use for matching. */
  text: string;
  /** Formatted for captions. */
  display: string;
  pronunciation?: PronunciationScore;
  spoken: boolean;
}

export type Outcome = { kind: "answered"; answer: LearnerAnswer } | { kind: "silent" };

export interface EngineSnapshot {
  phase: Phase;
  captions: Caption[];
  handsFree: boolean;
  /** i18n key of a short message under the call (reconnecting, mic off, …), or null. */
  notice: string | null;
  /** A learner turn is open (typing / options / tap-to-talk resolve it). */
  turnOpen: boolean;
  /** The mic is open for the current turn. */
  micOn: boolean;
  /** Speech recognition isn't usable this session (not configured / limit reached): typing only. */
  speechOff: boolean;
}

export class Cancelled extends Error {
  constructor() { super("cancelled"); this.name = "Cancelled"; }
}

const TAP_TO_TALK_KEY = "conversation.tapToTalk";
const uid = () => Math.random().toString(36).slice(2);

function readTapToTalk(): boolean {
  try { return localStorage.getItem(TAP_TO_TALK_KEY) === "1"; } catch { return false; }
}

/** HTTP status of a brain / edge-function / voice error, when there is one. */
export function statusOf(e: unknown): number | undefined {
  const any = e as { status?: unknown; context?: unknown } | null;
  if (!any) return undefined;
  if (typeof any.status === "number") return any.status;
  if (any.context instanceof Response) return any.context.status;
  return undefined;
}

/** Connection-type failures are retried; real answers (plan, limits, bad request, mic off) are not. */
export function isRetryable(e: unknown): boolean {
  if (e instanceof Cancelled) return false;
  if (e instanceof MicError) return false;
  if (e instanceof SpeechError) {
    if (e.kind !== "unavailable") return false;
  }
  if (isAutoplayBlocked(e)) return true;
  const s = statusOf(e);
  if (s === 400 || s === 401 || s === 403 || s === 429) return false;
  return true;
}

/** i18n key for an error shown as-is (not retried). */
export function errorKey(e: unknown): string {
  if (e instanceof MicError) return e.code === "denied" ? "web.mic.blocked" : "conversation.mic_unavailable";
  if (e instanceof SpeechError && e.kind === "not_configured") return "conversation.speech_unavailable";
  const s = statusOf(e);
  if (s === 429) return "conversation.daily_limit";
  if (s === 403) return "conversation.plan_required";
  if (s === 401 || (e instanceof SpeechError && e.kind === "not_signed_in")) return "conversation.signed_out";
  return "voice.connection_lost";
}

export interface EngineConfig {
  /** Locale the learner speaks (the target TTS code, e.g. "es-ES"). */
  locale: string;
  /** Voice for tutor lines (personality, rate, targetLocale, access token getter). */
  voice: () => Promise<SpeakTutorOptions>;
  /** Café: score pronunciation of free turns against what was recognised (in the background). */
  scoreFreeTurns?: boolean;
}

export class ConversationEngine {
  private snap: EngineSnapshot;
  private listeners = new Set<() => void>();
  private closed = false;
  private turn: { resolve: (o: Outcome) => void; reject: (e: unknown) => void; reference: string | null } | null = null;
  private turnId = 0;
  private bargeInUtterance: Utterance | null = null;
  private bargeInWatching = false;
  private waits = new Set<() => void>();

  constructor(public config: EngineConfig) {
    this.snap = ConversationEngine.fresh();
  }

  private static fresh(): EngineSnapshot {
    return { phase: { kind: "idle" }, captions: [], handsFree: !readTapToTalk(), notice: null, turnOpen: false, micOn: false, speechOff: false };
  }

  // ---------- store (useSyncExternalStore) ----------

  subscribe = (cb: () => void) => { this.listeners.add(cb); return () => { this.listeners.delete(cb); }; };
  getSnapshot = () => this.snap;
  private set(p: Partial<EngineSnapshot>) {
    this.snap = { ...this.snap, ...p };
    this.listeners.forEach((cb) => cb());
  }
  private setPhase(kind: Exclude<Phase["kind"], "reconnecting">) { this.set({ phase: { kind } as Phase }); }
  get phase() { return this.snap.phase.kind; }

  setHandsFree(on: boolean) {
    try { localStorage.setItem(TAP_TO_TALK_KEY, on ? "0" : "1"); } catch { /* ignore */ }
    this.set({ handsFree: on });
    if (!this.turn) return;
    if (on && !this.snap.micOn) this.openMic(10);
    else if (!on && this.snap.micOn && !mic.isSpeaking) { this.cancelMic(); this.setPhase("listening"); }
  }

  /** Adds a caption (e.g. a tutor line shown without being spoken). */
  addCaption(c: Omit<Caption, "id">): string {
    const id = uid();
    this.set({ captions: [...this.snap.captions, { ...c, id }] });
    return id;
  }
  updateCaption(id: string, patch: Partial<Caption>) {
    this.set({ captions: this.snap.captions.map((c) => (c.id === id ? { ...c, ...patch } : c)) });
  }
  clearCaptions() { this.set({ captions: [] }); }

  // ---------- Tutor ----------

  /**
   * Says one tutor line (captioned) and returns when she has finished or was interrupted.
   * Retries honestly until the voice is back.
   */
  async say(text: string, o: { translation?: string; caption?: boolean; bargeIn?: boolean } = {}): Promise<void> {
    const clean = text.replace(/\*\*/g, "").trim();
    if (!clean || this.closed) return;
    // Captions keep the brain's **target phrase** marks (screens render them bold); the voice doesn't.
    if (o.caption !== false) this.addCaption({ speaker: "tutor", text: text.trim(), translation: o.translation });
    await this.retrying(async () => {
      this.setPhase("tutorSpeaking");
      if (o.bargeIn !== false && this.canBargeIn()) this.startBargeInWatch();
      try {
        await speakTutorStrict(clean, await this.config.voice());
      } finally {
        this.stopBargeInWatch();
      }
    });
    if (this.phase === "tutorSpeaking") this.setPhase("idle");
  }

  /** Replays a phrase (tap on the whiteboard / a caption) without touching the lesson's flow. */
  async replay(text: string): Promise<void> {
    const k = this.phase;
    if (this.closed || !(k === "idle" || k === "listening")) return;
    if (mic.isSpeaking) return;
    mic.setMuted(true); // the mic must not take her voice for the learner's
    try { await speakTutorStrict(text.replace(/\*\*/g, ""), await this.config.voice()); } catch { /* a replay is best-effort */ }
    finally { mic.setMuted(false); }
  }

  /** Starts fetching lines that are about to be said, so they play without a gap. */
  async prefetch(lines: string[]) {
    try { prefetchTutor(lines.map((l) => l.replace(/\*\*/g, "")), await this.config.voice()); } catch { /* ignore */ }
  }

  /** Barge-in needs a mic that can't hear the tutor: echo cancellation on, and not the live video. */
  private canBargeIn(): boolean {
    if (!this.snap.handsFree) return false;
    if (!mic.isOpen || !mic.echoCancellation()) return false;
    return !isLiveAvatarOn();
  }

  private startBargeInWatch() {
    this.bargeInUtterance = null;
    this.bargeInWatching = true;
    mic.start({
      handsFree: true,
      onSpeechStart: () => {
        if (this.phase !== "tutorSpeaking") return;
        stopTutor();
        this.setPhase("learnerSpeaking");
      },
      onUtterance: (u) => {
        this.bargeInUtterance = u;
        this.bargeInWatching = false;
        mic.stop();
      },
      onDiscard: () => {
        // A cough or a knock, not a turn: the next listen() opens the mic as usual.
        if (this.phase !== "learnerSpeaking") return;
        this.bargeInWatching = false;
        mic.stop();
        this.setPhase("idle");
      },
    }).catch(() => { this.bargeInWatching = false; });
  }

  private stopBargeInWatch() {
    // Keep the mic open if the learner is mid-sentence — listen() picks the turn up.
    if (this.phase !== "learnerSpeaking" && !this.bargeInUtterance && this.bargeInWatching) {
      this.bargeInWatching = false;
      mic.stop();
    }
  }

  // ---------- Learner ----------

  /**
   * One learner turn. Hands-free: the mic opens now and closes on silence. Tap-to-talk: the mic
   * opens on tapToTalk(). Typing (submitTyped) always works. `reference`, when given, is the
   * phrase being practised — used ONLY for pronunciation scoring. `openMic: false` waits for a tap
   * (after a silent re-prompt).
   */
  async listen(o: { reference?: string | null; waitForSpeech?: number; openMic?: boolean } = {}): Promise<Outcome> {
    if (this.closed) throw new Cancelled();
    const reference = o.reference ?? null;
    this.set({ notice: null });
    // A turn started over the tutor (barge-in) is waiting to be recognised.
    if (this.bargeInUtterance) {
      const u = this.bargeInUtterance; this.bargeInUtterance = null;
      return this.recogniseAsTurn(u, reference);
    }
    if (this.phase === "learnerSpeaking" && this.bargeInWatching) {
      // Still talking over the end of her line — wait for the end of their turn (cap 20 s).
      const deadline = Date.now() + 21000;
      while (!this.bargeInUtterance && this.bargeInWatching && Date.now() < deadline && !this.closed) await this.sleep(100);
      this.bargeInWatching = false;
      if (this.bargeInUtterance) {
        const u = this.bargeInUtterance; this.bargeInUtterance = null;
        return this.recogniseAsTurn(u, reference);
      }
      mic.stop();
    }
    return new Promise<Outcome>((resolve, reject) => {
      this.turn = { resolve, reject, reference };
      this.set({ turnOpen: true });
      this.setPhase("listening");
      if (this.snap.handsFree && o.openMic !== false) this.openMic(o.waitForSpeech ?? 10);
    });
  }

  private async recogniseAsTurn(u: Utterance, reference: string | null): Promise<Outcome> {
    try {
      const out = await this.recognise(u, reference);
      if (out.kind === "answered") this.pushLearnerCaption(out.answer, u);
      if (this.phase === "thinking") this.setPhase("idle");
      return out;
    } catch (e) {
      if (e instanceof Cancelled) throw e;
      // Speech can't be used (not configured, limit…): the turn continues by typing.
      this.speechUnavailable(e);
      return this.listen({ reference, openMic: false });
    }
  }

  private speechUnavailable(e: unknown) {
    console.warn("[conversation] speech unavailable:", (e as Error)?.message ?? e);
    this.set({ speechOff: true, micOn: false, notice: errorKey(e) });
    if (this.turn) this.setPhase("listening");
  }

  /** Opens the mic for the open turn. Hands-free ends on silence; tap mode records until the next tap. */
  private openMic(waitForSpeech: number, tap = false) {
    if (this.snap.speechOff || this.closed) return;
    const id = ++this.turnId;
    let speechStarted = tap;
    let timer = 0;
    const armTimer = () => {
      window.clearTimeout(timer);
      if (tap) return;
      timer = window.setTimeout(() => {
        if (id === this.turnId && this.turn && !speechStarted) { this.cancelMic(); this.resolveTurn({ kind: "silent" }); }
      }, waitForSpeech * 1000);
    };
    this.set({ micOn: true });
    mic.start({
      handsFree: !tap,
      onSpeechStart: () => {
        if (id !== this.turnId) return;
        speechStarted = true;
        window.clearTimeout(timer);
        this.setPhase("learnerSpeaking");
      },
      onDiscard: () => {
        if (id !== this.turnId) return;
        if (tap) { this.cancelMic(); this.resolveTurn({ kind: "silent" }); return; }
        speechStarted = false;
        this.setPhase("listening");
        armTimer();
      },
      onUtterance: (u) => {
        if (id !== this.turnId || !this.turn) return;
        window.clearTimeout(timer);
        this.turnId++;
        mic.stop();
        this.set({ micOn: false });
        const turn = this.turn;
        this.recognise(u, turn.reference).then((out) => {
          if (this.turn !== turn) return; // typed / tapped meanwhile: that answer won
          if (out.kind === "answered") this.pushLearnerCaption(out.answer, u);
          this.resolveTurn(out);
        }, (e) => {
          if (e instanceof Cancelled || this.turn !== turn) return;
          this.speechUnavailable(e);
        });
      },
    }).then(() => {
      if (id !== this.turnId) mic.stop(); // turn resolved while the permission prompt was up
      else armTimer();
    }, (e) => {
      if (id !== this.turnId) return;
      // Mic off / unsupported: the turn stays open for typing and options (never a dead end).
      this.set({ micOn: false, notice: errorKey(e) });
      if (this.turn) this.setPhase("listening");
    });
  }

  private cancelMic() {
    this.turnId++;
    mic.stop();
    this.set({ micOn: false });
  }

  /** Tap-to-talk: first tap opens the mic (recording from the first sample), second tap ends the turn. */
  tapToTalk() {
    if (!this.turn) return;
    if (this.snap.micOn) {
      if (mic.isSpeaking && !this.snap.handsFree) mic.finish();
      else if (this.snap.handsFree) { /* hands-free: the turn ends on silence */ mic.finish(); }
      return;
    }
    stopTutor();
    this.set({ notice: null });
    this.openMic(30, true);
  }

  /** The learner typed (or tapped an option / a suggestion) instead of speaking. */
  submitTyped(text: string) {
    const t = text.trim();
    if (!t || !this.turn) return;
    this.cancelMic();
    const answer: LearnerAnswer = { text: t, display: t, spoken: false };
    this.pushLearnerCaption(answer);
    this.resolveTurn({ kind: "answered", answer });
  }

  private pushLearnerCaption(a: LearnerAnswer, u?: Utterance) {
    const id = this.addCaption({ speaker: "learner", text: a.display, pronunciation: a.pronunciation });
    // Café: free turns get a pronunciation score in the background, against what was recognised.
    if (u && a.spoken && !a.pronunciation && this.config.scoreFreeTurns) {
      scoreAgainst(wav(u.pcm), this.config.locale, a.text).then((p) => { if (p && !this.closed) this.updateCaption(id, { pronunciation: p }); });
    }
  }

  private resolveTurn(o: Outcome) {
    const t = this.turn;
    if (!t) return;
    this.turn = null;
    this.set({ turnOpen: false, micOn: false });
    if (this.phase === "listening" || this.phase === "learnerSpeaking" || this.phase === "thinking") this.setPhase("idle");
    t.resolve(o);
  }

  /** Speech → text (+ pronunciation), retried honestly on connection failures. */
  private async recognise(u: Utterance, reference: string | null): Promise<Outcome> {
    this.setPhase("thinking");
    try {
      const r = await this.retrying(() => recognize(wav(u.pcm), this.config.locale, reference));
      return { kind: "answered", answer: { text: r.text, display: r.display, pronunciation: r.pronunciation, spoken: true } };
    } catch (e) {
      if (e instanceof SpeechError && e.kind === "nothing_heard") return { kind: "silent" };
      throw e;
    }
  }

  // ---------- Honest pause and retry ----------

  /**
   * Runs `op`; on a connection-type failure shows "reconnecting" and retries with backoff
   * (1, 2, 4, 8, 8… s) until it works or the screen closes. Other errors are thrown as-is.
   */
  async retrying<T>(op: () => Promise<T>): Promise<T> {
    let attempt = 0;
    for (;;) {
      if (this.closed) throw new Cancelled();
      const before = this.phase;
      try {
        const v = await op();
        if (attempt > 0) {
          this.set({ notice: null });
          if (this.snap.phase.kind === "reconnecting") this.set({ phase: { kind: before === "reconnecting" ? "idle" : before } as Phase });
        }
        return v;
      } catch (e) {
        if (this.closed) throw new Cancelled();
        if (!isRetryable(e)) throw e;
        attempt++;
        if (isAutoplayBlocked(e)) {
          // The browser wants a tap before audio can play: wait for one, then carry on.
          this.set({ phase: { kind: "reconnecting", attempt }, notice: "conversation.tap_to_continue" });
          await this.nextGesture();
          continue;
        }
        this.set({ phase: { kind: "reconnecting", attempt }, notice: "voice.reconnecting" });
        console.warn(`[conversation] ${(e as Error)?.message ?? e} — retry ${attempt}`);
        await this.sleep(Math.min(8, 2 ** (attempt - 1)) * 1000);
      }
    }
  }

  private sleep(ms: number): Promise<void> {
    return new Promise((resolve, reject) => {
      if (this.closed) return reject(new Cancelled());
      const done = () => { window.clearTimeout(id); this.waits.delete(cancel); };
      const cancel = () => { done(); reject(new Cancelled()); };
      const id = window.setTimeout(() => { done(); resolve(); }, ms);
      this.waits.add(cancel);
    });
  }

  private nextGesture(): Promise<void> {
    return new Promise((resolve, reject) => {
      if (this.closed) return reject(new Cancelled());
      const done = () => { window.removeEventListener("pointerdown", go, true); window.removeEventListener("keydown", go, true); this.waits.delete(cancel); };
      const go = () => { done(); resolve(); };
      const cancel = () => { done(); reject(new Cancelled()); };
      window.addEventListener("pointerdown", go, true);
      window.addEventListener("keydown", go, true);
      this.waits.add(cancel);
    });
  }

  // ---------- Lifecycle ----------

  get isClosed() { return this.closed; }

  /** (Re)opens the engine for a new screen session — React StrictMode mounts effects twice. */
  reopen() {
    this.closed = false;
    this.turn = null;
    this.bargeInUtterance = null;
    this.bargeInWatching = false;
    this.snap = ConversationEngine.fresh();
    this.listeners.forEach((cb) => cb());
  }

  /** Screen closed: stop talking, close the mic, cancel retries. */
  close() {
    if (this.closed) return;
    this.closed = true;
    stopTutor();
    this.turnId++;
    mic.release();
    [...this.waits].forEach((c) => c());
    const t = this.turn;
    this.turn = null;
    t?.reject(new Cancelled());
    this.set({ phase: { kind: "idle" }, turnOpen: false, micOn: false });
  }
}

/**
 * One engine per screen mount; closed on unmount. Re-renders on every engine change.
 * `config` is read when needed, so voice settings can change mid-call.
 */
export function useConversation(config: EngineConfig): [ConversationEngine, EngineSnapshot] {
  const ref = useRef<ConversationEngine | null>(null);
  if (!ref.current) ref.current = new ConversationEngine(config);
  const engine = ref.current;
  engine.config = config;
  // Declared before the screen's own effects, so it reopens first on (StrictMode) remounts.
  useEffect(() => {
    if (engine.isClosed) engine.reopen();
    return () => engine.close();
  }, [engine]);
  const snap = useSyncExternalStore(engine.subscribe, engine.getSnapshot);
  return [engine, snap];
}

export { VoiceError };
