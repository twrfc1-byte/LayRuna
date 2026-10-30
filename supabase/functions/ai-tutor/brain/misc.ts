// v2 modes: scenario, check_answer, profile_update.
import {
  type Auth, getScenario, l10n, loadProfile, placeLine, repairBaseLanguage, resolveUiLang, saveProfile, type TextRef,
} from "./context.ts";
import { clamp, HttpError, isObj, json, num, str, strArray } from "./http.ts";
import { chatJSON } from "./openai.ts";
import { mergeEvents, mergeInsights, mergeInterests, parseEvents } from "./profile.ts";
import { groundKey, languageName, wrongScript } from "./text.ts";

// ---------- mode: scenario ----------

export function handleScenario(body: Record<string, unknown>): Response {
  const layerCode = str(body.layerCode, 20);
  if (!layerCode) throw new HttpError(400, "layerCode is required");
  const ui = resolveUiLang(body.uiLang, str(body.baseLang, 12) || "en");
  const sc = getScenario(layerCode);
  if (!sc) throw new HttpError(404, "No scenario for this layer");
  return json({
    layerCode,
    kind: sc.kind,
    title: l10n(sc.title, ui),
    summary: l10n(sc.summary, ui),
    stages: sc.stages.map((st) => ({ id: st.id, title: l10n(st.title, ui) })),
  });
}

// ---------- mode: check_answer ----------

export async function handleCheckAnswer(body: Record<string, unknown>): Promise<Response> {
  const targetLang = str(body.targetLang, 12);
  const baseLang = str(body.baseLang, 12) || "en";
  if (!targetLang) throw new HttpError(400, "targetLang is required");
  const prompt = str(body.prompt, 400);
  const expected = strArray(body.expected, 10, 200);
  const learnerAnswer = str(body.learnerAnswer, 300);
  if (!expected.length) throw new HttpError(400, "expected is required");
  if (!learnerAnswer) throw new HttpError(400, "learnerAnswer is required");
  const B = str(body.baseLanguageName, 60) || languageName(baseLang) || "English";
  const T = str(body.targetLanguageName, 60) || languageName(targetLang);
  const region = str(body.region, 12) || targetLang;
  const place = placeLine(region, targetLang);

  const out = await chatJSON(
    `You are a native ${T} speaker from ${place} and an experienced ${T} teacher, grading a learner whose base language is ${B}.
The "expected" answers are EXAMPLES from the learner's deck, not the only right answers. Judge whether the learner's answer would work in real life, in ${place}, for the situation in the question.

Decide step by step (fill the fields in this order):
1. "task": what the learner has to communicate (one short phrase, in English).
2. "meaning": does the answer communicate that? "yes" if a native would understand it as doing the task — synonyms, colloquial words, regional words and everyday slang count (e.g. in Spain "¿me pones una caña?" = asking for a (small) beer; in Mexico "una chela" = a beer). "no" if it asks for/says something different (e.g. wine instead of beer) or misses a key part.
3. "grammar": "ok", "slip" or "error". "slip" = small mistakes that don't block understanding: a spelling typo, a wrong gender/article or ending ("un cerveza"), a missing small word — a native would understand perfectly. "error" ONLY when the mistake changes or blurs the meaning (wrong verb/person that changes who does what, wrong tense that changes the meaning, word order that makes it unclear). Ignore accents/diacritics, punctuation and capitalisation completely.${/^(ja|zh|ko)/.test(targetLang) ? " Accept script variants (kana vs kanji, simplified vs traditional characters, spacing)." : ""}
4. "register": "natural" (how people there really talk in this situation, including casual/slang where it fits), "stiff" (correct but textbook, overly formal or odd — a native wouldn't say it like that; being too formal or too polite is ALWAYS "stiff", never "wrong") or "wrong" (only when clearly rude or offensive, or very familiar slang with someone it would offend, e.g. an official).
5. "correct": true when meaning is "yes", grammar is "ok" or "slip", and register is not "wrong". Being different from the expected answers is NEVER a reason for false.
6. "score": 0–1 (1 = natural and correct; slip or stiff ≈ 0.7–0.85; wrong ≈ 0–0.4).
7. "feedback": ONE short, warm sentence in ${B}. If not correct: name the specific problem, quoting the ${T} word (never generic advice). If correct with a slip: point out the slip. If correct but stiff: say how people in ${place} would usually say it, quoting the ${T}. If correct and natural with a colloquial/local expression: say so warmly. Otherwise a brief well-done.
8. "corrected": the best ${T} answer — the learner's own answer if it was correct and natural; otherwise their answer fixed if it was close, else the closest expected answer.
Respond with JSON only: {"task":string,"meaning":"yes"|"no","grammar":"ok"|"slip"|"error","register":"natural"|"stiff"|"wrong","correct":boolean,"score":number,"feedback":string,"corrected":string}`,
    [{ role: "user", content: JSON.stringify({ question: prompt, expected, learnerAnswer }) }],
    { model: "gpt-4o", temperature: 0, maxTokens: 320, tag: "check" },
  );
  // The verdict follows the stepwise judgement (meaning + grammar + register), not literal overlap.
  const judged = out.meaning === "yes" || out.meaning === "no"
    ? out.meaning === "yes" && out.grammar !== "error" && out.register !== "wrong"
    : out.correct === true;
  // Slips and stiff-but-understood answers pass with a lower score and a note (contract: a small slip
  // that doesn't change the meaning is correct).
  const correct = judged || (out.meaning === "yes" && out.register !== "wrong" && num(out.score, 0) >= 0.7);
  const score = Math.round(clamp(num(out.score, correct ? 1 : 0), 0, 1) * 100) / 100;
  let feedback = str(out.feedback, 300);
  let corrected = str(out.corrected, 200) || expected[0];
  if (wrongScript(corrected, targetLang, baseLang)) corrected = expected[0];
  // Exact (normalised) matches are always correct.
  const exact = expected.some((e) => groundKey(e) === groundKey(learnerAnswer));
  const refs: TextRef[] = [{ get: () => feedback, set: (v) => { feedback = v; } }];
  await repairBaseLanguage(refs, { baseLang, baseLanguageName: B, targetLang, targetLanguageName: T });
  return json({ correct: correct || exact, score: exact ? 1 : score, feedback, corrected: exact ? learnerAnswer : corrected });
}

// ---------- mode: profile_update ----------

export async function handleProfileUpdate(body: Record<string, unknown>, auth: Auth): Promise<Response> {
  const source = body.source === "cafe" ? "cafe" : body.source === "lesson" ? "lesson" : null;
  if (!source) throw new HttpError(400, "source must be 'lesson' or 'cafe'");
  const layerCode = str(body.layerCode, 20);
  const baseLang = str(body.baseLang, 12) || "en";
  const targetLang = str(body.targetLang, 12);
  if (!targetLang) throw new HttpError(400, "targetLang is required");
  if (!isObj(body.events)) throw new HttpError(400, "events is required");
  const ev = parseEvents(body.events);
  const B = str(body.baseLanguageName, 60) || languageName(baseLang) || "English";
  const T = str(body.targetLanguageName, 60) || languageName(targetLang);

  const before = await loadProfile(auth);
  const today = new Date().toISOString().slice(0, 10);
  const sc = layerCode ? getScenario(layerCode) : null;
  const strengthItem = source === "lesson" && sc ? l10n(sc.title, "en") : undefined;
  const merged = mergeEvents(before, ev, source, targetLang, today, strengthItem);

  // Refresh human-readable insights + explicit interests (best effort; profile is saved either way).
  try {
    const facts = {
      session: { source, layerCode, scenario: strengthItem ?? null, ...ev, learnerLines: undefined, mistakes: ev.mistakes.slice(0, 8) },
      profile: {
        style: merged.style, pace: merged.pace, speaking_confidence: merged.speaking_confidence,
        immersion_level: merged.immersion_level, stats: merged.stats,
        struggles: merged.struggles.filter((s) => s.target === targetLang).slice(0, 6),
        strengths: merged.strengths.filter((s) => s.target === targetLang).slice(-6),
        interests: merged.interests,
      },
      currentInsights: merged.insights.map((i) => ({ text: i.text, kind: i.kind, edited: i.edited === true })),
    };
    const out = await chatJSON(
      `You maintain a short, friendly profile of a language learner (base language ${B}, learning ${T}), shown to them as "what my tutor knows about me".
1) Write up to 8 insights, each at most 90 characters, in ${B} ONLY, second person, warm and specific (e.g. "You learn fastest with real examples"). Kinds: style | struggle | strength | interest | pace. Base them only on the data; keep still-true current insights (rephrase little); do not duplicate edited ones.
2) Extract interests the learner EXPLICITLY mentioned about themselves in their messages (hobbies, work, sports, food...). Only explicit ones, as short ${B} nouns; [] if none.
Respond with JSON only: {"insights":[{"text":string,"kind":string}],"interests":[string]}`,
      [{ role: "user", content: `DATA:\n${JSON.stringify(facts)}\n\nLEARNER MESSAGES:\n${JSON.stringify(ev.learnerLines)}` }],
      { model: "gpt-4o-mini", temperature: 0.3, maxTokens: 700, tag: "insights" },
    );
    const fresh = (Array.isArray(out.insights) ? out.insights : []).filter(isObj)
      .map((i) => ({ text: str(i.text, 200), kind: str(i.kind, 20) }))
      .filter((i) => i.text);
    const refs: TextRef[] = fresh.map((f) => ({ get: () => f.text, set: (v: string) => { f.text = v; } }));
    await repairBaseLanguage(refs, { baseLang, baseLanguageName: B, targetLang, targetLanguageName: T });
    const okFresh = fresh.filter((f) => !wrongScript(f.text, baseLang, targetLang));
    if (okFresh.length) merged.insights = mergeInsights(merged.insights, okFresh, baseLang);
    if (ev.learnerLines.length) merged.interests = mergeInterests(merged.interests, strArray(out.interests, 5, 40));
  } catch (e) {
    console.error("profile insights refresh failed", (e as Error).message);
  }

  await saveProfile(auth, merged);
  return json({ profile: merged });
}

// ---------- mode: translate (custom phrases) ----------

/** Translates a learner's own phrase base → target, as a native teacher would say it. */
export async function handleTranslate(body: Record<string, unknown>): Promise<Response> {
  const targetLang = str(body.targetLang, 12);
  const baseLang = str(body.baseLang, 12) || "en";
  const text = str(body.text, 300).trim();
  if (!targetLang) throw new HttpError(400, "targetLang is required");
  if (!text) throw new HttpError(400, "text is required");
  const B = str(body.baseLanguageName, 60) || languageName(baseLang) || "English";
  const T = str(body.targetLanguageName, 60) || languageName(targetLang);
  const region = str(body.region, 40);

  const out = await chatJSON(
    `You are a native ${T} teacher${region ? ` (${region})` : ""}. A learner whose own language is ${B} is building flashcards to learn ${T}.
The input may be written in ${B} OR already in ${T}. First decide which ("inputLanguage": "base" or "target").
- "front" MUST be in ${B}: the natural ${B} meaning of the phrase.
- "back" MUST be in ${T}: how a native ${T} speaker would naturally say it (everyday register, correct spelling, accents and punctuation${/^(ja|zh|ko)/.test(targetLang) ? ", native script" : ""}).
- If the input was in ${T}, "back" is the input (with any mistakes fixed) and "front" is its ${B} translation.
- Never put ${T} in "front" or ${B} in "back".
- "note": optional, ONE short sentence in ${B} only if something is important (formal vs informal, regional usage); otherwise "".
Respond with JSON only: {"inputLanguage": "base"|"target", "front": string, "back": string, "note": string}`,
    [{ role: "user", content: text }],
    { model: "gpt-4o", temperature: 0.2, maxTokens: 250, tag: "translate" },
  );
  let front = str(out.front, 300) || text;
  const back = str(out.back, 300);
  let note = str(out.note, 300);
  if (!back || wrongScript(back, targetLang, baseLang)) throw new HttpError(502, "Translation failed");
  const refs: TextRef[] = [
    { get: () => front, set: (v) => { front = v; } },
    { get: () => note, set: (v) => { note = v; } },
  ];
  await repairBaseLanguage(refs, { baseLang, baseLanguageName: B, targetLang, targetLanguageName: T });
  return json({ front, back, note });
}
