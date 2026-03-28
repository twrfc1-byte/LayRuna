# LayRuna – Localization & UX Audit

## 1. Localization audit

### 1.1 Completed
- **Learning path & Home**: `learning_path.*` (study_layer, plan.study/game/cafe, reason.*, etc.), `home.streak_days_straight`, `home.whats_next`, `home.next_best`, `home.todays_plan`, `home.learner` in all 10 locales. Home header uses localized "Learner" when display name is empty; "What's next" refreshes on language change.
- **Tabs**: `tabs.decks` translated in all locales (e.g. Baralles, Stapel for ca/de).
- **Tutor errors & grades**: `tutor.error.*`, `tutor.grade.*` in all locales.
- **LayerStudyViewModel**: Error descriptions and recovery suggestions use `tutor.error.*`; grade messages use `tutor.grade.*`.
- **LearningProfileService**: Recommendation titles/subtitles use `learning_path.*` and `learning_path.percent_complete` / `practice_layer`.

### 1.2 Fixes applied in this pass
- **Deck load error**: `LayerDeckListView` alert title "Error Loading Deck" → `deck.error_loading_title`; button "OK" → `alerts.ok`.
- **Layer titles**: "Layer X: Name" in `HomeDashboardView`, `LayerCompleteView`, `LayerDeckListView` → `layer.title_format` with localized layer name via `LayerMethodCurriculum.localizedLayerName(for:)`.
- **Layer complete**: "X of Y correct" → `complete.x_of_y_correct`.
- **Scenario game**: "Try saying one of the options below, or tap to select" → `games.try_saying_options_or_tap`.
- **Avatar picker**: "Tutor name", "Visual style", "Outfit / character", "Style" → `avatar.tutor_name`, `avatar.visual_style`, `avatar.outfit_character`, `avatar.style`.
- **Avatar expressions**: ReadyPlayerMe "Neutral", "Happy", etc. → `avatar.expression.*`.
- **Study tips**: "X-Day Streak! 🔥" → `tips.streak_day_title` with `{days}`.
- **Study view alerts**: "Cancel", "OK", "Settings", "Error", "Please try again." → `common.cancel`, `alerts.ok`, `common.settings`, `common.error`, `common.please_try_again`.
- **Talking avatar**: "Loading..." → `common.loading`.
- **Mic accessibility**: "Microphone" → `accessibility.microphone`.
- **Study UI**: "+X XP this session", "X% match" → `study.session_xp`, `study.percent_match`.
- **Games**: "Level X" where shown → `study.level_label` or `games.level`.
- **Café**: "X of Y" words header → `cafe.words_used_of_total` (if not already covered by existing key).

### 1.3 Optional / later
- **CafeTopicEngine / EnhancedCafePromptBuilder**: Spanish prompt examples are for Spanish target; fine for current scope. For other target languages, consider language-specific examples.
- **TutorIntelligenceService**: `formattedLearningStyle`, `adaptationHint`, `MistakeCategory.displayName` / `correctionTip` – localize if ever shown in settings or profile UI.
- **LocalizationTestView**: Dev-only strings; can stay in English or add keys for consistency.
- **Design system / progress %**: Generic "X%" in components may stay as-is unless reused with a visible label that should be localized.

---

## 2. Refresh on dismiss

- **Café**: `LayRunaCafeView.onDisappear` calls `LearningProfileService.shared.refresh()` so "What's next" is up to date when the user returns to Home.
- **Games**: Same `refresh()` in game views’ `onDisappear` so when the user returns to Home or Study Hub, recommendations reflect latest progress.

---

## 3. Feature & performance recommendations

### 3.1 Learning path & fluency
- **Why lines**: Optional short reason under each recommendation (e.g. "Based on your progress", "You're close to finishing this layer") to make the path clearer.
- **Refresh consistency**: Ensure any other entry points to Café or games (e.g. deep links) also trigger a refresh when returning, or rely on Home/Study Hub `onAppear` + the new `onDisappear` refresh.

### 3.2 Tutor & elicitation
- **Already in place**: Learning profile (style, correction preference, confidence/ratio, engagement) is in the café system prompt; elicitation is level- and interest-aware.
- **Optional**: Weight elicitation strategies by learning style (e.g. analytical → more direct prompts, contextual → more scenarios).

### 3.3 Performance
- **Deck/card loading**: Supabase fetch for layer cards is async; ensure loading states and error handling are clear (localized messages as above).
- **Voice / AI**: Tutor evaluation and café streaming are network-dependent; keep retry and offline messaging localized and actionable.
- **Memory**: Learning profile and TutorMemory are in memory; consider lightweight persistence or refresh on app foreground if you add more cross-session personalization.

### 3.4 UX polish
- **Haptics**: Consider light haptic on correct answer or streak milestone for tactile feedback.
- **Streak reminder**: Optional gentle notification or in-app nudge when user hasn’t studied today (respecting notification settings).
- **Offline**: Clarify which features work offline (e.g. cached decks vs. tutor/café) and surface a single, localized “Offline” or “No connection” state where relevant.
- **Accessibility**: Ensure all new keys are used for labels and hints so VoiceOver and other assistive tech get localized text.

### 3.5 Analytics & tuning
- **Track**: Which recommendations get tapped (study vs. game vs. café), completion rates by layer, and café session length to tune “What’s next” and difficulty.
- **A/B**: Test different correction styles (gentle vs. direct) against retention and satisfaction if you have the instrumentation.

---

## 4. Key inventory (new keys added)

| Key | Purpose |
|-----|--------|
| `deck.error_loading_title` | Alert when deck fails to load |
| `layer.title_format` | "Layer {code}: {name}" with localized name |
| `complete.x_of_y_correct` | "X of Y correct" on layer complete |
| `games.try_saying_options_or_tap` | Scenario game hint |
| `avatar.tutor_name` / `visual_style` / `outfit_character` / `style` | Avatar picker sections |
| `avatar.expression.*` | Neutral, Happy, Thinking, etc. |
| `tips.streak_day_title` | "{days}-Day Streak! 🔥" |
| `common.settings` / `common.please_try_again` | Study error alert |
| `study.session_xp` / `study.percent_match` | Study view labels |
| `study.level_label` or `games.level` | "Level {number}" in games |
| `cafe.words_used_of_total` | "X of Y" words in café header |
| `accessibility.microphone` | Mic button a11y label |

All of these should be added to `strings_en.json` and mirrored in other locale files (es, fr, de, it, pt, ja, ko, zh, ca) for full coverage.
