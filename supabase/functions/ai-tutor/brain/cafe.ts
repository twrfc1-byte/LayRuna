// v2 mode: cafe_turn — in-character role-play through the layer's scenario stages.
import {
  type Auth, cardsHash, fallbackScenario, findAnyPlan, getScenario, l10n, learnerSummary, loadProfile,
  loadTutorMemory, MAX_MESSAGE_CHARS, MAX_MESSAGES_V2, parseShared, placeLine, repairBaseLanguage, stageCardMap,
  type TextRef, type TutorId,
} from "./context.ts";
import { hintCards, PhraseIndex } from "./grounding.ts";
import { HttpError, isObj, json, str, strArray } from "./http.ts";
import { cafeImmersionRule, immersionFor } from "./immersion.ts";
import { type ChatMsg, chatJSON } from "./openai.ts";
import { groundKey, wrongScript } from "./text.ts";

const PERSONAS: Record<TutorId, string> = {
  friendly: "a warm, encouraging tutor who celebrates every small win",
  direct: "a clear, no-nonsense tutor who corrects precisely and briefly",
  playful: "a fun, lively tutor who keeps the scene immersive and playful",
  calm: "a very patient, gentle tutor who never rushes the learner",
  business: "a polished, professional tutor with a courteous tone",
};

const NO_SPACE = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}\p{Script=Thai}]/u;

/** True when `reply` repeats most of the learner's line (4+ words, ≥ 75% of them in order-free overlap
 *  and the reply's first sentence being mostly their words). */
function echoes(reply: string, learner: string): boolean {
  const lk = groundKey(learner), rk = groundKey(reply.split(/[.!?¿¡。！？]/).find((x) => x.trim()) ?? reply);
  if (!lk || !rk) return false;
  if (NO_SPACE.test(lk)) return lk.length >= 6 && rk.includes(lk);
  const lw = lk.split(" ").filter(Boolean), rw = new Set(rk.split(" ").filter(Boolean));
  if (lw.length < 4) return false;
  const overlap = lw.filter((w) => rw.has(w)).length / lw.length;
  return overlap >= 0.75 && rw.size <= lw.length + 4;
}

export async function handleCafeTurn(body: Record<string, unknown>, auth: Auth): Promise<Response> {
  const s = parseShared(body, { cardsRequired: true });
  const sc = getScenario(s.layerCode) ?? fallbackScenario(s.layerCode);
  const n = sc.stages.length;
  const rawIdx = Number(body.stageIndex ?? 0);
  if (!Number.isInteger(rawIdx) || rawIdx < 0 || rawIdx >= n) throw new HttpError(400, `stageIndex must be 0..${n - 1}`);
  const stageIndex = rawIdx;
  const stage = sc.stages[stageIndex];
  const next = sc.stages[stageIndex + 1];

  if (body.messages !== undefined && !Array.isArray(body.messages)) throw new HttpError(400, "messages must be an array");
  const messages: ChatMsg[] = (Array.isArray(body.messages) ? body.messages : [])
    .filter((m): m is Record<string, unknown> => isObj(m) && (m.role === "user" || m.role === "assistant") && typeof m.content === "string")
    .map((m) => ({ role: m.role as "user" | "assistant", content: str(m.content, MAX_MESSAGE_CHARS) }))
    .filter((m) => m.content.length > 0)
    .slice(-MAX_MESSAGES_V2);
  const usedWords = strArray(body.usedWords, 200, 60);
  const opening = messages.length === 0;
  const lastUser = [...messages].reverse().find((m) => m.role === "user")?.content ?? "";

  const idx = new PhraseIndex(s.cards);
  const [profile, mem, hash] = await Promise.all([loadProfile(auth), loadTutorMemory(auth), cardsHash(s.cards)]);
  const { immersion, bucket } = immersionFor(s.layerCode, profile.immersion_level);
  const anyPlan = await findAnyPlan(s.layerCode, s.baseLang, s.targetLang, hash).catch(() => null);
  const mapping = stageCardMap(anyPlan, idx);
  const cardsFor = (id: string, hints: string[]) => {
    const m = mapping.get(id);
    return m?.length ? m : hintCards({ id, phraseHints: hints }, idx, new Set(), 5);
  };
  const stageCardIds = cardsFor(stage.id, stage.phraseHints ?? []);
  const nextCardIds = next ? cardsFor(next.id, next.phraseHints ?? []) : [];
  const line = (id: string) => {
    const c = idx.card(id);
    return c ? `- ${c.back}  (= ${c.front})` : "";
  };
  const otherIds = s.cards.map((c) => c.id).filter((id) => !stageCardIds.includes(id) && !nextCardIds.includes(id));

  // Key phrases (Café completion, end-game spec #19): the phrases each stage of the scene needs —
  // up to 3 per stage, max 15 — and which ones the learner has said so far. Clients send back the
  // ids already said (`keySaid`) because only the last messages are sent each turn.
  const keyIds: string[] = [];
  for (const st of sc.stages) {
    for (const id of cardsFor(st.id, st.phraseHints ?? []).slice(0, 3)) if (!keyIds.includes(id) && keyIds.length < 15) keyIds.push(id);
  }
  const said = new Set(strArray(body.keySaid, 40, 80).filter((id) => keyIds.includes(id)));
  const learnerKeys = messages.filter((m) => m.role === "user").map((m) => groundKey(m.content)).filter(Boolean);
  const words = (k: string) => (NO_SPACE.test(k) ? Array.from(k) : k.split(" ")).filter(Boolean);
  for (const id of keyIds) {
    if (said.has(id)) continue;
    const hit = idx.altsOf(id).some((a) => learnerKeys.some((lk) => {
      if (!a.key) return false;
      if (NO_SPACE.test(lk) ? lk.includes(a.key) : ` ${lk} `.includes(` ${a.key} `)) return true;
      // Longer phrases: most of the phrase's words, in any order (small slips allowed).
      const aw = words(a.key);
      if (aw.length < 3) return false;
      const lw = new Set(words(lk));
      return aw.filter((w) => lw.has(w)).length / aw.length >= 0.8;
    }));
    if (hit) said.add(id);
  }
  const keyPhrases = keyIds.map((id) => {
    const c = idx.card(id)!;
    return { cardId: id, target: idx.primary(id)?.text ?? c.back, base: c.front, said: said.has(id) };
  });

  const B = s.baseLanguageName, T = s.targetLanguageName, place = placeLine(s.region, s.targetLang);
  const wroteBase = !opening && !!lastUser && wrongScript(lastUser, s.targetLang, s.baseLang);
  const system = `You are ${s.tutor.name}, ${PERSONAS[s.tutor.id]}. You run an immersive role-play in ${T} (${s.region} variety) for a learner whose base language is ${B}.
SCENE: ${sc.setting} It takes place in ${place}; use local names, places, prices and customs that fit ${place}.
CURRENT STAGE ${stageIndex + 1} of ${n}. Learner's goal: ${stage.goal}. You play: ${stage.roles.tutor}. The learner plays: ${stage.roles.learner}.
${next ? `NEXT STAGE (only once the current goal is done): goal: ${next.goal}. You play: ${next.roles.tutor}. The learner plays: ${next.roles.learner}.` : "This is the LAST stage."}
PHRASES FOR THIS STAGE (${T} = ${B}):
${stageCardIds.map(line).filter(Boolean).join("\n")}
${next ? `PHRASES FOR THE NEXT STAGE:\n${nextCardIds.map(line).filter(Boolean).join("\n")}\n` : ""}OTHER PHRASES FROM THIS LAYER:
${otherIds.slice(0, 20).map(line).filter(Boolean).join("\n")}
WORDS THE LEARNER HAS ALREADY USED: ${usedWords.slice(0, 80).join(", ") || "(none yet)"}
LEVEL: immersion ${immersion}. ${cafeImmersionRule(bucket, T)}
LEARNER PROFILE:
${learnerSummary(profile, mem, s.targetLang)}
${wroteBase ? `NOTE: the learner's last message is in ${B}, not ${T} — they may be stuck.\n` : ""}
RULES:
- "reply": ONLY ${T}, in character, sounding like a real person from ${place} in this role: natural everyday speech with the local words and expressions people there actually use (colloquial where the role is casual, e.g. a bartender or a friend; polite where it is formal). Keep it understandable for the learner's level — at low immersion prefer clear standard forms with at most one local expression. Keep the scene moving towards the stage goal; ask one thing at a time so the learner has something to answer. Encourage the learner to use the phrases above (and ones they haven't used yet).
- Never repeat, quote or paraphrase the learner's line back to them — answer it the way the character really would (react, then move the scene on). The only exception: if they made a mistake, weave the corrected fragment (a few words, not their whole line) naturally into your reply (no lecturing in character).
- "translation": the reply in ${B}.
- "corrections": 0–2 REAL mistakes from the learner's LAST message only: {"wrong","right","tip"} with "tip" in ${B}. "wrong" MUST be copied exactly from the learner's message (the words that are wrong); never flag words the learner used correctly. Ignore missing accents, punctuation and capitalisation. Colloquial, regional or slang forms that natives in ${place} really use are CORRECT — never "correct" them into textbook ${T}; only flag them if they are wrong for the situation (e.g. far too familiar with a stranger), and then say why in the tip. Empty array if none.
- "coachTip": in ${B}, out of character, ONLY when the learner seems stuck (about two turns without progress, says they don't understand, or writes in ${B}) or repeats the same mistake. Give a concrete hint (which phrase to use). Otherwise null.
- "stageComplete": true when the learner has accomplished the current stage goal in ${T} (be fair to beginners: short or imperfect but understandable ${T} counts). Never true for an opening line.
- When stageComplete is true${next ? ", your reply briefly closes this moment and opens the NEXT stage's scene in the next role (switch character if needed)" : ", your reply is a warm in-character wrap-up that ends the scene"}.
- "suggestions": 2–3 short ${T} lines the learner could say next, preferring the listed phrases; one may be the casual way a local would say it, if it fits the scene.
- "localTip": null, or (at most every few turns, when it really helps) ONE short ${B} sentence teaching how people in ${place} would naturally say what the learner just said or is trying to say — e.g. a common local expression or everyday slang, with when it's OK to use it. Only widely used, current, non-vulgar expressions; never invent. Not a correction: the learner wasn't wrong. The learner's gender is unknown: in reply and suggestions avoid forms that mark the learner's gender (e.g. prefer "Mucho gusto" over "Encantado/Encantada").
${opening ? `- OPENING: there are no messages yet. Speak first: set the scene in role for the current stage (e.g. answer the phone, greet the customer) and invite the learner to act.\n` : ""}Respond with JSON only: {"reply":string,"translation":string,"corrections":[{"wrong":string,"right":string,"tip":string}],"coachTip":string|null,"suggestions":[string],"localTip":string|null,"stageComplete":boolean}`;

  const convo: ChatMsg[] = opening ? [{ role: "user", content: "(Start the scene now.)" }] : messages;
  let out = await chatJSON(system, convo, { model: "gpt-4o-mini", temperature: 0.7, maxTokens: 500, tag: "cafe" });
  let reply = str(out.reply, 800);
  if (!reply || wrongScript(reply, s.targetLang, s.baseLang)) {
    out = await chatJSON(system + `\nIMPORTANT: "reply" MUST be written in ${T}.`, convo, { model: "gpt-4o-mini", temperature: 0.5, maxTokens: 500, tag: "cafe-retry" });
    reply = str(out.reply, 800);
  }
  if (!reply) throw new HttpError(502, "AI reply missing");
  // The tutor must answer the learner, not parrot them (tested: "Quiero una mesa para dos" →
  // "¿Quieres una mesa para dos? …"). One retry when the reply echoes most of their line.
  if (!opening && echoes(reply, lastUser)) {
    const again = await chatJSON(system + `\nIMPORTANT: your last draft repeated the learner's words. Do NOT repeat them; reply to what they said and move the scene on.`, convo, { model: "gpt-4o-mini", temperature: 0.8, maxTokens: 500, tag: "cafe-echo" }).catch(() => null);
    const r2 = again ? str(again.reply, 800) : "";
    if (r2 && !wrongScript(r2, s.targetLang, s.baseLang) && !echoes(r2, lastUser)) { out = again!; reply = r2; }
  }

  let translation = str(out.translation, 800);
  const corrections = (Array.isArray(out.corrections) ? out.corrections : []).filter(isObj)
    .map((c) => ({ wrong: str(c.wrong, 200), right: str(c.right, 200), tip: str(c.tip, 300) }))
    .filter((c) => c.wrong && c.right && groundKey(c.wrong) !== groundKey(c.right))
    // Only keep corrections of words the learner actually wrote (drops false "tu → tuyo" when they wrote "tuyo").
    .filter((c) => {
      const said = groundKey(lastUser), w = groundKey(c.wrong);
      if (!w || !said) return false;
      return NO_SPACE.test(said) ? said.includes(w) : ` ${said} `.includes(` ${w} `);
    })
    .slice(0, 2);
  let coachTip: string | null = str(out.coachTip, 400) || null;
  let localTip: string | null = opening ? null : (str(out.localTip, 300) || null);

  const suggestions: string[] = [];
  for (const x of Array.isArray(out.suggestions) ? out.suggestions : []) {
    const t = str(x, 120);
    if (t && !suggestions.some((y) => groundKey(y) === groundKey(t))) suggestions.push(t);
    if (suggestions.length >= 3) break;
  }
  if (suggestions.length < 2) {
    const used = usedWords.map(groundKey);
    const pool = [...stageCardIds, ...nextCardIds].map((id) => idx.primary(id)).filter((a) => !!a);
    const fresh = pool.filter((a) => !used.some((u) => u && a!.key.includes(u)));
    for (const a of [...fresh, ...pool]) {
      if (suggestions.length >= 3) break;
      if (!suggestions.some((y) => groundKey(y) === a!.key)) suggestions.push(a!.text);
    }
  }

  const stageComplete = out.stageComplete === true && !opening && !!lastUser && !wroteBase;
  const sceneOver = stageComplete && !next;
  const nextStageIndex = stageComplete && next ? stageIndex + 1 : stageIndex;

  const refs: TextRef[] = [
    { get: () => translation, set: (v) => { translation = v; } },
    { get: () => coachTip ?? "", set: (v) => { coachTip = v; } },
    { get: () => localTip ?? "", set: (v) => { localTip = v; } },
    ...corrections.map((c) => ({ get: () => c.tip, set: (v: string) => { c.tip = v; } })),
  ];
  await repairBaseLanguage(refs, s);

  return json({
    reply,
    translation,
    corrections,
    coachTip,
    localTip,
    suggestions,
    stageComplete,
    nextStageIndex,
    sceneOver,
    stageTitle: l10n(sc.stages[nextStageIndex].title, s.uiLang),
    keyPhrases,
    keySaid: [...said],
  });
}
