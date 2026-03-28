# Café tutor — diagnostic checklist

Use this when **the tutor seems dead** (no voice, no messages, or Anam black screen).

## 1. Is the Practice Café allowed to run?

`CafeLockHelper.isCafeUnlocked` must be `true` (at least one layer at **≥90%** progress in `UserDefaults`).

- **Symptom:** Log shows `☕ Café is locked - not starting session` and no vocabulary / greeting.
- **Fix:** Study any layer to 90%+ so the café unlocks.

## 2. Is the tutor Sofia (Anam path)?

Anam video + `talk()` only applies when:

- `LayRunaCafeView.useAnamAvatar == true`, and  
- `UserSession.activeTutor.id == "friendly"` (Sofia).

Other tutors use **SceneKit** + **ElevenLabs** only.

- **Symptom:** Wrong tutor selected in Settings / Home.

## 3. Anam race (fixed in code): speech before JS is ready

Previously, the **welcome** could run **before** `window.anamTalk` existed → **silent tutor**.

- **Fix:** `AnamPassthroughBridge` now **queues** lines until the HTML posts `ready`, then plays them.
- **Logs:** `⏳ Anam: voice queued...` then `✅ Anam: session ready — playing N queued line(s)`.

## 4. Supabase `anam-session-token`

- Function name must be **`anam-session-token`** (not `ANAM_API_KEY`).
- Secret **`ANAM_API_KEY`** in **Edge Functions → Secrets**.
- Deploy: `supabase functions deploy anam-session-token`

- **Symptom:** `❌ Anam session token HTTP 500/404` in Xcode.

## 5. Anam API / SDK errors

- **Symptom:** `Anam web error: ...` in Xcode (token, persona, `talk` API, WebRTC).
- Check [Anam dashboard](https://anam.ai) (API key, billing, avatar id).
- Optional secret: `ANAM_DEFAULT_LLM_ID` if your project requires `llmId` in `personaConfig`.

## 6. OpenAI / LayRuna AI (greeting & replies)

Text still comes from **`LayRunaAIService.chat`** (except fallbacks).

- **Symptom:** `⚠️ AI call failed` — user sees weak fallback text; if Anam works, **voice** can still play that text via `talk()`.

## 7. Café speech: Anam vs ElevenLabs

- **`LayRunaConfig.cafeForceElevenLabsSpeechOnly == false`** (default): **Anam `talk()`** when the WebView session is ready; **ElevenLabs** only on fallback paths.  
- **`true`:** **ElevenLabs only** (speaker workaround).

- **Symptom:** Chat works, **no Anam sound** → stream may not be `ready`; check `Anam web error:` in Xcode; verify Supabase per **`supabase/ANAM_SUPABASE_VERIFICATION.md`**. You may hear **ElevenLabs** if fallback ran.  
- **Symptom:** **No sound at all** → check **`ELEVENLABS_API_KEY`**, mute switch, and whether both Anam and EL paths failed in logs.

**Debug build:** WKWebView is **`isInspectable`** — on Mac, **Safari → Develop →** your simulator/device → **LayRuna** → inspect console for Anam/network errors.

## 8. Audio session / device

- Conflicts show as `Session activation failed` in logs. Try without other apps using the mic, or restart the device.

## 9. Quick log sequence (healthy Anam café)

1. `🎭 Loaded personality: friendly → Sofia`
2. `configureAnamVoiceMode` / vocabulary load
3. `☕ Café Session #N - Generating greeting...`
4. `✅ AI responded: ...`
5. `⏳ Anam: voice queued...` **or** `🔊 Anam: talk dispatched`
6. `✅ Anam: session ready`
7. `✅ Anam: session ready — playing N queued line(s)` (if anything was queued)

If step 6 never appears, focus on **token**, **HTML**, **WebView**, and **Anam SDK** errors in the console.

## 10. What to send if it’s still broken

Screenshots are optional; **Xcode console text** is usually enough:

1. Lines from **`📡 Anam: POST`** through **`Anam web error:`** (if any).  
2. Whether you see **`⚠️ Anam: stream failed earlier — using ElevenLabs`** (means video path failed but voice may still work).  
3. Confirm **`ANAM_API_KEY`** in Supabase is the **same full key** that works with `curl` to `GET /v1/avatars` (see `ANAM_SOFIA_SETUP.md`).
