# Fluency Tracking System — Pre-Launch Plan

## Why This Matters for PoC

Proof of Concept depends on **demonstrating that users are getting more fluent**. Right now you have rich progress data (layers, XP, accuracy, café completion) but **no single, stored “fluency” metric** and no history. Adding a minimal Fluency Tracking system pre-launch lets you:

- Show a **current fluency score** in the app (and in any demos).
- **Store and sync** it so it’s consistent everywhere (Café, Home, Profile).
- Optionally keep **snapshots over time** so you can show “fluency over time” and prove progress.

---

## What You Already Have

| Data | Where | Notes |
|------|--------|------|
| **User-level** | `user_progress` (Supabase) | total_xp, current_level, streak, total_cards_reviewed/correct, total_sessions, total_study_time_seconds, placement_level, accuracy |
| **Per-layer** | `layer_progress` (Supabase) | progress (0–1), card_index, best_score, completed_at, cafe_unlocked, cafe_completed |
| **Vocabulary** | `vocabulary_progress` | Words used in café (user_id, word_text, was_used, times_practiced) |
| **Card reviews** | `card_reviews` | Per-card review history (used in account deletion) |
| **Daily goals** | `LearningTracker` (UserDefaults) | today’s words/games/café, weekly, totals, streak |

**Current “fluency” (not stored):**

- **Café** (`LayRunaCafeViewModel.calculateFluencyLevel()`): 0–10 from *current* layer (1→1, 2→2, 3→4, 4→5, …).
- **Home** (`HomeDashboardView.loadUserData()`): `fluencyScore = min(100, completedLayers*5 + currentLevel*2)`.

So fluency is **computed on-the-fly in two different ways**. For a PoC you need **one definition**, **stored and synced**, and optionally **history**.

---

## Pre-Launch Scope: Minimal Fluency Tracking

### 1. Single fluency metric (0–100)

- **Define once**: e.g. a 0–100 score from:
  - **Placement** (L0 → 0, L1 → 10, …).
  - **Layer completion** (e.g. % of layers at ≥90% progress, or count of completed layers).
  - **Accuracy** (e.g. total_cards_correct / total_cards_reviewed).
  - **Café** (e.g. number or % of layers with café completed).
- **Store it** in the backend so every client and future feature (paywall, analytics, PoC) use the same value.

### 2. Persist and sync

- Add **fluency_score** (and optionally **fluency_level** label and **last_fluency_calculated_at**) to your existing progress storage:
  - **Option A**: New columns on **user_progress** (e.g. `fluency_score INT`, `fluency_level TEXT`, `last_fluency_calculated_at TIMESTAMPTZ`).
  - **Option B**: Small table **fluency_snapshots** (user_id, score, level, recorded_at) and keep “current” in **user_progress** (e.g. only `fluency_score` + `last_fluency_calculated_at`).
- Recompute fluency **whenever** you:
  - Save a study session (`save_study_session`).
  - Save layer progress (`save_layer_progress`).
  - Complete a café session (`complete_cafe_session`).
- Use your existing **ProgressService** (and optional RPC) so fluency is saved to Supabase and loaded with the rest of progress; keep local cache so UI is instant.

### 3. Optional: Snapshots for “fluency over time”

- If you want a **simple trend** (e.g. “last 4 weeks”):
  - Either insert a row into **fluency_snapshots** when you update fluency (e.g. once per day or on each major event), or
  - Add a scheduled job / Edge Function that writes a snapshot daily.
- App can then show a small chart or list: “Fluency: 42 → 48 → 51” for PoC.

### 4. One formula, one place

- Implement **one** function, e.g. `FluencyService.computeFluencyScore(userProgress, layerProgressList)` (or equivalent in Swift using your existing `UserProgress` and `CloudLayerProgress`).
- Inputs: placement_level, list of layer progress/completion, total_cards_correct/reviewed, which layers have café completed.
- Output: 0–100 (and optionally a label: “Beginner”, “Elementary”, “Intermediate”, etc.).
- Use this in:
  - **ProgressService** (or a small **FluencyService**) after each save that affects progress; then persist to DB.
  - **Café**: can either read the **stored** fluency_score for prompts, or keep a local 0–10 for prompts and still show the stored 0–100 in UI.
  - **Home / Profile**: read **fluency_score** from ProgressService cache (or from `user_progress` when loading progress).

### 5. UI

- **Single place** that shows “Your fluency: 47” (and optional “Fluency level: Elementary”).
- Optional: if you have snapshots, a simple “Last 4 weeks” trend (list or chart).
- Good spots: **Profile** or a small **Fluency** card on **Home** (same place as XP/level/streak).

---

## What You Need to Do (Checklist)

### Backend (Supabase)

- [ ] Add to **user_progress** (or create a small table):
  - `fluency_score` (INT, 0–100)
  - `fluency_level` (TEXT, optional, e.g. "beginner", "elementary", "intermediate")
  - `last_fluency_calculated_at` (TIMESTAMPTZ, optional)
- [ ] Optional: create **fluency_snapshots** (user_id, score, level, recorded_at) and write on each update or daily.
- [ ] Optional: add RPC e.g. `recalculate_fluency(p_user_id)` that:
  - Reads user_progress + layer_progress (and café completion) for that user.
  - Computes fluency_score (and level).
  - Updates user_progress (and optionally inserts into fluency_snapshots).
  - Returns new fluency_score/level.

### App (Swift)

- [ ] **Unified formula**: Add `FluencyService` (or a static helper) that computes 0–100 (and level) from:
  - Placement level
  - List of layer progress (e.g. count or % at ≥90%, café completed)
  - Accuracy (cards correct / reviewed)
- [ ] **Persist**: After `save_study_session`, `save_layer_progress`, `complete_cafe_session`:
  - Recompute fluency (from cached progress or from last RPC response).
  - Call new RPC or UPDATE **user_progress** with fluency_score (and level, last_fluency_calculated_at).
- [ ] **Load**: When `ProgressService.loadProgress()` runs, include fluency_score (and level) in cache; expose e.g. `ProgressService.cachedFluencyScore` / `cachedFluencyLevel`.
- [ ] **UI**: One screen or card that displays current fluency (and optional trend from snapshots).
- [ ] **Café**: Optionally use **stored** fluency_score (e.g. map 0–100 → 0–10) for prompts instead of recalculating only from current layer.

### Consistency

- [ ] Remove or refactor the **duplicate** formulas in `LayRunaCafeViewModel.calculateFluencyLevel()` and `HomeDashboardView.fluencyScore` so both use the **stored** fluency (or the single `FluencyService` output).

---

## Can You Add This Pre-Launch?

Yes. This is a small, well-scoped change:

- Reuses **existing** tables and sync flow (`user_progress`, `layer_progress`, ProgressService).
- One new formula, one place to store it, one place to show it.
- Snapshots are optional; you can ship with only “current fluency” first and add history later.

Suggested order:

1. Add columns (or table) in Supabase.
2. Implement `FluencyService` and call it from ProgressService after each relevant save; write result to DB.
3. Load fluency in `loadProgress()` and expose in cache.
4. Add one Fluency display (Profile or Home).
5. Optionally add snapshots and a simple trend UI.

That gives you a single, maintainable “fluency” metric for PoC and future paywall/analytics.
