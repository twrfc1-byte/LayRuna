# Supabase setup (LayRuna)

We **cannot** access your Supabase project from Cursor or this repo. Use this checklist on [supabase.com](https://supabase.com) (your project) or the [Supabase CLI](https://supabase.com/docs/guides/cli).

---

## 1. `tutor_memory` table (Café / tutor personalization)

If Café features fail to save “what the tutor learned,” or you see Postgrest errors for `tutor_memory`, create the table and RLS:

1. **Dashboard → SQL Editor**, paste and run:
   - `supabase/migrations/20260226120000_create_tutor_memory.sql`

   **Or** from a machine with CLI, in the project root:

   ```bash
   supabase link --project-ref YOUR_PROJECT_REF
   supabase db push
   ```

2. Confirm **Table Editor → `tutor_memory`** exists and **RLS** is enabled.

3. Sign in to the app, use the Café once, then check **Table Editor** for a row with your `user_id`.

**If you see** `new row violates row-level security policy for table "tutor_memory"` **in Xcode:**  
RLS requires `user_id = auth.uid()`. The app now upserts using the **Supabase Auth session’s user id** (not a temporary device id). Ensure you’re on a build that includes that fix, and that the user is signed in when tutor memory sync runs.

---

## 2. Edge function `anam-session-token` (Anam session + Sofia video/voice)

This is **only** needed if you use the **Anam** WebView avatar (Sofia). It is **not** required for the normal SceneKit tutor or tutor memory.

**Verification checklist (what to confirm in Dashboard — no secret values needed):** see **`supabase/ANAM_SUPABASE_VERIFICATION.md`**.

1. **Deploy the function**

   ```bash
   cd /path/to/LayRuna   # folder containing supabase/
   supabase functions deploy anam-session-token --no-verify-jwt
   ```

   (`--no-verify-jwt` is optional depending on how you invoke; the app sends anon + `Authorization: Bearer <anon>` like other client calls.)

2. **Request body from the app** — The function expects JSON (from `AnamSessionTokenService`) with `tutorId`, `targetLanguage`, `baseLanguage`, `userName`, `layerCode`, `layerWords`, `sessionType`, optional `avatarId`. The edge function builds `personaConfig` (`systemPrompt`, `languageCode`, `enableAudioPassthrough`, etc.) for Anam’s `/v1/auth/session-token` API.

3. **Optional: default LLM id** — If Anam requires an `llmId` in `personaConfig`, set:

   ```bash
   supabase secrets set ANAM_DEFAULT_LLM_ID=<id_from_anam_dashboard>
   ```

4. **Secret: Anam avatar UUID** (`ANAM_AVATAR_ID`) — same UUID as in the Anam dashboard for **your** account (see `LayRuna/Resources/ANAM_SOFIA_SETUP.md`). Required if the app leaves `LayRunaConfig.sofiaAnamAvatarId` empty.

   ```bash
   supabase secrets set ANAM_AVATAR_ID=<uuid_from_anam_dashboard>
   ```

5. **Secret: Anam API key** (server-side only — never put this in the iOS app)

   **If you see `{"error":"ANAM_API_KEY not configured"}` with HTTP 500**, the function is deployed but this secret is missing. Set it:

   ```bash
   supabase login
   supabase link --project-ref YOUR_PROJECT_REF
   supabase secrets set ANAM_API_KEY='paste_full_anam_key_from_dashboard'
   ```

   Or in **Dashboard → Project Settings → Edge Functions → Secrets**, add **`ANAM_API_KEY`**.

   See `supabase/functions/anam-session-token/README.md` for step-by-step troubleshooting.

6. **Test** (replace URL with your project’s functions URL):

   ```bash
   curl -sS -X POST 'https://YOUR_PROJECT.functions.supabase.co/anam-session-token' \
     -H 'apikey: YOUR_ANON_KEY' \
     -H 'Authorization: Bearer YOUR_ANON_KEY' \
     -H 'Content-Type: application/json' \
     -d '{}'
   ```

   You should get JSON from Anam (e.g. a session token field). If you see `ANAM_API_KEY not configured`, set the secret again.

---

## 3. Quick health checks in Dashboard

| Check | Where |
|--------|--------|
| Auth works | Authentication → Users |
| `profiles` row per user | Table Editor → `profiles` |
| Tutor memory sync | Table Editor → `tutor_memory` after using Café |
| Edge function logs | Edge Functions → `anam-session-token` → Logs |

---

## 4. “No tutor” in the UI — what it usually means

- **SceneKit / ReadyPlayerMe avatar:** driven by the app bundle + tutor selection; **no** extra Supabase table.
- **Tutor memory / personalization:** needs **`tutor_memory`** (section 1).
- **Anam video face:** needs **`anam-session-token`** deployed + **`ANAM_API_KEY`** (section 2).

If something still fails, copy the **Xcode console** line or **Supabase Logs** error text — that pinpoints missing tables vs RLS vs edge function.
