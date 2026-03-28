# Anam + Supabase — what to verify (no secrets in screenshots)

Use this so **LayRuna’s programmed Sofia persona** (from `personaConfig` → Anam session) matches what’s **actually deployed**.  
**Do not** paste API keys, JWTs, or session tokens in chat or tickets — only confirm names, shapes, and HTTP status codes.

---

## 1. Same Supabase project as the app

| Check | Where |
|--------|--------|
| **Project URL** | Dashboard URL: `https://supabase.com/dashboard/project/<project-ref>` |
| **Matches Xcode** | `Secrets.xcconfig` → `SUPABASE_URL` must be `https://<project-ref>.supabase.co` (same ref). |
| **Matches anon key** | `SUPABASE_ANON_KEY` must be from **this** project (Settings → API → anon public). |

**If the ref or URL differs**, the app calls a different project than where you set `ANAM_API_KEY` → tokens/avatars will never line up.

---

## 2. Edge function deployed

| Check | Where |
|--------|--------|
| **Function exists** | **Edge Functions** → list includes **`anam-session-token`**. |
| **Recently deployed** | After changing **secrets** or **function code**, run `supabase functions deploy anam-session-token --no-verify-jwt` so the **bundle** matches your repo. |

Secrets are read at **runtime**; you don’t always need redeploy after **only** changing a secret — but you **do** need redeploy after changing `index.ts`.

---

## 3. Edge Function secrets (names + what they must be)

Open **Project Settings → Edge Functions → Secrets** (or CLI `supabase secrets list` — values hidden).

| Secret name | Required? | What it must be |
|-------------|-----------|------------------|
| **`ANAM_API_KEY`** | **Yes** | The **full** Anam API key string from the Anam dashboard (often `uuid-like:base64…` — **not** `sk-…`, **not** a bare UUID). Must be the key that succeeds with `curl` to `GET https://api.anam.ai/v1/avatars`. |
| **`ANAM_AVATAR_ID`** | Optional* | A UUID that appears in **`data[].id`** from that same `GET /v1/avatars` call. *Optional if `LayRunaConfig.sofiaAnamAvatarId` is set in the app (body wins first). |
| **`ANAM_DEFAULT_LLM_ID`** | Optional | Only if Anam requires `llmId` in `personaConfig` for your org; get id from Anam dashboard/docs. |

**We do not need to “see” the secret values** — only that **the names exist** and you’ve double-checked the key with `GET /v1/avatars` locally.

---

## 4. Logs (what to look at — safe to share)

**Edge Functions → `anam-session-token` → Logs**

- After opening the Café, you should see invocations.
- Look for: `anam-session-token: calling Anam with avatarId (first 8 chars): …`
- **HTTP 400** `avatar_id_required` → no avatar resolved (fix body + secret + TS default).
- **HTTP 500** from Anam → often wrong/expired key, wrong avatar for key, or missing `llmId` (try `ANAM_DEFAULT_LLM_ID`).

Redact any line that might contain a full token.

---

## 5. Quick curl test (same project as the app)

Replace host and keys with **your** project (anon key is safe to use only on your machine):

```bash
curl -sS -w "\nHTTP %{http_code}\n" -X POST \
  'https://<PROJECT_REF>.functions.supabase.co/anam-session-token' \
  -H 'apikey: <SUPABASE_ANON_KEY>' \
  -H 'Authorization: Bearer <SUPABASE_ANON_KEY>' \
  -H 'Content-Type: application/json' \
  -d '{"tutorId":"sofia","targetLanguage":"es-ES","baseLanguage":"en-US","userName":"Test","layerCode":"1a","layerWords":[],"sessionType":"cafe"}'
```

- **200** + JSON containing a session token field → Edge + `ANAM_API_KEY` + avatar are **likely** OK for Anam’s API.
- **500** + `ANAM_API_KEY not configured` → secret missing on **this** project.
- **400** + `avatar_id_required` → set `ANAM_AVATAR_ID` or send `avatarId` from app.

---

## 6. What screenshots help (optional)

Useful **without** exposing secrets:

1. **Edge Functions** list showing **`anam-session-token`** exists.  
2. **Secrets** screen showing **only the key names** `ANAM_API_KEY`, `ANAM_AVATAR_ID` (blur values).  
3. **Logs** tail with **response status** lines (no full JSON body if it contains tokens).

---

## 7. Your “lesson programming” lives in two places

- **LayRuna edge function** builds **`systemPrompt`** (and languages, vocab) in `personaConfig` — that’s what we deploy from **`supabase/functions/anam-session-token/index.ts`**.  
- **Anam dashboard** (persona / LLM / tools) may add more; that still requires the **same** `ANAM_API_KEY` and a valid **session token** from this function.

So “correct information deployed” = **correct Supabase project** + **secrets** + **deployed `index.ts`** + **avatar id valid for that key**.
