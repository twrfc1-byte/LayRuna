// Grounding: every target phrase the tutor teaches or checks must come from the layer's cards.
// Pure functions (no I/O) so they can be unit-tested offline.
import { hash32, isObj, rng, str } from "./http.ts";
import { editSimilarity, groundKey, meaningSimilarity } from "./text.ts";

export interface Card { id: string; front: string; back: string }

export interface Alt {
  /** Target text as it appears on the card (one alternate). */
  text: string;
  key: string;
  cardId: string;
  front: string;
  /** Position of this alternate on the card (0 = the card's main answer). */
  order: number;
}

/** Splits a card back into alternates on "/" and "|"; adds a variant without "(…)" asides. */
export function splitBack(back: string): string[] {
  const out: string[] = [];
  const seen = new Set<string>();
  const add = (t: string) => {
    const k = groundKey(t);
    if (t && k && !seen.has(k)) { seen.add(k); out.push(t); }
  };
  for (const part of back.split(/[/|]/)) {
    const p = part.trim();
    if (!p) continue;
    add(p);
    const np = p.replace(/\s*\([^)]*\)\s*/g, " ").replace(/\s+/g, " ").trim();
    if (np !== p) add(np);
  }
  return out;
}

export class PhraseIndex {
  readonly cards: Card[];
  readonly alts: Alt[] = [];
  private byKey = new Map<string, Alt>();
  private byCard = new Map<string, Alt[]>();
  private cardById = new Map<string, Card>();

  constructor(cards: Card[]) {
    this.cards = cards;
    for (const c of cards) {
      this.cardById.set(c.id, c);
      const list: Alt[] = [];
      splitBack(c.back).forEach((text, order) => {
        const alt: Alt = { text, key: groundKey(text), cardId: c.id, front: c.front, order };
        list.push(alt);
        this.alts.push(alt);
        if (!this.byKey.has(alt.key)) this.byKey.set(alt.key, alt);
      });
      this.byCard.set(c.id, list);
    }
  }

  card(id: string): Card | undefined { return this.cardById.get(id); }
  altsOf(cardId: string): Alt[] { return this.byCard.get(cardId) ?? []; }
  primary(cardId: string): Alt | null { return this.altsOf(cardId)[0] ?? null; }

  /** Exact match after normalisation (accents/punctuation/case/spaces-for-CJK ignored). */
  exact(text: string): Alt | null {
    const k = groundKey(text);
    return k ? this.byKey.get(k) ?? null : null;
  }

  /** Near-exact match (typos, a missing article…). */
  fuzzy(text: string, min = 0.85): Alt | null {
    const k = groundKey(text);
    if (!k) return null;
    let best: Alt | null = null, bestS = 0;
    for (const a of this.alts) {
      const s = editSimilarity(k, a.key);
      if (s > bestS) { bestS = s; best = a; }
    }
    return bestS >= min ? best : null;
  }

  /** Card whose front (base-language meaning) best matches `base`. */
  byMeaning(base: string, min = 0.5): Card | null {
    if (!base) return null;
    let best: Card | null = null, bestS = 0;
    for (const c of this.cards) {
      const s = meaningSimilarity(base, c.front);
      if (s > bestS) { bestS = s; best = c; }
    }
    return bestS >= min ? best : null;
  }

  /**
   * Grounds a target string: exact → fuzzy → the card the model said it used → best card by base meaning.
   * Returns null when nothing credible matches (the item must then be dropped).
   */
  ground(text: string, opts: { cardId?: string; base?: string; allowMeaning?: boolean } = {}): Alt | null {
    const e = this.exact(text);
    if (e) return e;
    const f = this.fuzzy(text);
    if (f) return f;
    if (opts.cardId && this.cardById.has(opts.cardId)) return this.primary(opts.cardId);
    if (opts.allowMeaning && opts.base) {
      const c = this.byMeaning(opts.base);
      if (c) return this.primary(c.id);
    }
    return null;
  }

  /** True when `text` is a card phrase (exact, after normalisation). */
  isGrounded(text: string): boolean { return !!this.exact(text); }
}

// ---------- plan types ----------

export interface Phrase {
  target: string;
  base: string;
  cardId: string;
  note: string | null;
  /** Internal: base-language prompt that elicits this phrase (used for synthesized checks). */
  ask?: string;
}
export interface ChooseCheck { kind: "choose"; prompt: string; options: string[]; correctIndex: number; explanation: string }
export interface ProduceCheck { kind: "produce"; prompt: string; expected: string[]; hint: string }
export type Check = ChooseCheck | ProduceCheck;
/** Useful phrases the deck doesn't cover (e.g. booking by phone). Shown, never graded; reviewed by a native teacher. */
export interface Extra { target: string; base: string }
export interface PlanStage { id: string; teach: { text: string; phrases: Phrase[]; culture: string | null; extras?: Extra[] }; checks: Check[] }
export interface RecapItem { target: string; base: string; cardId: string }
export interface PlanCore { stages: PlanStage[]; recap: RecapItem[] }
export interface StageSpec { id: string; phraseHints: string[] }

export interface GroundReport { repaired: number; dropped: number; synthesized: number }

const MAX_EXTRAS = 3, MAX_PHRASES = 6, MAX_CHECKS = 4, MAX_EXPECTED = 8, MAX_RECAP = 12;

/** Cards whose base meaning matches a stage's English phrase hints (best first). */
export function hintCards(spec: StageSpec, idx: PhraseIndex, exclude: Set<string> = new Set(), limit = 3): string[] {
  const scored = idx.cards
    .map((c) => ({ id: c.id, s: Math.max(0, ...spec.phraseHints.map((h) => meaningSimilarity(h, c.front))) }))
    .filter((x) => x.s >= 0.5)
    .sort((a, b) => b.s - a.s)
    .map((x) => x.id);
  const out = scored.filter((id) => !exclude.has(id)).slice(0, limit);
  if (out.length) return out;
  if (scored.length) return scored.slice(0, limit);
  const free = idx.cards.find((c) => !exclude.has(c.id));
  return free ? [free.id] : idx.cards.length ? [idx.cards[0].id] : [];
}

/** Builds 2–4 unique grounded options (correct + distractors from other cards), deterministically shuffled. */
export function buildOptions(
  correct: Alt,
  proposed: string[],
  preferCardIds: string[],
  idx: PhraseIndex,
  seed: string,
): { options: string[]; correctIndex: number } | null {
  const chosen: Alt[] = [correct];
  const usedCards = new Set([correct.cardId]);
  const usedKeys = new Set([correct.key]);
  const tryAdd = (a: Alt | null) => {
    if (!a || chosen.length >= 4 || usedCards.has(a.cardId) || usedKeys.has(a.key)) return;
    chosen.push(a);
    usedCards.add(a.cardId);
    usedKeys.add(a.key);
  };
  for (const p of proposed) tryAdd(idx.exact(p) ?? idx.fuzzy(p));
  const r = rng(hash32(seed));
  const rotate = <T>(xs: T[]) => {
    if (!xs.length) return xs;
    const k = Math.floor(r() * xs.length);
    return [...xs.slice(k), ...xs.slice(0, k)];
  };
  for (const id of rotate(preferCardIds)) tryAdd(idx.primary(id));
  for (const c of rotate(idx.cards)) tryAdd(idx.primary(c.id));
  if (chosen.length < 2) return null;
  // Fisher–Yates with the seeded PRNG so the correct answer is not always first.
  const order = chosen.map((_, i) => i);
  for (let i = order.length - 1; i > 0; i--) {
    const j = Math.floor(r() * (i + 1));
    [order[i], order[j]] = [order[j], order[i]];
  }
  return { options: order.map((i) => chosen[i].text), correctIndex: order.indexOf(0) };
}

function expectedFor(cardIds: string[], idx: PhraseIndex): string[] {
  const out: string[] = [];
  for (const id of cardIds) for (const a of idx.altsOf(id)) if (!out.includes(a.text)) out.push(a.text);
  return out.slice(0, MAX_EXPECTED);
}

/** Validates/repairs one raw check. Returns null when it cannot be grounded. */
export function groundCheck(
  raw: unknown,
  idx: PhraseIndex,
  stageCardIds: string[],
  seed: string,
  report?: GroundReport,
): Check | null {
  if (!isObj(raw)) return null;
  const prompt = str(raw.prompt, 400);
  if (!prompt) return null;
  const cardId = str(raw.cardId, 80) || undefined;
  if (raw.kind === "choose") {
    const options = Array.isArray(raw.options) ? raw.options.map((o) => str(o, 200)) : [];
    const ci = Number(raw.correctIndex);
    const proposedCorrect = Number.isInteger(ci) && ci >= 0 && ci < options.length ? options[ci] : "";
    let correct = proposedCorrect ? (idx.exact(proposedCorrect) ?? idx.fuzzy(proposedCorrect)) : null;
    if (!correct && cardId && idx.card(cardId)) correct = idx.primary(cardId);
    if (!correct) { if (report) report.dropped++; return null; }
    const distractors = options.filter((_, i) => i !== ci);
    const built = buildOptions(correct, distractors, stageCardIds, idx, seed + prompt);
    if (!built) { if (report) report.dropped++; return null; }
    if (report && (!idx.isGrounded(proposedCorrect) || distractors.some((d) => !idx.isGrounded(d)))) report.repaired++;
    return { kind: "choose", prompt, options: built.options, correctIndex: built.correctIndex, explanation: str(raw.explanation, 400) };
  }
  if (raw.kind === "produce") {
    const exp = Array.isArray(raw.expected) ? raw.expected.map((e) => str(e, 200)).filter(Boolean) : [];
    const ids: string[] = [];
    for (const e of exp) {
      const a = idx.exact(e) ?? idx.fuzzy(e);
      if (a && !ids.includes(a.cardId)) ids.push(a.cardId);
    }
    if (!ids.length && cardId && idx.card(cardId)) ids.push(cardId);
    if (!ids.length) { if (report) report.dropped++; return null; }
    if (report && exp.some((e) => !idx.isGrounded(e))) report.repaired++;
    return { kind: "produce", prompt, expected: expectedFor(ids, idx), hint: str(raw.hint, 300) };
  }
  return null;
}

function firstWordHint(target: string): string {
  const w = target.trim().split(/\s+/)[0] ?? "";
  if (!w) return "";
  if (w.length === target.trim().length) return Array.from(w).slice(0, 2).join("") + "…";
  return w + " …";
}

export function synthChoose(p: Phrase, stageCardIds: string[], idx: PhraseIndex, seed: string): ChooseCheck | null {
  const correct = idx.primary(p.cardId);
  if (!correct) return null;
  const built = buildOptions(correct, [], stageCardIds, idx, seed + "choose" + p.cardId);
  if (!built) return null;
  return {
    kind: "choose",
    prompt: p.ask || `“${p.base}”`,
    options: built.options,
    correctIndex: built.correctIndex,
    explanation: `**${correct.text}** — ${p.base}`,
  };
}

export function synthProduce(p: Phrase, idx: PhraseIndex): ProduceCheck | null {
  const expected = expectedFor([p.cardId], idx);
  if (!expected.length) return null;
  return { kind: "produce", prompt: p.ask || `“${p.base}” → ?`, expected, hint: firstWordHint(expected[0]) };
}

function groundPhrase(raw: unknown, idx: PhraseIndex, report: GroundReport): Phrase | null {
  if (!isObj(raw)) return null;
  const target = str(raw.target, 200);
  const base = str(raw.base, 200);
  const cardId = str(raw.cardId, 80) || undefined;
  const alt = idx.ground(target, { cardId, base, allowMeaning: true });
  if (!alt) { report.dropped++; return null; }
  if (!idx.isGrounded(target)) report.repaired++;
  const note = str(raw.note, 300);
  const ask = str(raw.ask, 300);
  return { target: alt.text, base: base || alt.front, cardId: alt.cardId, note: note || null, ...(ask ? { ask } : {}) };
}

/**
 * Validates and repairs a model-produced plan against the cards and the scenario stages.
 * Guarantees: stages in scenario order; each stage has ≥1 grounded phrase and ≥1 choose + ≥1 produce check;
 * every phrase target, correct option, distractor, expected answer and recap target is a card phrase.
 */
export function groundPlan(raw: unknown, specs: StageSpec[], idx: PhraseIndex): { plan: PlanCore; report: GroundReport } {
  const report: GroundReport = { repaired: 0, dropped: 0, synthesized: 0 };
  const rawStages = isObj(raw) && Array.isArray(raw.stages) ? raw.stages.filter(isObj) : [];
  const specIds = new Set(specs.map((s) => s.id));
  const byId = new Map<string, Record<string, unknown>>();
  for (const rs of rawStages) {
    const id = str(rs.id, 60);
    if (id && !byId.has(id)) byId.set(id, rs);
  }
  const usedCards = new Set<string>();
  const stages: PlanStage[] = specs.map((spec, i) => {
    let rs = byId.get(spec.id);
    if (!rs && rawStages[i] && !specIds.has(str(rawStages[i].id, 60))) rs = rawStages[i];
    const teachRaw = rs && isObj(rs.teach) ? rs.teach : {};

    const phrases: Phrase[] = [];
    for (const rp of Array.isArray(teachRaw.phrases) ? teachRaw.phrases : []) {
      const p = groundPhrase(rp, idx, report);
      if (p && !phrases.some((q) => q.cardId === p.cardId)) phrases.push(p);
      if (phrases.length >= MAX_PHRASES) break;
    }
    if (!phrases.length) {
      for (const id of hintCards(spec, idx, usedCards)) {
        const a = idx.primary(id);
        if (a) phrases.push({ target: a.text, base: a.front, cardId: id, note: null });
      }
      report.synthesized++;
    }
    phrases.forEach((p) => usedCards.add(p.cardId));
    const stageCardIds = phrases.map((p) => p.cardId);

    const checks: Check[] = [];
    for (const rc of rs && Array.isArray(rs.checks) ? rs.checks : []) {
      const c = groundCheck(rc, idx, stageCardIds, spec.id + checks.length, report);
      if (c) checks.push(c);
      if (checks.length >= MAX_CHECKS) break;
    }
    if (!checks.some((c) => c.kind === "choose") && phrases[0]) {
      const c = synthChoose(phrases[0], stageCardIds, idx, spec.id);
      if (c) { checks.unshift(c); report.synthesized++; }
    }
    if (!checks.some((c) => c.kind === "produce") && phrases.length) {
      const c = synthProduce(phrases[phrases.length - 1], idx);
      if (c) { checks.push(c); report.synthesized++; }
    }

    let text = str(teachRaw.text, 2000);
    if (!text) {
      text = phrases.map((p) => `**${p.target}** — ${p.base}`).join("\n");
      report.synthesized++;
    }
    const culture = str(teachRaw.culture, 400) || null;
    const extras: Extra[] = [];
    for (const e of Array.isArray(teachRaw.extras) ? teachRaw.extras : []) {
      if (!isObj(e)) continue;
      const target = str(e.target, 120).trim(), base = str(e.base, 160).trim();
      // Skip empties and anything that is already a deck phrase (that belongs in phrases).
      if (target && base && !idx.exact(target) && extras.length < MAX_EXTRAS) extras.push({ target, base });
    }
    return { id: spec.id, teach: { text, phrases, culture, extras }, checks: checks.slice(0, MAX_CHECKS) };
  });

  const recap: RecapItem[] = [];
  const rawRecap = isObj(raw) && Array.isArray(raw.recap) ? raw.recap : [];
  for (const r of rawRecap) {
    if (!isObj(r)) continue;
    const target = str(r.target, 200), base = str(r.base, 200);
    const alt = idx.ground(target, { cardId: str(r.cardId, 80) || undefined, base, allowMeaning: true });
    if (!alt) { report.dropped++; continue; }
    if (recap.some((x) => x.cardId === alt.cardId)) continue;
    recap.push({ target: alt.text, base: base || alt.front, cardId: alt.cardId });
    if (recap.length >= MAX_RECAP) break;
  }
  if (!recap.length) {
    for (const s of stages) for (const p of s.teach.phrases) {
      if (!recap.some((x) => x.cardId === p.cardId) && recap.length < MAX_RECAP) recap.push({ target: p.target, base: p.base, cardId: p.cardId });
    }
  }
  return { plan: { stages, recap }, report };
}

/** Per-call: add one extra produce check (max 2 total) on phrases the learner has struggled with. */
export function addStruggleChecks(plan: PlanCore, struggleItems: string[], idx: PhraseIndex): PlanCore {
  if (!struggleItems.length) return plan;
  let added = 0;
  const stages = plan.stages.map((s) => ({ ...s, checks: [...s.checks] }));
  for (const item of struggleItems) {
    if (added >= 2) break;
    const alt = idx.exact(item) ?? idx.fuzzy(item, 0.85);
    if (!alt) continue;
    const stage = stages.find((s) => s.teach.phrases.some((p) => p.cardId === alt.cardId));
    if (!stage) continue;
    const already = stage.checks.some((c) =>
      c.kind === "produce" && c.expected.some((e) => idx.exact(e)?.cardId === alt.cardId)
    );
    if (already) continue;
    const phrase = stage.teach.phrases.find((p) => p.cardId === alt.cardId)!;
    const c = synthProduce(phrase, idx);
    if (c) { stage.checks.push(c); added++; }
  }
  return { ...plan, stages };
}

/** Strips internal fields for the API response. */
export function publicStage(s: PlanStage) {
  return {
    id: s.id,
    teach: {
      text: s.teach.text,
      phrases: s.teach.phrases.map((p) => ({ target: p.target, base: p.base, cardId: p.cardId, note: p.note })),
      culture: s.teach.culture,
      extras: s.teach.extras ?? [],
    },
    checks: s.checks,
  };
}
