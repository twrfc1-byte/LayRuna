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
- Café completion = every scenario stage complete (`sceneOver`) **and** every key phrase said (Phase 1, spec #19). Other deck words used are a tracked bonus.

## Server implementation notes (details the contract left open)

- **Limits.** `cards` > 40 → `400 {"error":"cards: max 40"}`. Café `messages`: only the last 16 are used, each capped at 1000 chars (no error). JSON body ≤ 128 KB (`413`). v2 modes are limited to 60/min per user and instance; v1 modes to 30/min, counted separately (`429`). An OpenAI failure or 25 s timeout → `502`.
- **Errors.** `404` from `scenario` when the layer has no scenario. `lesson_plan`, `lesson_reteach` and `cafe_turn` fall back to one generic stage (`id: "core"`) for layers without a scenario.
- **`uiLang`.** `body.uiLang` if it is one of the 10 UI languages, else `baseLang` if it is one, else `en`. `baseLang` defaults to `en`. `region` defaults to `targetLang`. `baseLanguageName` and `targetLanguageName` are optional everywhere; they are derived from the codes when missing. A missing `tutor.name` defaults by id (Sofia, George, Kayla, Claudia, Fred).
- **`lesson_plan` extra fields.** `stages[].title` (uiLang), `recap[].cardId` and `verified` (boolean: the native-speaker review succeeded). `choose.options` has 2–4 items. There are fewer than 4 only when the layer has fewer than 4 distinct cards. `correctIndex` is shuffled by the server. `produce.expected` lists every alternate of the matching card(s) (up to 8). Stages may carry one extra `produce` check on the learner's past struggles. A check synthesized during repair may use a language-neutral prompt such as `“I'd like to book a table” → ?`.
- **`lesson_reteach`.** An unknown `stageId` → `400`. The new check has the same `kind` as the failed one. `example` also includes `cardId`.
- **`check_answer`.** An answer that matches an `expected` item after normalisation (case, accents, punctuation) always returns `correct: true, score: 1`.
- **`cafe_turn`.** A `stageIndex` outside 0..stages-1 → `400`. `stageComplete` is always false for the opening, and also false when the learner's last message is clearly written in the base-language script. When the **last** stage completes, the response is `stageComplete: true, sceneOver: true, nextStageIndex: stageIndex` (it is not +1), with `stageTitle` = the last stage's title. If the model gives fewer than 2 `suggestions`, they are filled from the stage's cards.
- **`profile_update`.** Returns the full profile. `stats` may also hold `checksTotal`, `firstTryTotal` and `secPerStage`. Insights have `lang = baseLang`. A regenerated insight with unchanged text keeps its id, and new ones get `k…` ids. Insights with `edited: true` are kept verbatim, so **clients should set `edited: true` when the user edits one**. Interests are only added from `learnerLines`, and only explicit ones.

## Phase 1 changes (end-game spec, Oct 2026)

- **Removed:** v1 mode `chat`. It accepted any system prompt, which made it an open GPT proxy.
- **Transcribe:** the client `prompt` is ignored, so expected answers no longer prime Whisper.
- **Guard** (`_shared/guard.ts`, shared by every function):
  - **Sign-in:** required.
  - **Effective tier:** max(`profiles.subscription_tier`, verified `profiles.store_tier`), each with its own expiry.
  - **Layer gating:** layer 2+ needs Pro for `lesson`, `lesson_plan`, `lesson_reteach` and `cafe_turn`. It only blocks when the secret `ENFORCE_TIERS=1`; until then it logs.
  - **Daily fair use** (`usage_daily` / `consume_quota`):

    | Kind | Free | Pro | Premium |
    |---|---|---|---|
    | brain | 150 | 800 | 1500 |
    | speech | 150 | 800 | 1500 |
    | tts_chars | 20k | 120k | 250k |
    | live_sessions | – | – | 12 |

  - **Errors:** `{error, code}` with status 401 `unauthenticated`, 403 `pro_required` / `premium_required`, or 429 `daily_limit`.
- **`cafe_turn`** takes an optional `keySaid: string[]`: the card ids already said this session.
  - The response adds `keyPhrases: [{cardId, target, base, said}]` (up to 3 per stage, max 15) and `keySaid: string[]` (cumulative).
  - **Café complete** = `sceneOver` (all stages done) **and** every key phrase said.
- **New function `verify-purchase`:**
  - Request `POST {transactions: string[]}`: StoreKit 2 JWS.
  - It verifies the Apple chain (pinned Root CA G3), the signature, the bundle id, the product, expiry and revocation, then writes `profiles.store_tier` / `store_expires_at`.
  - Response: `{tier, expiresAt, productId}`.
- **New function `speech-token`:** `POST {}` → `{token, region, expiresInSeconds: 600, pronunciation}`. It returns a short-lived Azure Speech token; `pronunciation` is true for Pro and Premium.
- **`elevenlabs-tts`:**
  - Takes `targetLocale`, which picks the tutor's native dialect voice (`DIALECT_VOICES` / secret `TUTOR_DIALECT_VOICES`).
  - `mode: "voices"` lists account voices, Voice Library search results and plan usage.
  - Charged against `tts_chars`.

## Phase 2: assist modes (end-game spec, Oct 2026)

These replace the iOS features that called `api.openai.com` directly with the embedded key. They live in `brain/assist.ts`, are v2 modes (60/min) and charge one `brain` call each. The prompts are ported from the iOS sources. Any OpenAI failure or an unusable model answer → `502`; clients keep their local fallbacks.

### `study_tips`
- **Request:** `{ mode, context: string (≤ 4000 chars; the learner profile lines the app builds), uiLang, languageName? }`
- **Response:** `{ tips: [{ title, content, action: string|null, icon: "SF Symbol name", color: "blue|green|orange|purple|red|yellow|pink" }] }`, 1–4 tips written in the UI language. Unknown colours become `yellow`, invalid icons `sparkles`.

### `weekly_report`
- **Request:** `{ mode, uiLang, stats: { wordsStudied, lessonsCompleted, gamesPlayed, cafeSessions, streakDays, fluencyScore, fluencyLevel: string } }`
- **Response:** `{ summary: string, highlights: [3 strings], focus: [3 strings] }`, in the UI language.

### `story`
- **Request:** `{ mode, category: "history"|"travel"|"dailyLife"|"fantasy"|"popCulture", targetLang, targetLanguageName?, baseLang?, baseLanguageName?, targetWords: [≤ 8 strings], characterName?, interests?: [≤ 3 strings] }`
- **Response:** `{ segments: [{ text: "(target lang)", imagePrompt: "(English) scene + vocabulary link" | null }] }`, 3–4 segments.

### `evaluate_speaking`
- **Request:** `{ mode, expectedPhrase, transcript, targetLang }`
- **Response:** `{ wordAccuracy: 0-1, pronunciationScore: 0-1, feedback: "one short sentence" }`. An empty `transcript` returns zeros without calling the model.

### `refine_placement`
- **Request:** `{ mode, currentLevel: "L1".."L5", results: { correct, total, easy?: {correct,total}, medium?: {correct,total}, hard?: {correct,total} } }`
- **Response:** `{ level: "L1".."L5", reason: "one sentence" }`. (The old iOS prompt mixed two level sets; the server only accepts and returns the app's L1–L5 codes.)

### `image` (Pro / Premium)
- **Request:** `{ mode, prompt: string (≤ 1000 chars) }`
- **Response:** `{ b64: "<base64 PNG>", mimeType: "image/png" }`. DALL·E 2, 256×256, same as the old client call.
- Gated with `requireTier(pro, "story images")` before the quota is charged (`403 pro_required` once `ENFORCE_TIERS=1`).

### `translate`: batch variant
The single-text shape above (`{ text, targetLang, … }` → `{ front, back, note }`) is unchanged. When the body has `texts`, it is a plain batch translation instead:
- **Request:** `{ mode: "translate", texts: [≤ 40 strings, each ≤ 500 chars], sourceLanguageName? | sourceLang?, targetLanguageName | targetLang, kind?: "deck_title" }`
- **Response:** `{ translations: [string] }`, same length and order as `texts`. Empty inputs come back empty; an empty model answer falls back to the input. A wrong count → `502`.
- Used by iOS card-prompt translation, deck-title translation and `LayRunaAIService.translate` (Café message translation).

## Phase 3: the conversation engine and the new screens (both clients)

Both apps implement the same client-side engine: `LayRuna/Core/ConversationEngine.swift` on iOS and `web/src/lib/conversation.ts` on web. Screens decide *what* is said; the engine decides *how*.

**States.** `idle`, `tutorSpeaking`, `listening` (mic open, waiting), `learnerSpeaking` (voice detected), `thinking` (recognising or waiting on the brain), `reconnecting(attempt)`.

**Turn-taking.**

| Setting | Value |
|---|---|
| Default mode | Hands-free: the mic opens when the tutor finishes speaking. |
| Speech starts after | 120 ms above the adaptive noise floor (3× the floor, minimum 0.012 RMS). |
| Turn ends after | 1.8 s of silence (2.2 s while less than 1.5 s has been said), so learners can pause to find a word. A turn is capped at 20 s. Tapping the mic ends it straight away. |
| Turns ignored | Shorter than 0.3 s. |
| Pre-roll kept | 300 ms of audio before speech starts, so first syllables aren't cut. |
| No speech within 10 s | The turn resolves as *silent*. The screen re-prompts kindly once, then waits for a tap. |
| Tap-to-talk | A per-learner setting, stored in `conversation.tapToTalk`. First tap opens the mic; second tap ends the turn. |
| Typing / tapping an option | Always available. It resolves the open turn immediately. |
| Barge-in | Only where the mic can't hear the tutor: headphones or Bluetooth, or her voice played by the app with echo cancellation. Never on the phone speaker while the live video tutor is talking. When the learner starts speaking over her, she stops and their words become the next turn. |

**Speech.**
- Azure, using a token from `speech-token`, locale = the target-language TTS code.
- What the learner said always comes from an *unbiased* recognition.
- When a phrase is being practised, a second, parallel request with `ReferenceText` scores pronunciation only (Pro and Premium).
- `text` (lexical) is used for matching and `display` for captions.

**Voice.** `elevenlabs-tts` with `targetLocale`, giving the tutor's native dialect voice. There is no browser or system TTS fallback.

**Honest pause and retry.**
- Any voice, speech or brain failure shows `voice.connection_lost` ("Connection lost — reconnecting…").
- It retries the *same* step with backoff (1, 2, 4, 8, 8… s) until it works or the screen closes.
- Not retried, and shown as-is: 401, 403 (`pro_required` / `premium_required`), 429 (`daily_limit`), 400, and microphone denied.
- There is never a fallback voice, a scripted reply or an older lesson.

**Classroom: call plus whiteboard.**
- Tutor presence on top: the portrait, or live video for Premium. Below it, the **whiteboard**.
- Flow per `lesson_plan`:
  1. `intro`.
  2. For each stage: `teach.text`, said phrase by phrase. Each phrase appears on the whiteboard as she says it, with the target in bold, its meaning and note, plus the `culture` card. Tapping a phrase replays it.
  3. Each check:
     - The prompt is spoken and shown.
     - `choose` shows tappable options. The learner can also say one of them.
     - `produce` opens the mic with `reference` = `expected[0]` for pronunciation.
- **Grading:**
  - Local match first. Only when that is inconclusive, call `check_answer`.
  - The verdict is never primed: the expected answer is not sent to recognition.
  - Pronunciation is shown per word. Words under 60 are highlighted, and she coaches the weakest one in one short sentence.
- **Miss:** `lesson_reteach`, at most twice per check, then she gives the answer and moves on.
- **Finish:** a recap of the phrases, with each one's best pronunciation score, and a CTA to "Practise the deck". Then `profile_update` (source `lesson`), and the lesson is saved as complete.

**Café: call plus live captions.**
- The tutor is large on screen. Captions show both sides; tapping a tutor caption shows its translation.
- A stage progress strip and key-phrase chips (said / not yet) sit above the captions.
- `cafe_turn` is sent with `keySaid`. Its cards (correction plus tip, `coachTip`, 2–3 `suggestions`) are small and dismissible, and tapping a suggestion says it as the learner's turn.
- The transcript is one tap away.
- **Complete:** `sceneOver` and every key phrase said.
- **Recap:** time, stages, key phrases (said vs missed), bonus words, corrections and pronunciation highlights. Then `profile_update` (source `cafe`) and the completion is saved.
- **Silence:** a silent turn after the tutor's question shows the suggestions. It never auto-sends.

**Brain fix (Phase 3).** `cafe_turn` no longer echoes the learner's line back. The prompt forbids it, and a reply whose first sentence repeats at least 75% of a learner line of 4+ words is regenerated once.

**Native, not textbook (Phase 3).**
- **`check_answer`** takes an optional `region` (the dialect, e.g. `es-ES`). It grades as a native speaker from that place would: colloquial, regional and everyday-slang answers that natives really use are correct. Examples: "¿me pones una caña?" for "a beer, please" in Spain. These are marked wrong only when the register is wrong for the situation. A correct but stiff answer gets one sentence of `feedback` on how locals would usually say it.
- **Clients never mark an answer wrong locally.** A local match may only say *correct*. Anything else, apart from an empty answer, goes to `check_answer`. A native alternative can share no words with the deck's answer.
- **`lesson_plan`** (cache version `v2.3`):
  - A phrase's `note` may say how locals in the region really say it (a colloquial form, a regional word, or common slang), with register advice. At most one such note per stage.
  - One `extras` item may be the casual local way to say something, with "(informal)" at the end of `base`.
  - The native-speaker reviewer removes anything dated, from another region, vulgar or doubtful.
- **`cafe_turn`:**
  - The tutor speaks like a real local in the role: casual roles sound casual, polite roles polite. It is kept clear at low immersion.
  - Corrections never "fix" valid colloquial, regional or slang usage.
  - One suggestion may be the local casual way.
  - New field **`localTip`**: null, or one sentence in the base language on how locals would naturally say it (not a correction). Clients show it in the tip card when `coachTip` is null.

## Resume where you left off (both clients)

The table `public.learning_sessions` holds one row per learner × `kind` (`lesson` | `cafe` | `deck`) × `layer_code` × `target_lang` (the TTS code, e.g. `es-ES`).
- **Access:** RLS lets only the owner read or write their rows. Clients upsert directly on (user_id, kind, layer_code, target_lang).
- **Contents:** `state` is JSON of at most 64 KB, plus `updated_at`.
- **When it's written:**
  - after each meaningful step: a completed stage, an answered check, a café turn, a reviewed card;
  - always also when the screen closes.

  Writes are debounced to one every 2 s at most, plus a final write on close. A local copy is written too, so offline closes are not lost and sync on the next open.
- **On open:** if a row exists, is not complete, and is less than 30 days old, resume it. Otherwise start fresh.
- **On completion:** delete the row (or set `state.complete = true`).
- **Conflicts:** the newest `updated_at` wins.

**`lesson` state** (`v: 1`)
```jsonc
{ "v": 1, "planStageIds": ["call","order","pay"], "stageIndex": 2,          // next stage to run
  "completedStageIds": ["call","order"], "checkIndex": 0,                    // within stageIndex
  "counts": { "firstTry": 3, "afterReteach": 1, "failed": 0 }, "mistakes": [...], "retaughtStages": [...],
  "bestScores": { "<normalised phrase>": 86 }, "learnerLines": ["…"], "elapsedSec": 410 }
```
- **Resume:** load `lesson_plan` as usual (it is cached server-side, so it's the same plan). If `planStageIds` still match, skip the intro and say a short welcome-back line in the base language, e.g. "Welcome back! We'd done X and Y. Let's carry on with Z." The whiteboard shows the completed stages' phrases. Then continue at `stageIndex` / `checkIndex`.
- **Plan changed** (the ids differ): keep the counts, then start at the first stage whose id is not in `completedStageIds`.

**`cafe` state** (`v: 1`)
```jsonc
{ "v": 1, "stageIndex": 1, "keySaid": ["cardId", "…"], "usedWords": ["…"],
  "messages": [{ "role": "assistant"|"user", "content": "…", "translation": "…" }],   // last 16
  "corrections": [...], "pronunciation": {...}, "elapsedSec": 300, "learnerTurns": 5 }
```
- **Resume:** show the messages as captions, along with the stage strip and key-phrase chips.
- **Next step depends on the last message:**
  - **The tutor's:** she says it again, prefixed by a short in-character "so, where were we…" if the gap is over 10 minutes. Then the learner's turn.
  - **The learner's:** call `cafe_turn` as normal.

**`deck` state.** The deck already persists in `layer_progress` (`progress`, `card_index`) and `card_memory`. Clients must:
- resume at `card_index`;
- never restart a part-done deck at card 1;
- use `learning_sessions` only for in-session extras that `layer_progress` lacks (e.g. the current review queue order).

**Screens that list layers** (Home, Classroom, Decks) show a "Continue" state for any layer with an open `lesson` or `cafe` session, with stage progress such as "Scene 2 of 3".
