// AppLanguages.all from LayRunaOnboardingFlow.swift. `code` is the 2-letter DB
// code used by decks.language_code / decks.base_language; `tts` is the full
// locale stored in profiles.target_language and used for speech.

export interface Language {
  code: string;
  tts: string;
  name: string; // English name, as stored in profiles.*_language_name
  native: string; // endonym, shown in pickers so they read in any UI language
  flag: string;
  rtl?: boolean;
}

export const LANGUAGES: Language[] = [
  { code: "en", tts: "en-US", name: "English (US)", native: "English (US)", flag: "🇺🇸" },
  { code: "en", tts: "en-GB", name: "English (UK)", native: "English (UK)", flag: "🇬🇧" },
  { code: "es", tts: "es-ES", name: "Spanish (Spain)", native: "Español (España)", flag: "🇪🇸" },
  { code: "es", tts: "es-MX", name: "Spanish (Mexico)", native: "Español (México)", flag: "🇲🇽" },
  { code: "fr", tts: "fr-FR", name: "French", native: "Français", flag: "🇫🇷" },
  { code: "de", tts: "de-DE", name: "German", native: "Deutsch", flag: "🇩🇪" },
  { code: "it", tts: "it-IT", name: "Italian", native: "Italiano", flag: "🇮🇹" },
  { code: "pt", tts: "pt-PT", name: "Portuguese", native: "Português", flag: "🇵🇹" },
  { code: "ca", tts: "ca-ES", name: "Catalan", native: "Català", flag: "🏴" },
  { code: "ja", tts: "ja-JP", name: "Japanese", native: "日本語", flag: "🇯🇵" },
  { code: "ko", tts: "ko-KR", name: "Korean", native: "한국어", flag: "🇰🇷" },
  { code: "zh", tts: "zh-CN", name: "Mandarin", native: "中文 (普通话)", flag: "🇨🇳" },
  { code: "ru", tts: "ru-RU", name: "Russian", native: "Русский", flag: "🇷🇺" },
  { code: "ar", tts: "ar-SA", name: "Arabic", native: "العربية", flag: "🇸🇦", rtl: true },
  { code: "nl", tts: "nl-NL", name: "Dutch", native: "Nederlands", flag: "🇳🇱" },
  { code: "hi", tts: "hi-IN", name: "Hindi", native: "हिन्दी", flag: "🇮🇳" },
];

export const byTts = (tts: string) => LANGUAGES.find((l) => l.tts.toLowerCase() === tts.toLowerCase());
export const byCode = (code: string) => LANGUAGES.find((l) => l.code === code);
export const regionsFor = (code: string) => LANGUAGES.filter((l) => l.code === code);
/** One entry per language (first region wins), for pickers. */
export const uniqueLanguages = (codes?: string[]) =>
  LANGUAGES.filter((l, i, all) => all.findIndex((x) => x.code === l.code) === i && (!codes || codes.includes(l.code)));

/** Resolve profiles.target_language, which may be a full locale ("es-MX") or legacy 2-letter code. */
export function resolveLanguage(value: string | null | undefined, fallback: Language): Language {
  if (!value) return fallback;
  return byTts(value) ?? byCode(value.slice(0, 2).toLowerCase()) ?? fallback;
}

/** Deck pairs in Supabase (base → targets) at the time of writing; refreshed live at runtime. */
export const FALLBACK_PAIRS: Record<string, string[]> = {
  en: ["ar", "ca", "de", "es", "fr", "hi", "it", "ja", "ko", "pt", "ru", "zh"],
  es: ["en"],
  ca: ["en", "es"],
  fr: ["en", "es"],
  de: ["en", "es"],
  it: ["en", "es"],
  pt: ["en", "es"],
};

/**
 * Language name in the UI language via Intl.DisplayNames, cased as that
 * language writes it mid-sentence ("castellà" in Catalan, "Spanisch" in German).
 */
export function langName(code: string, uiLang: string): string {
  try {
    const n = new Intl.DisplayNames([uiLang], { type: "language" }).of(code);
    if (n && n !== code) return n;
  } catch { /* older browsers */ }
  return byCode(code)?.native ?? code;
}
