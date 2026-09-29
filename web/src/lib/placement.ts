// Port of UniversalAssessmentQuestionGenerator.generateStaircaseQuestions.
// Content/audio/passage render in the TARGET language; options in the BASE
// language (grammar options in target); reading question in base.
import data from "../data/placement.json";

type QType = "listening" | "vocabulary" | "grammar" | "reading" | "speaking";
interface Master { id: string; type: QType; instructionKey: string; level: number | null; content: string; options: string[]; correct: number; passage: string | null; question: string | null }

export interface PlacementQuestion {
  id: string;
  type: QType;
  level: number;
  instructionKey: string;
  content: string; // target language (prompt / audio / speaking text)
  hint?: string; // base-language meaning for speaking
  passage?: string;
  question?: string;
  options: string[];
  correct: number;
}

const DICT = data.translations as Record<string, Record<string, string>>;
const translate = (text: string, lang: string) => (lang === "en" ? text : DICT[text]?.[lang] ?? text);
const shuffle = <T,>(xs: T[]) => [...xs].sort(() => Math.random() - 0.5);

/** True when the question bank has real translations for this language (otherwise it falls back to English). */
export const placementSupports = (lang: string) => lang === "en" || Object.values(DICT).some((d) => d[lang]);

export function staircaseQuestions(base: string, target: string, perLevel = 4): PlacementQuestion[] {
  const masters = data.questions as Master[];
  const out: PlacementQuestion[] = [];
  for (let level = 1; level <= 5; level++) {
    for (const m of shuffle(masters.filter((q) => q.level === level)).slice(0, perLevel)) {
      // Listening: make sure the correct option is the one that matches the audio.
      let correct = m.correct;
      if (m.type === "listening" && m.options[correct] !== m.content) {
        const i = m.options.indexOf(m.content);
        if (i >= 0) correct = i;
      }
      const optLang = m.type === "grammar" ? target : base;
      out.push({
        id: m.id,
        type: m.type,
        level,
        instructionKey: m.instructionKey,
        content: translate(m.content, target),
        hint: m.type === "speaking" ? translate(m.content, base) : undefined,
        passage: m.passage ? translate(m.passage, target) : undefined,
        question: m.question ? translate(m.question, base) : undefined,
        options: m.options.map((o) => translate(o, optLang)),
        correct,
      });
    }
  }
  return out;
}

/**
 * Staircase scoring: the level is set by how many whole levels were answered
 * correctly before the first miss (4 correct → L2, 8 → L3, 12 → L4, 16 → L5).
 */
export function scoreStaircase(answers: boolean[], perLevel = 4) {
  const miss = answers.indexOf(false);
  const run = miss === -1 ? answers.length : miss;
  return Math.min(1 + Math.floor(run / perLevel), 5);
}
