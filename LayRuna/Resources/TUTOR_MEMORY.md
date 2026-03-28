# Tutor Memory – Per-User Review

The tutor stores what it learns about each user in **Supabase** so it can personalize the Café and feel continuous across sessions.

## Table: `tutor_memory`

**Create this table in your Supabase project** if it does not exist yet: run the migration  
`supabase/migrations/20260226120000_create_tutor_memory.sql` (see repo `supabase/SUPABASE_SETUP.md`).

- **Primary key / conflict:** `user_id` (UUID string of the signed-in user).
- **Columns:**  
  `user_id`, `student_name`, `interests` (array), `occupation`, `learning_goals` (array), `weak_areas` (array), `strong_areas` (array), `personal_notes` (JSON string – e.g. `last_session_mood`, `next_time_hint`, `hate_interruptions`), `session_count`, `last_session_date`, `last_session_summary`, `preferred_topics` (array), `conversation_highlights` (array), `family_info`, `location`, `updated_at`.

## How to review memory for a specific user

### Option 1: Supabase Dashboard

1. Open your Supabase project → **Table Editor**.
2. Open the **tutor_memory** table.
3. Find the row where `user_id` = the user’s UUID (e.g. from Auth or your app’s user id).
4. Inspect columns to see what the tutor has stored (name, interests, goals, session summary, personal_notes, etc.).

### Option 2: SQL (Supabase SQL Editor)

```sql
-- Replace with the actual user UUID
SELECT *
FROM tutor_memory
WHERE user_id = 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx';
```

To list all users with tutor memory:

```sql
SELECT user_id, student_name, session_count, last_session_date, updated_at
FROM tutor_memory
ORDER BY updated_at DESC;
```

### Option 3: In the app (current user only)

- **Settings → Data & Privacy → View Tutor Memory**  
  Shows a read-only summary of `TutorMemoryService.shared.memory` for the currently signed-in user (same data that syncs to `tutor_memory` for that `user_id`).

## How the tutor uses this

- **Café system prompt** (e.g. `EnhancedCafePromptBuilder.buildPersonalContext`) injects: name, interests, occupation, goals, weak/strong areas, last session summary, and from `personal_notes`: `last_session_mood`, `next_time_hint`, and any other keys (e.g. `hate_interruptions`).
- **Elicitation / corrections** use interests, weak areas, and learning profile so the tutor teaches and adapts instead of “just chatting.”
- **Teaching vs chat:** The prompt instructs the tutor to include at least one small teaching moment per turn (recast, check understanding, or use a target word/structure).

## Coding the tutor to feel like teaching

- **Already in prompt:** “TEACHING, NOT JUST CHAT” block; learning profile (style, correction preference); mistake patterns; vocabulary elicitation; session mood/hint from `personal_notes`.
- **To reinforce teaching:** Ensure `personal_notes` and `last_session_summary` are written when the user ends a Café session (e.g. mood and next-time hint). Use `TutorMemoryService.setLastSessionMood` / `setNextTimeHint` and `setSessionSummary` so the next session prompt includes them.
