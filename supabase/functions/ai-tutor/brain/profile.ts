// LearnerProfile shape, normalisation and the deterministic event merge (pure; no I/O).
import { clamp, isObj, num, str, strArray } from "./http.ts";
import { DEFAULT_IMMERSION_LEVEL } from "./immersion.ts";
import { groundKey } from "./text.ts";

export type InsightKind = "style" | "struggle" | "strength" | "interest" | "pace";
export const INSIGHT_KINDS: InsightKind[] = ["style", "struggle", "strength", "interest", "pace"];

export interface Insight { id: string; text: string; lang: string; kind: InsightKind; edited?: boolean }
export interface Struggle { item: string; target: string; count: number; last: string }
export interface Strength { item: string; target: string }

export interface LearnerProfile {
  insights: Insight[];
  style: { examples: number; explanations: number; repetition: number };
  immersion_level: number;
  pace: "slow" | "steady" | "fast";
  speaking_confidence: number;
  struggles: Struggle[];
  strengths: Strength[];
  interests: string[];
  stats: {
    lessons: number;
    cafe: number;
    firstTryRate: number;
    /** Running totals behind firstTryRate. */
    checksTotal?: number;
    firstTryTotal?: number;
    /** Exponential moving average of seconds per completed stage. */
    secPerStage?: number;
  };
  /** Any other keys a client stored are preserved. */
  [k: string]: unknown;
}

export function defaultProfile(): LearnerProfile {
  return {
    insights: [],
    style: { examples: 0.5, explanations: 0.5, repetition: 0.5 },
    immersion_level: DEFAULT_IMMERSION_LEVEL,
    pace: "steady",
    speaking_confidence: 0.3,
    struggles: [],
    strengths: [],
    interests: [],
    stats: { lessons: 0, cafe: 0, firstTryRate: 0 },
  };
}

const r2 = (x: number) => Math.round(x * 100) / 100;

/** Coerces whatever is stored in learner_profiles.profile into a valid LearnerProfile. */
export function normalizeProfile(raw: unknown): LearnerProfile {
  const d = defaultProfile();
  if (!isObj(raw)) return d;
  const style = isObj(raw.style) ? raw.style : {};
  const stats = isObj(raw.stats) ? raw.stats : {};
  const pace = raw.pace === "slow" || raw.pace === "fast" || raw.pace === "steady" ? raw.pace : d.pace;
  const out: LearnerProfile = {
    ...raw,
    insights: (Array.isArray(raw.insights) ? raw.insights : []).filter(isObj).map((i, n) => ({
      id: str(i.id, 40) || `k${n + 1}`,
      text: str(i.text, 200),
      lang: str(i.lang, 12),
      kind: (INSIGHT_KINDS as string[]).includes(i.kind as string) ? i.kind as InsightKind : "style",
      ...(i.edited === true ? { edited: true } : {}),
    })).filter((i) => i.text).slice(0, 20),
    style: {
      examples: clamp(num(style.examples, 0.5), 0, 1),
      explanations: clamp(num(style.explanations, 0.5), 0, 1),
      repetition: clamp(num(style.repetition, 0.5), 0, 1),
    },
    immersion_level: clamp(num(raw.immersion_level, DEFAULT_IMMERSION_LEVEL), 0, 1),
    pace,
    speaking_confidence: clamp(num(raw.speaking_confidence, 0.3), 0, 1),
    struggles: (Array.isArray(raw.struggles) ? raw.struggles : []).filter(isObj).map((s) => ({
      item: str(s.item, 120),
      target: str(s.target, 12),
      count: Math.max(1, Math.round(num(s.count, 1))),
      last: str(s.last, 10),
    })).filter((s) => s.item).slice(0, 40),
    strengths: (Array.isArray(raw.strengths) ? raw.strengths : []).filter(isObj).map((s) => ({
      item: str(s.item, 120),
      target: str(s.target, 12),
    })).filter((s) => s.item).slice(0, 20),
    interests: strArray(raw.interests, 20, 60),
    stats: {
      ...stats,
      lessons: Math.max(0, Math.round(num(stats.lessons, 0))),
      cafe: Math.max(0, Math.round(num(stats.cafe, 0))),
      firstTryRate: clamp(num(stats.firstTryRate, 0), 0, 1),
    },
  };
  return out;
}

export interface SessionEvents {
  durationSec: number;
  stagesCompleted: number;
  stagesTotal: number;
  checks: { firstTry: number; afterReteach: number; failed: number };
  retaughtStages: string[];
  mistakes: { expected: string; said: string }[];
  inputs: { spoken: number; typed: number };
  learnerLines: string[];
  reteachHelped: boolean | null;
}

export function parseEvents(raw: unknown): SessionEvents {
  const e = isObj(raw) ? raw : {};
  const checks = isObj(e.checks) ? e.checks : {};
  const inputs = isObj(e.inputs) ? e.inputs : {};
  const nn = (v: unknown, max: number) => clamp(Math.round(num(v, 0)), 0, max);
  return {
    durationSec: nn(e.durationSec, 6 * 3600),
    stagesCompleted: nn(e.stagesCompleted, 50),
    stagesTotal: nn(e.stagesTotal, 50),
    checks: { firstTry: nn(checks.firstTry, 500), afterReteach: nn(checks.afterReteach, 500), failed: nn(checks.failed, 500) },
    retaughtStages: strArray(e.retaughtStages, 20, 60),
    mistakes: (Array.isArray(e.mistakes) ? e.mistakes : []).filter(isObj)
      .map((m) => ({ expected: str(m.expected, 120), said: str(m.said, 120) }))
      .filter((m) => m.expected)
      .slice(0, 20),
    inputs: { spoken: nn(inputs.spoken, 1000), typed: nn(inputs.typed, 1000) },
    learnerLines: strArray(e.learnerLines, 12, 300),
    reteachHelped: typeof e.reteachHelped === "boolean" ? e.reteachHelped : null,
  };
}

/**
 * Deterministic merge of one session's events into the profile.
 * - counts & running firstTryRate
 * - struggles from mistakes (count/last), top 30 kept
 * - immersion_level ±0.05 (clamped 0.05–0.95)
 * - speaking_confidence from spoken share blended with success
 * - pace from seconds per completed stage (EMA)
 */
export function mergeEvents(
  profileIn: LearnerProfile,
  ev: SessionEvents,
  source: "lesson" | "cafe",
  targetLang: string,
  today: string,
  strengthItem?: string,
): LearnerProfile {
  const p: LearnerProfile = structuredClone(profileIn);
  const stats = { ...p.stats };
  if (source === "lesson") stats.lessons += 1; else stats.cafe += 1;

  const { firstTry, afterReteach, failed } = ev.checks;
  const totalChecks = firstTry + afterReteach + failed;
  const sessionRate = totalChecks > 0 ? firstTry / totalChecks : null;
  if (totalChecks > 0) {
    stats.checksTotal = (stats.checksTotal ?? 0) + totalChecks;
    stats.firstTryTotal = (stats.firstTryTotal ?? 0) + firstTry;
    stats.firstTryRate = r2(stats.firstTryTotal / Math.max(1, stats.checksTotal));
  }

  // Struggles
  const struggles = [...p.struggles];
  for (const m of ev.mistakes) {
    const k = groundKey(m.expected);
    if (!k) continue;
    const hit = struggles.find((s) => s.target === targetLang && groundKey(s.item) === k);
    if (hit) { hit.count += 1; hit.last = today; } else struggles.push({ item: m.expected, target: targetLang, count: 1, last: today });
  }
  struggles.sort((a, b) => b.count - a.count || b.last.localeCompare(a.last));
  p.struggles = struggles.slice(0, 30);

  // Strengths: a clean lesson on a scenario counts as a strength.
  if (strengthItem && sessionRate !== null && sessionRate >= 0.8 && failed === 0) {
    if (!p.strengths.some((s) => s.target === targetLang && s.item === strengthItem)) {
      p.strengths = [...p.strengths, { item: strengthItem, target: targetLang }].slice(-20);
    }
  }

  // Immersion
  const reteachRate = ev.stagesTotal > 0 ? ev.retaughtStages.length / ev.stagesTotal : (ev.retaughtStages.length ? 1 : 0);
  let lvl = p.immersion_level;
  if (totalChecks > 0) {
    if (failed > 0 || reteachRate >= 0.5) lvl -= 0.05;
    else if (sessionRate! >= 0.8 && ev.retaughtStages.length === 0) lvl += 0.05;
  }
  p.immersion_level = r2(clamp(lvl, 0.05, 0.95));

  // Speaking confidence
  const inputsTotal = ev.inputs.spoken + ev.inputs.typed;
  if (inputsTotal > 0) {
    const spokenShare = ev.inputs.spoken / inputsTotal;
    const success = sessionRate ?? (ev.stagesTotal > 0 ? ev.stagesCompleted / ev.stagesTotal : 0.5);
    const session = 0.6 * spokenShare + 0.4 * success;
    p.speaking_confidence = r2(clamp(0.7 * p.speaking_confidence + 0.3 * session, 0, 1));
  }

  // Pace
  if (ev.durationSec > 0 && ev.stagesCompleted > 0) {
    const sps = ev.durationSec / ev.stagesCompleted;
    stats.secPerStage = Math.round(stats.secPerStage ? 0.7 * stats.secPerStage + 0.3 * sps : sps);
    p.pace = stats.secPerStage < 90 ? "fast" : stats.secPerStage > 240 ? "slow" : "steady";
  }

  // Style: repetition need rises with failures, falls with clean runs; examples up when a reteach helped.
  const style = { ...p.style };
  if (failed > 0) style.repetition += 0.03;
  else if (sessionRate !== null && sessionRate >= 0.9) style.repetition -= 0.02;
  if (ev.reteachHelped === true && ev.retaughtStages.length > 0) style.examples += 0.02;
  p.style = {
    examples: r2(clamp(style.examples, 0, 1)),
    explanations: r2(clamp(style.explanations, 0, 1)),
    repetition: r2(clamp(style.repetition, 0, 1)),
  };

  p.stats = stats;
  return p;
}

/** Keeps user-edited insights verbatim, then fills with fresh ones (max 8, ≤ 90 chars). */
export function mergeInsights(
  existing: Insight[],
  fresh: { text: string; kind: string }[],
  lang: string,
): Insight[] {
  const out: Insight[] = existing.filter((i) => i.edited === true).slice(0, 8);
  const byText = new Map(existing.map((i) => [groundKey(i.text), i]));
  let n = 0;
  for (const f of fresh) {
    if (out.length >= 8) break;
    let text = f.text.trim().replace(/\s+/g, " ");
    if (!text) continue;
    if (text.length > 90) {
      const cut = text.slice(0, 89);
      const sp = cut.lastIndexOf(" ");
      text = (sp > 40 ? cut.slice(0, sp) : cut).replace(/[,;:\s]+$/, "") + "…";
    }
    const key = groundKey(text);
    if (out.some((i) => groundKey(i.text) === key)) continue;
    const kind = (INSIGHT_KINDS as string[]).includes(f.kind) ? f.kind as InsightKind : "style";
    const prev = byText.get(key);
    out.push({ id: prev?.id ?? `k${Date.now().toString(36)}${(n++).toString(36)}`, text, lang, kind });
  }
  return out;
}

/** Adds explicit interests (deduped, case-insensitive), cap 20. */
export function mergeInterests(existing: string[], add: string[]): string[] {
  const out = [...existing];
  for (const a of add) {
    const t = a.trim().slice(0, 60);
    if (t && !out.some((x) => x.toLowerCase() === t.toLowerCase())) out.push(t);
  }
  return out.slice(-20);
}
