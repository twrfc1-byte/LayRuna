# LayRuna roadmap

From the product council of 2 Oct 2026 (code audit plus five advisors and peer review).

North-star metric: **Café conversations completed per learner per week.**

## 0. Now: iOS live tutor (Sofia)
- [x] Web live tutor working (waiting screen, real speech-end timing, 3:2 box)
- [x] iOS: launch screen light logo (3x asset)
- [x] iOS: Classroom/Café layout no longer pushed off screen
- [x] iOS: voice from the same `elevenlabs-tts` server function as web (PCM for Anam)
- [x] iOS: removed the stream-reattach "repair" that cut the audio
- [x] iOS: if live fails, show the new tutor's picture with her voice (never the old 3D tutor)
- [x] iOS: Café mic works alongside the live tutor (mixable audio session); tapping the mic interrupts the tutor
- [ ] iOS: confirm on device that the video moves, voice and lips are in sync, and the speech-end timing is right (send the Xcode "Live tutor" log lines)
- [ ] Decision gate: if the iOS live tutor isn't solid within 5 working days, ship Premium video as web-only for now
- [ ] Commit the iOS live-tutor work once it's verified on device

## 1. Stop the bleeding (weeks 1–2) — end-game phase 1 in progress
- [x] Café completion = all stages + key phrases (server `cafe_turn` returns `keyPhrases` / `keySaid`)
- [x] `speech-token` function for Azure Speech (needs the Azure account + secrets)
- [ ] Progress per language pair (needs the database schema dumped into the repo first)
- [x] App Store purchases verified on the server (`verify-purchase`: Apple signature check) and stored in `profiles.store_tier`, separate from promo grants; the iOS app syncs them on every entitlement refresh (deploy + migration pending)
- [x] Shared guard on every edge function: sign-in, effective tier, Layer 2+ = Pro (soft until `ENFORCE_TIERS=1`), daily fair-use limits in the database (deploy + migration pending)
- [x] Removed the legacy `chat` mode (open GPT proxy); web no longer calls it
- [ ] Add crash reporting and analytics (Sentry plus PostHog) to iOS and web
- [ ] iOS lesson: stop the 30 s timeout falling back to the legacy lesson (prefetch or wait for the AI plan; pre-generate plans)
- [ ] Hide languages without verified decks (Dutch); fix placement for ru, ar and hi

## 2. Keys out of the iOS app (weeks 2–4)
- [x] Whisper (speech-to-text) now goes through `ai-tutor` transcribe on the server (no app key)
- [ ] Move the remaining direct OpenAI calls to edge functions, one feature at a time: café fallback, translation, story, study tips, weekly report, placement, DALL·E
- [ ] Stop logging the ElevenLabs key prefix; drop the voice-list call that uses the embedded key
- [ ] Ship a forced-update prompt, then rotate the OpenAI and ElevenLabs keys
- [ ] Put the full database schema and RLS (row-level security) into `supabase/migrations`
- [ ] Add tests for scoring, gating and grounding

## 3. Honest learning core (weeks 4–6)
- [x] Server transcription no longer primed with the expected answer (score floors are removed in the phase-3 rebuild)
- [ ] Remove the generous score floors from speaking scores
- [ ] Use one shared FSRS spaced-repetition queue for iOS and web
- [ ] Store progress per language pair, with a migration that keeps existing history
- [ ] Buy real pronunciation scoring (Azure Pronunciation Assessment)

## 4. Revenue (weeks 4–7)
- [ ] Web checkout (Stripe) designed within App Store rule 3.1.1, plus App Store Server Notifications
- [ ] Measure the live-video cost per session before promoting it
- [ ] Add promo-code redemption to iOS only if it complies with Apple's rules

## 5. Compliance
- [ ] GDPR: consent for voice and video sent to OpenAI, ElevenLabs and Anam; data processing agreements; a retention policy; data export (currently a TODO in Settings)
- [ ] Age gating for family use

## 6. Grow the moat (after 1–4)
- [ ] First five minutes: a free Café role-play in the first session; plain step names (Learn → Practice → Real conversation)
- [ ] Café "missions" with shareable clips
- [ ] Learning-outcome check-ins (CEFR-style) to show that learners improve
- [ ] Under-served language pairs (e.g. Spanish→Japanese), then B2B and family plans
- [ ] Social features: referrals and "challenge a friend"
- [ ] Live-tutor avatars for George, Kayla, Claudia and Fred, plus a café version of Sofia

## Deferred
Game parity, leaderboards, more tutor personalities, and refactoring large files only when we need to change them.
