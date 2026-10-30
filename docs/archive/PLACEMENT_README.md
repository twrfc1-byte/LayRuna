# Placement assessment – what you need for correct placement and cloud/local sync

## Multi-language (base + target)

- **Base language (UI):** The app uses `LocalizationService.currentLanguage` (e.g. en, es, fr). All placement UI strings (welcome, level names, skills, buttons, result, question templates, options for translation questions, explanations) are looked up in the matching `strings_XX.json`. So the test adapts to the user’s app language.
- **Target language (language being learned):** The view reads `targetLanguageCode` from UserDefaults (e.g. "es"). Question and passage text that is in the **target** language (e.g. Spanish phrase to translate or complete) is resolved from keys like `placement.q1.phrase_es`, `placement.q12.passage_es`. So the same 20-question flow works for Spanish as target; adding `placement.qN.phrase_fr` (and a French question bank in code) would support French as target later.
- **Current content:** All 20 questions are **Spanish as target**. Each question has:
  - `placement.qN.question`: template in base language, using `{phrase}` where the target-language snippet goes.
  - `placement.qN.phrase_es`: the Spanish snippet (used when target is "es").
  - For reading questions (q12, q19): `placement.qN.passage_es` holds the Spanish passage (same as passage content).
- **Locales:** Full placement block (welcome, levels, skills, q1–q20 with phrase_es, passage_es, options, explanations) is in **strings_en.json**, **strings_es.json**, and **strings_fr.json**. Other locales (de, it, pt, ja, ko, zh, ca) fall back to English for missing keys; add the same block and translate the UI strings (and keep phrase_es/passage_es and Spanish-option values where options are in Spanish) to support that base language.

## Current setup (no changes to questions)

- **Question text** comes from your localization JSON (`placement.q1.question`, `placement.q1.opt_a`, …). The app already uses those keys; no code change needed for the wording.
- **Correct answers** are defined in `PlacementAssessmentData.swift` as `correctIndex` (0 = A, 1 = B, 2 = C, 3 = D) per question. These already match your JSON (e.g. q1 correct = “How are you?” = opt_c = index 2).
- **Scoring:** Total correct (out of 20) → CEFR by thresholds: A1 ≥0, A2 ≥5, B1 ≥9, B2 ≥13, C1 ≥17.
- **Layer codes:** A1→1a, A2→2a, B1→4a, B2→7a, C1→10a. Same value is written locally (`placementLevelCode`, `placement_starting_layer`) and to Supabase (`placement_level` = CEFR raw, `current_layer` = layer code).

## What to provide if you want to change anything

### 1. Changing the 20 questions (text or order)

- **Per question:**  
  - Question text (or keep existing key, e.g. `placement.qN.question`).  
  - Passage key if needed (e.g. `placement.q12.passage`).  
  - Four option keys (e.g. `placement.qN.opt_a` … `placement.qN.opt_d`).  
  - **Correct index:** 0 = first option, 1 = second, 2 = third, 3 = fourth.  
  - Explanation key (e.g. `placement.qN.explanation`).
- **Level/skill per question:** Which CEFR level (A1–C1) and which skill (vocabulary, grammar, reading, discourse, idioms) the question belongs to. This keeps the breakdown by level/skill correct.
- Add the new keys/values to your localization file(s); the code in `PlacementAssessmentData.swift` will reference them by key.

### 2. Making placement “correct” (scoring and levels)

- **Score → CEFR thresholds:** Right now: 0–4 → A1, 5–8 → A2, 9–12 → B1, 13–16 → B2, 17–20 → C1. If you want different cutoffs, specify the minimum correct count for each level (e.g. “A2 from 6, B1 from 10”).
- **CEFR → starting layer:** Right now: A1→1a, A2→2a, B1→4a, B2→7a, C1→10a. If your curriculum uses different layer codes for each CEFR level, provide the mapping (e.g. “B1 → 5a”).

### 3. Keeping cloud and local placement the same

- **Stored values:**  
  - Local: `placementLevelCode` and `placement_starting_layer` are set to the **layer code** (1a, 2a, 4a, 7a, 10a).  
  - Cloud: `placement_level` = CEFR raw (A1, A2, B1, B2, C1), `current_layer` = same layer code (1a, 2a, 4a, 7a, 10a).
- **Sync:** After the CEFR assessment, the app writes the same result to UserDefaults and to Supabase. On login, if the profile has `placement_level` / `current_layer`, that can restore local placement; the app now treats both CEFR raw (A1, A2, …) and layer codes (1a, 2a, …) as valid and maps them so unlock logic (HomeDashboard, LayerDeckListView) stays in sync.

## Summary

- **No change to questions:** Your JSON is already used; the question bank in code already matches the correct answers you described.
- **To change questions:** Provide per-question: keys (or text), correct index (0–3), level, skill; add strings to localization.
- **To change placement rules:** Provide score thresholds per CEFR level and/or CEFR → layer code mapping.
- **Cloud = local:** Same layer code and CEFR level are written locally and to Supabase; restore and unlock logic now accept both CEFR and layer code formats.
