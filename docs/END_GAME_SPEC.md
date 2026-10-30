# LayRuna end-game spec: the core experience (iOS and web)

Status: agreed decisions, 19 Oct 2026. This is the reference for the revamp. Both apps implement it the same way.

## 1. Decisions

| # | Topic | Decision |
|---|---|---|
| 1 | Reference | A new end-game design. Web and iOS both move to it. |
| 2 | Journey | Keep **Lesson → Deck → Café** per layer. The next layer unlocks when all three are done. |
| 3 | Lesson style | A **spoken 1-on-1 lesson**, like a private tutor call. Voice is the main way to answer; typing is always available. |
| 4 | Turn-taking | **Hands-free.** The mic opens when the tutor finishes, ends the turn on silence, and the learner can interrupt by speaking. Tap-to-talk stays as a backup. |
| 5 | Tutor visual | **Retire the 3D tutors.** Free/Pro: a portrait of the new tutor with a subtle speaking animation. Premium: live video (Anam). One identity per tutor. |
| 6 | Failures | **Honest pause and retry.** No robotic voice, no scripted replies, no legacy lesson. The app shows "Connection lost — reconnecting…", retries, then resumes exactly where the learner was. |
| 7 | Scope | Rebuild Classroom, Café, audio, voice and tutor visuals. Move flashcards, games, placement and drills onto the new audio and voice services (same screens). |
| 8 | Café layout | **Call plus live captions.** The tutor is large on screen, with captions for both sides (tap to translate). Corrections, tips and suggestions show as small cards. The transcript is one tap away. |
| 9 | Lesson layout | **Call plus whiteboard.** Same call screen, with a whiteboard under the tutor showing the phrases she's teaching, the current question and the options. Tap any phrase to hear it. |
| 10 | Speaking checks | **Meaning plus pronunciation.** Meaning and grammar are judged honestly, with no priming on the expected answer. Pronunciation is scored per word and per sound, and the tutor coaches the weak ones. |
| 11 | Speech engine | **Azure Speech:** real-time recognition for hands-free turns and captions, plus pronunciation assessment. |
| 12 | Tutors | **5 personalities** (Sofia, George, Kayla, Claudia, Fred), each with a **native voice and look per dialect**. The tutor keeps that native voice and accent when speaking the learner's language. |
| 13 | Launch languages | **Spanish, French, Italian, German, Portuguese.** |
| 14 | Dialects | **es-ES, fr-FR, it-IT, de-DE, pt-PT**: 25 native voices and 25 live avatars. |
| 15 | Learners | **English speakers first.** Other base languages are added pair by pair once their decks are verified. The UI stays in 10 languages. Unverified pairs are hidden. |
| 16 | Curriculum | **Shared spine, local grammar.** The same 13 levels and real-life scenarios for every language. Grammar layers inside a level are tailored to that language (e.g. German cases, French gender). |
| 17 | Verification | **AI native-teacher review of everything,** plus a paid native speaker who spot-checks a sample and every flagged item before a language goes live. |
| 18 | Rollout | **Shared brain first, then both apps side by side.** Release to the founder and testers (TestFlight and a test web link) before everyone. |
| 19 | Café complete | **All scene stages done, and the scenario's key phrases (~8–15) said and understood.** Other deck words are a tracked bonus. |
| 20 | Plans | **Free:** all of Layer 1 (lesson, deck, one Café) with voice and honest feedback. **Pro:** every layer, spoken lessons and Café, pronunciation scoring. **Premium:** everything plus the live video tutor. Daily fair-use limits are enforced on the server. |

Carried over from earlier decisions:
- Gradual immersion by level. The Café is always in the target language, with support for beginners.
- Mistakes: the tutor recasts in character, shows a tip card, and steps out of character briefly to coach when the learner is stuck or repeats a mistake.
- Local culture tips by region.
- The tutor learns about the learner, who can view, edit and delete what it knows.
- Informal tu/du register.
- Everything localized in 10 UI languages.

## 2. The experience

### Classroom lesson (spoken 1-on-1)
1. **Start.** The tutor appears and greets the learner by name, personalised from the learner profile. The whiteboard shows the lesson's stages.
2. **Each stage.** The tutor teaches 2–4 phrases. Each phrase appears on the whiteboard as she says it (target in bold, meaning, note), with any "also useful" extras and a culture tip.
3. **Check.**
   - She asks a question out loud. The whiteboard shows it, with tappable options for multiple-choice questions.
   - The mic opens hands-free and the learner answers by voice; options can also be tapped or the answer typed.
   - The answer gets an honest meaning/grammar verdict, plus a pronunciation score per word, highlighting weak sounds.
4. **Reteach.** On a miss she explains it a different way, at most twice, then moves on. A miss is never a dead end.
5. **Finish.** A recap of the phrases with pronunciation highlights, then a CTA: "Practise the deck".
6. **Save.** The lesson is saved as completed, and the learner profile is updated with what was hard, how they answered, and their pace.

### Deck
Unchanged screens. Under the hood:
- the new audio and voice services;
- Azure pronunciation scoring on spoken recall;
- honest scores, with no priming and no score floors;
- one shared spaced-repetition (FSRS) queue across iOS and web.

### Café (call plus live captions)
1. **Opening.** The tutor opens the scene in character, e.g. answering the phone at a restaurant. Live captions show what she says (tap to translate).
2. **Turns.** The learner speaks hands-free and their words appear as captions. She replies in role, recasts any mistakes, and moves through the scene's stages, shown as a progress strip.
3. **Support cards** (small and dismissible): correction plus tip, coach tip when the learner is stuck, and 2–3 suggested phrases. Beginners get more support; advanced learners get fewer aids.
4. **Complete.** All stages are done and the key phrases have been said and understood. Bonus words are tracked.
5. **Recap.** Time, stages, key phrases (said vs missed), bonus words, corrections, and pronunciation highlights.
6. **Save.** The Café completion, the vocabulary used, the tutor's memory and the learner profile.

### Tutor presence
- **Free/Pro:** a portrait of the new tutor in her setting, with a subtle speaking animation driven by the audio level.
- **Premium:** live video (Anam), lip-synced to the tutor's native ElevenLabs voice.
- **While connecting:** "{Tutor} will be with you shortly", over a softened portrait. It never shows a different tutor.
- **If the live video fails:** the portrait, with the voice continuing.

### When something fails
- **Brain, voice or speech unavailable:** show "Connection lost — reconnecting…" and retry with backoff. Captions and the whiteboard stay readable, and the lesson resumes at the same step.
- **There are no silent fallbacks to a different voice, a scripted reply or an older lesson.**

## 3. Architecture (both apps)

```
            ┌──────────── Supabase (shared) ────────────┐
            │ ai-tutor brain: scenario, lesson_plan,     │
            │   lesson_reteach, check_answer, cafe_turn, │
            │   profile_update, translate                │
            │ speech: Azure token / pronunciation        │
            │ elevenlabs-tts: native dialect voices      │
            │ anam-session-token: live avatars           │
            │ tier + rate limits on every function       │
            └────────────────────────────────────────────┘
                 ▲                               ▲
     iOS (SwiftUI)                         Web (React)
     ├─ AudioEngine (one owner of AVAudioSession, mic, playback, capture)
     ├─ SpeechService (Azure streaming STT + pronunciation)
     ├─ VoiceService (server TTS, cache, PCM for live video)
     ├─ TutorPresence (portrait | live video)
     ├─ ConversationEngine (turns, barge-in, retries, state)
     └─ Classroom / Café screens
```

- **One audio owner per app.** On iOS, only `AudioEngine` touches `AVAudioSession`, with one playAndRecord configuration that mixes with WebKit. Every feature (lessons, Café, flashcards, games, placement) asks `AudioEngine` to play or listen.
- **No keys in the apps.** All AI, voice and speech calls go through edge functions. Azure is used with short-lived tokens issued by the server.
- **A shared contract.** `CONTRACT.md` is the single source of truth. Both apps implement the same states and thresholds.
- **Progress per language pair**, with a migration that keeps existing history.

## 4. Content

- **Per dialect:** 5 native ElevenLabs voices (from the Voice Library) and 5 Anam avatars, in a matching style and setting.
- **Curriculum:** the shared 13-level spine plus per-language grammar layers. Scenarios are shared, with local settings by region.
- **Verification pipeline:** an AI native-teacher review of decks, lessons and scenarios, then a human spot-check of a sample and all flagged items. A language is shown only once it passes.

## 5. Build phases

1. **Shared brain and services**
   - Azure speech function
   - dialect voice map
   - tier and rate limits
   - key-phrase Café completion
   - honest checks
   - progress per language pair
   - removing the open `chat` mode
2. **iOS foundation**
   - `AudioEngine`, `SpeechService`, `VoiceService`, `TutorPresence`
   - move flashcards, games and placement onto them
   - delete the old audio code and the remaining direct OpenAI calls
   - rotate the keys after a forced update
3. **New Classroom and Café**, on iOS and web side by side, on the shared `ConversationEngine` design.
4. **Content for 5 languages:** voices, avatars, grammar layers, verification.
5. **Testers release** (TestFlight plus a test web link), then general release.

## 6. Accounts, costs and assets needed

- **Azure Speech:** a Microsoft Azure account and a Speech resource, with its key added to Supabase secrets. Pricing to be confirmed before committing.
- **ElevenLabs:** voice slots for 25 library voices. The plan tier is to be checked with the voices lookup.
- **Anam:** 25 custom avatars (5 tutors × 5 dialects) and their plan limits.
- **Native-speaker reviewers:** one freelancer per language for spot-checks.

## 7. Success measures

- **North star:** Café conversations completed per learner per week.
- **Quality:** no silent fallbacks, lip-sync and turn latency under ~1.5 s, crash-free sessions.
- **Learning:** pronunciation scores and check accuracy improving over time, plus periodic CEFR-style check-ins.
