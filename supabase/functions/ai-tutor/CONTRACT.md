# LayRuna tutor brain: `ai-tutor` contract (v2)

This is the single source of tutor behaviour for **web and iOS**. Both clients call:

`POST {SUPABASE_URL}/functions/v1/ai-tutor`

with the signed-in user's JWT (`Authorization: Bearer <access_token>`, `apikey: <anon>`). JSON bodies unless noted. Anonymous callers get 401.

The v1 modes `chat`, `lesson` and `transcribe` stay for backward compatibility.

## Principles (enforced server-side)

1. **Grounded content.**
   - Every target-language phrase the tutor *teaches or checks* must come from the layer's deck `cards` sent by the client (`back`, with alternates split on `/` and `|`).
   - The server validates this and repairs or drops anything ungrounded.
   - Connective words inside tutor replies are fine.
2. **Verified accuracy.** Lesson plans go through a second "native-speaker reviewer" pass for the *target* language (grammar, spelling, register, culture notes) before being returned or cached. Low temperature is used for lessons.
3. **Localized.**
   - Explanations, hints, feedback, tips and profile insights are written in the learner's **base** language (`baseLang`).
   - Scenario/stage titles come from `_shared/scenarios.ts` in the **UI** language (`uiLang`, one of en es ca fr de it pt ja ko zh; this equals the base language when supported, else `en`).
   - Role-play lines are in the **target** language.
4. **Immersion.** `immersion` (0–1) = f(layer group index, `learner_profiles.profile.immersion_level`).
   - Lessons use more target language as it rises.
   - The Café is always in the target language, with more support (short sentences, slower, translations) when it is low.
5. **Culture.** Scenarios are set in the learner's region (`region` = TTS locale, e.g. `es-MX` → Mexico City). Short culture notes are added only when they are well-established facts; the reviewer pass checks them.
6. **The learner profile adapts everything.** The server loads `learner_profiles` for the caller on every request (interests for examples, style for explanation type, struggles for extra checks, pace).

## Shared request fields

```jsonc
{
  "layerCode": "3f",
  "baseLang": "en",  "baseLanguageName": "English",
  "targetLang": "es", "targetLanguageName": "Spanish",
  "region": "es-ES",            // TTS locale of the target variety
  "uiLang": "en",
  "tutor": { "id": "friendly", "name": "Sofia" },   // friendly|direct|playful|calm|business
  "cards": [{ "id": "uuid", "front": "base text", "back": "target text" }]   // the layer's deck, ≤ 40
}
```

## Modes

### `scenario`
- **Request:** `{ mode, layerCode, uiLang }`
- **Response:** `{ layerCode, kind, title, summary, stages: [{ id, title }] }`, localized to `uiLang`.

### `lesson_plan`
- **Request:** shared fields + `mode`.
- **Response:**
```jsonc
{
  "layerCode": "3f", "title": "…(uiLang)…", "immersion": 0.25,
  "intro": "Tutor's opening line (base lang, personalised to the learner)",
  "stages": [{
    "id": "call", "title": "Book a table by phone",
    "teach": {
      "text": "Explanation (base lang, with **target phrases** in bold; more target language when immersion is high)",
      "phrases": [{ "target": "Quisiera reservar una mesa", "base": "I'd like to book a table", "cardId": "uuid", "note": "optional usage note (base lang)" }],
      "culture": "optional short culture note (base lang) or null"
    },
    "checks": [
      { "kind": "choose",  "prompt": "(base lang) What do you say when…", "options": ["4 target strings"], "correctIndex": 0, "explanation": "(base lang)" },
      { "kind": "produce", "prompt": "(base lang) The restaurant answers the phone. Ask to book a table for two.", "expected": ["acceptable target answers, from cards"], "hint": "(base lang)" }
    ]
  }],
  "recap": [{ "target": "…", "base": "…" }]
}
```
- **Caching:** plans are cached in `lesson_plans_cache` keyed by (layer, base, target, region, immersion bucket 0/1/2, cards hash). The personal `intro` is generated per call.

### `lesson_reteach`
- **Request:** shared fields + `{ mode, stageId, check: <the check object>, learnerAnswer: "…" }`
- **Response:** `{ text: "a DIFFERENT explanation (base lang, simpler, new example tied to the learner's interests)", example: { "target": "…", "base": "…" }, check: <one new check object for the same skill> }`

### `check_answer`
Clients call this only when local word-match is inconclusive.
- **Request:** `{ mode, targetLang, baseLang, prompt, expected: [..], learnerAnswer }`
- **Response:** `{ correct: boolean, score: 0-1, feedback: "(base lang, 1 sentence)", corrected: "best target answer" }`
- **Grading:** meaning and grammar are what count. Minor accents and punctuation are ignored. For CJK, script variants are accepted.

### `cafe_turn`
- **Request:** shared fields + `{ mode, stageIndex: 0, messages: [{ role: "user"|"assistant", content }], usedWords: ["target words already used"] }`
- Empty `messages` = the opening line of `stages[stageIndex]` (the tutor sets the scene in role).
- **Response:**
```jsonc
{
  "reply": "(target) in-character line; recasts the learner's error naturally",
  "translation": "(base lang)",
  "corrections": [{ "wrong": "…", "right": "…", "tip": "(base lang)" }],   // 0–2, real mistakes only
  "coachTip": "(base lang) out-of-character tip when stuck or the same mistake repeats, else null",
  "suggestions": ["2–3 short target things they could say next, from cards where possible"],
  "stageComplete": false,              // learner handled this stage's goal successfully
  "nextStageIndex": 0,                 // = stageIndex, or +1 when stageComplete (scene moves on)
  "sceneOver": false,                  // true after the last stage completes
  "stageTitle": "(uiLang) title of nextStageIndex"
}
```

### `profile_update`
Called at the end of every lesson and Café session.
- **Request:**
```jsonc
{ "mode": "profile_update", "source": "lesson"|"cafe", "layerCode": "3f", "baseLang": "en", "targetLang": "es",
  "events": {
    "durationSec": 420, "stagesCompleted": 3, "stagesTotal": 4,
    "checks": { "firstTry": 5, "afterReteach": 2, "failed": 1 },
    "retaughtStages": ["order"],
    "mistakes": [{ "expected": "…", "said": "…" }],          // ≤ 20
    "inputs": { "spoken": 6, "typed": 4 },
    "learnerLines": ["up to 12 recent learner messages (target lang)"],
    "reteachHelped": true
  } }
```
- **Response:** `{ profile: <LearnerProfile> }`. The server merges the events and uses gpt-4o-mini to refresh the human-readable `insights`, then upserts `learner_profiles`.

## `learner_profiles` table

`user_id` uuid primary key, `profile` jsonb, `updated_at`. RLS: the owner can select, insert, update and delete. Clients read it directly for the "What Sofia knows about me" page and may edit or delete `insights` and `interests`.

```jsonc
// LearnerProfile
{
  "insights": [{ "id": "k1", "text": "Learns best from real-life examples", "lang": "en", "kind": "style|struggle|strength|interest|pace" }],
  "style": { "examples": 0.7, "explanations": 0.4, "repetition": 0.5 },
  "immersion_level": 0.3,           // grows with first-try success, shrinks with reteaches
  "pace": "steady",                 // slow|steady|fast
  "speaking_confidence": 0.4,       // share of spoken vs typed answers + success
  "struggles": [{ "item": "ser vs estar", "target": "es", "count": 3, "last": "2026-09-29" }],
  "strengths": [{ "item": "greetings", "target": "es" }],
  "interests": ["cooking", "football"],
  "stats": { "lessons": 4, "cafe": 2, "firstTryRate": 0.72 }
}
```

## Lock order (both clients)

Within a layer the order is **Lesson → Deck → Café**:
- The deck is available once the lesson is complete. A deck that is already started (progress > 0) is grandfathered.
- The Café is available once the deck reaches ≥ 90%.
- The next layer needs all three, unless placement unlocks it.
- Café completion = every scenario stage complete **and** ≥ 90% of the layer's words used (across the session).

## Server implementation notes (details the contract left open)

- **Limits.** `cards` > 40 → `400 {"error":"cards: max 40"}`. Café `messages`: only the last 16 are used, each capped at 1000 chars (no error). JSON body ≤ 128 KB (`413`). v2 modes are limited to 60/min per user and instance; v1 modes to 30/min, counted separately (`429`). An OpenAI failure or 25 s timeout → `502`.
- **Errors.** `404` from `scenario` when the layer has no scenario. `lesson_plan`, `lesson_reteach` and `cafe_turn` fall back to one generic stage (`id: "core"`) for layers without a scenario.
- **`uiLang`.** `body.uiLang` if it is one of the 10 UI languages, else `baseLang` if it is one, else `en`. `baseLang` defaults to `en`. `region` defaults to `targetLang`. `baseLanguageName` and `targetLanguageName` are optional everywhere; they are derived from the codes when missing. A missing `tutor.name` defaults by id (Sofia, George, Kayla, Claudia, Fred).
- **`lesson_plan` extra fields.** `stages[].title` (uiLang), `recap[].cardId` and `verified` (boolean: the native-speaker review succeeded). `choose.options` has 2–4 items. There are fewer than 4 only when the layer has fewer than 4 distinct cards. `correctIndex` is shuffled by the server. `produce.expected` lists every alternate of the matching card(s) (up to 8). Stages may carry one extra `produce` check on the learner's past struggles. A check synthesized during repair may use a language-neutral prompt such as `“I'd like to book a table” → ?`.
- **`lesson_reteach`.** An unknown `stageId` → `400`. The new check has the same `kind` as the failed one. `example` also includes `cardId`.
- **`check_answer`.** An answer that matches an `expected` item after normalisation (case, accents, punctuation) always returns `correct: true, score: 1`.
- **`cafe_turn`.** A `stageIndex` outside 0..stages-1 → `400`. `stageComplete` is always false for the opening, and also false when the learner's last message is clearly written in the base-language script. When the **last** stage completes, the response is `stageComplete: true, sceneOver: true, nextStageIndex: stageIndex` (it is not +1), with `stageTitle` = the last stage's title. If the model gives fewer than 2 `suggestions`, they are filled from the stage's cards.
- **`profile_update`.** Returns the full profile. `stats` may also hold `checksTotal`, `firstTryTotal` and `secPerStage`. Insights have `lang = baseLang`. A regenerated insight with unchanged text keeps its id, and new ones get `k…` ids. Insights with `edited: true` are kept verbatim, so **clients should set `edited: true` when the user edits one**. Interests are only added from `learnerLines`, and only explicit ones.
