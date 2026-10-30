// v2 "assist" modes (end-game spec, phase 2): the iOS features that used to call OpenAI directly
// with the embedded key. Prompts are ported from the iOS sources named on each handler.
//   study_tips, weekly_report, story, evaluate_speaking, refine_placement, image, translate (batch)
import { resolveUiLang } from "./context.ts";
import { clamp, HttpError, isObj, json, num, str, strArray } from "./http.ts";
import { chatJSON, OPENAI_TIMEOUT_MS, openAIKey } from "./openai.ts";
import { languageName } from "./text.ts";

const MINI = "gpt-4o-mini";

/** English name for a UI language code ("ca" → "Catalan"). Mirrors LocalizationService.currentLanguageName. */
function uiLanguageName(ui: string): string {
  return ui === "zh" ? "Chinese" : (languageName(ui) || "English");
}

// ---------- mode: study_tips (LayRuna/Design/AIStudyTipsView.swift) ----------

const TIP_COLORS = ["blue", "green", "orange", "purple", "red", "yellow", "pink"];

export async function handleStudyTips(body: Record<string, unknown>): Promise<Response> {
  const context = str(body.context, 4000);
  if (!context) throw new HttpError(400, "context is required");
  const ui = resolveUiLang(body.uiLang, "en");
  const L = str(body.languageName, 60) || uiLanguageName(ui);

  const out = await chatJSON(
    "You are a helpful language learning coach. Always respond with valid JSON only. Generate tips in the user's native language as specified.",
    [{
      role: "user",
      content: `You are a language learning coach. Based on the following learner profile, generate 3-4 highly personalized study tips in ${L}.

IMPORTANT: Generate all tips in ${L}, not English. The user speaks ${L}.

LEARNER PROFILE:
${context}

Generate tips that are:
1. Specific to their level and progress
2. Related to their interests and goals if known
3. Actionable with concrete suggestions
4. Encouraging but honest
5. Written in ${L}

Respond in JSON format only:
{"tips": [
    {
        "title": "Short catchy title in ${L}",
        "content": "2-3 sentence tip content in ${L}",
        "action": "Specific action they can take in ${L}",
        "icon": "SF Symbol name (like star.fill, book.fill, mic.fill)",
        "color": "blue, green, orange, purple, red, or yellow"
    }
]}`,
    }],
    { model: MINI, temperature: 0.7, maxTokens: 800, tag: "study_tips" },
  );
  const tips = (Array.isArray(out.tips) ? out.tips : []).filter(isObj).map((t) => {
    const color = str(t.color, 20).toLowerCase();
    const icon = str(t.icon, 60);
    return {
      title: str(t.title, 120),
      content: str(t.content, 600),
      action: str(t.action, 300) || null,
      icon: /^[a-z0-9.]+$/.test(icon) ? icon : "sparkles",
      color: TIP_COLORS.includes(color) ? color : "yellow",
    };
  }).filter((t) => t.title && t.content).slice(0, 4);
  if (!tips.length) throw new HttpError(502, "AI returned no tips");
  return json({ tips });
}

// ---------- mode: weekly_report (LayRuna/Design/ProfileView.swift, WeeklyProgressReportGenerator) ----------

export async function handleWeeklyReport(body: Record<string, unknown>): Promise<Response> {
  const s = isObj(body.stats) ? body.stats : {};
  const n = (k: string) => Math.max(0, Math.round(num(s[k])));
  const ui = resolveUiLang(body.uiLang, "en");
  const L = uiLanguageName(ui);
  const level = str(s.fluencyLevel, 60);

  const out = await chatJSON(
    "You are a language learning coach. Return valid JSON only.",
    [{
      role: "user",
      content: `Create a concise weekly language-learning report in JSON.
Return only JSON with keys: summary (string), highlights (array of exactly 3 strings), focus (array of exactly 3 strings).
Keep practical tone, no markdown, no emojis.
Write every string in ${L}, addressing the learner directly.

Data:
- Weekly words studied: ${n("wordsStudied")}
- Weekly lessons completed: ${n("lessonsCompleted")}
- Weekly games played: ${n("gamesPlayed")}
- Weekly cafe sessions: ${n("cafeSessions")}
- Current streak days: ${n("streakDays")}
- Fluency score: ${n("fluencyScore")}
- Fluency level: ${level || "unknown"}`,
    }],
    { model: MINI, temperature: 0.5, maxTokens: 300, tag: "weekly_report" },
  );
  const summary = str(out.summary, 800);
  const highlights = strArray(out.highlights, 3, 300);
  const focus = strArray(out.focus, 3, 300);
  if (!summary || !highlights.length || !focus.length) throw new HttpError(502, "AI returned an invalid report");
  return json({ summary, highlights, focus });
}

// ---------- mode: story (LayRuna/Games/StoryGeneratorService.swift) ----------

const STORY_CATEGORIES = ["history", "travel", "dailyLife", "fantasy", "popCulture"] as const;
type StoryCategory = typeof STORY_CATEGORIES[number];

function categoryInstruction(c: StoryCategory, B: string, T: string): string {
  switch (c) {
    case "history":
      return `The story MUST be about history and culture: connections between ${B} and ${T}, exploration, shared events, or how languages met. No food/cooking focus unless it’s a historical moment.`;
    case "travel":
      return "The story MUST be a travel story: airport, hotel, beach, market, new city, or a trip. Scenes and plot must center on traveling, not on the learner’s hobbies.";
    case "dailyLife":
      return "The story MUST be everyday life: morning routine, café, meeting friends, shopping, home, work. You may lightly mention the learner’s interests (e.g. food) only if it fits this setting.";
    case "fantasy":
      return "The story MUST be light fantasy: castle, quest, magic, a small adventure. Keep it simple and evocative. No real-world hobbies as the main theme.";
    case "popCulture":
      return "The story MUST be pop culture: music, film, city life, a concert, a movie reference, or meeting someone at a cool spot. Not centered on food or cooking unless it’s a quick line.";
  }
}

export async function handleStory(body: Record<string, unknown>): Promise<Response> {
  const category = str(body.category, 20) as StoryCategory;
  if (!STORY_CATEGORIES.includes(category)) throw new HttpError(400, `category must be one of: ${STORY_CATEGORIES.join(", ")}`);
  const targetLang = str(body.targetLang, 12);
  if (!targetLang) throw new HttpError(400, "targetLang is required");
  const words = strArray(body.targetWords, 8, 80);
  if (!words.length) throw new HttpError(400, "targetWords is required");
  const T = str(body.targetLanguageName, 60) || languageName(targetLang);
  const B = str(body.baseLanguageName, 60) || languageName(str(body.baseLang, 12) || "en") || "English";
  const characterName = str(body.characterName, 40) || "Diego";
  const interests = strArray(body.interests, 3, 40).join(", ");
  const interestsRule = interests
    ? `- Optional light touch only: you MAY mention the learner’s interests (${interests}) in at most ONE segment, or not at all. The chosen category must define the story; do not make every story about the same topic (e.g. not every story about paella or food).`
    : "";

  const system = `You are an expert language-learning content writer. Write a SHORT immersive story in ${T} only.

CRITICAL: The story theme and setting MUST match the chosen category. Balance variety: do not repeat the same topic (e.g. paella, cooking) across stories. Each category should feel distinct.

RULES:
- Exactly 4 segments. Each segment is 1-2 sentences (max 25 words per segment).
- Main character: ${characterName}. Use their name in the story.
${interestsRule}
- You MUST use these vocabulary words naturally (at least 6 different ones across the story): ${words.join(", ")}
- ${categoryInstruction(category, B, T)}

For each segment you must also provide an "imagePrompt" for generating an illustration. The image should:
1) Show the scene literally (who, where, what is happening — e.g. "Three friends meeting at a sunny beach, waving").
2) Chain-link to the vocabulary: visually suggest or highlight the KEY WORD(S) from this segment so the learner remembers the word by linking it to the image. Be explicit (e.g. "with a speech bubble saying 'hola'" or "clearly showing them ordering coffee").
3) Style: simple, clear, friendly illustration suitable for language learning. No text in the image except if it helps the vocabulary link.
Keep each imagePrompt to 1-2 sentences in English, under 150 characters.

Respond with JSON only, exactly this shape:
{"segments": [{"text": "segment text in ${T}", "imagePrompt": "image prompt in English: scene + vocabulary chain-link"}, ... exactly 4 items]}`;

  const out = await chatJSON(system, [{ role: "user", content: "Generate the story now." }], {
    model: MINI, temperature: 0.7, maxTokens: 700, tag: "story",
  });
  const segments = (Array.isArray(out.segments) ? out.segments : []).filter(isObj)
    .map((s) => ({ text: str(s.text, 400), imagePrompt: str(s.imagePrompt, 200) || null }))
    .filter((s) => s.text)
    .slice(0, 4);
  if (segments.length < 3) throw new HttpError(502, "AI returned an invalid story");
  return json({ segments });
}

// ---------- mode: evaluate_speaking (LayRunaAIService.evaluateSpeaking, onboarding assessment) ----------

export async function handleEvaluateSpeaking(body: Record<string, unknown>): Promise<Response> {
  const expected = str(body.expectedPhrase, 300);
  const transcript = str(body.transcript, 500);
  const targetLang = str(body.targetLang, 12);
  if (!expected) throw new HttpError(400, "expectedPhrase is required");
  if (!targetLang) throw new HttpError(400, "targetLang is required");
  if (!transcript) return json({ wordAccuracy: 0, pronunciationScore: 0, feedback: "" });

  const out = await chatJSON(
    "You respond only with valid JSON.",
    [{
      role: "user",
      content: `You are a language assessment expert. Evaluate the learner's attempt.
Target language: ${targetLang}. Expected phrase: ${JSON.stringify(expected)}. What the learner said (from speech-to-text): ${JSON.stringify(transcript)}.
Consider: (1) Word accuracy - did they say the right words? (2) Pronunciation - likely pronunciation quality based on how close the transcript is and common L2 errors (e.g. missing accents, wrong word forms).
Reply with only this JSON: {"wordAccuracy":0.0 to 1.0,"pronunciationScore":0.0 to 1.0,"feedback":"One short sentence."}`,
    }],
    { model: MINI, temperature: 0.2, maxTokens: 100, tag: "evaluate_speaking" },
  );
  if (out.wordAccuracy === undefined || out.pronunciationScore === undefined) throw new HttpError(502, "AI returned an invalid evaluation");
  return json({
    wordAccuracy: clamp(num(out.wordAccuracy), 0, 1),
    pronunciationScore: clamp(num(out.pronunciationScore), 0, 1),
    feedback: str(out.feedback, 300),
  });
}

// ---------- mode: refine_placement (LayRunaAIService.refinePlacementLevel, onboarding assessment) ----------

const PLACEMENT_LEVELS = ["L1", "L2", "L3", "L4", "L5"];

export async function handleRefinePlacement(body: Record<string, unknown>): Promise<Response> {
  const currentLevel = str(body.currentLevel, 8);
  if (!PLACEMENT_LEVELS.includes(currentLevel)) throw new HttpError(400, `currentLevel must be one of: ${PLACEMENT_LEVELS.join(", ")}`);
  const r = isObj(body.results) ? body.results : {};
  const count = (v: unknown) => Math.max(0, Math.min(100, Math.round(num(v))));
  const part = (k: string) => {
    const o = isObj(r[k]) ? r[k] as Record<string, unknown> : null;
    const t = o ? count(o.total) : 0;
    return t > 0 ? `${k[0].toUpperCase()}${k.slice(1)}: ${Math.min(count(o!.correct), t)}/${t}. ` : "";
  };
  const total = count(r.total);
  // Same summary string the app used to build locally.
  const summary = `Total: ${Math.min(count(r.correct), total)}/${total} correct. ${part("easy")}${part("medium")}${part("hard")}Suggested level: ${currentLevel}.`;

  // The old prompt listed two contradictory level sets; the app's placement codes are L1–L5.
  const out = await chatJSON(
    "You respond only with valid JSON.",
    [{
      role: "user",
      content: `You are a language placement advisor. Given this assessment summary, suggest the best level (exactly one of: ${PLACEMENT_LEVELS.join(", ")}) and one short sentence why.
Summary: ${summary}
Current suggested level: ${currentLevel}
Reply with only a JSON object: {"level":"L1" or "L2" or "L3" or "L4" or "L5","reason":"Your one sentence reason here."}`,
    }],
    { model: MINI, temperature: 0.3, maxTokens: 120, tag: "refine_placement" },
  );
  const level = str(out.level, 8);
  const reason = str(out.reason, 300);
  if (!PLACEMENT_LEVELS.includes(level) || !reason) throw new HttpError(502, "AI returned an invalid placement");
  return json({ level, reason });
}

// ---------- mode: image (LayRunaAIService.generateImage, Storytelling game; Pro/Premium) ----------

export async function handleImage(body: Record<string, unknown>): Promise<Response> {
  const prompt = str(body.prompt, 1000);
  if (!prompt) throw new HttpError(400, "prompt is required");

  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), OPENAI_TIMEOUT_MS);
  try {
    const res = await fetch("https://api.openai.com/v1/images/generations", {
      method: "POST",
      signal: ctrl.signal,
      headers: { "Authorization": `Bearer ${openAIKey()}`, "Content-Type": "application/json" },
      body: JSON.stringify({ model: "dall-e-2", prompt, n: 1, size: "256x256", response_format: "b64_json" }),
    });
    if (!res.ok) {
      const detail = (await res.text().catch(() => "")).slice(0, 200);
      console.error(`OpenAI image error ${res.status}: ${detail}`);
      throw new HttpError(502, `Image request failed (${res.status})`);
    }
    const data = await res.json();
    const b64 = data?.data?.[0]?.b64_json;
    if (typeof b64 !== "string" || !b64) throw new HttpError(502, "AI returned no image");
    return json({ b64, mimeType: "image/png" });
  } catch (e) {
    if (e instanceof HttpError) throw e;
    const aborted = (e as { name?: string })?.name === "AbortError";
    console.error(`OpenAI image: ${aborted ? "timeout" : "network error"}`);
    throw new HttpError(502, aborted ? "AI request timed out" : "AI request failed");
  } finally {
    clearTimeout(timer);
  }
}

// ---------- mode: translate, batch variant (CardTranslationService, DeckTitleTranslationService, LayRunaAIService.translate) ----------

const MAX_BATCH = 40;

/** `{ texts: string[] }` variant of `translate`: plain translation between two named languages, order preserved. */
export async function handleTranslateBatch(body: Record<string, unknown>): Promise<Response> {
  if (!Array.isArray(body.texts)) throw new HttpError(400, "texts must be an array");
  if (body.texts.length > MAX_BATCH) throw new HttpError(400, `texts: max ${MAX_BATCH}`);
  const texts = body.texts.map((t) => str(t, 500));
  if (!texts.some((t) => t)) throw new HttpError(400, "texts is empty");
  const from = str(body.sourceLanguageName, 60) || languageName(str(body.sourceLang, 12)) || "English";
  const to = str(body.targetLanguageName, 60) || languageName(str(body.targetLang, 12));
  if (!to) throw new HttpError(400, "targetLanguageName or targetLang is required");
  const kind = body.kind === "deck_title" ? "deck title" : "text";

  // Prompt from CardTranslationService / LayRunaAIService.translate, made order-preserving for batches.
  const out = await chatJSON(
    `You are a translator. Translate each ${from} ${kind} in the input array to ${to}. Keep it natural and conversational. Return ONLY the ${to} translations, no quotes, no explanation.
Respond with JSON only: {"translations": [string, ...]} — exactly one translation per input item, in the same order.`,
    [{ role: "user", content: JSON.stringify(texts) }],
    { model: MINI, temperature: 0.3, maxTokens: Math.min(4000, 200 + 120 * texts.length), tag: "translate_batch" },
  );
  const raw = Array.isArray(out.translations) ? out.translations : [];
  if (raw.length !== texts.length) throw new HttpError(502, "AI returned the wrong number of translations");
  // Empty inputs (and empty outputs) fall back to the original text.
  const translations = texts.map((t, i) => (t ? str(raw[i], 1000) || t : ""));
  return json({ translations });
}
