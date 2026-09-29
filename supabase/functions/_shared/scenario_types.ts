// Shared types for the LayRuna tutor brain (Supabase Edge Functions).
// Scenario data lives in ./scenarios.ts; the ai-tutor function uses both.

/** The 10 interface languages (same as the app's strings_{lang}.json files). */
export const UI_LANGS = ["en", "es", "ca", "fr", "de", "it", "pt", "ja", "ko", "zh"] as const;
export type UiLang = typeof UI_LANGS[number];
/** A string in every interface language. */
export type L10n = Record<UiLang, string>;

export type ScenarioKind = "situation" | "grammar" | "numbers" | "time" | "patterns";

export interface ScenarioStage {
  /** Stable id, e.g. "call", "arrive", "order", "pay". */
  id: string;
  /** Short stage title shown in the UI (e.g. "Book a table by phone"). */
  title: L10n;
  /** What the learner must be able to DO at the end of this stage (English; for prompts). */
  goal: string;
  /** Who the tutor plays and who the learner is in the Café role-play (English; for prompts). */
  roles: { tutor: string; learner: string };
  /**
   * English meanings of the deck phrases this stage relies on (matched to the layer's real cards
   * at runtime, in any language pair). Language-neutral: never target-language text.
   */
  phraseHints: string[];
}

export interface Scenario {
  layer: string; // "3f"
  kind: ScenarioKind;
  title: L10n; // e.g. "Dinner out: from booking to paying"
  summary: L10n; // one sentence
  /** English setting description for prompts; the region/city is injected at runtime. */
  setting: string;
  stages: ScenarioStage[]; // 2–4, in order
}

/** Where a scenario takes place, by the learner's chosen region (TTS locale). */
export interface RegionSetting { city: string; country: string }
