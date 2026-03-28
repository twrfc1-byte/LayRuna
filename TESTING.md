# LayRuna – Stabilization & Testing Checklist

Use this list to verify main flows before release. Check off each item as you test.

---

## Before you start

- [ ] **Secrets.xcconfig** is in the project root (same folder as `LayRuna.xcodeproj`) with your `SUPABASE_ANON_KEY`.
- [ ] **Clean build**: Product → Clean Build Folder (⇧⌘K), then Build (⌘B).
- [ ] **Console visible**: View → Debug Area → Activate Console (⇧⌘C) so you can see logs and errors.

---

## 1. Launch & auth

- [ ] **Cold start**: Force-quit app, open again. Splash appears, then either auth screen or main app.
- [ ] **Sign in (email)**: Enter email + password → Sign In. No “Supabase API key not set” or “No API Key found”. Lands on onboarding or main app.
- [ ] **Sign in with Apple**: Tap “Sign in with Apple”. Completes without crash; lands on onboarding or main app.
- [ ] **Sign out**: Profile (or Settings) → Sign Out. Returns to auth screen. Sign back in works.
- [ ] **Forgot password**: Tap “Forgot password?” → email sent (check inbox). Reset link opens app and shows reset sheet (if configured).

---

## 2. Onboarding (new user)

- [ ] **First-time flow**: Sign up or sign in as new user. Onboarding / placement flow appears (language, avatar, placement if applicable).
- [ ] **Complete onboarding**: Finish all steps. `hasCompletedPlacement` is set; app shows main tab (Home).

---

## 3. Home & navigation

- [ ] **Tabs**: Home, Decks, Study, Café, Profile all switch without crash.
- [ ] **Home content**: Dashboard loads; “What’s next” or cards visible. No blank screen.
- [ ] **Notifications**: Any tab-switch notifications (e.g. “Go to Decks”) work.

---

## 4. Decks & layers

- [ ] **Deck list**: Layers/decks load. Locked layers show lock; unlocked show correctly.
- [ ] **Unlock order**: Only layers that should be unlocked (e.g. after 90% + café) are tappable.
- [ ] **Tap layer**: Opens study or layer detail as expected (no crash).

---

## 5. Study (deck study)

- [ ] **Start study**: Pick a layer, start study. Cards appear; you can flip/answer.
- [ ] **Progress**: Completing cards updates progress. Layer completion (e.g. 90%) matches UI.
- [ ] **Exit and return**: Progress persists; resuming works.

---

## 6. Café

- [ ] **Unlock**: Café is locked until required progress; message is clear. After unlock, Café opens.
- [ ] **Session start**: Open Café (from tab or from a layer). Vocabulary loads; welcome message and tutor appear. No crash.
- [ ] **Audio**: Tap to speak or use voice. Recording starts; tutor responds with TTS. No “Audio player failed to start” in console (or one retry then success).
- [ ] **Progress this session**: Use some words (e.g. 10 of 50). Progress shows **X/Y** for **this session** (e.g. 10/50). Do **not** use last ~29 words.
- [ ] **Not “all completed”**: With 29 words left, UI must **not** show “Complete” or 100%. Only when you use 90%+ this session should it show complete.
- [ ] **Vocabulary tray**: Open tray; word list shows. Used words (this session or ever) indicated correctly.
- [ ] **Exit**: Close Café. Next open: progress resets to 0/X for the new session; completion state is for the new session only.

---

## 7. Games

- [ ] **Games hub**: Open from Home or Study. Game list or tiles load.
- [ ] **Start a game**: e.g. Speed Round, Flash Match, Listening, Scenario. Game starts without crash.
- [ ] **Play one round**: Complete or exit. No crash; return to list or home works.

---

## 8. Profile & settings

- [ ] **Profile**: Shows user info (email/Apple). Sign out works.
- [ ] **Settings**: Open Settings. Language, theme, or other options load. Changing language (if available) updates UI.
- [ ] **Change password**: If implemented, flow completes without crash.

---

## 9. Console & stability

- [ ] **No repeated errors**: During the above flows, console has no **repeating** crash or error (single retries/logs are OK).
- [ ] **Auth errors**: No “No API Key found” or “Supabase API key not set” when signed in.
- [ ] **Audio**: Any “Audio player failed to start” is rare and followed by retry or fallback; TTS still plays.

---

## Quick reference – what we fixed recently

| Area            | Fix |
|-----------------|-----|
| Config          | API keys from `GeneratedSecrets.swift` (Run Script from `Secrets.xcconfig`). |
| Café completion | Session state resets when opening Café (deck or layer). “Complete” and per-layer completion use **this session** only. |
| Audio playback  | Audio session activated before `play()`; retry once if `play()` fails. |

---

## If something fails

1. **Note the flow** (e.g. “Café → first voice reply”).
2. **Copy the console** error or last 10 lines around the failure.
3. **Repro steps**: e.g. “Open Café → tap mic → say one word → tutor reply.”
4. Share flow + console + steps for a targeted fix.
