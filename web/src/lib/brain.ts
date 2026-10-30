// Client for the shared tutor brain (`ai-tutor` v2 — see supabase/functions/ai-tutor/CONTRACT.md).
// Web and iOS call the same modes, so the tutor behaves identically everywhere.
import { supabase, previewMode, type Card } from "./supabase";
import { tutorById } from "../data/content";
import type { AppState } from "./store";
import { UI_LANGUAGES } from "./i18n";

export interface Phrase { target: string; base: string; cardId?: string; note?: string }
export interface ChooseCheck { kind: "choose"; prompt: string; options: string[]; correctIndex: number; explanation: string }
export interface ProduceCheck { kind: "produce"; prompt: string; expected: string[]; hint: string }
export type Check = ChooseCheck | ProduceCheck;
export interface LessonStage { id: string; title: string; teach: { text: string; phrases: Phrase[]; culture?: string | null; extras?: { target: string; base: string }[] }; checks: Check[] }
export interface LessonPlan { layerCode: string; title: string; immersion: number; intro: string; stages: LessonStage[]; recap: { target: string; base: string }[] }
export interface Reteach { text: string; example: { target: string; base: string }; check: Check }
export interface CheckResult { correct: boolean; score: number; feedback: string; corrected: string }
export interface Correction { wrong: string; right: string; tip: string }
export interface CafeTurn {
  reply: string; translation: string; corrections: Correction[]; coachTip: string | null; localTip?: string | null; suggestions: string[];
  stageComplete: boolean; nextStageIndex: number; sceneOver: boolean; stageTitle: string;
  /** Phase 1: the scenario's key phrases (≤ 3 per stage, ≤ 15) and the cumulative card ids said. */
  keyPhrases?: KeyPhrase[]; keySaid?: string[];
}
export interface KeyPhrase { cardId: string; target: string; base: string; said: boolean }
export interface ScenarioInfo { layerCode: string; kind: string; title: string; summary: string; stages: { id: string; title: string }[] }
export interface Insight { id: string; text: string; lang: string; kind: "style" | "struggle" | "strength" | "interest" | "pace"; edited?: boolean }
export interface LearnerProfile {
  insights?: Insight[]; interests?: string[]; immersion_level?: number; pace?: string; speaking_confidence?: number;
  style?: Record<string, number>; struggles?: { item: string; target: string; count: number; last: string }[];
  strengths?: { item: string; target: string }[]; stats?: { lessons?: number; cafe?: number; firstTryRate?: number };
}
export interface SessionEvents {
  durationSec: number; stagesCompleted: number; stagesTotal: number;
  checks?: { firstTry: number; afterReteach: number; failed: number };
  retaughtStages?: string[]; mistakes: { expected: string; said: string }[];
  inputs: { spoken: number; typed: number }; learnerLines?: string[]; reteachHelped?: boolean;
}

/** Fields every mode shares, built from the learner's current state + the layer deck. */
export function shared(s: AppState, layerCode: string, cards: Card[]) {
  const tutor = tutorById(s.tutorId);
  const ui = (UI_LANGUAGES as readonly string[]).includes(s.baseLang.code) ? s.baseLang.code : "en";
  return {
    layerCode,
    baseLang: s.baseLang.code, baseLanguageName: s.baseLang.name.replace(/\s*\(.*\)/, ""),
    targetLang: s.targetLang.code, targetLanguageName: s.targetLang.name.replace(/\s*\(.*\)/, ""),
    region: s.targetLang.tts, uiLang: ui,
    tutor: { id: tutor.id, name: tutor.name },
    cards: cards.slice(0, 40).map((c) => ({ id: c.id, front: c.front, back: c.back })),
  };
}

async function call<T>(body: Record<string, unknown>): Promise<T> {
  if (previewMode) throw new Error("preview");
  const { data, error } = await supabase.functions.invoke("ai-tutor", { body });
  if (error) throw error;
  if (!data || (data as { error?: string }).error) throw new Error((data as { error?: string })?.error ?? "empty");
  return data as T;
}

export const brain = {
  scenario: (layerCode: string, uiLang: string) => call<ScenarioInfo>({ mode: "scenario", layerCode, uiLang }),
  lessonPlan: (base: ReturnType<typeof shared>) => call<LessonPlan>({ mode: "lesson_plan", ...base }),
  reteach: (base: ReturnType<typeof shared>, stageId: string, check: Check, learnerAnswer: string) =>
    call<Reteach>({ mode: "lesson_reteach", ...base, stageId, check, learnerAnswer }),
  checkAnswer: (p: { targetLang: string; baseLang: string; prompt: string; expected: string[]; learnerAnswer: string; region?: string }) =>
    call<CheckResult>({ mode: "check_answer", ...p }),
  cafeTurn: (base: ReturnType<typeof shared>, stageIndex: number, messages: { role: "user" | "assistant"; content: string }[], usedWords: string[], keySaid?: string[]) =>
    call<CafeTurn>({ mode: "cafe_turn", ...base, stageIndex, messages: messages.slice(-16), usedWords, ...(keySaid ? { keySaid } : {}) }),
  profileUpdate: (source: "lesson" | "cafe", layerCode: string, baseLang: string, targetLang: string, events: SessionEvents) =>
    call<{ profile: LearnerProfile }>({ mode: "profile_update", source, layerCode, baseLang, targetLang, events }).catch(() => null),
  /** Custom phrases: base or target text → natural native phrasing. */
  translate: (p: { text: string; baseLang: string; targetLang: string; baseLanguageName: string; targetLanguageName: string }) =>
    call<{ front: string; back: string; note: string }>({ mode: "translate", ...p }),
};

// ---- learner_profiles: read/edit directly (RLS: owner only) ----

export async function loadLearnerProfile(userId: string): Promise<LearnerProfile> {
  const { data } = await supabase.from("learner_profiles").select("profile").eq("user_id", userId).maybeSingle();
  return (data?.profile as LearnerProfile) ?? {};
}

export async function saveLearnerProfile(userId: string, profile: LearnerProfile) {
  if (previewMode) return;
  const { error } = await supabase.from("learner_profiles").upsert({ user_id: userId, profile, updated_at: new Date().toISOString() }, { onConflict: "user_id" });
  if (error) throw error;
}

export async function resetLearnerProfile(userId: string) {
  if (previewMode) return;
  const { error } = await supabase.from("learner_profiles").delete().eq("user_id", userId);
  if (error) throw error;
}
