# World-Class AI Tutor Plan – LayRuna

**Goal:** Make the LayRuna tutor act, feel, and respond like a tutor from out of this world—human, warm, and powered by super AI so users reach fluency at record speeds.

---

## Product decisions (from product)

- **Tone:** Use humor; natural conversation. **Warm, Patient, Witty, Encouraging, Calm.** The tutor should feel like a friend as well as a teacher.
- **Learning & adaptation:** The tutor should learn how the user learns from **games, decks, café**, etc., and adjust teaching style to match. No two tutors should be the same (personalized). Continuously improve teaching style for the best learning experience.
- **Hard rule:** **Age-appropriate always.** No topics that could lead to lawsuits with children. All content safe for all ages.
- **Personalities:** Tone/teaching style come from **TutorPersonality** (toneStyle, teachingStyle). Session mood/hint stored in **TutorMemory** (personalNotes), backed by Supabase.
- **Corrections:** Keep the four styles (gentle, direct, Socratic, delayed). Optional fifth: “recast only” for highly immersive sessions.

---

## What’s Already Strong (Keep & Build On)

- **Learning profile in the prompt** – Style (contextual/analytical/repetitive/immersive), correction preference (gentle/direct/Socratic/delayed), target-language ratio, engagement hint.
- **Tutor memory** – Name, interests, occupation, preferred topics, session count, last session summary, personal notes (e.g. “hate_interruptions”).
- **Real-time adaptation** – `UserState` (frustrated / bored / accurate-but-slow) from response time + message length; prompt gets a “current student state” block.
- **Mistake tracking** – Ser/estar, gender, pronoun overuse recorded; grammar weaknesses and successful/failed strategies stored.
- **Layer-adaptive teaching** – Different instructions for L1 (direct), L2 (scaffolding), L3 (real conversation), L4–5 (full natural), L6+ (native-like).
- **Vocabulary elicitation** – Priority words + hints (e.g. “Ask: ¿Cuántos…?”); topic-based strategy for L3+.
- **Correction guidelines** – By layer + learner preference + “don’t interrupt” when memory says so.
- **Varied greetings** – Multiple AI greeting styles (energetic, casual, direct, warm, playful, curious); first session vs returning.
- **Topic rotation** – Prevents sticking on one topic too long; forces natural topic shifts.
- **Fluency auto-adjustment** – `assessFluencyFromResponse` can promote/demote confidence level (beginner → advanced) from sentence complexity, speed, vocabulary.

---

## Gaps to Close (So It Feels Human + Super AI)

### 1. **Use Mistake Patterns in the Prompt (Proactive Teaching)**

**Today:** Mistakes are recorded (ser/estar, gender, etc.) but the system prompt never tells the tutor “this student often confuses X” or “focus on Y.”

**Change:** In `EnhancedCafePromptBuilder`, add a **“RECURRING PATTERNS”** block (only when `learningProfile.commonMistakes` or `grammarWeaknesses` exist):

- Top 3–5 mistake categories with one-line hint (e.g. “Ser/estar: they’ve made this mistake 5 times – gently recast when you hear it”).
- Optional: “When they make one of these again, use their preferred correction style and one of these tips: [MistakeCategory.correctionTip].”

**Effect:** The tutor feels like it “remembers” and proactively helps on weak spots instead of only reacting once.

---

### 2. **Richer Personal Context (Goals, Highlights, Weak/Strong)**

**Today:** Prompt uses name, interests, occupation, preferred topics, session count, last summary. It does **not** use:

- `learningGoals`
- `conversationHighlights`
- `weakAreas` / `strongAreas`
- `familyInfo` / `location` (memory has them; prompt doesn’t)

**Change:** In `buildPersonalContext`, append (when present):

- “LEARNING GOALS: …”
- “RECENT HIGHLIGHTS: …” (last 2–3 from `conversationHighlights`)
- “AREAS THEY WANT TO WORK ON: …” (from weakAreas or grammarWeaknesses)
- “STRENGTHS: …” (strongAreas / vocabularyStrengths)
- “CONTEXT: …” (family/location if we have it)

**Effect:** Conversations feel continuous and goal-oriented (“last time you said you wanted to work on prepositions”).

---

### 3. **Emotional Continuity (Last Session Mood)**

**Today:** We have `lastSessionSummary` but no explicit “last session mood” or “what to do differently this time.”

**Change:**

- When saving the session, optionally store a one-line **mood/outcome** (e.g. “ended on a high note,” “struggled with long sentences,” “very engaged on food topic”).
- In the next session’s prompt, add one line under personal context: “LAST SESSION: [mood]. [Optional hint: e.g. ‘Keep sentences shorter today’ or ‘They loved talking about cooking – build on that.’]”

**Effect:** The tutor feels like it “remembers how it went” and adapts tone/pacing from the start.

---

### 4. **Micro-Celebrations and Pacing (Feel Human, Not Robotic)**

**Today:** We say “Lots of encouragement” and “VARY YOUR RESPONSES” but don’t tell the model *when* to celebrate or *how* to vary.

**Change:** Add a short **“CELEBRATIONS & PACING”** section to the prompt:

- **When to celebrate (naturally, once):** First time they use a priority vocabulary word; first full sentence in target language; after they self-correct; when they ask a question in target language.
- **How:** One natural line (“¡Ah, usaste ‘playa’! Perfecto.”) then **keep the conversation moving** – no drill, no list of words.
- **Pacing:** “If they’re on a roll (long, fluent answer), don’t interrupt with praise every time – react to *content* like a friend. If they just struggled, one short encouragement then an easier question.”

**Effect:** Encouragement feels genuine and situational, not generic.

---

### 5. **Greeting Uses Memory (When Natural)**

**Today:** Greeting styles say “NO forced references to past topics” and “NO scripted topics from memory,” so we never use `lastSessionSummary` or interests in the greeting.

**Change:** Add **one** optional greeting style (e.g. “Session recap”) used sometimes for returning users:

- “Last time: [lastSessionSummary in one line]. Greet them in [targetLanguage], optionally reference something from last time (e.g. ‘Did you get to try that recipe?’) in 1–2 sentences. Keep it short and natural.”

**Effect:** Returning users feel “remembered” without making every greeting about the past.

---

### 6. **Response Diversity (Never Sound Repetitive)**

**Today:** “Never say the same thing twice” and “Use different expressions.”

**Change:** Make it concrete:

- “You have 20+ ways to acknowledge a good answer. Examples: [list 10–15 in target language: ‘¡Claro!’, ‘¡Exacto!’, ‘¡Muy bien!’, ‘¡Perfecto!’, ‘¡Genial!’, ‘¡Qué bien!’, ‘¡Lo tienes!’, ‘¡Así es!’, …]. Rotate; never use the same phrase twice in a row.”
- Same for “gentle correction” openers and “keep going” phrases.

**Effect:** The tutor sounds like a person with a rich vocabulary, not a bot with 3 stock phrases.

---

### 7. **Confidence Level Flows Into Every Turn**

**Today:** `spanishConfidenceLevel` and `spanishRatio` are in the learning profile block. Fluency is updated after responses.

**Change:** Ensure the **next** message always uses the **current** ratio (prompt already has it). Optionally add one line: “If you just heard a response that was clearly above their current level, you can slightly increase target-language use in your next message.” (So we don’t wait for the next session to feel harder.)

**Effect:** Difficulty and language mix stay in sync with real-time performance.

---

### 8. **Tutor Personality (Warm / Witty / Calm) in the Prompt**

**Today:** `selectedPersonality` gives display name only; prompt says “friendly, encouraging, and energetic” for everyone.

**Change:** If personalities have (or get) a **tone** field (e.g. warm, witty, calm, energetic), inject it:

- “Your tone: [warm/witty/calm/energetic]. Stay in character: [one line]. E.g. [warm]: more ‘I’m here for you.’ [witty]: light humor when appropriate. [calm]: slower, reassuring.”

**Effect:** Users can choose a tutor that matches how they like to learn; feels more “human” and consistent.

---

### 9. **Same “Person” in Layer Study / Flashcards**

**Today:** Café has the full prompt; layer study/flashcards have their own feedback (grades, “Good!”, “Try again”).

**Change:** Wherever we generate feedback (e.g. pronunciation grade, card correct/incorrect):

- Use the **same** correction preference and learning style (from TutorIntelligenceService).
- Use the **same** celebration/correction phrasing guidelines (short, varied, no repetition).
- Optionally pass a one-line “persona” from the selected café tutor: “You are [name]. Same warm, [correction style] style as in conversation.”

**Effect:** One coherent “tutor” across café and study, so fluency practice feels unified.

---

### 10. **Optional: Light “Why” Explanations (For Analytical Learners)**

**Today:** Learning style is in the prompt; we don’t explicitly tell the model to give “why” for analytical learners.

**Change:** In the learning profile block, when `learningStyle == .analytical` add:

- “When correcting or introducing a structure, give a SHORT reason (e.g. ‘We use estar here because it’s a temporary state’). One line max; then continue the conversation.”

**Effect:** Analytical users get the small dose of “why” they need without turning the café into a grammar lecture.

---

## Implementation Order (Suggested)

| Phase | What | Impact |
|-------|------|--------|
| **1** | Inject **mistake patterns + grammar weaknesses** into the prompt (recurring patterns block). | Tutor proactively addresses weak spots; feels “aware.” |
| **2** | **Richer personal context** (goals, highlights, weak/strong, family/location). | Conversations feel continuous and goal-oriented. |
| **3** | **Micro-celebrations & pacing** + **response diversity** (concrete examples). | Sounds human, not repetitive. |
| **4** | **Emotional continuity** (last session mood + one-line hint). | “Remembers how it went.” |
| **5** | **Greeting** optionally uses last session / interests (one style). | Returning users feel remembered. |
| **6** | **Tutor personality** (tone) in prompt; **same persona** in layer study/flashcards. | One coherent, human tutor everywhere. |
| **7** | **Analytical** short “why” line when correcting. | Better fit for rule-loving learners. |

---

## Implemented (current codebase)

- **Polish:** File headers and comments updated in `EnhancedCafePromptBuilder`, `TutorMemoryService`, `LayRunaCafeViewModel`. Indentation and signature formatting normalized. `LOCALIZATION_AND_UX_AUDIT.md` updated with home/tabs/learner completion.
- **Personality & safety:** `EnhancedCafePromptBuilder` now has:
  - **buildPersonalityAndSafetyBlock:** Who you are (tutor name), tone (warm/patient/witty/encouraging/calm), teaching style from `TutorPersonality` (toneStyle, teachingStyle). **AGE-APPROPRIATE** hard rule: all content suitable for all ages; no adult-only, romance, violence, or legally sensitive topics.
- **Friend + adapt + improve:** Mission says “tutor AND a friend” and “Adapt how you teach to how THIS learner learns” and “Keep improving your approach based on what works for them.”
- **Mistake patterns:** **buildMistakePatternsBlock** injects top recurring mistake categories and grammar weaknesses with one-line correction tips so the tutor proactively supports weak spots.
- **Richer personal context:** Goals, conversation highlights, weak/strong areas, family, location, plus **last_session_mood** and **next_time_hint** from `TutorMemory.personalNotes` (synced to Supabase via existing `personalNotes` JSON).
- **TutorMemoryService:** `setLastSessionMood(_:)` and `setNextTimeHint(_:)` write to `personalNotes` and save/sync. Call these when generating or saving an end-of-session summary (e.g. after café exit or when you add an AI summary step).

## Layer study / flashcards

- **LayerStudyViewModel** (Deck_Study) and **FlashcardScoringService** (tutor.grade.* localized strings) produce the “Good!”, “Try again,” pronunciation feedback. To make the same “person” as café: pass `TutorIntelligenceService.shared.learningProfile.correctionPreference` (or selected personality) into the feedback path and prefer messages that match (e.g. gentle vs direct). Optional follow-up.

## Learning from games & decks

- **TutorIntelligenceService** already has: `recordSuccessfulStrategy`, `recordFailedStrategy`, `analyzeMistake`, `updateEngagement`, `updateConfidenceLevel`, `updateLearningStyleFromBehavior`. **Games and deck study** should call these where appropriate (e.g. after a game round: record strategy or engagement; after a card: recordMistake or recordSuccessfulStrategy). LayerStudyViewModel already has `saveCardToTutorMemory`; ensure that path also updates TutorIntelligenceService when we detect confidence mismatch or mastery so the café prompt benefits. Optional follow-up: add explicit calls from game completion and deck review into TutorIntelligenceService.
