// v2 modes: lesson_plan and lesson_reteach.
import type { Scenario, ScenarioStage } from "../../_shared/scenario_types.ts";
import {
  type Auth, cardsHash, fallbackScenario, findAnyPlan, getScenario, l10n, learnerSummary, loadProfile,
  loadTutorMemory, parseShared, placeLine, readPlanCache, repairBaseLanguage, type Shared, stageCardMap,
  type TextRef, type TutorMemory, writePlanCache,
} from "./context.ts";
import {
  addStruggleChecks, type Check, groundCheck, groundPlan, hintCards, type Phrase, PhraseIndex, type PlanCore,
  publicStage, type StageSpec, synthChoose, synthProduce,
} from "./grounding.ts";
import { HttpError, isObj, json, sha256Hex, str } from "./http.ts";
import { immersionFor, lessonImmersionRule } from "./immersion.ts";
import { chatJSON } from "./openai.ts";
import type { LearnerProfile } from "./profile.ts";
import { wrongScript } from "./text.ts";

/** Bump when prompts/validation change so old cached plans are not reused. */
export const PLAN_VERSION = "v2.3";

interface CachedPlan extends PlanCore { v: string; cardsHash: string; reviewed: boolean }

const specsOf = (sc: Scenario): StageSpec[] => sc.stages.map((s) => ({ id: s.id, phraseHints: s.phraseHints ?? [] }));

function cardsBlock(s: Shared): string {
  return s.cards.map((c) => JSON.stringify({ id: c.id, front: c.front, back: c.back })).join("\n");
}

function stagesBlock(sc: Scenario): string {
  return sc.stages.map((st) =>
    JSON.stringify({ id: st.id, goal: st.goal, roles: st.roles, phraseHints: st.phraseHints })
  ).join("\n");
}

// ---------- generation + review ----------

async function generateDraft(s: Shared, sc: Scenario, bucket: 0 | 1 | 2): Promise<Record<string, unknown>> {
  const B = s.baseLanguageName, T = s.targetLanguageName, place = placeLine(s.region, s.targetLang);
  const system = `You are an expert ${T} teacher who is also fluent in ${B}. You write short, scenario-based lessons for a learner whose BASE language is ${B} (code ${s.baseLang}) and who is learning ${T} (code ${s.targetLang}), regional variety ${s.region}. The scenario takes place in ${place}.
Scenario setting: ${sc.setting}

Respond with JSON only, exactly this shape:
{"stages":[{"id":string,"teach":{"text":string,"phrases":[{"cardId":string,"target":string,"base":string,"note":string|null,"ask":string}],"culture":string|null,"extras":[{"target":string,"base":string}]},"checks":[{"kind":"choose","cardId":string,"prompt":string,"options":[string,string,string,string],"correctIndex":0,"explanation":string},{"kind":"produce","cardId":string,"prompt":string,"expected":[string],"hint":string}]}],"recap":[{"cardId":string,"target":string,"base":string}]}

GROUNDING (strict — the app rejects anything else):
- One stage object per scenario stage, same ids, same order. Do NOT write titles.
- Assign cards to each stage by matching the stage's phraseHints (English meanings) to the MEANING of the card fronts (fronts are in ${B}). 2–4 phrases per stage.
- Every phrases[].target, every string in options, every string in expected and every recap target MUST be copied EXACTLY from one card's "back" (if a back contains "/" or "|", copy one alternate). Never invent, extend or edit ${T} text in these fields. "cardId" is that card's id (for checks: the card of the correct answer).
- choose: 4 options = the correct card back + 3 backs of OTHER cards (plausible but clearly wrong in context). Vary correctIndex.
- produce: "expected" lists every acceptable card back for the answer.
- Each stage has 2 checks: first a "choose", then a "produce", both testing that stage's phrases. Add a 3rd check only if the stage has 4 phrases.
- recap: the most useful 4–10 phrases of the whole lesson.
- extras (the ONLY place for ${T} text that is not on a card): if the stage's goal needs everyday language the cards do not cover (e.g. booking a table by phone needs "a table for two", a time, a name), add up to 3 short, very common phrases a native speaker in ${place} would really use, with their ${B} meaning in "base". One extra may be the casual way locals really say something in this situation (mark it "(informal)" at the end of "base"). Keep them simple and at the learner's level. If the cards already cover the goal, use []. Extras are never used in checks, options, expected or recap. You may mention them in teach.text in **bold**.

LANGUAGE OF EACH FIELD:
- teach.text (40–110 words): ${lessonImmersionRule(bucket, B, T)} Put every ${T} phrase in **bold**. Explain when/how to use the phrases and one key grammar or usage point. Everything you state about ${T} must be factually correct for ${s.region}.
- phrases[].base, phrases[].note, phrases[].ask, teach.culture, checks[].prompt, checks[].explanation, checks[].hint, recap[].base: written in ${B} ONLY (never ${T}${B === "English" ? "" : ", never English"}), except quoted ${T} words.
- phrases[].base: natural ${B} meaning. note: short usage note in ${B} or null. ask: a ${B} situation/question that makes the learner say this phrase.
- SOUND LIKE A LOCAL: when people in ${place} usually say it differently in everyday speech (a colloquial form, a common regional word, or well-known everyday slang — e.g. Spain "vale", "una caña", "guay"; Mexico "¿qué onda?", "padre", "ahorita"), the note says so in one short ${B} sentence quoting the ${T} form and when it's OK to use it (friends vs. strangers, casual vs. polite). Only widely used, non-vulgar expressions you are sure are current in ${place}; never invent slang. At most one such note per stage; null when the card already is the everyday form.
- culture: at most one short, well-established, non-stereotyped fact about ${place} relevant to the stage, else null.
- hint: a short ${B} nudge (may quote the first ${T} word of the answer).
- Register must fit ${place} and the situation (formal/informal address as locals would use).`;
  const user = `SCENARIO STAGES (in order):\n${stagesBlock(sc)}\n\nCARDS (id, front = ${B} meaning, back = ${T}):\n${cardsBlock(s)}`;
  return await chatJSON(system, [{ role: "user", content: user }], { model: "gpt-4o", temperature: 0.4, maxTokens: 3200, tag: "plan", timeoutMs: 70_000 });
}

const FIX_PATHS: [RegExp, boolean][] = [
  // [pattern, nullable]
  [/^stages\.(\d+)\.teach\.text$/, false],
  [/^stages\.(\d+)\.teach\.culture$/, true],
  [/^stages\.(\d+)\.teach\.phrases\.(\d+)\.(base|note|ask)$/, true],
  [/^stages\.(\d+)\.checks\.(\d+)\.(prompt|explanation|hint)$/, false],
  [/^stages\.(\d+)\.checks\.(\d+)$/, true], // null = drop an ambiguous/wrong check
  [/^recap\.(\d+)\.base$/, false],
  [/^stages\.(\d+)\.teach\.extras\.(\d+)\.(target|base)$/, true], // null = drop that extra
];

/** Applies reviewer fixes to allow-listed text paths only (targets/options/expected are never editable). */
export function applyFixes(plan: PlanCore, fixes: unknown): { plan: PlanCore; applied: number } {
  const out = structuredClone(plan) as unknown as Record<string, unknown>;
  const drops: { stage: number; check: number }[] = [];
  let applied = 0;
  for (const f of Array.isArray(fixes) ? fixes : []) {
    if (!isObj(f)) continue;
    const path = str(f.path, 80);
    const rule = FIX_PATHS.find(([re]) => re.test(path));
    if (!rule) continue;
    const value = f.value === null ? null : str(f.value, 2000);
    if (value === null && !rule[1]) continue;
    if (value === "" ) continue;
    const parts = path.split(".");
    if (/^stages\.\d+\.checks\.\d+$/.test(path)) {
      if (value === null) drops.push({ stage: +parts[1], check: +parts[3] });
      continue;
    }
    let node: unknown = out;
    for (const p of parts.slice(0, -1)) node = isObj(node) || Array.isArray(node) ? (node as Record<string, unknown>)[p] : undefined;
    const last = parts[parts.length - 1];
    if (!(isObj(node) && last in node)) continue;
    if (value !== null && typeof node[last] !== "string" && node[last] !== null) continue;
    node[last] = value;
    applied++;
  }
  const res = out as unknown as PlanCore;
  for (const d of drops.sort((a, b) => b.check - a.check)) {
    const st = res.stages[d.stage];
    if (st && st.checks[d.check]) { st.checks.splice(d.check, 1); applied++; }
  }
  return { plan: res, applied };
}

async function reviewPlan(plan: PlanCore, s: Shared, sc: Scenario): Promise<{ fixes: unknown; issues: number }> {
  const B = s.baseLanguageName, T = s.targetLanguageName, place = placeLine(s.region, s.targetLang);
  const system = `You are a native ${T} speaker from ${place} and an experienced ${T} teacher, fluent in ${B}. You review a lesson draft written for a learner whose base language is ${B}.
Check carefully:
1. Every statement about ${T} grammar, usage, spelling, pronunciation or register is factually correct for the ${s.region} variety.
2. All ${B}-language fields (teach.text framing, base, note, ask, culture, prompt, explanation, hint, recap base) are natural, correct ${B}${B === "English" ? "" : " — not English, not " + T} (bold **${T}** phrases and short ${T} sentences with glosses inside teach.text are intended).
3. Culture notes are accurate, well-established and not stereotyped. If you are not sure, remove it (value null).
4. The register (formal/informal address, politeness) fits the situation in ${place}.
5. Each check is clear and has exactly one correct answer among its options; the explanation matches the correct option. If a check cannot be fixed by editing text, drop it (value null on "stages.N.checks.M").
6. teach.extras are NOT from the deck: each "target" must be correct, natural, everyday ${T} as said in ${place}, and "base" its accurate ${B} meaning. Fix a wrong or unnatural extra (path "stages.N.teach.extras.M.target" / ".base"), or set the target to null to drop it if unsure.
7. Colloquial / slang mentions (in notes, extras or teach.text) must be genuinely current, widely used and non-vulgar in ${place}, with the right register advice. Remove any that are dated, from another region, offensive or doubtful.
The ${T} strings in phrases target/options/expected come from the learner's deck and MUST NOT be changed.
Respond with JSON only: {"verdict":"ok"|"fixed","fixes":[{"path":string,"value":string|null}],"issues":[string]}
Paths use the draft's structure, e.g. "stages.0.teach.text", "stages.1.teach.culture", "stages.0.teach.phrases.2.note", "stages.0.checks.1.hint", "recap.3.base". Give the FULL corrected value for each fixed field. Use an empty fixes array if everything is correct.`;
  const draft = {
    scenario: sc.setting,
    stages: plan.stages.map((st, i) => ({ id: st.id, goal: sc.stages[i]?.goal, teach: st.teach, checks: st.checks })),
    recap: plan.recap,
  };
  const out = await chatJSON(system, [{ role: "user", content: JSON.stringify(draft) }], {
    model: "gpt-4o", temperature: 0, maxTokens: 2500, tag: "review", timeoutMs: 50_000,
  });
  if (out.verdict !== "ok" && out.verdict !== "fixed" && !Array.isArray(out.fixes)) throw new HttpError(502, "review malformed");
  return { fixes: out.fixes, issues: Array.isArray(out.issues) ? out.issues.length : 0 };
}

function planTextRefs(plan: PlanCore, bucket: 0 | 1 | 2): TextRef[] {
  const refs: TextRef[] = [];
  const ref = (o: Record<string, unknown>, k: string, skip = false) => {
    if (typeof o[k] === "string" && (o[k] as string).trim()) {
      refs.push({ get: () => o[k] as string, set: (v) => { o[k] = v; }, skip });
    }
  };
  for (const st of plan.stages) {
    const teach = st.teach as unknown as Record<string, unknown>;
    ref(teach, "text", bucket === 2);
    ref(teach, "culture");
    for (const p of st.teach.phrases) {
      const o = p as unknown as Record<string, unknown>;
      ref(o, "base"); ref(o, "note"); ref(o, "ask");
    }
    for (const e of st.teach.extras ?? []) ref(e as unknown as Record<string, unknown>, "base");
    for (const c of st.checks) {
      const o = c as unknown as Record<string, unknown>;
      ref(o, "prompt"); ref(o, "explanation"); ref(o, "hint");
    }
  }
  for (const r of plan.recap) ref(r as unknown as Record<string, unknown>, "base");
  return refs;
}

async function buildPlan(s: Shared, sc: Scenario, bucket: 0 | 1 | 2, idx: PhraseIndex, hash: string): Promise<CachedPlan> {
  const specs = specsOf(sc);
  const draft = await generateDraft(s, sc, bucket);
  const g1 = groundPlan(draft, specs, idx);
  let plan = g1.plan;
  let reviewed = false;
  try {
    const rv = await reviewPlan(plan, s, sc);
    const patched = applyFixes(plan, rv.fixes);
    plan = groundPlan(patched.plan, specs, idx).plan;
    reviewed = true;
    console.log(`plan ${s.layerCode}/${s.targetLang}: ground repaired=${g1.report.repaired} dropped=${g1.report.dropped} synth=${g1.report.synthesized}; review fixes=${patched.applied} issues=${rv.issues}`);
  } catch (e) {
    console.error(`plan ${s.layerCode}/${s.targetLang}: review failed (${(e as Error).message})`);
  }
  await repairBaseLanguage(planTextRefs(plan, bucket), s);
  return { v: PLAN_VERSION, cardsHash: hash, reviewed, stages: plan.stages, recap: plan.recap };
}

// ---------- intro (per call, personal) ----------

async function generateIntro(s: Shared, sc: Scenario, profile: LearnerProfile, mem: TutorMemory, bucket: 0 | 1 | 2): Promise<string> {
  const B = s.baseLanguageName, T = s.targetLanguageName;
  const fallback = l10n(sc.summary, s.uiLang);
  try {
    const out = await chatJSON(
      `You are ${s.tutor.name}, a ${s.tutor.id} language tutor. Write the opening line of today's ${T} lesson for your learner.
Lesson: "${l10n(sc.title, "en")}" — ${sc.setting} (in ${placeLine(s.region, s.targetLang)}).
Write it in ${B} ONLY${bucket === 2 ? ` (you may add one very short ${T} greeting)` : ""}: 1–2 warm sentences, max 220 characters. Personalise it lightly (name, an interest, or last session) if that information exists; never invent facts about the learner. No titles, no lists.
Respond with JSON only: {"intro": string}`,
      [{ role: "user", content: `LEARNER:\n${learnerSummary(profile, mem, s.targetLang) || "(no information yet)"}` }],
      { model: "gpt-4o-mini", temperature: 0.7, maxTokens: 160, tag: "intro" },
    );
    let intro = str(out.intro, 300);
    if (!intro) return fallback;
    if (wrongScript(intro, s.baseLang, s.targetLang)) {
      const refs: TextRef[] = [{ get: () => intro, set: (v) => { intro = v; } }];
      await repairBaseLanguage(refs, s);
      if (wrongScript(intro, s.baseLang, s.targetLang)) return fallback;
    }
    return intro;
  } catch {
    return fallback;
  }
}

// ---------- mode: lesson_plan ----------

export async function handleLessonPlan(body: Record<string, unknown>, auth: Auth): Promise<Response> {
  const s = parseShared(body, { cardsRequired: true });
  const sc = getScenario(s.layerCode) ?? fallbackScenario(s.layerCode);
  const idx = new PhraseIndex(s.cards);
  const [profile, mem, hash] = await Promise.all([loadProfile(auth), loadTutorMemory(auth), cardsHash(s.cards)]);
  const { immersion, bucket } = immersionFor(s.layerCode, profile.immersion_level);

  const scenarioSig = JSON.stringify(sc.stages.map((st) => [st.id, st.goal, st.phraseHints, st.roles]).concat([sc.setting]));
  const cacheKey = await sha256Hex([PLAN_VERSION, s.layerCode, s.baseLang, s.targetLang, s.region, bucket, hash, scenarioSig].join("|"));

  const introP = generateIntro(s, sc, profile, mem, bucket);
  let core: PlanCore | null = null;
  let verified = false;
  const cached = await readPlanCache(cacheKey).catch(() => null);
  if (cached && isObj(cached.plan) && (cached.plan as unknown as CachedPlan).v === PLAN_VERSION) {
    // Re-validate against the current cards (cheap; also guards against stale/bad rows).
    core = groundPlan(cached.plan, specsOf(sc), idx).plan;
    verified = cached.verified;
  }
  if (!core) {
    const built = await buildPlan(s, sc, bucket, idx, hash);
    core = built;
    verified = built.reviewed;
    await writePlanCache({
      cache_key: cacheKey, layer_code: s.layerCode, base_lang: s.baseLang, target_lang: s.targetLang,
      region: s.region, immersion_bucket: bucket, plan: built, verified,
    });
  }

  // Personal, per-call: extra checks on this learner's struggles (never cached).
  const struggles = profile.struggles.filter((x) => x.target === s.targetLang).map((x) => x.item);
  core = addStruggleChecks(core, struggles, idx);

  const intro = await introP;
  const titleOf = (id: string) => l10n(sc.stages.find((st) => st.id === id)?.title, s.uiLang);
  return json({
    layerCode: s.layerCode,
    title: l10n(sc.title, s.uiLang),
    immersion,
    intro,
    stages: core.stages.map((st) => {
      const p = publicStage(st);
      return { id: p.id, title: titleOf(p.id), teach: p.teach, checks: p.checks };
    }),
    recap: core.recap.map((r) => ({ target: r.target, base: r.base, cardId: r.cardId })),
    verified,
  });
}

// ---------- mode: lesson_reteach ----------

function originalAnswerCard(check: Record<string, unknown>, idx: PhraseIndex): string | null {
  if (check.kind === "produce" && Array.isArray(check.expected)) {
    for (const e of check.expected) {
      const a = idx.exact(str(e, 200)) ?? idx.fuzzy(str(e, 200));
      if (a) return a.cardId;
    }
  }
  if (check.kind === "choose" && Array.isArray(check.options)) {
    const i = Number(check.correctIndex);
    const opt = Number.isInteger(i) ? str(check.options[i], 200) : "";
    const a = opt ? idx.exact(opt) ?? idx.fuzzy(opt) : null;
    if (a) return a.cardId;
  }
  return null;
}

export async function handleLessonReteach(body: Record<string, unknown>, auth: Auth): Promise<Response> {
  const s = parseShared(body, { cardsRequired: true });
  const stageId = str(body.stageId, 60);
  if (!stageId) throw new HttpError(400, "stageId is required");
  if (!isObj(body.check)) throw new HttpError(400, "check is required");
  const learnerAnswer = str(body.learnerAnswer, 300);
  const origCheck = body.check;
  const origKind = origCheck.kind === "choose" ? "choose" : "produce";

  const sc = getScenario(s.layerCode) ?? fallbackScenario(s.layerCode);
  const stage: ScenarioStage | undefined = sc.stages.find((st) => st.id === stageId);
  if (!stage) throw new HttpError(400, "unknown stageId");
  const idx = new PhraseIndex(s.cards);
  const [profile, mem, hash] = await Promise.all([loadProfile(auth), loadTutorMemory(auth), cardsHash(s.cards)]);
  const anyPlan = await findAnyPlan(s.layerCode, s.baseLang, s.targetLang, hash).catch(() => null);
  const mapped = stageCardMap(anyPlan, idx).get(stageId);
  const stageCardIds = mapped?.length ? mapped : hintCards({ id: stage.id, phraseHints: stage.phraseHints ?? [] }, idx, new Set(), 4);
  const answerCard = originalAnswerCard(origCheck, idx);
  if (answerCard && !stageCardIds.includes(answerCard)) stageCardIds.unshift(answerCard);
  const originalText = isObj(anyPlan) && Array.isArray(anyPlan.stages)
    ? str((anyPlan.stages.find((x) => isObj(x) && x.id === stageId) as { teach?: { text?: unknown } } | undefined)?.teach?.text, 1200)
    : "";

  const st = profile.style;
  const angle = st.examples >= 0.6 && st.examples >= st.explanations
    ? "a concrete real-life example (a mini situation) that shows the phrase in use"
    : st.explanations >= 0.6
    ? "a clear, simple rule with one example"
    : "a friendly analogy or comparison with how the learner's own language works";
  const B = s.baseLanguageName, T = s.targetLanguageName;
  const stageCards = stageCardIds.map((id) => idx.card(id)).filter((c) => !!c).map((c) => JSON.stringify(c));
  const { bucket } = immersionFor(s.layerCode, profile.immersion_level);

  const system = `You are ${s.tutor.name}, a patient ${T} tutor. The learner (base language ${B}) just got a check wrong. Re-teach the same point from a DIFFERENT angle than the original explanation: use ${angle}. Keep it simpler and shorter (40–90 words). ${lessonImmersionRule(bucket, B, T)} If the learner has interests, tie the example to one of them when natural. Be kind; name the specific mistake briefly if the learner's answer shows one.
Stage goal: ${stage.goal}. Setting: ${sc.setting} in ${placeLine(s.region, s.targetLang)}.
Respond with JSON only:
{"text": string (in ${B}, ${T} phrases in **bold**), "example": {"cardId": string, "target": string, "base": string (in ${B})}, "check": ${origKind === "choose"
    ? `{"kind":"choose","cardId":string,"prompt":string (in ${B}),"options":[4 strings],"correctIndex":0-3,"explanation":string (in ${B})}`
    : `{"kind":"produce","cardId":string,"prompt":string (in ${B}),"expected":[string],"hint":string (in ${B})}`}}
GROUNDING: example.target, every option and every expected answer MUST be copied EXACTLY from a card back below (one alternate if it contains "/" or "|"); distractors are backs of OTHER cards. The new check tests the same skill as the failed one but must be different from it (new situation/prompt).`;
  const user = `CARDS FOR THIS STAGE (front = ${B}, back = ${T}):\n${stageCards.join("\n")}\n\nOTHER CARDS:\n${s.cards.filter((c) => !stageCardIds.includes(c.id)).slice(0, 20).map((c) => JSON.stringify(c)).join("\n")}
\nFAILED CHECK: ${JSON.stringify({ kind: origCheck.kind, prompt: str(origCheck.prompt, 300), options: origCheck.options, expected: origCheck.expected })}
LEARNER ANSWER: ${JSON.stringify(learnerAnswer)}
ORIGINAL EXPLANATION (do not repeat it): ${JSON.stringify(originalText.slice(0, 800))}
LEARNER:\n${learnerSummary(profile, mem, s.targetLang)}`;

  const out = await chatJSON(system, [{ role: "user", content: user }], { model: "gpt-4o-mini", temperature: 0.5, maxTokens: 900, tag: "reteach" });

  let text = str(out.text, 1500);
  const ex = isObj(out.example) ? out.example : {};
  const exAlt = idx.ground(str(ex.target, 200), { cardId: str(ex.cardId, 80) || undefined, base: str(ex.base, 200), allowMeaning: true })
    ?? idx.primary(answerCard ?? stageCardIds[0] ?? idx.cards[0].id);
  if (!exAlt) throw new HttpError(502, "AI returned an invalid reteach");
  const example = { target: exAlt.text, base: str(ex.base, 200) || exAlt.front, cardId: exAlt.cardId };

  let check: Check | null = groundCheck(out.check, idx, stageCardIds, `reteach${stageId}${learnerAnswer}`);
  if (check && check.kind !== origKind) check = null;
  if (!check) {
    const cid = answerCard ?? example.cardId;
    const a = idx.primary(cid)!;
    const p: Phrase = { target: a.text, base: a.front, cardId: cid, note: null, ask: str(origCheck.prompt, 300) || undefined };
    check = origKind === "choose" ? synthChoose(p, stageCardIds, idx, `reteach${learnerAnswer}`) : synthProduce(p, idx);
  }
  if (!check) throw new HttpError(502, "AI returned an invalid reteach");
  if (!text) text = `**${example.target}** — ${example.base}`;

  const refs: TextRef[] = [
    { get: () => text, set: (v) => { text = v; }, skip: bucket === 2 },
    { get: () => example.base, set: (v) => { example.base = v; } },
  ];
  const co = check as unknown as Record<string, unknown>;
  for (const k of ["prompt", "explanation", "hint"]) {
    if (typeof co[k] === "string" && co[k]) refs.push({ get: () => co[k] as string, set: (v) => { co[k] = v; } });
  }
  await repairBaseLanguage(refs, s);
  return json({ text, example, check });
}
