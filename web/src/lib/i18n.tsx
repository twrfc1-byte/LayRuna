// Port of LocalizationService: flat dotted keys from the iOS strings_{lang}.json
// files, `{placeholder}` interpolation, fallback current → en → key.
// The UI language always follows the learner's base language, as on iOS.
import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import en from "../i18n/en.json";
import { WEB_STRINGS as WEB_BASE } from "../i18n/web";
import { WEB_PAGE_STRINGS } from "../i18n/web_pages";

const WEB_STRINGS: Record<string, Record<string, string>> = { ...WEB_BASE, ...WEB_PAGE_STRINGS };

export const UI_LANGUAGES = ["en", "es", "ca", "fr", "de", "it", "pt", "ja", "ko", "zh"] as const;
type Dict = Record<string, string>;

const loaders = import.meta.glob<{ default: Dict }>("../i18n/*.json");
const cache: Record<string, Dict> = { en: en as Dict };

async function loadDict(lang: string): Promise<Dict> {
  if (cache[lang]) return cache[lang];
  const load = loaders[`../i18n/${lang}.json`];
  if (!load) return cache.en;
  cache[lang] = (await load()).default;
  return cache[lang];
}

export type T = (key: string, vars?: Record<string, string | number>) => string;

function makeT(lang: string, dict: Dict): T {
  return (key, vars) => {
    let s = dict[key] ?? WEB_STRINGS[key]?.[lang] ?? cache.en[key] ?? WEB_STRINGS[key]?.en ?? key;
    if (vars) for (const [k, v] of Object.entries(vars)) s = s.split(`{${k}}`).join(String(v));
    return s;
  };
}

/** One string in a given UI language (e.g. the tutor's in-character line in the target language). */
export async function translateIn(lang: string, key: string, vars?: Record<string, string | number>): Promise<string> {
  const l = (UI_LANGUAGES as readonly string[]).includes(lang) ? lang : "en";
  return makeT(l, await loadDict(l))(key, vars);
}

const Ctx = createContext<{ lang: string; t: T }>({ lang: "en", t: makeT("en", cache.en) });

export function I18nProvider({ lang: requested, children }: { lang: string; children: ReactNode }) {
  const lang = (UI_LANGUAGES as readonly string[]).includes(requested) ? requested : "en";
  const [dict, setDict] = useState<Dict>(cache[lang] ?? cache.en);
  const [loaded, setLoaded] = useState(lang);

  useEffect(() => {
    let live = true;
    loadDict(lang).then((d) => { if (live) { setDict(d); setLoaded(lang); } });
    document.documentElement.lang = lang;
    return () => { live = false; };
  }, [lang]);

  const value = useMemo(() => ({ lang: loaded, t: makeT(loaded, dict) }), [loaded, dict]);
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export const useT = () => useContext(Ctx).t;
export const useLang = () => useContext(Ctx).lang;
