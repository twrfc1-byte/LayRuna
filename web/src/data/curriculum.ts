// Mirrors LayerMethodCurriculum in LayRuna/Deck_Study/LayerModels.swift.

export interface LayerGroup {
  id: string;
  nameKey: string;
  descKey: string;
  /** Description key when the target isn't Spanish (groups 12-13 are Spanish-flavoured on iOS). */
  descKeyOther?: string;
  color: string;
  layerCodes: string[];
}

export interface Layer {
  code: string;
  nameKey: string;
  groupId: string;
  cardCount: number;
}

const seq = (n: number, letters: string) => letters.split("").map((c) => `${n}${c}`);

// Colors and codes from LayerMethodCurriculum; keys from strings_*.json (web.* for groups iOS hard-codes in English).
export const GROUPS: LayerGroup[] = [
  { id: "beginner", nameKey: "groups.beginner", descKey: "groups.beginner_desc", color: "#4CAF50", layerCodes: seq(1, "abc") },
  { id: "elementary", nameKey: "groups.elementary", descKey: "groups.elementary_desc", color: "#8BC34A", layerCodes: seq(2, "abcd") },
  { id: "pre-intermediate", nameKey: "groups.pre_intermediate", descKey: "groups.pre_intermediate_desc", color: "#CDDC39", layerCodes: seq(3, "abcdefgh") },
  { id: "intermediate", nameKey: "groups.intermediate", descKey: "groups.intermediate_desc", color: "#FFEB3B", layerCodes: seq(4, "abc") },
  { id: "intermediate-plus", nameKey: "groups.upper_intermediate", descKey: "groups.upper_intermediate_desc", color: "#FFC107", layerCodes: seq(5, "abcd") },
  { id: "adjectives", nameKey: "groups.advanced", descKey: "groups.advanced_desc", color: "#FF9800", layerCodes: seq(6, "abcd") },
  { id: "past-tense", nameKey: "web.group.past_tense", descKey: "web.group.past_tense_desc", color: "#FF5722", layerCodes: seq(7, "abcdef") },
  { id: "negatives", nameKey: "web.group.negatives", descKey: "web.group.negatives_desc", color: "#E91E63", layerCodes: seq(8, "abcdefghijklm") },
  { id: "conjugations", nameKey: "web.group.conjugations", descKey: "web.group.conjugations_desc", color: "#9C27B0", layerCodes: seq(9, "abcdefgh") },
  { id: "time", nameKey: "web.group.time", descKey: "web.group.time_desc", color: "#673AB7", layerCodes: seq(10, "abcdefghi") },
  { id: "counting", nameKey: "web.group.counting", descKey: "web.group.counting_desc", color: "#3F51B5", layerCodes: seq(11, "abcdefghijklmnopqrs") },
  { id: "por-para", nameKey: "web.group.por_para", descKey: "web.group.por_para_desc", descKeyOther: "web.group.por_para_desc_other", color: "#2196F3", layerCodes: seq(12, "abcdefghijk") },
  { id: "patterns", nameKey: "web.group.patterns", descKey: "web.group.patterns_desc", descKeyOther: "web.group.patterns_desc_other", color: "#00BCD4", layerCodes: seq(13, "abcdef") },
];

const CARD_COUNTS: Record<string, number> = {
  "1a": 20, "1b": 20, "1c": 11, "2a": 20, "2b": 20, "2c": 20, "2d": 20,
  "3a": 12, "3b": 11, "3c": 15, "3d": 20, "3e": 15, "3f": 25, "3g": 30, "3h": 20,
  "4a": 20, "4b": 25, "4c": 25, "5a": 20, "5b": 25, "5c": 20, "5d": 25,
  "6a": 20, "6b": 20, "6c": 25, "6d": 20, "7a": 20, "7b": 25, "7c": 20, "7d": 20, "7e": 25, "7f": 30,
};

export const LAYERS: Layer[] = GROUPS.flatMap((g) =>
  g.layerCodes.map((code) => ({ code, nameKey: `layers.${code}`, groupId: g.id, cardCount: CARD_COUNTS[code] ?? 20 })),
);

export const ALL_CODES = LAYERS.map((l) => l.code);
export const layerByCode = (code: string) => LAYERS.find((l) => l.code === code);
export const groupById = (id: string) => GROUPS.find((g) => g.id === id)!;
export const previousLayer = (code: string) => ALL_CODES[ALL_CODES.indexOf(code) - 1];
export const nextLayer = (code: string) => ALL_CODES[ALL_CODES.indexOf(code) + 1];
