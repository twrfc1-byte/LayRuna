# LayRuna Supabase Edge Functions

| Function | Purpose | Secret(s) |
|---|---|---|
| `delete-user` | Deletes the caller's auth user | `SUPABASE_SERVICE_ROLE_KEY` (built in) |
| `elevenlabs-tts` | Text-to-speech proxy (ElevenLabs) | `ELEVENLABS_API_KEY` |
| `ai-tutor` | Tutor brain: v1 chat/lesson/transcribe + v2 scenario, lesson_plan, lesson_reteach, check_answer, cafe_turn, profile_update (see `ai-tutor/CONTRACT.md`) | `OPENAI_API_KEY` (+ built-in `SUPABASE_SERVICE_ROLE_KEY`) |

(`openai-proxy`, `anam-session-token`, `delete-auth-user` are empty placeholder folders.)

All functions require a **signed-in user**. They verify the caller's JWT with
`supabase.auth.getUser()` and return `401 {"error": ...}` for missing/invalid tokens
or anonymous users. CORS is open (`*`) for `POST, OPTIONS`.

Errors are always JSON: `{"error": "message"}`.

---

## `elevenlabs-tts`

`POST /functions/v1/elevenlabs-tts` — `Content-Type: application/json`

```json
{
  "text": "Hola, ¿qué tal?",
  "personalityId": "friendly",
  "voiceId": "EXAVITQu4vr4xnSDxMaL",
  "speed": 1.0,
  "model": "quality"
}
```

- `text` (required) — max 1000 characters, else `400`.
- `personalityId` — `friendly | direct | playful | calm | business` (optional).
- `voiceId` — optional; only ids from the map below are accepted (others are ignored).
  Resolution order: valid `voiceId` → `personalityId` → fallback `EXAVITQu4vr4xnSDxMaL`.
- `speed` — clamped to 0.8–1.1 (default 1.0).
- `model` — `quality` (default, `eleven_multilingual_v2`) or `fast`
  (`eleven_turbo_v2_5`, automatically retried on `eleven_multilingual_v2` if it fails).

| personalityId | voiceId | Voice |
|---|---|---|
| friendly | `EXAVITQu4vr4xnSDxMaL` | Bella / Sofia |
| direct | `onwK4e9ZLuTAKqWW03F9` | Daniel / George |
| playful | `jBpfuIE2acCO8z3wKNLl` | Gigi / Kayla |
| calm | `pFZP5JQG7iQjIQuC4Bku` | Lily / Claudia |
| business | `nPczCjzI2devNBz1zQrb` | Brian / Fred |

**Response:** `200`, `Content-Type: audio/mpeg` (mp3 44.1kHz 128kbps), raw bytes,
`Cache-Control: private, max-age=86400`. Upstream failure → `502 {"error"}`.

---

## `ai-tutor`

`POST /functions/v1/ai-tutor`. Mode is chosen by the body. Per-user soft limits per function
instance (`429`): 30/min for v1 modes (chat, lesson, transcribe), 60/min for v2 modes (counted
separately). JSON body max 128 KB. All OpenAI calls abort after 25 s (`502`).

The **v2 tutor brain** API (used by web and iOS) is specified in
[`ai-tutor/CONTRACT.md`](ai-tutor/CONTRACT.md); implementation notes are in the
"ai-tutor v2" section below. The v1 modes are unchanged:

### mode `chat` (JSON)

```json
{
  "mode": "chat",
  "system": "You are Sofia, a friendly Spanish tutor...",
  "messages": [
    { "role": "assistant", "content": "¡Hola! ¿Cómo estás?" },
    { "role": "user", "content": "Yo es bien" }
  ],
  "baseLanguageName": "English",
  "targetLanguageName": "Spanish"
}
```

Only the last 12 `user`/`assistant` messages are used (each truncated to 2000 chars).
Model `gpt-4o-mini`, temperature 0.8, max_tokens 220, JSON mode.

**Response `200`:**

```json
{
  "reply": "¡Muy bien! ¿Qué hiciste hoy?",
  "translation": "Very good! What did you do today?",
  "corrections": [
    { "wrong": "Yo es bien", "right": "Estoy bien", "tip": "Use 'estar' for how you feel." }
  ],
  "suggestions": ["Fui al trabajo.", "Estudié español.", "Nada especial."]
}
```

`corrections` has 0–2 items, `suggestions` 0–3 items (always arrays).

### mode `lesson` (JSON)

```json
{
  "mode": "lesson",
  "layerCode": "A1-3",
  "layerName": "At the café",
  "baseLanguageName": "English",
  "targetLanguageName": "Spanish",
  "tutorName": "Sofia",
  "cards": [ { "front": "un café", "back": "a coffee" } ]
}
```

Up to 30 cards are used (each side truncated to 200 chars).

**Response `200`:**

```json
{
  "title": "Ordering at the café",
  "segments": [
    { "kind": "instruction", "text": "... **un café, por favor** ..." },
    { "kind": "instruction", "text": "..." },
    { "kind": "instruction", "text": "..." },
    { "kind": "mcq", "prompt": "How do you ask for the bill?", "options": ["La cuenta, por favor", "...", "...", "..."], "correctIndex": 0, "explanation": "..." }
  ]
}
```

Instructions come first (up to 3), then MCQs (up to 4). Every MCQ is guaranteed to have
exactly 4 non-empty options and an integer `correctIndex` 0–3; malformed items are dropped.
If fewer than 1 instruction or 1 MCQ survive validation → `502`. Clients should still
handle fewer than 3/4 gracefully.

### mode `transcribe` (multipart/form-data)

Any `multipart/form-data` request is treated as transcribe. Fields:

- `mode` = `transcribe` (optional, informational)
- `file` (required) — audio `webm` / `mp4` / `ogg` (also `mpeg`, `m4a`), max 5 MB (`413` otherwise)
- `language` — 2-letter ISO code, e.g. `es` (optional but recommended)
- `prompt` — expected text to bias recognition (optional, max 500 chars)

**Response `200`:** `{ "text": "hola que tal" }` (OpenAI `whisper-1`).

---

## `ai-tutor` v2 — tutor brain

Code: `ai-tutor/index.ts` (entry, auth, CORS, rate limit, v1 modes) and `ai-tutor/brain/*.ts`:

| File | What |
|---|---|
| `brain/lesson.ts` | `lesson_plan` (generate → native-speaker review → grounding → cache) and `lesson_reteach` |
| `brain/cafe.ts` | `cafe_turn` (in-character role-play through the scenario stages) |
| `brain/misc.ts` | `scenario`, `check_answer`, `profile_update` |
| `brain/grounding.ts` | phrase index from `cards`, plan/check validation and repair (pure) |
| `brain/immersion.ts` | layer-group + profile immersion math, bucket 0/1/2 (pure) |
| `brain/profile.ts` | `LearnerProfile` normalisation and deterministic event merge (pure) |
| `brain/text.ts` | normalisation, similarity, script heuristic, language names (pure) |
| `brain/context.ts` | request parsing, scenarios/regions lookup, Supabase reads/writes, base-language repair |
| `brain/openai.ts` | OpenAI JSON-mode helper with 25 s timeout |

Scenario data comes from `_shared/scenarios.ts` (`SCENARIOS`, `REGIONS`, `scenarioFor`) and
`_shared/scenario_types.ts`. Scenario and stage titles are never written by the model.

Models: `lesson_plan` generation `gpt-4o` @0.4 then review `gpt-4o` @0; `lesson_reteach` `gpt-4o-mini` @0.5;
`check_answer` `gpt-4o-mini` @0; `cafe_turn` `gpt-4o-mini` @0.7; `profile_update` insights and the
per-call lesson `intro` `gpt-4o-mini`. All in JSON mode.

**Grounding.** Every phrase target, correct option, distractor, `expected` answer, recap target and
reteach example is matched against the layer's cards (`back` split on `/` and `|`; comparison ignores
case, accents, punctuation/¿¡ and, for CJK/Thai, spaces). Ungrounded items are repaired (near-exact
match → the card the model named → the card whose `front` best matches the English/base meaning) or
dropped. Each stage always ends with ≥ 1 phrase and ≥ 1 `choose` + ≥ 1 `produce` check (synthesized
from the stage's cards when needed). Distractors are always other cards of the layer.

**Review.** The reviewer returns fixes for allow-listed text fields only (`teach.text`, `culture`,
phrase `base`/`note`, check `prompt`/`explanation`/`hint`, recap `base`, or dropping a broken check);
deck strings can never be changed by it. The plan is re-grounded after fixes.

**Cache.** `lesson_plans_cache` (service role only) keyed by sha256 of
`PLAN_VERSION|layer|baseLang|targetLang|region|immersion bucket|cards hash|scenario`. Reviewed plans
are cached with `verified=true` indefinitely; if the review call fails the plan is still returned
but cached with `verified=false` and ignored after 1 hour. Bump `PLAN_VERSION` in `brain/lesson.ts`
to invalidate all plans. No personal data is cached: the `intro` and struggle checks are per call.

**Profile.** `learner_profiles` is read with the caller's JWT (RLS) on every v2 request that needs it;
`tutor_memory` is read (never written) for name/interests/last session.

### Deploy v2 (run these yourself)

```bash
# 1) create learner_profiles + lesson_plans_cache
supabase db push            # applies supabase/migrations/20260929120000_tutor_brain.sql
# 2) make sure the OpenAI secret exists (SUPABASE_URL / ANON / SERVICE_ROLE keys are built in)
supabase secrets list
# 3) deploy (bundles _shared/scenarios.ts and ai-tutor/brain/*)
supabase functions deploy ai-tutor
```

To clear cached plans after changing prompts without bumping `PLAN_VERSION`:
`delete from public.lesson_plans_cache;` (SQL editor).

---

## Calling from the web client

These functions verify the JWT, so call them **with the user's access token**.
`supabase.functions.invoke` adds it automatically when the user is signed in:

```ts
// JSON
const { data, error } = await supabase.functions.invoke("ai-tutor", {
  body: { mode: "chat", system, messages, baseLanguageName, targetLanguageName },
});

// TTS: ask for a Blob
const { data: audio } = await supabase.functions.invoke("elevenlabs-tts", {
  body: { text, personalityId: "friendly" },
});
// data is a Blob when the response Content-Type is audio/mpeg
const url = URL.createObjectURL(audio as Blob);

// Transcription: pass FormData (do NOT set Content-Type yourself)
const fd = new FormData();
fd.append("mode", "transcribe");
fd.append("language", "es");
fd.append("file", recordedBlob, "speech.webm");
const { data: stt } = await supabase.functions.invoke("ai-tutor", { body: fd });
```

---

## Setting secrets and deploying (run these yourself)

The CLI is already linked to project `hnbhnxbdxrkkprppfwks`. From the repo root:

```bash
supabase secrets set ELEVENLABS_API_KEY=your_elevenlabs_key OPENAI_API_KEY=your_openai_key
supabase functions deploy elevenlabs-tts ai-tutor
```

`SUPABASE_URL` and `SUPABASE_ANON_KEY` are provided automatically to edge functions.

**Rotate the keys first.** The iOS app currently ships the ElevenLabs and OpenAI keys
inside the app binary, so treat those keys as exposed: create new keys in the
ElevenLabs and OpenAI dashboards, set the new ones as secrets above, and revoke the old
ones once the iOS app is also moved onto these functions (revoking earlier will break
shipped iOS builds that still call the APIs directly).

Check logs with `supabase functions logs ai-tutor` (or in the Supabase dashboard).
