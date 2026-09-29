// Request context for v2 modes: input parsing, scenario/region lookup, Supabase access, language repair.
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.41.1";
import { REGIONS, SCENARIOS, scenarioFor } from "../../_shared/scenarios.ts";
import { type L10n, type RegionSetting, type Scenario, UI_LANGS, type UiLang } from "../../_shared/scenario_types.ts";
import { type Card, PhraseIndex } from "./grounding.ts";
import { HttpError, isObj, sha256Hex, str } from "./http.ts";
import { chatJSON } from "./openai.ts";
import { type LearnerProfile, normalizeProfile } from "./profile.ts";
import { languageName, wrongScript } from "./text.ts";

export const MAX_CARDS_V2 = 40;
export const MAX_CARD_CHARS = 200;
export const MAX_MESSAGES_V2 = 16;
export const MAX_MESSAGE_CHARS = 1000;

export const TUTOR_IDS = ["friendly", "direct", "playful", "calm", "business"] as const;
export type TutorId = typeof TUTOR_IDS[number];
const DEFAULT_TUTOR_NAMES: Record<TutorId, string> = {
  friendly: "Sofia", direct: "George", playful: "Kayla", calm: "Claudia", business: "Fred",
};

export interface Auth { userId: string; client: SupabaseClient }

export interface Shared {
  layerCode: string;
  baseLang: string;
  baseLanguageName: string;
  targetLang: string;
  targetLanguageName: string;
  region: string;
  uiLang: UiLang;
  tutor: { id: TutorId; name: string };
  cards: Card[];
}

const langCode = (v: unknown) => str(v, 12).replace("_", "-");

export function resolveUiLang(uiLang: unknown, baseLang: string): UiLang {
  const u = str(uiLang, 8).toLowerCase() as UiLang;
  if ((UI_LANGS as readonly string[]).includes(u)) return u;
  const b = baseLang.toLowerCase().split("-")[0] as UiLang;
  return (UI_LANGS as readonly string[]).includes(b) ? b : "en";
}

export function parseCards(v: unknown, required: boolean): Card[] {
  if (v === undefined || v === null) {
    if (required) throw new HttpError(400, "cards is required");
    return [];
  }
  if (!Array.isArray(v)) throw new HttpError(400, "cards must be an array");
  if (v.length > MAX_CARDS_V2) throw new HttpError(400, `cards: max ${MAX_CARDS_V2}`);
  const seen = new Set<string>();
  const cards: Card[] = [];
  v.forEach((c, i) => {
    if (!isObj(c)) return;
    const back = str(c.back, MAX_CARD_CHARS);
    if (!back) return;
    let id = str(c.id, 80) || `c${i}`;
    if (seen.has(id)) id = `${id}#${i}`;
    seen.add(id);
    cards.push({ id, front: str(c.front, MAX_CARD_CHARS), back });
  });
  if (required && cards.length === 0) throw new HttpError(400, "cards is empty");
  return cards;
}

/** Shared request fields (CONTRACT.md "Shared request fields"). */
export function parseShared(body: Record<string, unknown>, opts: { cardsRequired: boolean }): Shared {
  const layerCode = str(body.layerCode, 20);
  if (!layerCode) throw new HttpError(400, "layerCode is required");
  const targetLang = langCode(body.targetLang);
  if (!targetLang) throw new HttpError(400, "targetLang is required");
  const baseLang = langCode(body.baseLang) || "en";
  const tutorRaw = isObj(body.tutor) ? body.tutor : {};
  const tid = (TUTOR_IDS as readonly string[]).includes(tutorRaw.id as string) ? tutorRaw.id as TutorId : "friendly";
  return {
    layerCode,
    baseLang,
    baseLanguageName: str(body.baseLanguageName, 60) || languageName(baseLang) || "English",
    targetLang,
    targetLanguageName: str(body.targetLanguageName, 60) || languageName(targetLang),
    region: langCode(body.region) || targetLang,
    uiLang: resolveUiLang(body.uiLang, baseLang),
    tutor: { id: tid, name: str(tutorRaw.name, 40) || DEFAULT_TUTOR_NAMES[tid] },
    cards: parseCards(body.cards, opts.cardsRequired),
  };
}

// ---------- scenarios ----------

export function l10n(t: L10n | Record<string, string> | undefined | null, ui: UiLang): string {
  if (!t) return "";
  const r = t as Record<string, string>;
  return r[ui] || r.en || "";
}

export function getScenario(layerCode: string): Scenario | null {
  const ok = (s: unknown): s is Scenario => isObj(s) && Array.isArray(s.stages) && s.stages.length > 0;
  try {
    const s = (scenarioFor as unknown as (l: string) => unknown)(layerCode);
    if (ok(s)) return s;
  } catch { /* fall through */ }
  const all = SCENARIOS as unknown;
  if (Array.isArray(all)) return (all.find((s) => ok(s) && s.layer === layerCode) as Scenario) ?? null;
  if (isObj(all)) {
    const s = all[layerCode] ?? all[layerCode.toLowerCase()];
    return ok(s) ? s : null;
  }
  return null;
}

/** Used only when a layer has no scenario yet: one generic stage so lessons/Café still work. */
export function fallbackScenario(layerCode: string): Scenario {
  const t = (s: string) => Object.fromEntries(UI_LANGS.map((u) => [u, s])) as L10n;
  const title: L10n = {
    ...t("Key phrases"), es: "Frases clave", ca: "Frases clau", fr: "Phrases clés", de: "Schlüsselsätze",
    it: "Frasi chiave", pt: "Frases-chave", ja: "重要フレーズ", ko: "핵심 표현", zh: "关键短语",
  };
  return {
    layer: layerCode,
    kind: "situation",
    title,
    summary: title,
    setting: "An everyday conversation where the learner uses this layer's phrases.",
    stages: [{
      id: "core",
      title,
      goal: "Understand and use this layer's key phrases in a short everyday exchange.",
      roles: { tutor: "a friendly local", learner: "a visitor" },
      phraseHints: [],
    }],
  };
}

export function regionFor(region: string, targetLang: string): RegionSetting | null {
  const all = REGIONS as unknown;
  if (!isObj(all)) return null;
  const cands = [region, region.toLowerCase(), region.replace("-", "_"), targetLang, targetLang.toLowerCase()];
  for (const c of cands) {
    const r = all[c];
    if (isObj(r) && typeof r.city === "string") return r as unknown as RegionSetting;
  }
  return null;
}

export function placeLine(region: string, targetLang: string): string {
  const r = regionFor(region, targetLang);
  return r ? `${r.city}, ${r.country}` : `a place where people speak the ${region} variety`;
}

export async function cardsHash(cards: Card[]): Promise<string> {
  const canon = [...cards].sort((a, b) => a.id.localeCompare(b.id)).map((c) => `${c.id}\u0001${c.front}\u0001${c.back}`).join("\u0002");
  return (await sha256Hex(canon)).slice(0, 32);
}

// ---------- Supabase ----------

let svc: SupabaseClient | null | undefined;
/** Service-role client (lesson_plans_cache only). Null when the key is unavailable. */
export function serviceClient(): SupabaseClient | null {
  if (svc !== undefined) return svc;
  const url = Deno.env.get("SUPABASE_URL"), key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  svc = url && key ? createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } }) : null;
  return svc;
}

export async function loadProfile(auth: Auth): Promise<LearnerProfile> {
  const { data, error } = await auth.client.from("learner_profiles").select("profile").eq("user_id", auth.userId).maybeSingle();
  if (error) console.error("learner_profiles read failed", error.code ?? "");
  return normalizeProfile(data?.profile);
}

export async function saveProfile(auth: Auth, profile: LearnerProfile): Promise<void> {
  const { error } = await auth.client.from("learner_profiles").upsert(
    { user_id: auth.userId, profile, updated_at: new Date().toISOString() },
    { onConflict: "user_id" },
  );
  if (error) {
    console.error("learner_profiles upsert failed", error.code ?? "");
    throw new HttpError(502, "Could not save profile");
  }
}

export interface TutorMemory { studentName: string; interests: string[]; lastSession: string; topics: string[] }

/** Read-only view of the iOS-owned tutor_memory row (if any). */
export async function loadTutorMemory(auth: Auth): Promise<TutorMemory> {
  const empty: TutorMemory = { studentName: "", interests: [], lastSession: "", topics: [] };
  try {
    const { data, error } = await auth.client.from("tutor_memory").select("*").eq("user_id", auth.userId).maybeSingle();
    if (error || !isObj(data)) return empty;
    const arr = (v: unknown) => Array.isArray(v) ? v.filter((x): x is string => typeof x === "string").map((x) => x.slice(0, 60)).slice(0, 10) : [];
    return {
      studentName: str(data.student_name, 40),
      interests: arr(data.interests),
      lastSession: str(data.last_session_summary, 300),
      topics: arr(data.preferred_topics),
    };
  } catch {
    return empty;
  }
}

/** Short learner summary for prompts (no raw user text beyond short fields). */
export function learnerSummary(profile: LearnerProfile, mem: TutorMemory, targetLang: string): string {
  const interests = [...new Set([...profile.interests, ...mem.interests, ...mem.topics])].slice(0, 8);
  const struggles = profile.struggles.filter((s) => s.target === targetLang).slice(0, 5).map((s) => s.item);
  const lines = [
    mem.studentName ? `Name: ${mem.studentName}` : "",
    interests.length ? `Interests: ${interests.join(", ")}` : "",
    `Learning style weights (0-1): examples ${profile.style.examples}, explanations ${profile.style.explanations}, repetition ${profile.style.repetition}`,
    `Pace: ${profile.pace}; speaking confidence ${profile.speaking_confidence}`,
    struggles.length ? `Recent struggles: ${struggles.join("; ")}` : "",
    mem.lastSession ? `Last session: ${mem.lastSession}` : "",
  ];
  return lines.filter(Boolean).join("\n");
}

// ---------- plan cache ----------

export interface CachedPlanRow { plan: unknown; verified: boolean; created_at: string }

export const UNVERIFIED_TTL_MS = 60 * 60 * 1000;

export async function readPlanCache(key: string): Promise<CachedPlanRow | null> {
  const db = serviceClient();
  if (!db) return null;
  const { data, error } = await db.from("lesson_plans_cache").select("plan, verified, created_at").eq("cache_key", key).maybeSingle();
  if (error || !data) return null;
  const row = data as CachedPlanRow;
  if (!row.verified && Date.now() - new Date(row.created_at).getTime() > UNVERIFIED_TTL_MS) return null;
  return row;
}

export async function writePlanCache(row: {
  cache_key: string; layer_code: string; base_lang: string; target_lang: string; region: string;
  immersion_bucket: number; plan: unknown; verified: boolean;
}): Promise<void> {
  const db = serviceClient();
  if (!db) return;
  const { error } = await db.from("lesson_plans_cache").upsert({ ...row, created_at: new Date().toISOString() }, { onConflict: "cache_key" });
  if (error) console.error("lesson_plans_cache write failed", error.code ?? "");
}

/** Any cached plan for this deck (any region/bucket) — used to reuse its stage→card mapping. */
export async function findAnyPlan(layer: string, base: string, target: string, hash: string): Promise<unknown | null> {
  const db = serviceClient();
  if (!db) return null;
  const { data, error } = await db.from("lesson_plans_cache")
    .select("plan, verified, created_at")
    .eq("layer_code", layer).eq("base_lang", base).eq("target_lang", target)
    .eq("plan->>cardsHash", hash)
    .order("verified", { ascending: false }).order("created_at", { ascending: false })
    .limit(1);
  if (error || !Array.isArray(data) || !data.length) return null;
  return (data[0] as CachedPlanRow).plan;
}

/** stageId → cardIds from a cached plan (validated against the current cards). */
export function stageCardMap(plan: unknown, idx: PhraseIndex): Map<string, string[]> {
  const out = new Map<string, string[]>();
  if (!isObj(plan) || !Array.isArray(plan.stages)) return out;
  for (const s of plan.stages) {
    if (!isObj(s) || !isObj(s.teach) || !Array.isArray(s.teach.phrases)) continue;
    const ids = s.teach.phrases.filter(isObj).map((p) => str(p.cardId, 80)).filter((id) => !!idx.card(id));
    if (ids.length) out.set(str(s.id, 60), ids);
  }
  return out;
}

// ---------- language repair ----------

export interface TextRef { get(): string; set(v: string): void; /** Skip script check (e.g. mostly-target text). */ skip?: boolean }

/**
 * For fields that must be in the base language: if the base and target scripts differ and a field is
 * clearly in the wrong script, re-ask once (gpt-4o-mini) to rewrite those fields in the base language.
 * Returns the number of fields fixed. Never throws.
 */
export async function repairBaseLanguage(refs: TextRef[], s: { baseLang: string; baseLanguageName: string; targetLang: string; targetLanguageName: string }): Promise<number> {
  const bad = refs.filter((r) => !r.skip && wrongScript(r.get(), s.baseLang, s.targetLang));
  if (!bad.length) return 0;
  try {
    const out = await chatJSON(
      `You fix language mistakes in a language-learning app. Each item below MUST be written in ${s.baseLanguageName} (language code ${s.baseLang}), but some are in the wrong language.
Rewrite every item fully in natural ${s.baseLanguageName}, keeping the meaning. Keep any ${s.targetLanguageName} example phrases that are wrapped in **double asterisks** or quotes exactly as they are.
Respond with JSON only: {"items": [string, ...]} — same number of items, same order.`,
      [{ role: "user", content: JSON.stringify({ items: bad.map((r) => r.get()) }) }],
      { model: "gpt-4o-mini", temperature: 0, maxTokens: 1500, tag: "relocalize" },
    );
    const items = Array.isArray(out.items) ? out.items : [];
    let fixed = 0;
    bad.forEach((r, i) => {
      const v = typeof items[i] === "string" ? (items[i] as string).trim() : "";
      if (v && !wrongScript(v, s.baseLang, s.targetLang)) { r.set(v); fixed++; }
    });
    return fixed;
  } catch {
    return 0;
  }
}
