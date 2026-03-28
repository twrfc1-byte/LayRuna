# LayRuna tutor system and personalization

This document describes **how the app tailors the tutor experience** and **how the tutor stack is structured**, based on the current LayRuna codebase (Swift app + Supabase).

---

## Important clarification: what “the tutor learns” means here

LayRuna does **not** fine-tune or train a separate machine-learning model per user. Personalization works by:

1. **Collecting structured signals** (conversation patterns, timing, optional mistake heuristics, flashcard outcomes, etc.).
2. **Storing facts and metrics** locally (`UserDefaults`) and/or in **Supabase** (`tutor_memory`, card memory tables).
3. **Injecting that context into LLM system prompts** (Café) and **parameterizing** lesson generation and TTS (Classroom, voice).

The underlying models (OpenAI for text, ElevenLabs for speech, etc.) behave differently per user because **the instructions and facts in each request change**, not because weights are retrained on-device.

---

## 1. How behavior is observed and used

### 1.1 Long-term “who is this learner?” — `TutorMemoryService`

**Purpose:** Remember stable facts about the person so the Café tutor can sound continuous and avoid re-asking the same questions.

**What gets stored** (see `TutorMemory` in `Avatars/TutorMemoryService.swift`):

- Name, occupation, location, family notes  
- Interests, learning goals, preferred topics  
- Weak / strong areas (when populated)  
- Session count, last session date, last session summary  
- Conversation highlights (recent notes)  
- **`personalNotes`** — flexible string map (e.g. `last_session_mood`, `next_time_hint`, preferences like fewer interruptions)

**How it is populated:**

- **Pattern extraction** on user messages: `extractMemoryFromMessage(_:)` runs lightweight phrase detection (e.g. “my name is…”, “I work as…”, “I live in…”, siblings, goals). This is **rule-based**, not an LLM call.
- **Session lifecycle:** increment session count, optional session summary generation from message topics, and explicit setters like `setLastSessionMood`, `setNextTimeHint`, `setSessionSummary`.

**Where it is synced:** Rows in Supabase table **`tutor_memory`** (see `Resources/TUTOR_MEMORY.md` and migrations under `supabase/`).

**How the tutor uses it:** `TutorMemory.buildContextString()` is folded into the Café system prompt via `EnhancedCafePromptBuilder.buildPersonalContext` so the model sees an “ABOUT THIS STUDENT” block (name, goals, last session, mood/hints, etc.).

---

### 1.2 Short-term “how is this session going?” — `TutorIntelligenceService`

**Purpose:** Maintain a **`LearningProfile`** (local JSON in `UserDefaults`, key `LayRuna_learning_profile`) that steers **tone of corrections**, **vocabulary elicitation weighting**, and **session adaptation text** in the Café prompt.

**Profile includes** (`Avatars/TutorIntelligenceService.swift`):

| Area | Examples |
|------|----------|
| **Mistake patterns** | Categories (e.g. ser/estar, gender), example strings, frequency |
| **Learning style** | contextual / analytical / repetitive / immersive |
| **Correction preference** | gentle / direct / socratic / delayed |
| **Grammar weaknesses / vocab strengths** | string tags |
| **Strategies** | successful vs failed strategy labels (strings) |
| **Timing** | Average response time, response count |
| **Engagement** | high / medium / low / frustrated (updated from response-time heuristics) |
| **User state** (session) | neutral / frustrated / bored / accurateButSlow — drives an extra prompt block |

**Signals actually wired in code:**

- **Response timing:** `markResponseStart()` / `markResponseEnd()` in the Café flow update average response time, engagement level, and `userState` from simple thresholds (message length + seconds to respond).
- **User message length:** `recordUserMessage(length:)` feeds the same state logic.
- **Mistake heuristics:** `analyzeMistake(_:)` scans user text for a **small fixed set** of Spanish patterns (ser/estar swaps, some gender errors, “yo” overuse). Matches **increment** `commonMistakes` and may add **grammar weaknesses** after repeated hits.
- **Strategy labels:** `recordSuccessfulStrategy` / `recordFailedStrategy` are called from **games**, **layer study** (mastery / overconfidence paths), and **Café** (elicitation success). These strings are stored for prompt context, not for ML training.
- **Correction style for UI:** `getBestCorrectionStyle()` maps **engagement** (e.g. frustrated → delayed) to a `CorrectionStyle`; **flashcard grading** in `LayerStudyViewModel` uses this for tutor feedback wording.

**Note:** Methods such as `updateLearningStyleFromBehavior` and `updateConfidenceLevel` exist in `TutorIntelligenceService` but are **not widely called** from production UI paths today; the main live loop is timing + mistake patterns + strategy strings + stored profile fields.

---

### 1.3 Activity aggregates (dashboard / goals) — `LearningTracker`

**Purpose:** Daily/weekly/total stats: words studied, games, café sessions, lessons completed, streak, study minutes.

**Used for:** Home / Goal Station style UX and notifications; **not** the main Classroom lesson generator. It helps the **product** track habit, not the **LLM** directly.

---

### 1.4 Per-card performance (cloud) — `CardMemoryService`

**Purpose:** After flashcard interactions, persist rich metrics (scores, ease, mastery, pronunciation-related fields, etc.) to **Supabase** for analytics and cross-device continuity.

**Used for:** Progress and insights; the Café prompt builder’s primary path is **`TutorIntelligenceService` + `TutorMemory` + layer vocabulary**, not this service’s raw rows—though future work could connect them more tightly.

---

### 1.5 Layer progress and fluency — `ProgressService` + `FluencyService`

- **Layer completion / scores** drive unlocks and recommendations (`LearningProfileService`, `LocalProgressStore`, etc.).
- **`FluencyService`** exposes a **0–10 fluency level** consumed when building the Café system prompt (`fluencyLevelForCafePrompt`), so the tutor’s expected difficulty and Spanish/base ratio adapt with overall progress.

---

### 1.6 How this becomes “teaching style” in the Café — `EnhancedCafePromptBuilder`

`Cafe/LayRunaCafeViewModel.buildSystemPrompt()` assembles:

- **Personality:** `TutorPersonality` → `toneStyle`, `teachingStyle`, display name  
- **Memory:** `TutorMemory` → personal context block  
- **Learning profile:** mistakes, style, correction instructions  
- **User state:** frustrated / bored / accurate-but-slow hints  
- **Layer + vocabulary:** current layer code and active `VocabularyWord` list → elicitation strategy (via `buildVocabularyElicitationStrategy`, weighted by `learningProfile`)  
- **Fluency:** numeric level from `FluencyService`  
- **Recent turns:** last messages + “questions already asked” to reduce repetition  

So “tailoring” is **explicit prompt sections** that reference stored data and heuristics.

**Vocabulary elicitation:** `VocabularyElicitationEngine` works with the Café view model to track which words were used and adjust follow-up strategies (recorded back into intelligence / session state as implemented).

---

### 1.7 Classroom lessons — different surface, overlapping identity

**`TutorLessonPlanService`** generates or loads structured **classroom plans** (instructions + MCQs) per layer, base/target language, and **`UserSession.shared.activeTutor.id`** (cache keys include tutor id).

- AI path: OpenAI generates a plan with **LayRuna method rules** + **layer-specific teaching flow** + **`tutorVoiceBrief(for:)`** so the *written* lesson matches the selected personality (friendly vs direct, etc.).
- The classroom flow does **not** currently inject the full `TutorMemory` / `LearningProfile` block the way the Café does; personalization there is mainly **personality voice in prompts**, **language pair**, and **layer vocabulary**.

**Speech:** `ElevenLabsService` resolves voice by **tutor personality + target language** (`TutorVoiceCatalog` / `TutorPersonalityLibrary.voiceId`).

---

## 2. Full tutor setup — structure

High-level architecture:

```mermaid
flowchart TB
    subgraph userFacing["User-facing surfaces"]
        CafeView["LayRunaCafeView"]
        LessonView["TutorLessonView (Classroom)"]
        Picker["PersonalityPickerView / AvatarPickerView"]
    end

    subgraph viewModels["View models"]
        CafeVM["LayRunaCafeViewModel"]
        LessonVM["TutorLessonViewModel"]
    end

    subgraph identity["Tutor identity"]
        UserSession["UserSession.activeTutor"]
        PersLib["TutorPersonalityLibrary"]
        VoiceCat["TutorVoiceCatalog"]
    end

    subgraph memoryIntel["Memory and adaptation"]
        MemSvc["TutorMemoryService"]
        IntelSvc["TutorIntelligenceService"]
        Fluency["FluencyService"]
    end

    subgraph prompts["Prompt construction"]
        PromptB["EnhancedCafePromptBuilder"]
        LessonPlan["TutorLessonPlanService"]
    end

    subgraph aiTts["External AI / TTS"]
        OpenAI["OpenAI (lesson plans, café chat)"]
        EL["ElevenLabsService"]
    end

    subgraph cloud["Cloud"]
        SB[(Supabase: tutor_memory, cards, progress)]
    end

    CafeView --> CafeVM
    LessonView --> LessonVM
    Picker --> UserSession
    UserSession --> PersLib

    CafeVM --> PromptB
    CafeVM --> MemSvc
    CafeVM --> IntelSvc
    CafeVM --> Fluency
    PromptB --> OpenAI

    LessonVM --> LessonPlan
    LessonPlan --> OpenAI
    LessonVM --> EL
    EL --> VoiceCat
    VoiceCat --> UserSession

    MemSvc --> SB
    CafeVM --> EL
```

### 2.1 Identity and personality

| Piece | Role |
|-------|------|
| **`TutorPersonality`** (`Avatars/TutorPersonality.swift`) | Model: `id`, localized name/description keys, `toneStyle`, `teachingStyle`, `energyLevel`, mood hints, legacy `voiceProfile` id |
| **`TutorPersonalityLibrary`** | Static list: friendly, direct, playful, calm, business — each mapped to an ElevenLabs voice id |
| **`UserSession`** (`Users/UserSession.swift`) | **`activeTutor`** persisted as `tutorPersonalityId` in `UserDefaults` |
| **`PersonalityPickerView`** | UI to change tutor |
| **`LayRunaTutorAvatarLibrary` / SceneKit views** | 3D avatar choice tied to personality id (Café + Classroom) |

### 2.2 Café conversation stack

| Piece | Role |
|-------|------|
| **`LayRunaCafeView`** | UI: conversation, composer, optional Anam / avatar bridge as configured |
| **`LayRunaCafeViewModel`** | Session setup, deck/layer vocabulary, `buildSystemPrompt()`, sending user turns, calling `TutorMemoryService.extractMemoryFromMessage`, `TutorIntelligenceService` timing/mistakes, topic engine |
| **`EnhancedCafePromptBuilder`** | Large system prompt: safety, teaching mission, layer-adaptive guidance, corrections, elicitation |
| **`VocabularyElicitationEngine`** | Tracks and suggests how to surface unused words naturally |
| **`CafeTopicEngine`** | Topic classification / rotation to avoid stale threads |
| **`ElevenLabsService`** | Tutor speech; voice from catalog + language |

### 2.3 Classroom lesson stack

| Piece | Role |
|-------|------|
| **`TutorLessonView` / `TutorLessonViewModel`** | Phases: loading, instruction audio, MCQ, **vocabulary recap**, completion tracking |
| **`TutorLessonPlanService`** | AI or deterministic plans; cache per tutor + languages + layer |
| **`TutorLessonEligibility` / `TutorLessonScriptService`** | When lessons show, script cache keys, vocabulary sourcing |
| **`ElevenLabsService`** | Instruction and vocabulary “listen” TTS |

### 2.4 Supporting services (cross-cutting)

| Piece | Role |
|-------|------|
| **`TutorMemoryService`** | CRUD + sync + extraction + `TutorMemoryViewerView` (settings) |
| **`TutorIntelligenceService`** | `LearningProfile` + live `userState` |
| **`LearningTracker`** | Streaks and daily aggregates |
| **`LearningProfileService`** | Home / path recommendations from progress and weak spots |
| **`FluencyService`** | Score used in Café prompt |
| **`ProgressService` / `LocalProgressStore`** | Layer unlocks, lesson/café flags, hydration |

---

## 3. Quick reference — key files

| Concern | Primary files |
|---------|----------------|
| Personality model | `Avatars/TutorPersonality.swift`, `TutorPersonalityLibrary.swift` |
| User’s chosen tutor | `Users/UserSession.swift` |
| Long-term memory | `Avatars/TutorMemoryService.swift`, `Resources/TUTOR_MEMORY.md` |
| Learning / adaptation profile | `Avatars/TutorIntelligenceService.swift` |
| Café prompt | `Cafe/EnhancedCafePromptBuilder.swift`, `Cafe/LayRunaCafeViewModel.swift` |
| Vocabulary in café | `Avatars/VocabularyElicitationEngine.swift`, café VM vocabulary loading |
| Classroom lessons | `Deck_Study/TutorLessonView*.swift`, `Deck_Study/TutorLessonPlanService.swift` |
| TTS / voice | `AI Service/ElevenLabsService.swift`, `Avatars/TutorVoiceCatalog.swift` |
| Activity stats | `Users/LearningTracker.swift` |
| Card-level cloud memory | `Services/CardMemoryService.swift` |
| Fluency in prompts | `Services/FluencyService.swift` |

---

## 4. Summary

- **“Learning the user”** = **rule-based extraction**, **heuristic mistake detection**, **response-time state**, **explicit strategy tags**, **stored memory**, and **progress/fluency** — all **fed into prompts** (especially Café) or **lesson/voice parameters** (Classroom).
- **Not** = offline neural fine-tuning of the tutor model per subscriber.
- **Tutor setup** = **`UserSession.activeTutor`** → personality + voice + avatar → **Café** (full adaptive prompt) and **Classroom** (layer lesson + TTS with tutor-flavored plan text).

For database columns and how to inspect a user’s `tutor_memory` row, see **`LayRuna/Resources/TUTOR_MEMORY.md`**.
