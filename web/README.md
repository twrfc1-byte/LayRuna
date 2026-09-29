# LayRuna Web

The browser version of LayRuna. It is built with Vite, React and TypeScript, and connects to the same Supabase project, the same accounts and the same content as the iOS app.

```bash
cd web
npm install
npm run dev        # http://localhost:5173
```

`web/.env` holds `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`. These are the public anon values from `Secrets.xcconfig`. The file is git-ignored; see `.env.example`.

> **iCloud:** `node_modules` is a symlink to `node_modules.nosync` so iCloud doesn't sync dependencies. To recreate it:
> `mkdir node_modules.nosync && ln -s node_modules.nosync node_modules`

## Any language → any language

- **Language pairs come from Supabase.** The app reads which `decks.base_language → decks.language_code` pairs exist, so onboarding and Settings only offer pairs that have content. Today there are 23:
  - English → 12 languages
  - Spanish → English
  - Catalan, French, German, Italian or Portuguese → English or Spanish

  Adding decks for a new pair makes it appear automatically.
- **The interface language follows the learner's base language**, as on iOS. It uses the iOS `strings_{lang}.json` files in 10 languages, with the same `{placeholder}` convention and English fallback. Web-only strings live in `src/i18n/web.ts`.
- **Language names** are shown in the learner's own language ("castellà", "espagnol") via `Intl.DisplayNames`. Pickers show each language's own name.
- **The placement staircase** is ported from `UniversalPlacementSystem`: 20 questions, 4 per level.
  - Content is in the target language; answer options and instructions are in the base language.
  - This works when the target is English, which the iOS code didn't handle.
  - Targets outside the iOS translation dictionary (ru, ar, hi, nl) fall back to English question text, as on iOS.
- **Classroom lessons** use the iOS offline-lesson templates filled with the deck's cards, so every pair gets a lesson.
- **The Café's offline tutor** speaks 14 target languages. Its translations are shown in the learner's language.
- **Word matching** handles gender alternates, "/" alternates, and Japanese/Chinese by characters (these scripts don't use spaces).

## Supabase mapping

| Web action | Supabase call (same as iOS) |
|---|---|
| Sign up / in / reset | `auth.signUp` (with `display_name`), `signInWithPassword`, `resetPasswordForEmail` |
| Sign-in restore | `profiles` upsert + select; `user_progress` and `layer_progress` select |
| Onboarding / language change | `profiles.update` (`has_completed_placement`, `placement_level`, `target_language` full locale, `base_language` 2-letter) |
| Decks / cards | `decks` filtered by `base_language` and `language_code` (2-letter codes); `cards` by `deck_id`, ordered by `sort_order` |
| Finish a deck | RPC `save_layer_progress` + `save_study_session` (params as strings, like Swift) |
| Finish the Café | RPC `complete_cafe_session` + `layer_progress.cafe_completed` upsert |
| Fluency | RPC `save_fluency` |
| Lesson done | `layer_progress.lesson_completed`; needs the migration below |
| Reset | RPC `reset_user_progress` |
| Membership | `profiles.subscription_tier` / `subscription_expires_at` (read-only) |

### Changes from the iOS behaviour

1. **Lesson completion is saved to the cloud.** On iOS it was only ever stored on the device, which caused the lock-out after reinstalls.
   - The migration `supabase/migrations/20260927120000_add_lesson_completed.sql` adds the column and backfills it. It was applied on 2026-09-27.
   - The iOS app doesn't write this column yet.
2. **Placement codes compare the full layer number.** iOS compares only the first character, so "10a" counts as layer 1 and L1 placement unlocks layers 10–13.
3. **The wider placement wins.** When `profiles.placement_level` and `user_progress.placement_level` disagree, the web app uses whichever unlocks more. This avoids the stale "1a" lock-out.
4. **Progress is not split by target language**, same as iOS: `layer_progress` has no language column.

## Sign in with Apple (web)

The iOS app signs in with Apple natively (an ID token checked against the bundle ID `com.necole.LayRuna`). The web app uses Supabase's redirect flow, which needs a **Services ID** and a **signing secret** as well.

Until both are set up, the button shows "Unsupported provider: missing OAuth secret". Apple gives the same user ID to every app and Services ID in a team, so once this is configured, signing in on the web opens the **same account and progress** as on the iPhone.

1. **Apple Developer → Identifiers → +** → *Services IDs*, e.g. `com.necole.layruna.com`.
   - Enable *Sign in with Apple* → *Configure*.
   - **Primary App ID:** `com.necole.LayRuna`. Grouping it with the app is what keeps the user ID the same as on iOS.
   - **Domains:** `hnbhnxbdxrkkprppfwks.supabase.co`, plus your future web domain.
   - **Return URL:** `https://hnbhnxbdxrkkprppfwks.supabase.co/auth/v1/callback`
2. **Keys → +** → enable *Sign in with Apple* (configured for the same primary App ID) → download `AuthKey_XXXXXXXXXX.p8`. Note the Key ID and your Team ID (`W6LU77N7BQ`). The download is one-time only; keep the file private (`*.p8` is git-ignored).
3. Generate the secret:
   ```bash
   node web/scripts/apple_client_secret.mjs W6LU77N7BQ <KEY_ID> com.necole.layruna.com ~/path/AuthKey_<KEY_ID>.p8
   ```
4. **Supabase → Authentication → Providers → Apple:**
   - **Client IDs:** `com.necole.layruna.com,com.necole.LayRuna`. The web Services ID must be **first**; Supabase sends the first Client ID to Apple. Keep the bundle ID second so iOS sign-in keeps working.
   - **Secret Key (for OAuth):** paste the output from step 3.
5. **Supabase → Authentication → URL Configuration → Redirect URLs:** add `http://localhost:5173` and your web domain.
6. **Renew the secret** by repeating steps 3–4 before it expires (it lasts 180 days; the script prints the date). An expired secret breaks web sign-in only; iOS is unaffected.

Web sign-in never overwrites the name you set on iOS, and it never builds a name from Apple's private-relay email address.

## Branding

Follows the LayRuna Logo Guide:

- **Colours:** olive `#87702c`, blue `#044d68`
- **Tagline:** "LAYER. LEARN. REMEMBER."
- **Logo type:** Ofelia Display Bold. It is a licensed Adobe font; add a kit to enable it. Until then the wordmark falls back to Space Grotesk, and the logo artwork itself uses the iOS PNGs.
- **App-icon tiles:** blue and olive variants, plus a one-colour mark (`src/components/Brand.tsx`)
- **UI tokens** come from `LayRunaDesignSystemV2`:
  - Gold theme for Home, Onboarding and Lessons; teal theme for Decks, Games and Café
  - Space Grotesk; spacing and radius scales
  - LevelBadge, FilterChip, GlowButton, CircularProgress
- **V1 gradients:** hero, streak and XP
- **Accessibility minimums:** 44px touch targets, visible focus, 12px minimum captions

## Strings

`python3 web/scripts/sync_strings.py` (run from the repo root) copies the iOS strings into `web/src/i18n/` and repairs broken placeholders.

About 100 translated iOS strings had renamed placeholders, such as Catalan `{parells}` for `{pairs}` or Japanese `{パーセント}`, which showed raw braces on screen. They were fixed in `LayRuna/Resources` on 2026-09-27 with `--ios`. Run it again after any new machine translation:

```bash
python3 web/scripts/sync_strings.py --ios && python3 web/scripts/sync_strings.py
```

## Development

`http://localhost:5173/?preview=ca-es` (any `base-target` pair) renders the signed-in app against real decks without an account.

- It never writes to Supabase, and progress is kept in memory only.
- It only works in `npm run dev`.

## Voices, tutors and AI (Phase 2)

- **3D tutors.** `src/components/TutorAvatar.tsx` renders the iOS Ready Player Me models: Sofia, George, Kayla, Claudia and Fred.
  - The models were compressed from 9–13 MB to 0.5–0.8 MB each (`scripts/compress_avatars.sh`), keeping all 67 facial controls.
  - Camera, lighting, blinking, breathing and moods are copied from iOS.
  - Lip-sync follows the real audio level and frequencies (`src/lib/lipsync.ts`), where iOS moves the mouth at random.
- **Voices.** `src/lib/voice.ts` and `src/lib/tutorVoice.ts` use ElevenLabs through the `elevenlabs-tts` Edge Function, with the same voice IDs and settings as iOS.
  - They fall back to browser speech until the function is deployed, or after 3 failures in a row.
- **AI.** The `ai-tutor` Edge Function powers Café chat (reply, translation, corrections and suggestions), classroom lesson plans and Whisper transcription.
  - Until it is deployed, the Café and lessons fall back to the scripted versions.
- **Deploying:** see `supabase/functions/README.md`. You set the keys yourself:
  ```bash
  supabase secrets set ELEVENLABS_API_KEY=... OPENAI_API_KEY=...
  ```
  Then run:
  ```bash
  supabase functions deploy elevenlabs-tts ai-tutor
  ```

## Cross-device sync (Phase 1)

The web and iOS apps read and write the same data:

| Data | Where it lives |
|---|---|
| Tutor and pace | `profiles.tutor_personality_id` and `profiles.learning_pace` (migration `20260928140000`). iOS reads and writes them too. |
| Every card review | `card_memory`, which also powers the **review queue** (`src/lib/review.ts`: 1, 3, 7, 14, 30 and 60-day intervals; misses and "Hard" come back the same day) |
| Café words used | `vocabulary_progress` |
| What the tutor remembers | `tutor_memory`. `personal_notes` must stay a JSON **string** of flat string pairs, because iOS decodes it that way. |

## Install as an app

`vite-plugin-pwa` handles installing:
- The app shell and any decks you've opened work offline.
- Avatars are cached after their first load.
- Account and progress data is never cached.

To test it:
```bash
npm run build && npm run preview
```

## Not done yet

- **Deploy the Edge Functions** (above). After that, switch the iPhone app to use them so the API keys no longer ship inside it.
- **Speech:** browser Web Speech is used in place of Whisper and ElevenLabs. Chrome, Edge and Safari support speaking; Firefox users type.
- **Other missing features:**
  - Apple sign-in on web: the code is done; it needs the Apple and Supabase setup above
  - Web billing (Stripe → `set_membership`)
  - Account deletion
  - Tutor memory
  - Custom phrases
  - AI deck generator
  - Five of the seven games
