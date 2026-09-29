// Text utilities: normalisation for grounding, fuzzy similarity, script detection, language names.
// Pure functions (no I/O) so they can be unit-tested offline.

const STRIP_MARKS_AFTER =
  /([\p{Script=Latin}\p{Script=Greek}\p{Script=Cyrillic}\p{Script=Arabic}\p{Script=Hebrew}])\p{M}+/gu;
const NO_SPACE_SCRIPT = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}\p{Script=Thai}]/u;

/**
 * Lowercase, strip accents (Latin/Greek/Cyrillic/Arabic/Hebrew only — kana dakuten, Hangul and
 * Indic vowel signs are kept), strip punctuation/symbols (incl. ¿¡«»「」), collapse spaces.
 */
export function normalizeText(s: string): string {
  return s
    .normalize("NFD")
    .replace(STRIP_MARKS_AFTER, "$1")
    .normalize("NFC")
    .toLowerCase()
    .replace(/[\p{P}\p{S}]+/gu, " ")
    .replace(/\s+/g, " ")
    .trim();
}

/** Comparison key: normalised text; CJK/Thai compared without spaces. */
export function groundKey(s: string): string {
  const n = normalizeText(s);
  return NO_SPACE_SCRIPT.test(n) ? n.replace(/\s+/g, "") : n;
}

/** Levenshtein similarity ratio in [0,1] (on code points). */
export function editSimilarity(a: string, b: string): number {
  if (a === b) return 1;
  const x = Array.from(a), y = Array.from(b);
  if (!x.length || !y.length) return 0;
  let prev = Array.from({ length: y.length + 1 }, (_, j) => j);
  for (let i = 1; i <= x.length; i++) {
    const cur = [i];
    for (let j = 1; j <= y.length; j++) {
      cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] === y[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return 1 - prev[y.length] / Math.max(x.length, y.length);
}

const STOP = new Set([
  "the", "a", "an", "to", "of", "is", "are", "i", "you", "it", "my", "your", "for", "and", "in", "on", "at",
  "please", "be", "do", "this", "that", "me", "we", "some", "with",
]);

/** Meaning tokens: words (minus a few English stopwords) or, for CJK, character bigrams. */
export function meaningTokens(s: string): Set<string> {
  const n = normalizeText(s);
  if (NO_SPACE_SCRIPT.test(n)) {
    const c = Array.from(n.replace(/\s+/g, ""));
    const out = new Set<string>();
    for (let i = 0; i < c.length; i++) out.add(i + 1 < c.length ? c[i] + c[i + 1] : c[i]);
    return out;
  }
  const words = n.split(" ").filter((w) => w.length > 0);
  const content = words.filter((w) => !STOP.has(w));
  return new Set(content.length ? content : words);
}

/** Dice coefficient over meaning tokens, with light prefix matching (book ≈ booking). */
export function meaningSimilarity(a: string, b: string): number {
  const A = meaningTokens(a), B = meaningTokens(b);
  if (!A.size || !B.size) return 0;
  let hit = 0;
  for (const t of A) {
    if (B.has(t)) { hit++; continue; }
    if (t.length >= 4) {
      for (const u of B) {
        if (u.length >= 4 && (u.startsWith(t.slice(0, 4)) && t.startsWith(u.slice(0, 4)))) { hit += 0.8; break; }
      }
    }
  }
  return (2 * hit) / (A.size + B.size);
}

// ---------- scripts ----------

export type Script =
  | "latin" | "cyrillic" | "greek" | "arabic" | "hebrew" | "devanagari" | "bengali" | "thai"
  | "han" | "kana" | "hangul" | "georgian" | "armenian" | "tamil" | "telugu" | "gujarati" | "gurmukhi" | "ethiopic";

const SCRIPT_RE: [Script, RegExp][] = [
  ["latin", /\p{Script=Latin}/u],
  ["cyrillic", /\p{Script=Cyrillic}/u],
  ["greek", /\p{Script=Greek}/u],
  ["arabic", /\p{Script=Arabic}/u],
  ["hebrew", /\p{Script=Hebrew}/u],
  ["devanagari", /\p{Script=Devanagari}/u],
  ["bengali", /\p{Script=Bengali}/u],
  ["thai", /\p{Script=Thai}/u],
  ["han", /\p{Script=Han}/u],
  ["kana", /[\p{Script=Hiragana}\p{Script=Katakana}]/u],
  ["hangul", /\p{Script=Hangul}/u],
  ["georgian", /\p{Script=Georgian}/u],
  ["armenian", /\p{Script=Armenian}/u],
  ["tamil", /\p{Script=Tamil}/u],
  ["telugu", /\p{Script=Telugu}/u],
  ["gujarati", /\p{Script=Gujarati}/u],
  ["gurmukhi", /\p{Script=Gurmukhi}/u],
  ["ethiopic", /\p{Script=Ethiopic}/u],
];

const LANG_SCRIPTS: Record<string, Script[]> = {
  ja: ["kana", "han"], zh: ["han"], ko: ["hangul"],
  ru: ["cyrillic"], uk: ["cyrillic"], bg: ["cyrillic"], sr: ["cyrillic", "latin"], be: ["cyrillic"],
  kk: ["cyrillic"], mk: ["cyrillic"], mn: ["cyrillic"], ky: ["cyrillic"],
  el: ["greek"], ar: ["arabic"], fa: ["arabic"], ur: ["arabic"], ps: ["arabic"], he: ["hebrew"], yi: ["hebrew"],
  hi: ["devanagari"], mr: ["devanagari"], ne: ["devanagari"], bn: ["bengali"], th: ["thai"],
  ka: ["georgian"], hy: ["armenian"], ta: ["tamil"], te: ["telugu"], gu: ["gujarati"], pa: ["gurmukhi"],
  am: ["ethiopic"],
};

/** Scripts a language is normally written in (Latin for unknown/Latin-script languages). */
export function scriptsFor(lang: string): Script[] {
  return LANG_SCRIPTS[lang.toLowerCase().split(/[-_]/)[0]] ?? ["latin"];
}

/** True when two languages are written in different scripts (so the heuristic can tell them apart). */
export function scriptsDiffer(a: string, b: string): boolean {
  const A = scriptsFor(a), B = scriptsFor(b);
  return !A.some((s) => B.includes(s));
}

/** Units per script: CJK/Hangul/Thai chars count 1 each, alphabetic word-runs count 1 each. */
function scriptUnits(text: string): Map<Script, number> {
  const out = new Map<Script, number>();
  let prev: Script | null = null;
  for (const ch of text) {
    let sc: Script | null = null;
    for (const [s, re] of SCRIPT_RE) if (re.test(ch)) { sc = s; break; }
    if (!sc) { prev = null; continue; }
    const perChar = sc === "han" || sc === "kana" || sc === "hangul" || sc === "thai";
    if (perChar || sc !== prev) out.set(sc, (out.get(sc) ?? 0) + 1);
    prev = sc;
  }
  return out;
}

/** Removes **bold** spans and quoted spans (usually embedded target phrases) before script checks. */
export function stripEmbedded(text: string): string {
  return text
    .replace(/\*\*[^*]{0,200}\*\*/g, " ")
    .replace(/[“"«「『„][^”"»」』“]{0,200}[”"»」』“]/g, " ");
}

/**
 * Heuristic: does `text` look written in `lang`? Returns null when it can't tell (too short).
 * Only meaningful when the expected language's script differs from the "other" language's script.
 */
export function looksLikeLang(text: string, lang: string): boolean | null {
  const units = scriptUnits(stripEmbedded(text));
  let total = 0;
  for (const v of units.values()) total += v;
  if (total < 3) return null;
  const want = scriptsFor(lang);
  let good = 0;
  for (const s of want) good += units.get(s) ?? 0;
  return good / total >= 0.3;
}

/** True only when we can confidently say `text` is NOT in `lang` (scripts must differ from `otherLang`). */
export function wrongScript(text: string, lang: string, otherLang: string): boolean {
  if (!text || !scriptsDiffer(lang, otherLang)) return false;
  return looksLikeLang(text, lang) === false;
}

// ---------- language names ----------

let displayNames: Intl.DisplayNames | null = null;
export function languageName(code: string): string {
  const c = code.trim();
  if (!c) return "";
  try {
    displayNames ??= new Intl.DisplayNames(["en"], { type: "language" });
    return displayNames.of(c) ?? c;
  } catch {
    return c;
  }
}
