// Pure game rules ported from the iOS app. No React here.
import { ALL_CODES, previousLayer } from "../data/curriculum";

// ---------- Scoring (LayerStudyViewModel + TutorScore) ----------

/** Lower-case, accents and punctuation stripped — for exact answer matching. */
export const normalize = (s: string) =>
  s.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[¿?¡!.,;:"“”'…()]/g, " ").replace(/\s+/g, " ").trim();

const words = (s: string) => normalize(s).split(" ").filter(Boolean);

// gato/gata count as the same word.
const sameWord = (a: string, b: string) =>
  a === b || (a.length > 2 && a.length === b.length && a.slice(0, -1) === b.slice(0, -1) && /[oa]$/.test(a) && /[oa]$/.test(b));

/** Fraction of expected words that were spoken. "/" or "|" alternates accept either form. */
const CJK = /[぀-ヿ㐀-鿿가-힯]/;

/** Unspaced scripts (Japanese/Chinese): share of expected characters matched in order (LCS). */
function charMatch(expected: string, spoken: string) {
  const a = [...normalize(expected).replace(/\s/g, "")];
  const b = [...normalize(spoken).replace(/\s/g, "")];
  if (!a.length) return 0;
  const dp = Array.from({ length: a.length + 1 }, () => new Array(b.length + 1).fill(0));
  for (let i = 1; i <= a.length; i++) for (let j = 1; j <= b.length; j++) dp[i][j] = a[i - 1] === b[j - 1] ? dp[i - 1][j - 1] + 1 : Math.max(dp[i - 1][j], dp[i][j - 1]);
  return dp[a.length][b.length] / a.length;
}

export function wordMatchScore(expected: string, spoken: string): number {
  const said = words(spoken);
  const alternates = expected.split(/[/|]/).map((a) => a.trim()).filter(Boolean);
  let best = 0;
  for (const alt of alternates) {
    if (CJK.test(alt) && !/\s/.test(alt.trim())) {
      best = Math.max(best, charMatch(alt, spoken));
      continue;
    }
    const exp = [...new Set(words(alt))];
    if (!exp.length) continue;
    const hit = exp.filter((w) => said.some((s) => sameWord(w, s))).length;
    best = Math.max(best, hit / exp.length);
  }
  return best;
}

export interface Grade { key: string; xp: number; tone: "great" | "good" | "practice" }

export function tutorScore(opts: { wordMatch: number; pronunciation: number; peeked: boolean; attempts: number }) {
  let final = 0.8 * opts.wordMatch + 0.2 * opts.pronunciation;
  if (opts.peeked) final *= 0.75;
  final *= 1 - Math.min(Math.max(opts.attempts - 1, 0) * 0.05, 0.1);
  const mastered = final >= 0.7 && !opts.peeked;
  let grade: Grade;
  if (final >= 0.95 && !opts.peeked) grade = { key: "tutor.grade.perfect", xp: 20, tone: "great" };
  else if (final >= 0.75 && !opts.peeked) grade = { key: "tutor.grade.excellent", xp: 15, tone: "great" };
  else if (final >= 0.5) grade = { key: "tutor.grade.good", xp: 10, tone: "good" };
  else grade = { key: "tutor.grade.lets_practice", xp: 5, tone: "practice" };
  return { final, mastered, grade };
}

// ---------- XP & levels (HomeDashboardView) ----------

export function levelFromXP(xp: number) {
  let level = 1;
  let remaining = xp;
  while (remaining >= 100 + level * 50) {
    remaining -= 100 + level * 50;
    level++;
  }
  const needed = 100 + level * 50;
  return { level, into: remaining, needed, pct: remaining / needed };
}

/** home.level_* localization key for an XP level. */
export function levelTitleKey(level: number) {
  if (level <= 5) return "home.level_beginner";
  if (level <= 10) return "home.level_elementary";
  if (level <= 20) return "home.level_intermediate";
  if (level <= 35) return "home.level_advanced";
  if (level <= 50) return "home.level_fluent";
  return "home.level_master";
}

// ---------- Unlocking (LayerUnlockHelper.isLayerUnlocked) ----------

export interface LayerProgress {
  progress: number; // 0..1, "complete" at >= 0.9
  cardsCorrect: number;
  cardsReviewed: number;
  bestScore: number;
  lessonCompleted: boolean;
  cafeCompleted: boolean;
  /** layer_progress.card_index: where a part-done deck resumes (== card count once finished). */
  cardIndex?: number;
  /** layer_progress.struggling_words, sent back unchanged by mid-deck position saves. */
  strugglingWords?: string[];
  /** layer_progress.updated_at. */
  updatedAt?: string;
}

export const emptyProgress = (): LayerProgress => ({ progress: 0, cardsCorrect: 0, cardsReviewed: 0, bestScore: 0, lessonCompleted: false, cafeCompleted: false });

const layerNumber = (code: string) => parseInt(code, 10);
const CEFR: Record<string, string> = { a1: "1a", a2: "2a", b1: "4a", b2: "7a", c1: "10a" };

/**
 * Placement codes seen in the wild: "L0".."L5" (staircase), layer codes
 * "1a"/"2a"/"4a"/"7a"/"10a", or CEFR "a1".."c1". Returns whether it unlocks `code`.
 * (iOS compares only the first character, so "10a" counts as layer 1 there — fixed here.)
 */
export function placementUnlocks(placement: string | null, code: string): boolean {
  if (!placement) return false;
  let p = placement.trim().toLowerCase();
  p = CEFR[p] ?? p;
  if (/^\d+[a-z]$/.test(p)) {
    const pi = ALL_CODES.indexOf(p);
    return pi >= 0 && ALL_CODES.indexOf(code) <= pi;
  }
  const n = parseInt(p.replace(/^l/, ""), 10);
  return Number.isFinite(n) && n > 0 && layerNumber(code) <= n;
}

/** Numeric level 0-5 for display and fluency, from any placement code. */
export function placementNumber(placement: string | null): number {
  if (!placement) return 0;
  let p = placement.trim().toLowerCase();
  p = CEFR[p] ?? p;
  if (/^\d+[a-z]$/.test(p)) return ({ "1a": 1, "2a": 2, "4a": 3, "7a": 4, "10a": 5 } as Record<string, number>)[p] ?? Math.min(layerNumber(p), 5);
  const n = parseInt(p.replace(/^l/, ""), 10);
  return Number.isFinite(n) ? Math.max(0, Math.min(n, 5)) : 0;
}

/** The more permissive of two placement codes (profiles vs user_progress can disagree). */
export const widerPlacement = (a: string | null, b: string | null) => {
  if (!a) return b;
  if (!b) return a;
  const reach = (p: string) => ALL_CODES.filter((c) => placementUnlocks(p, c)).length;
  return reach(b) > reach(a) ? b : a;
};

export interface Lock { key: string; layer: string }

/** Next-layer lock. Order within a layer is Lesson → Deck → Café; all three unlock the next layer. */
export function lockReason(code: string, all: Record<string, LayerProgress>, placement: string | null): Lock | null {
  if (code === ALL_CODES[0]) return null;
  if ((all[code]?.progress ?? 0) >= 0.9) return null;
  if (placementUnlocks(placement, code)) return null;
  const prev = previousLayer(code);
  const p = all[prev] ?? emptyProgress();
  const layer = prev.toUpperCase();
  if (!p.lessonCompleted) return { key: "web.lock.lesson_first", layer };
  if (p.progress < 0.9) return { key: "layer.lock.study_first", layer };
  if (!p.cafeCompleted) return { key: "layer.lock.cafe_first", layer };
  return null;
}

/**
 * Within an unlocked layer: the deck opens once its lesson is done. Grandfathered when the deck
 * was already started, or when placement covers the layer (the learner tested out of it).
 */
export function deckOpen(code: string, all: Record<string, LayerProgress>, placement: string | null) {
  const p = all[code] ?? emptyProgress();
  return p.lessonCompleted || p.progress > 0 || placementUnlocks(placement, code);
}

/** Within a layer: the Café opens once the deck reaches 90%. */
export const cafeOpen = (code: string, all: Record<string, LayerProgress>) => (all[code]?.progress ?? 0) >= 0.9;

/** The Café opens once any layer's deck reaches 90% (contract; matches iOS CafeLockHelper). */
export const cafeUnlocked = (all: Record<string, LayerProgress>) =>
  Object.values(all).some((p) => p.progress >= 0.9);

// ---------- Fluency (FluencyService) ----------

export function fluencyScore(all: Record<string, LayerProgress>, placement: string | null) {
  const vals = Object.values(all);
  const total = ALL_CODES.length;
  const done = vals.filter((p) => p.progress >= 0.9).length;
  const cafe = vals.filter((p) => p.cafeCompleted).length;
  const reviewed = vals.reduce((a, p) => a + p.cardsReviewed, 0);
  const correct = vals.reduce((a, p) => a + p.cardsCorrect, 0);
  const score = placementNumber(placement) * 5 + 40 * (done / total) + 20 * (cafe / total) + (reviewed ? Math.min(correct / reviewed, 1) * 15 : 0);
  return Math.round(Math.min(score, 100));
}

/** FluencyLevel raw values (also the fluency.level.* localization keys). */
export function fluencyLevel(score: number) {
  if (score >= 90) return "fluent";
  if (score >= 75) return "advanced";
  if (score >= 60) return "upper_intermediate";
  if (score >= 45) return "intermediate";
  if (score >= 30) return "pre_intermediate";
  if (score >= 15) return "elementary";
  return "beginner";
}

// ---------- Membership (LayRunaSubscriptionManager) ----------

export type Tier = "free" | "pro" | "premium";
export const TIER_LIMITS: Record<Tier, { decks: number; games: number; cafeMinutes: number }> = {
  free: { decks: 10, games: 4, cafeMinutes: 30 },
  pro: { decks: 40, games: Infinity, cafeMinutes: 60 },
  premium: { decks: Infinity, games: Infinity, cafeMinutes: Infinity },
};
export type Feature = "premiumContent" | "weeklyAIReports" | "fluencyRadarChart" | "offlineMode";
export function hasFeature(tier: Tier, f: Feature) {
  if (f === "premiumContent") return tier !== "free";
  return tier === "premium";
}

/** Free members get every Layer 1 lesson (1a–1c); Classroom lessons from 2a need Pro. */
export const lessonIsFree = (code: string) => parseInt(code, 10) === 1;
export const canOpenLesson = (code: string, tier: Tier) => lessonIsFree(code) || hasFeature(tier, "premiumContent");

export const todayKey = () => new Date().toISOString().slice(0, 10);
