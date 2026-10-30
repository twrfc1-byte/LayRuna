# Tutor & Localization Review – LayRuna

## 1. Tutor: Real-Tutor Behavior & Elicitation

### What’s already in place
- **Layer-adaptive teaching** (`EnhancedCafePromptBuilder`): Different instructions for Layer 1 (direct, one word), 2 (conversational scaffolding), 3 (real conversation), 4–5 (advanced), 6+ (fluent). Teaching approach and correction guidelines vary by layer.
- **Vocabulary elicitation**: Unused words with hints, priority words, and strategy (direct for L1–2, topic-based for L3+). Hints are generated from word categories (numbers → “¿Cuántos…?”, food → “¿Qué te gusta beber/comer?”, etc.).
- **Tutor memory**: Name, interests, occupation, preferred topics, session count, last summary are injected into the system prompt.
- **Elicitation engine** (`VocabularyElicitationEngine`): Builds strategies from interests, occupation, and **learning profile**; sorts by difficulty. Used by the café VM to generate strategies.

### Gap: Learning profile not used in the café prompt
- `buildSystemPrompt(..., learningProfile: LearningProfile)` receives `learningProfile` but **never uses it** in the prompt.
- So the AI does **not** get:
  - **Learning style**: contextual vs analytical vs repetitive vs immersive.
  - **Correction preference**: gentle vs direct vs Socratic vs delayed.
  - **Confidence / level**: e.g. “Use 30% Spanish” vs “Use 90%+ Spanish”.
  - **Engagement**: e.g. “Student is frustrated – slow down, simplify.”

### Recommended changes (tutor)
1. **Inject learning profile into the café system prompt**
   - Add a short “LEARNING PROFILE” block that includes:
     - `learningProfile.formattedLearningStyle` (or equivalent) so the tutor adapts explanation/style.
     - `learningProfile.correctionPreference.promptInstruction` so corrections match preference.
     - `learningProfile.spanishConfidenceLevel.spanishRatio` (from `ConfidenceLevel`) for target-language ratio.
   - If `learningProfile.engagementLevel == .low` or `.frustrated`, append `engagementLevel.adaptationHint`.
2. **Keep elicitation as-is** for now (already level-aware and interest-based). Optionally later: weight strategies by learning style (e.g. analytical → more direct, contextual → more scenarios).
3. **Correction guidelines**: Keep current layer-based correction text; **add** one line that says “Preferred correction style: [learningProfile.correctionPreference.promptInstruction]” so the tutor follows user preference.

---

## 2. Learning Path: Clarity & Fluency

### Current state
- **LearningProfileService** recommends: next layer to study, a game (“Speed Round”), and café if they haven’t had a session.
- **RecommendedActivity** has: `title`, `subtitle`, `iconName`. Titles include “Café conversation” and layer name; subtitles include “Play again”, “Play your first game today”, “Practice {layerName}”, “Practice conversation”.

### Recommended changes (learning path)
1. **Localize** all recommendation strings (see Section 3) so the learning path is fully translatable.
2. **Optional**: Add a short “why” line (e.g. “Based on your progress” or “You’re close to finishing this layer”) using localized strings; can be a later iteration.
3. **Refresh** recommendations when returning from café/games (already done for study; ensure café/games also call `LearningProfileService.shared.refresh()` on dismiss if not already).

---

## 3. Localization: Full Coverage

### 3.1 Learning Path & LearningProfileService (priority)
- **Keys to add** (and use in code):
  - `learning_path.cafe_conversation` → “Café conversation”
  - `learning_path.speed_round` → “Speed Round”
  - `learning_path.play_again` → “Play again”
  - `learning_path.play_first_game_today` → “Play your first game today”
  - `learning_path.practice_layer` → “Practice {name}” (layer name)
  - `learning_path.practice_conversation` → “Practice conversation”
  - `learning_path.percent_complete` → “{percent}% complete” (for study layer subtitle)
- **Code**: In `LearningProfileService`, replace hardcoded `title`/`subtitle` for each `RecommendedActivity` with `.localized` using these keys (and pass `name`/`percent` as parameters where needed).

### 3.2 LayerStudyViewModel (priority)
- **Error/mic strings** (replace hardcoded returns with localized keys):
  - “Microphone Access Needed” → e.g. `tutor.error.microphone_access_needed`
  - “Speech Recognition Error” → `tutor.error.speech_recognition_error`
  - “Microphone Unavailable” → `tutor.error.microphone_unavailable`
  - “Speech Recognition Unavailable” → `tutor.error.speech_recognition_unavailable`
  - “Recording Failed: …” → `tutor.error.recording_failed`
  - “Evaluation Failed: …” → `tutor.error.evaluation_failed`
  - “Network Error” → `tutor.error.network_error`
  - Long mic/settings message → `tutor.need_microphone_access` (or existing equivalent)
  - Other long user-facing messages → dedicated keys.
- **generateTutorGrade fallback messages** (the non–FlashcardScoringService path): “Perfect!”, “Excellent!”, “Good effort!”, “Good!”, “Keep trying!”, “Let’s practice”, “Your pronunciation is good!…”, “No worries!…”, “¡Muy bien!…”, etc. Either use existing `tutor.*` keys where they exist or add new keys and use `.localized`.

### 3.3 HomeDashboardView
- “You've been learning for {days} days straight. Keep it up!” → e.g. `home.streak_days_straight` with `{days}` parameter, then use `.localized(with:)`.

### 3.4 Other files (audit)
- **FlashcardScoringService**: Already uses `tutor.*`.localized; no change needed.
- **CafeTopicEngine**: Topic examples are Spanish prompts for the AI; they’re appropriate when target language is Spanish. For other target languages, the prompt builder could later use language-specific examples or omit; not required for “all UI localized.”
- **VocabularyElicitationEngine**: `ElicitationApproach.promptDescription` and `VocabularyTopic.relatedInterests` are internal/strategy; localize only if shown in UI.
- **TutorIntelligenceService**: `formattedLearningStyle`, `adaptationHint`, `spanishRatio`, `MistakeCategory.displayName` / `correctionTip` – localize if any are shown in settings or profile UI.

### 3.5 Process
1. Add all new keys to `strings_en.json` with English text.
2. Add the same keys to every other `strings_XX.json` (es, ca, de, fr, it, ja, ko, pt, zh) – start with Spanish, then others; can use English as placeholder for missing translations.
3. In code, replace every hardcoded user-facing string with `"key".localized` or `"key".localized(with: ["param": value])`.

---

## 4. Implementation Order

1. **Tutor**: Wire `learningProfile` into `EnhancedCafePromptBuilder.buildSystemPrompt` (learning style, correction preference, confidence/ratio, optional engagement hint).
2. **Localization – Learning Path**: Add keys, use them in `LearningProfileService` for all recommendation titles/subtitles.
3. **Localization – LayerStudyViewModel**: Add error and tutor-grade keys, replace hardcoded strings.
4. **Localization – Home**: Add streak subtitle key and use it.
5. **Localization – Other locales**: Fill in all new keys in `strings_es.json`, then the rest (can be English copy until translated).

This order keeps the tutor behavior and learning path clear and ensures all user-facing text is localized so the app performs to its full capabilities in the user’s base language.
