// Café tutor. Replies come from the `ai-tutor` Supabase Edge Function (OpenAI on
// the server — no keys in the client). Until it's deployed, or if it fails, a
// local scripted tutor runs the same MODEL → ELICIT → RECAST loop in the target
// language, with the translation rendered from the same template in the base language.
import { supabase, type Card, type TutorMemory } from "./supabase";
import { TUTOR_LINES, type Language, type TutorLines } from "../data/languages";
import { firstForm } from "./cards";

export interface ChatMsg { id: string; fromUser: boolean; text: string; translation?: string }
export interface Correction { wrong: string; right: string; tip: string }
export interface TutorReply { text: string; translation: string; corrections?: Correction[]; suggestions?: string[]; ai?: boolean }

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

/** Compact "what I remember about you" block (tutor_memory, shared with iOS). */
function memoryBlock(m: TutorMemory | null | undefined) {
  if (!m) return "";
  const bits = [
    m.student_name && `Name: ${m.student_name}`,
    m.occupation && `Work: ${m.occupation}`,
    m.location && `Lives in: ${m.location}`,
    m.family_info && `Family: ${m.family_info}`,
    m.interests?.length && `Interests: ${m.interests.join(", ")}`,
    m.learning_goals?.length && `Goals: ${m.learning_goals.join(", ")}`,
    m.weak_areas?.length && `Needs work on: ${m.weak_areas.join(", ")}`,
    m.last_session_summary && `Last session: ${m.last_session_summary}`,
  ].filter(Boolean);
  return bits.length ? `WHAT YOU REMEMBER ABOUT THE STUDENT (use naturally, never recite):\n${bits.join("\n")}` : "";
}

export function buildSystemPrompt(o: { tutorName: string; persona: string; target: Language; base: Language; layerCode: string; vocab: Card[]; memory?: TutorMemory | null }) {
  return [
    `You are ${o.tutorName}, a ${o.persona} for LayRuna.`,
    memoryBlock(o.memory),
    `The student speaks ${o.base.name} and is learning ${o.target.name}.`,
    `MISSION: REAL CONVERSATION + VOCABULARY MASTERY for layer ${o.layerCode.toUpperCase()}.`,
    `Target words: ${o.vocab.map((c) => `${firstForm(c.back)} (${c.front})`).join(", ")}.`,
    "For each word: MODEL it naturally, ELICIT it with a question that invites it, then RECAST & EXTEND the student's answer.",
    "Never ask the student to simply repeat a word. Correct gently by recasting.",
    `Respond in 2-3 short sentences, mostly in ${o.target.name}. React first, then ask. Return JSON {"reply": string, "translation": string (in ${o.base.name})}.`,
  ].join("\n");
}

let aiUnavailable = false; // set after the function is missing/misconfigured, for this session

async function remoteReply(system: string, history: ChatMsg[], baseName: string, targetName: string): Promise<TutorReply | null> {
  if (aiUnavailable) return null;
  try {
    const { data, error } = await supabase.functions.invoke("ai-tutor", {
      body: { mode: "chat", system, baseLanguageName: baseName, targetLanguageName: targetName, messages: history.slice(-12).map((m) => ({ role: m.fromUser ? "user" : "assistant", content: m.text })) },
    });
    if (error || !data?.reply) {
      const status = (error as { context?: { status?: number } } | null)?.context?.status;
      if (status === 404 || status === 500 || status === 401) aiUnavailable = true;
      return null;
    }
    return { text: data.reply, translation: data.translation ?? "", corrections: data.corrections ?? [], suggestions: data.suggestions ?? [], ai: true };
  } catch {
    aiUnavailable = true;
    return null;
  }
}

const fill = (tpl: string, vars: Record<string, string>) => Object.entries(vars).reduce((s, [k, v]) => s.split(`{${k}}`).join(v), tpl);
const lines = (code: string): TutorLines => TUTOR_LINES[code] ?? TUTOR_LINES.en;

/** One sentence in the target language plus its gloss in the base language. */
type Pair = [string, string];
const join = (ps: Pair[]): TutorReply => ({ text: ps.map((p) => p[0]).join(" "), translation: ps.map((p) => p[1]).join(" ") });

export async function tutorReply(o: { system: string; history: ChatMsg[]; message: string; used: Card[]; remaining: Card[]; target: string; base: string; targetName: string; baseName: string; justCompleted: boolean; code: string }): Promise<TutorReply> {
  const T = lines(o.target);
  const B = lines(o.base);
  const remote = await remoteReply(o.system, o.history, o.baseName, o.targetName);
  const ps: Pair[] = [];
  if (remote?.text) ps.push([remote.text, remote.translation]);
  else {
    await new Promise((r) => setTimeout(r, 600 + Math.random() * 500));
    const i = Math.floor(Math.random() * 4);
    if (o.used.length) {
      const w = firstForm(o.used[0].back);
      ps.push([T.praise[i], B.praise[i]], [fill(T.used, { w }), fill(B.used, { w })]);
    } else if (!o.remaining.length) {
      ps.push([T.praise[i], B.praise[i]]);
    } else {
      ps.push([T.tryTarget, B.tryIn ? fill(B.tryIn, { lang: o.targetName }) : T.tryTarget]);
    }
    const next = o.remaining[0];
    if (next) {
      const w = firstForm(next.back);
      ps.push([fill(T.model, { w }), fill(B.model, { w: `${w} (${next.front})` })], [T.elicit, B.elicit]);
    } else ps.push([T.allDone, B.allDone]);
  }
  if (o.justCompleted) ps.push([fill(T.complete, { code: o.code.toUpperCase() }), fill(B.complete, { code: o.code.toUpperCase() })]);
  // Suggestion chips: AI's, else the next unused words (iOS builds these but never shows them).
  const suggestions = remote?.suggestions?.length ? remote.suggestions : o.remaining.slice(0, 3).map((c) => firstForm(c.back));
  return { ...join(ps), corrections: remote?.corrections ?? [], suggestions, ai: !!remote };
}

export function openingLine(tutorName: string, first: Card | undefined, target: string, base: string): TutorReply {
  const T = lines(target);
  const B = lines(base);
  const ps: Pair[] = [[fill(T.opening, { name: tutorName }), fill(B.opening, { name: tutorName })]];
  if (first) {
    const w = firstForm(first.back);
    ps.push([fill(T.openingWord, { w }), fill(B.openingWord, { w: `${w} (${first.front})` })]);
  }
  return join(ps);
}
