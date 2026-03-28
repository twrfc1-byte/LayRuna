# `anam-session-token` — fix `ANAM_API_KEY not configured`

That **HTTP 500** means the Edge Function is deployed, but **Supabase does not have the secret** `ANAM_API_KEY` for your project.

## 1. Get your Anam API key

- Sign in at [Anam](https://anam.ai) (or your Anam dashboard).
- Create or copy an **API key** (often looks like `sk_...`).

Do **not** put this key in the iOS app — only in Supabase (server-side).

## 2. Set the secret on Supabase

### Option A — Supabase CLI (recommended)

From a machine with the [Supabase CLI](https://supabase.com/docs/guides/cli) installed, in your project folder (or any folder after login):

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
```

`YOUR_PROJECT_REF` is in the Supabase URL: `https://app.supabase.com/project/<project-ref>`.

Then:

```bash
supabase secrets set ANAM_API_KEY=sk_your_actual_key_here
```

No spaces around `=`. If the key has special characters, use quotes:

```bash
supabase secrets set ANAM_API_KEY='sk_...'
```

### Option B — Dashboard

1. Open **Supabase Dashboard** → your project.  
2. Go to **Project Settings** → **Edge Functions** (or **Functions** → **Secrets**, depending on UI version).  
3. Add a secret named exactly: **`ANAM_API_KEY`**  
4. Paste your Anam API key as the value → Save.

## 3. Redeploy (usually not required)

Secrets are read when the function runs. If it still fails after a few minutes, redeploy:

```bash
supabase functions deploy anam-session-token
```

## 4. “Key is in Dashboard” but still 500 / `ANAM_API_KEY not configured`

Check these in order:

| Issue | What to do |
|--------|------------|
| **Wrong place** | Secret must be under **Project Settings → Edge Functions → Secrets** (not only “API keys”, not Vault-only). |
| **Wrong name** | Name must be exactly **`ANAM_API_KEY`** (all caps, underscore). `anam_api_key` or `ANAM-API-KEY` will **not** work. |
| **Wrong project** | URL must match: `https://<ref>.functions.supabase.co/...` — secrets are **per project**. Open the project whose **ref** matches your app’s `SUPABASE_URL`. |
| **Empty value** | If the value was pasted wrong, the secret can exist but be **empty** — delete and add again. |
| **CLI vs Dashboard** | If you use CLI: `supabase link --project-ref <ref>` must be the **same** project, then `supabase secrets set ANAM_API_KEY=...`. |

After changing secrets, **redeploy** once so you’re sure the latest function bundle is live:

`supabase functions deploy anam-session-token`

Then open **Edge Functions → anam-session-token → Invocations** and read the **response body**. After the next deploy, a missing vs empty key returns a **`detail`** field in JSON to tell which case it is.

## 5. Verify

```bash
curl -sS -X POST 'https://YOUR_PROJECT.functions.supabase.co/anam-session-token' \
  -H 'apikey: YOUR_ANON_KEY' \
  -H 'Authorization: Bearer YOUR_ANON_KEY' \
  -H 'Content-Type: application/json' \
  -d '{}'
```

You should get **200** and JSON containing a session token — **not** `ANAM_API_KEY not configured`.

## 6. iOS app

`LayRunaConfig.anamAPIKey` is a **placeholder** for local reference only. The app **never** sends the real key; it only calls your Supabase function, which uses `ANAM_API_KEY` on the server.
