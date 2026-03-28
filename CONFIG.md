# API keys and secrets

API keys are **not** stored in source code. They are injected at build time by the **Generate Secrets** Run Script, which reads `Secrets.xcconfig` and writes `LayRuna/GeneratedSecrets.swift`.

**If you see "Supabase API key is not set" when signing in:** follow the steps below.

---

## Do this on your machine (step by step)

### 1. Put `Secrets.xcconfig` in the right place

The file **must** sit in the **same folder as `LayRuna.xcodeproj`** (the project root), **not** inside the `LayRuna` app folder.

- In Finder: open the folder that contains **`LayRuna.xcodeproj`**.
- You should see something like: `LayRuna.xcodeproj`, `LayRuna.xcconfig`, and (after you add it) **`Secrets.xcconfig`**.

If you don’t have `Secrets.xcconfig` yet:

- Copy **`Secrets.template.xcconfig`** (from that same folder) and rename the copy to **`Secrets.xcconfig`**.
- Open `Secrets.xcconfig` and set `SUPABASE_ANON_KEY =` to your real anon key (from Supabase: Project Settings → API → anon public). Save the file.

### 2. In Xcode

1. **Product → Clean Build Folder** (Shift+Cmd+K).
2. **Product → Build** (Cmd+B).
3. **Product → Run** (Cmd+R).

On each build, the **Generate Secrets** script runs, reads `Secrets.xcconfig`, and overwrites `LayRuna/GeneratedSecrets.swift`. The app then uses those values.

### 3. If it still says "Supabase API key is not set"

- Confirm again that **`Secrets.xcconfig`** is next to **`LayRuna.xcodeproj`** (same folder).
- In Xcode, open **Report navigator** (last tab), select the latest build, and expand **Run Script: Generate Secrets**. Check for any red errors.
- When you run the app, look at the **Xcode console**. You should see a line like:  
  `Config: SUPABASE_ANON_KEY set (length 200)`  
  If it says `missing` or `placeholder`, the script didn’t run or didn’t find your key.

---

## Base language and UI language (where is it saved?)

**Both locally and in Supabase.**

- **Local:** Base language is stored in **UserDefaults** (`baseLanguageDbCode`, `baseLanguageCode`, `baseLanguageName`). The UI language used for all `.localized` strings is stored in **`LayRuna_ui_language`** and is kept in sync with the base language when you change it in Settings.
- **Supabase:** When you complete onboarding or change language in **Settings**, the app syncs to the **`profiles`** table: `base_language`, `base_language_name`, `target_language`, `target_language_name`.
- **After sign-in:** When you sign in (or the app restores your session), it **restores** language from Supabase into UserDefaults and updates **LocalizationService**, so the UI should match your last saved choice. If the base language resets after a rebuild, make sure you’re **signed in** (restore runs only when signed in) and that you had previously opened **Settings** or completed onboarding so the profile in Supabase has your language. If the profile has no language set, the app keeps local defaults.

---

## Keep secrets out of git

Ensure **`Secrets.xcconfig`** is in **`.gitignore`** so it is never committed.

---

## CI / production

Provide the same variables via your CI environment or build settings (e.g. `SUPABASE_ANON_KEY`, `OPENAI_API_KEY`, `ELEVENLABS_API_KEY`, `SUPABASE_URL`) and ensure your CI runs the same **Generate Secrets** logic or injects keys into `GeneratedSecrets` another way.

---

## Paywall bypass for TestFlight

The paywall is **bypassed** when the app is built with the **TestFlight** build configuration (compilation condition `TESTFLIGHT_BUILD`). Testers get full access without hitting the paywall or daily limits.

**To build for TestFlight (bypass paywall):**

1. In Xcode, open **Product → Scheme → Edit Scheme…** (or **Manage Schemes…**).
2. Duplicate the **LayRuna** scheme and name it e.g. **LayRuna TestFlight**.
3. In the duplicate, set **Run** and **Archive** to use **Build Configuration: TestFlight** (instead of Debug/Release).
4. When you want to ship to TestFlight, select the **LayRuna TestFlight** scheme and **Product → Archive**. Upload that build to TestFlight.

**To build for App Store (paywall active):** use the default **LayRuna** scheme with **Release**; do not use the TestFlight configuration.
