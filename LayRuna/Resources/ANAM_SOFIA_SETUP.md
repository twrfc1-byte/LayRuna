# Sofia (Anam) — “new tutor” video face

The **Anam** integration is a **video avatar** that replaces the **3D SceneKit** Sofia only when all of the following are true. If any step is missing, you’ll still see the **old 3D tutor** (or an empty/web error state).

**Pivot (current):** `AnamPlayer.html` uses `createClient(sessionToken)` and `streamToVideoElement("video")`. With **`LayRunaConfig.cafeForceElevenLabsSpeechOnly = false`** (default), tutor lines use **Anam `talk()`** when the JS session is ready so **voice and behavior stay on your Anam session** (persona + `systemPrompt` from the edge function). **ElevenLabs** is used only as fallback (WebView missing, stream error, or session not ready in time). Set **`cafeForceElevenLabsSpeechOnly = true`** if you need device-speaker audio only while debugging iOS WebRTC.

### ⚠️ Anam API key format (Terminal / Supabase)

Anam’s key is usually a **single long string** (often looks like `xxxx-xxxx-...:Base64...`), **not** `sk-...` and **not** a bare UUID.

```bash
export ANAM_API_KEY='paste_the_full_key_from_anam_dashboard_here'
curl -sS 'https://api.anam.ai/v1/avatars?page=1&perPage=50' \
  -H "Authorization: Bearer ${ANAM_API_KEY}"
```

Put that **exact same string** in Supabase secret **`ANAM_API_KEY`**. If you ever paste a key in chat or a ticket, **revoke it in Anam** and create a new one.

### ⚠️ Avatar ID (must match your Anam account)

If Xcode shows:

`details=…Avatar with id … does not exist`

That UUID is **not** in `GET /v1/avatars` for your key (wrong id, or id from docs / another account). The dashboard may **not** show a menu labeled “Avatars” — use one of these:

#### A) List avatars via API (recommended)

Use the **same** key as Supabase `ANAM_API_KEY` (see key format above).

```bash
curl -sS 'https://api.anam.ai/v1/avatars?page=1&perPage=50' \
  -H "Authorization: Bearer ${ANAM_API_KEY}"
```

Each object in `data` has an **`id`** (UUID). Pick one, then:

- `supabase secrets set ANAM_AVATAR_ID=<uuid>` and redeploy `anam-session-token`, **or**
- `LayRunaConfig.sofiaAnamAvatarId = "<uuid>"` in Xcode.

With `jq`: `... | jq '.data[] | {id, displayName}'`

#### B) Anam Lab / Personas

Log in at **[lab.anam.ai](https://lab.anam.ai)** (or **Personas** in the product). When you **choose an avatar** for a persona, the UUID may appear in devtools → Network, or you can still use **API (A)** to list valid ids.

#### C) Avatar gallery (docs / marketing)

Search **“Anam avatar gallery”** on [anam.ai](https://anam.ai) → many entries include a copyable **avatar id**.

Do **not** use random example UUIDs from the internet — they will 500.

### iOS: `talk()` vs WebRTC peer

If the console shows **`sendTalkCommand: peer connection is null`**, Swift called **`talk()`** before the Anam SDK’s **RTCPeerConnection** was ready. **`AnamPlayer.html`** waits for the **`<video>` `playing`** event (or **5s** fallback) plus a short cushion **before** posting **`ready`**, so **`talk()`** runs after **`play()`** and peer setup. There can be a **few seconds** of silence before the first line while that finishes.

### iOS: ElevenLabs vs Anam WebRTC (real device)

Starting **ElevenLabs** while the WebView is still starting **WebRTC** can abort **`video.play()`** (`AbortError`). Ordering is: **`streamToVideoElement` → `play()` → tap listeners → wait for peer/`playing` → `ready` → Swift `talk()`**.

### Simulator vs real device (video)

**iOS Simulator** often logs `AppleAVD` / `MDNS` errors and can take **30–60+ seconds** (or never) for `streamToVideoElement`. If Xcode shows **`session not ready in time`**, increase **`LayRunaConfig.anamSessionReadyTimeoutSeconds`** (default **60s**) and **test on a physical iPhone** for reliable WebRTC video.

**Real device gotcha (fixed in current `AnamPlayer.html`):** Do not **`await video.play()`** before posting the `ready` bridge message. If Swift times out and **ElevenLabs** activates `AVAudioSession` first, WebKit can **abort** that `play()` with `AbortError`, and `ready` only arrived *after* the fallback — so you saw café background, ElevenLabs voice, and `w=0 h=0` forever. The page now **fires `play()` without blocking** the `ready` path, and the café enables **`.mixWithOthers`** while Anam’s web view is active so fallback TTS is less likely to stomp WebRTC.

**`peer connection is null` on `talk()`:** The SDK can report stream attached before the PC used for `talk()` exists. The HTML now (1) waits in **parallel** for a **playing** window (~22s + cushion) and for **`videoWidth`/`videoHeight` > 0** (up to ~45s), (2) applies a **final cushion** before `ready`, and (3) **retries `client.talk`** with backoff when the error mentions a null peer. **`LayRunaConfig.anamSessionReadyTimeoutSeconds`** should stay **above** that combined wait (default **90s**).

---

## 1. In the app (who sees Anam?)

| Requirement | Details |
|-------------|--------|
| **Tutor** | Must be **Sofia** — personality id **`friendly`**. Other tutors always use SceneKit. |
| **Flag** | `useAnamAvatar = true` in `LayRunaCafeView` (developer toggle). |
| **Where** | **Practice Café** avatar strip only — not the deck tutor lesson screen unless wired separately. |

**Check:** Home / Settings → pick tutor **Sofia**, then open the **Café**.

## 2. Supabase (session token)

Anam needs a **short-lived session token** from your backend. The app calls:

`POST https://<project>.functions.supabase.co/anam-session-token`

with the **anon** key (same as the rest of the app).

You must:

1. **Deploy** the edge function from this repo: `supabase/functions/anam-session-token/`
2. Set the secret: **`ANAM_API_KEY`** = your key from [Anam](https://anam.ai) (Dashboard → API):

   ```bash
   supabase secrets set ANAM_API_KEY=sk_...
   ```

3. **Test** with curl (see `supabase/SUPABASE_SETUP.md`). A **404** means the function was never deployed. **500** + `ANAM_API_KEY not configured` means the secret is missing.

## 3. Xcode console (what to look for)

After opening the Café with Sofia:

| Log | Meaning |
|-----|--------|
| `Anam video metrics: sdk_import_ok:` | Shows which **@anam-ai/js-sdk** URL loaded (pinned versions tried first). |
| `Anam video metrics: startAnamSession: tokenLength=N` | Token length only (secret never printed). |
| `Anam web error: [step_streamToVideoElement] \| ...` | **Rich error** — look for `status`, `body`, `message`, `stack` (real cause vs generic ClientError). |
| `✅ Anam: session ready` | JS connected; video should show. |
| `❌ Anam session token HTTP 404` | Edge function not deployed or wrong URL. |
| `❌ Anam session token HTTP 401/403` | Bad anon key or auth on the function. |
| `Anam web error: ...` | Other JS/SDK steps (`step_createClient`, `step_talk`, etc.). |
| `❌ Anam: AnamPlayer.html missing from app bundle` | HTML not copied into the app target. |
| Logs show **`8s + 800ms`** / **`posting_ready_after_peer_window`** but not **`pre_ready_wait parallel`** or **`LAYRUNA_ANAM_HTML rev=`** | **Stale app bundle** — Xcode did not embed the latest `AnamPlayer.html`. **Product → Clean Build Folder**, **delete the app** from the device/simulator, **Build & Run** again. On launch you should see **`✅ Anam: AnamPlayer.html bundle revision … OK`**. |
| `Anam WKWebView navigation failed` | Network / ATS / blocked load. |

## 4. Common “I don’t see her” causes

1. **Wrong tutor** — only **Sofia / friendly** shows Anam.
2. **Edge function not deployed** — token fetch fails; check logs above.
3. **No `ANAM_API_KEY`** on Supabase — function returns 500.
4. **`AnamPlayer.html` not in the app bundle** — verify under **Build Phases → Copy Bundle Resources** (folder-sync projects usually include `LayRuna/Resources/` automatically).
5. **Anam API URL or response shape changed** — token not found in JSON; check printed response snippet in Xcode.
6. **Play button / black video** — On iOS, WebRTC video often **won’t start** until there is a **real tap** on the web view. **Tap once** on the tutor area; you should see `✅ Anam: video started after user gesture` in Xcode. **Hit testing must be enabled** on `AnamAvatarView` (it is in code).
7. **Camera/mic permission** — If iOS shows a system prompt, allow it; `Info.plist` includes usage strings for the tutor video path.

## 5. Turning Anam off

Set **`useAnamAvatar = false`** in `LayRunaCafeView` to use the **original 3D avatar** for everyone (no code removal required).
