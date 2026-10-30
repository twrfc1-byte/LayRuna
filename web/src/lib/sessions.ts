// Resume where you left off (CONTRACT.md "Resume where you left off (both clients)").
// One `learning_sessions` row per learner × kind × layer × target language (TTS code), holding
// the in-progress Classroom lesson or Café scene as JSON (`v: 1`, same keys as iOS) so a session
// paused on one device resumes on the other.
//
//  • Saves: a local copy at once (per user, so offline closes aren't lost), the cloud row at most
//    once every 2 s, plus a final write on close / unmount / pagehide / tab hidden.
//  • Loads: the newest `updated_at` of the local copy and the cloud row wins; a newer local copy
//    is pushed up (sync on the next open). Older than 30 days, complete, or another version → none.
//  • Completion deletes the row (and leaves a local tombstone, so an offline delete can't come back).
//  • Until the migration is applied the table is missing: everything works from the local copy,
//    logged once, never blocking a lesson.
import { useEffect, useRef, useState } from "react";
import { supabase, previewMode } from "./supabase";
import type { Correction, KeyPhrase } from "./brain";
import type { T } from "./i18n";

export type SessionKind = "lesson" | "cafe" | "deck";

export interface LessonCounts { firstTry: number; afterReteach: number; failed: number }
export interface Mistake { expected: string; said: string }

/** `lesson` state, v 1 — the exact keys iOS reads and writes. */
export interface LessonSessionState {
  v: 1;
  planStageIds: string[];
  /** Next stage to run. */
  stageIndex: number;
  completedStageIds: string[];
  /** Next check within `stageIndex`. */
  checkIndex: number;
  counts: LessonCounts;
  mistakes: Mistake[];
  retaughtStages: string[];
  /** Normalised phrase → best pronunciation score (0–100). */
  bestScores: Record<string, number>;
  learnerLines: string[];
  elapsedSec: number;
  complete?: boolean;
}

export interface CafeMessage { role: "assistant" | "user"; content: string; translation?: string }

/** `cafe` state, v 1 — the exact keys iOS reads and writes. */
export interface CafeSessionState {
  v: 1;
  stageIndex: number;
  /** Key-phrase card ids said so far (cumulative, as `cafe_turn` returns them). */
  keySaid: string[];
  /** Deck words the learner has used (target text, first form). */
  usedWords: string[];
  /** The last 16 messages. */
  messages: CafeMessage[];
  corrections: Correction[];
  /** Normalised learner line → pronunciation score (0–100). */
  pronunciation: Record<string, number>;
  elapsedSec: number;
  learnerTurns: number;
  complete?: boolean;
}

export type SessionState = LessonSessionState | CafeSessionState;
type StateOf<K extends SessionKind> = K extends "lesson" ? LessonSessionState : K extends "cafe" ? CafeSessionState : never;

/** Web-only extras kept in the local copy only (never sent): e.g. the Café's key phrases. */
export interface SessionExtras { keyPhrases?: KeyPhrase[]; stagesTotal?: number }

export interface LoadedSession<S> { state: S; updatedAt: string; extras?: SessionExtras }

const TABLE = "learning_sessions";
const DEBOUNCE_MS = 2000;
const MAX_AGE_MS = 30 * 86_400_000;
const MAX_BYTES = 60_000; // the column allows 64 KB; keep a margin
const MESSAGES = 16;

// ---------- table availability ----------

let tableMissing = false;
let warned = false;
function cloudOff(uid: string | null) { return !uid || uid === "preview" || previewMode || tableMissing; }
/** Missing table (migration not applied yet) → local only, logged once. Other errors: warned once. */
function onError(e: { code?: string; message?: string } | null) {
  if (!e) return;
  const missing = e.code === "42P01" || e.code === "PGRST205" || /learning_sessions|relation .* does not exist|schema cache/i.test(e.message ?? "");
  if (missing) tableMissing = true;
  if (!warned) {
    warned = true;
    console.info(missing ? "[sessions] learning_sessions table not found — resume uses this device only until the migration is applied." : `[sessions] cloud sync failed, kept on this device: ${e.message}`);
  }
}

// ---------- local copy ----------

interface LocalEntry { state: SessionState | null; updated_at: string; deleted?: boolean; extras?: SessionExtras }
type LocalMap = Record<string, LocalEntry>;
const localKey = (uid: string) => `layruna.web.sessions.${uid}`;
const entryKey = (kind: SessionKind, layer: string, lang: string) => `${kind}|${layer}|${lang}`;

function readLocal(uid: string): LocalMap {
  try { return JSON.parse(localStorage.getItem(localKey(uid)) ?? "{}") as LocalMap; } catch { return {}; }
}
function writeLocal(uid: string, fn: (m: LocalMap) => void) {
  try {
    const m = readLocal(uid);
    fn(m);
    // Prune old entries and tombstones.
    const now = Date.now();
    for (const [k, e] of Object.entries(m)) if (now - Date.parse(e.updated_at) > MAX_AGE_MS) delete m[k];
    localStorage.setItem(localKey(uid), JSON.stringify(m));
  } catch { /* storage unavailable: cloud only */ }
}

// ---------- validation ----------

const isObj = (x: unknown): x is Record<string, unknown> => !!x && typeof x === "object" && !Array.isArray(x);
const strs = (x: unknown): string[] => (Array.isArray(x) ? x.filter((s): s is string => typeof s === "string") : []);
const num = (x: unknown, d = 0) => (typeof x === "number" && Number.isFinite(x) ? x : d);
const scores = (x: unknown): Record<string, number> =>
  isObj(x) ? Object.fromEntries(Object.entries(x).filter(([, v]) => typeof v === "number")) as Record<string, number> : {};

/** Decodes a stored state leniently (missing fields → defaults); null if it isn't a v1 state of this kind. */
function decode(kind: SessionKind, raw: unknown): SessionState | null {
  if (!isObj(raw) || raw.v !== 1) return null;
  if (kind === "lesson") {
    const c = isObj(raw.counts) ? raw.counts : {};
    return {
      v: 1, planStageIds: strs(raw.planStageIds), stageIndex: num(raw.stageIndex), completedStageIds: strs(raw.completedStageIds),
      checkIndex: num(raw.checkIndex), counts: { firstTry: num(c.firstTry), afterReteach: num(c.afterReteach), failed: num(c.failed) },
      mistakes: (Array.isArray(raw.mistakes) ? raw.mistakes : []).filter(isObj).map((m) => ({ expected: String(m.expected ?? ""), said: String(m.said ?? "") })),
      retaughtStages: strs(raw.retaughtStages), bestScores: scores(raw.bestScores), learnerLines: strs(raw.learnerLines),
      elapsedSec: num(raw.elapsedSec), ...(raw.complete === true ? { complete: true } : {}),
    };
  }
  if (kind === "cafe") {
    return {
      v: 1, stageIndex: num(raw.stageIndex), keySaid: strs(raw.keySaid), usedWords: strs(raw.usedWords),
      messages: (Array.isArray(raw.messages) ? raw.messages : []).filter(isObj)
        .filter((m) => (m.role === "assistant" || m.role === "user") && typeof m.content === "string")
        .map((m) => ({ role: m.role as CafeMessage["role"], content: m.content as string, ...(typeof m.translation === "string" && m.translation ? { translation: m.translation } : {}) })),
      corrections: (Array.isArray(raw.corrections) ? raw.corrections : []).filter(isObj).map((c) => ({ wrong: String(c.wrong ?? ""), right: String(c.right ?? ""), tip: String(c.tip ?? "") })),
      pronunciation: scores(raw.pronunciation), elapsedSec: num(raw.elapsedSec), learnerTurns: num(raw.learnerTurns),
      ...(raw.complete === true ? { complete: true } : {}),
    };
  }
  return null;
}

const fresh = (updatedAt: string) => Date.now() - Date.parse(updatedAt) < MAX_AGE_MS;

/** Keeps a state under the size limit (drops the oldest messages / lines first). */
function fit<S extends SessionState>(s: S): S {
  const out = { ...s } as S & Partial<CafeSessionState & LessonSessionState>;
  if (out.messages) out.messages = out.messages.slice(-MESSAGES);
  if (out.mistakes) out.mistakes = out.mistakes.slice(-30);
  if (out.learnerLines) out.learnerLines = out.learnerLines.slice(-30);
  if (out.corrections) out.corrections = out.corrections.slice(-30);
  while (JSON.stringify(out).length > MAX_BYTES) {
    if (out.messages && out.messages.length > 2) out.messages = out.messages.slice(1);
    else if (out.learnerLines?.length) out.learnerLines = out.learnerLines.slice(1);
    else if (out.mistakes?.length) out.mistakes = out.mistakes.slice(1);
    else break;
  }
  return out;
}

// ---------- cloud ----------

async function upsertRemote(uid: string, kind: SessionKind, layer: string, lang: string, state: SessionState, updatedAt: string) {
  if (cloudOff(uid)) return;
  const { error } = await supabase.from(TABLE).upsert(
    { user_id: uid, kind, layer_code: layer, target_lang: lang, state, updated_at: updatedAt },
    { onConflict: "user_id,kind,layer_code,target_lang" },
  );
  onError(error);
}

async function deleteRemote(uid: string, kind: SessionKind, layer: string, lang: string) {
  if (cloudOff(uid)) return;
  const { error } = await supabase.from(TABLE).delete().eq("user_id", uid).eq("kind", kind).eq("layer_code", layer).eq("target_lang", lang);
  onError(error);
}

/** Deletes a session everywhere (local tombstone + cloud row). */
export async function deleteSession(uid: string, kind: SessionKind, layer: string, lang: string) {
  writeLocal(uid, (m) => { m[entryKey(kind, layer, lang)] = { state: null, updated_at: new Date().toISOString(), deleted: true }; });
  await deleteRemote(uid, kind, layer, lang).catch(() => {});
}

/**
 * The open session for this layer, or null (fresh start). Never throws: any failure falls back
 * to the local copy.
 */
export async function loadSession<K extends "lesson" | "cafe">(uid: string | null, kind: K, layer: string, lang: string): Promise<LoadedSession<StateOf<K>> | null> {
  if (!uid) return null;
  const local = readLocal(uid)[entryKey(kind, layer, lang)];
  let remote: { state: unknown; updated_at: string } | null = null;
  if (!cloudOff(uid)) {
    try {
      const { data, error } = await supabase.from(TABLE).select("state, updated_at")
        .eq("user_id", uid).eq("kind", kind).eq("layer_code", layer).eq("target_lang", lang).maybeSingle();
      onError(error);
      if (!error && data) remote = data as { state: unknown; updated_at: string };
    } catch (e) { onError({ message: (e as Error)?.message }); }
  }
  const lt = local ? Date.parse(local.updated_at) : -Infinity;
  const rt = remote ? Date.parse(remote.updated_at) : -Infinity;

  if (local && lt >= rt) {
    if (local.deleted) {
      if (remote) deleteRemote(uid, kind, layer, lang).catch(() => {}); // an offline delete, finish it
      return null;
    }
    const s = decode(kind, local.state);
    if (!s || s.complete || !fresh(local.updated_at)) { deleteSession(uid, kind, layer, lang); return null; }
    // The local copy is newer (closed offline, or the cloud write was cut short): sync it up.
    if (lt > rt) upsertRemote(uid, kind, layer, lang, s, local.updated_at).catch(() => {});
    return { state: s as StateOf<K>, updatedAt: local.updated_at, extras: local.extras };
  }
  if (remote) {
    const s = decode(kind, remote.state);
    if (!s || s.complete || !fresh(remote.updated_at)) { deleteSession(uid, kind, layer, lang); return null; }
    // Paused on another device: its state replaces this device's copy (and its local extras).
    writeLocal(uid, (m) => { m[entryKey(kind, layer, lang)] = { state: s, updated_at: remote!.updated_at }; });
    return { state: s as StateOf<K>, updatedAt: remote.updated_at };
  }
  return null;
}

// ---------- saving ----------

/** Throttled writer for one session: local at once, cloud ≤ 1 per 2 s, `flush()` on close. */
export class SessionSaver<S extends SessionState> {
  private pending: { state: S; at: string } | null = null;
  private timer = 0;
  private lastRemote = 0;
  private chain: Promise<void> = Promise.resolve();
  private removed = false;
  private extras: SessionExtras | undefined;

  constructor(private uid: string | null, private kind: SessionKind, private layer: string, private lang: string) {}

  get isRemoved() { return this.removed; }

  setExtras(extras: SessionExtras) { this.extras = { ...this.extras, ...extras }; }

  save(state: S) {
    if (!this.uid || this.removed) return;
    const s = fit(state);
    const at = new Date().toISOString();
    const extras = this.extras;
    writeLocal(this.uid, (m) => { m[entryKey(this.kind, this.layer, this.lang)] = { state: s, updated_at: at, ...(extras ? { extras } : {}) }; });
    this.pending = { state: s, at };
    if (this.timer) return;
    const wait = Math.max(0, this.lastRemote + DEBOUNCE_MS - Date.now());
    this.timer = window.setTimeout(() => { this.timer = 0; this.push(); }, wait);
  }

  /** Writes any pending state to the cloud now (close, unmount, pagehide, tab hidden). */
  flush() {
    if (this.timer) { window.clearTimeout(this.timer); this.timer = 0; }
    this.push();
  }

  private push() {
    const p = this.pending;
    if (!p || !this.uid || this.removed) return;
    this.pending = null;
    this.lastRemote = Date.now();
    const uid = this.uid;
    this.chain = this.chain.then(() => (this.removed ? undefined : upsertRemote(uid, this.kind, this.layer, this.lang, p.state, p.at))).catch(() => {});
  }

  /** Completed: delete the session everywhere; later saves are ignored. */
  remove(): Promise<void> {
    this.removed = true;
    this.pending = null;
    if (this.timer) { window.clearTimeout(this.timer); this.timer = 0; }
    if (!this.uid) return Promise.resolve();
    const uid = this.uid;
    this.chain = this.chain.then(() => deleteSession(uid, this.kind, this.layer, this.lang)).catch(() => {});
    return this.chain;
  }
}

/**
 * A saver for the screen's session. `snapshot()` (read at close time) returns the state to write
 * on close / unmount / pagehide / tab hidden, or null when there is nothing to keep.
 */
export function useSessionSaver<K extends "lesson" | "cafe">(uid: string | null, kind: K, layer: string, lang: string, snapshot: () => StateOf<K> | null) {
  const ref = useRef<SessionSaver<StateOf<K>> | null>(null);
  if (!ref.current) ref.current = new SessionSaver<StateOf<K>>(uid, kind, layer, lang);
  const saver = ref.current;
  const snap = useRef(snapshot);
  snap.current = snapshot;
  useEffect(() => {
    const close = () => {
      if (saver.isRemoved) return;
      const s = snap.current();
      if (s) saver.save(s);
      saver.flush();
    };
    const onHide = () => { if (document.visibilityState === "hidden") close(); };
    window.addEventListener("pagehide", close);
    document.addEventListener("visibilitychange", onHide);
    return () => {
      window.removeEventListener("pagehide", close);
      document.removeEventListener("visibilitychange", onHide);
      close();
    };
  }, [saver]);
  return saver;
}

// ---------- list screens ----------

export interface OpenSession {
  kind: "lesson" | "cafe";
  layerCode: string;
  /** 1-based stage the learner will continue with. */
  stage: number;
  /** Stage count, when known (lessons always; Café when this device has seen the scenario). */
  total: number | null;
  updatedAt: string;
}

function summarise(kind: "lesson" | "cafe", layer: string, s: SessionState, updatedAt: string, extras?: SessionExtras): OpenSession {
  if (kind === "lesson") {
    const l = s as LessonSessionState;
    const total = l.planStageIds.length || null;
    return { kind, layerCode: layer, stage: Math.min(l.stageIndex + 1, total ?? Infinity), total, updatedAt };
  }
  const c = s as CafeSessionState;
  const total = extras?.stagesTotal ?? cafeStageCount(layer);
  return { kind, layerCode: layer, stage: total ? Math.min(c.stageIndex + 1, total) : c.stageIndex + 1, total, updatedAt };
}

/** "Continue · Scene 2 of 3" (with the activity — Classroom / Café — when `withKind`). */
export function resumeLabel(t: T, o: OpenSession, withKind = false): string {
  const scene = o.total ? t("resume.scene_of", { n: o.stage, total: o.total }) : t("resume.web.scene_n", { n: o.stage });
  return [t("resume.continue"), withKind ? t(o.kind === "lesson" ? "tabs.classroom" : "tabs.cafe") : null, scene].filter(Boolean).join(" · ");
}

/** Where an open session continues. */
export const resumePath = (o: OpenSession) => (o.kind === "lesson" ? `/lesson/${o.layerCode}` : `/cafe?layer=${o.layerCode}`);

/** Café scenario stage counts this device has seen (scenarios don't change), for "Scene 2 of 3". */
const STAGES_KEY = "layruna.web.cafeStages";
export function rememberCafeStages(layer: string, count: number) {
  try { localStorage.setItem(STAGES_KEY, JSON.stringify({ ...JSON.parse(localStorage.getItem(STAGES_KEY) ?? "{}"), [layer]: count })); } catch { /* ignore */ }
}
function cafeStageCount(layer: string): number | null {
  try { return Number(JSON.parse(localStorage.getItem(STAGES_KEY) ?? "{}")[layer]) || null; } catch { return null; }
}

/**
 * The learner's open lesson / Café sessions in this target language, by layer (newest wins when
 * a layer has both). One cloud query per mount, merged with this device's copies.
 */
export function useOpenSessions(uid: string | null, lang: string): Record<string, OpenSession> {
  const [out, setOut] = useState<Record<string, OpenSession>>({});
  useEffect(() => {
    if (!uid) { setOut({}); return; }
    let live = true;
    (async () => {
      const found = new Map<string, LocalEntry & { kind: "lesson" | "cafe"; layer: string }>();
      for (const [k, e] of Object.entries(readLocal(uid))) {
        const [kind, layer, l] = k.split("|");
        if (l === lang && (kind === "lesson" || kind === "cafe")) found.set(`${kind}|${layer}`, { ...e, kind, layer });
      }
      if (!cloudOff(uid)) {
        try {
          const { data, error } = await supabase.from(TABLE).select("kind, layer_code, state, updated_at")
            .eq("user_id", uid).eq("target_lang", lang).in("kind", ["lesson", "cafe"]);
          onError(error);
          for (const r of (data ?? []) as { kind: "lesson" | "cafe"; layer_code: string; state: SessionState; updated_at: string }[]) {
            const key = `${r.kind}|${r.layer_code}`;
            const l = found.get(key);
            if (!l || Date.parse(r.updated_at) > Date.parse(l.updated_at)) found.set(key, { state: r.state, updated_at: r.updated_at, kind: r.kind, layer: r.layer_code, extras: l?.extras });
          }
        } catch (e) { onError({ message: (e as Error)?.message }); }
      }
      const res: Record<string, OpenSession> = {};
      for (const e of found.values()) {
        if (e.deleted || !fresh(e.updated_at)) continue;
        const s = decode(e.kind, e.state);
        if (!s || s.complete) continue;
        if (e.kind === "cafe" && !(s as CafeSessionState).learnerTurns && !(s as CafeSessionState).messages.some((m) => m.role === "user")) continue;
        const o = summarise(e.kind, e.layer, s, e.updated_at, e.extras);
        if (!res[e.layer] || Date.parse(o.updatedAt) > Date.parse(res[e.layer].updatedAt)) res[e.layer] = o;
      }
      if (live) setOut(res);
    })();
    return () => { live = false; };
  }, [uid, lang]);
  return out;
}

// ---------- decks (layer_progress.card_index; web-only extras on this device) ----------

/** In-session deck extras layer_progress lacks (first-pass grades, XP, drills, review queue). Local only. */
export interface DeckExtras {
  deckLen: number;
  idx: number;
  reviewing: boolean;
  queueIds: string[];
  reviewIds: string[];
  firstPass: Record<string, boolean>;
  xp: number;
  drills: { front: string; expected: string; said: string; addedAt: number }[];
  savedAt: string;
}
const deckKey = (uid: string, layer: string, lang: string) => `layruna.web.deck.${uid}.${layer}.${lang}`;
export function readDeckExtras(uid: string | null, layer: string, lang: string): DeckExtras | null {
  if (!uid) return null;
  try {
    const e = JSON.parse(localStorage.getItem(deckKey(uid, layer, lang)) ?? "null") as DeckExtras | null;
    return e && fresh(e.savedAt) ? e : null;
  } catch { return null; }
}
export function writeDeckExtras(uid: string | null, layer: string, lang: string, e: DeckExtras | null) {
  if (!uid) return;
  try {
    if (e) localStorage.setItem(deckKey(uid, layer, lang), JSON.stringify(e));
    else localStorage.removeItem(deckKey(uid, layer, lang));
  } catch { /* ignore */ }
}
