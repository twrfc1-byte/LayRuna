// Café helper: spotting the layer's vocabulary in what the learner said.
// (Tutor replies come from the shared brain, lib/brain.ts.)
import type { Card } from "./supabase";

const norm = (s: string) => s.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[¿?¡!.,;:"“”«»„'…()。、！？「」]/g, " ").replace(/\s+/g, " ").trim();
const spaced = (lang: string) => !["ja", "zh"].includes(lang);

/** Which vocabulary cards appear in the learner's message. */
export function wordsUsed(message: string, vocab: Card[], targetCode: string): Card[] {
  const m = norm(message);
  return vocab.filter((c) => c.back.split(/[/|]/).some((alt) => {
    const a = norm(alt);
    if (!a) return false;
    return spaced(targetCode) ? ` ${m} `.includes(` ${a} `) : m.includes(a);
  }));
}
