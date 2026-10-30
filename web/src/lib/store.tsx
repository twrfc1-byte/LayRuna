// App state. Server truth (profile, XP/streak, layer progress, decks) comes from
// Supabase exactly as the iOS app stores it; device preferences live in
// localStorage per user, like the iOS UserDefaults keys.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import type { Session } from "@supabase/supabase-js";
import { LANGUAGES, resolveLanguage, type Language } from "../data/languages";
import type { Pace } from "../data/content";
import * as db from "./supabase";
import { emptyProgress, fluencyLevel, fluencyScore, todayKey, widerPlacement, type LayerProgress, type Tier } from "./rules";

export interface Drill { front: string; expected: string; said: string; addedAt: number }
interface SessionLog { date: string; kind: string; label: string; xp: number }

interface LocalPrefs {
  pace: Pace;
  tutorId: string;
  showTargetFirst: boolean;
  speechRate: number;
  today: { date: string; words: number; lessons: number; games: number; cafe: number; decks: number };
  drills: Drill[];
  fluencyHistory: { date: string; score: number }[];
  gameBest: Record<string, number>;
  sessions: SessionLog[];
  /** Lesson completions not yet storable in the cloud (until the lesson_completed migration runs). */
  lessons: string[];
}

const freshToday = () => ({ date: todayKey(), words: 0, lessons: 0, games: 0, cafe: 0, decks: 0 });
const defaultPrefs = (): LocalPrefs => ({
  pace: "committed", tutorId: "friendly", showTargetFirst: false, speechRate: 0.9, today: freshToday(),
  drills: [], fluencyHistory: [], gameBest: {}, sessions: [], lessons: [],
});

export interface AppState extends LocalPrefs {
  phase: "loading" | "signedOut" | "recovery" | "signedIn";
  userId: string | null;
  email: string;
  name: string;
  onboarded: boolean;
  baseLang: Language;
  targetLang: Language;
  placement: string | null;
  tier: Tier;
  xp: number;
  streak: number;
  longestStreak: number;
  lastStudyDate: string | null;
  studySeconds: number;
  layers: Record<string, LayerProgress>;
  decks: Record<string, db.DeckRef>;
  decksLoading: boolean;
  syncError: string | null;
  /** What the tutor remembers (tutor_memory, shared with iOS). */
  tutorMemory: db.TutorMemory | null;
  /** layer_progress was loaded from the cloud (mid-deck position saves need the real row values). */
  progressLoaded: boolean;
}

const initialState = (): AppState => ({
  ...defaultPrefs(),
  phase: "loading", userId: null, email: "", name: "", onboarded: false,
  baseLang: guessBase(), targetLang: LANGUAGES[2], placement: null, tier: "free",
  xp: 0, streak: 0, longestStreak: 0, lastStudyDate: null, studySeconds: 0,
  layers: {}, decks: {}, decksLoading: false, syncError: null, tutorMemory: null, progressLoaded: false,
});

/** Device locale → base language, as iOS does on first launch. */
function guessBase(): Language {
  const nav = (navigator.language || "en").toLowerCase();
  return LANGUAGES.find((l) => l.tts.toLowerCase() === nav) ?? LANGUAGES.find((l) => l.code === nav.slice(0, 2)) ?? LANGUAGES[0];
}

const prefsKey = (uid: string) => `layruna.web.prefs.${uid}`;
function readPrefs(uid: string): LocalPrefs {
  try {
    const raw = localStorage.getItem(prefsKey(uid));
    if (raw) {
      const p = { ...defaultPrefs(), ...JSON.parse(raw) } as LocalPrefs;
      if (p.today.date !== todayKey()) p.today = freshToday();
      return p;
    }
  } catch { /* storage unavailable */ }
  return defaultPrefs();
}
function pickPrefs(s: AppState): LocalPrefs {
  const { pace, tutorId, showTargetFirst, speechRate, today, drills, fluencyHistory, gameBest, sessions, lessons } = s;
  return { pace, tutorId, showTargetFirst, speechRate, today, drills, fluencyHistory, gameBest, sessions, lessons };
}

/** Merge cloud lesson flags, local ones, and the iOS recovery rule (≥90% + café ⇒ lesson done). */
function withLessons(layers: Record<string, LayerProgress>, local: string[]) {
  const out: Record<string, LayerProgress> = {};
  for (const [c, p] of Object.entries(layers)) out[c] = { ...p, lessonCompleted: p.lessonCompleted || local.includes(c) || (p.progress >= 0.9 && p.cafeCompleted) };
  for (const c of local) out[c] ??= { ...emptyProgress(), lessonCompleted: true };
  return out;
}

const log = (s: AppState, kind: string, label: string, xp: number): SessionLog[] =>
  [{ date: new Date().toISOString(), kind, label, xp }, ...s.sessions].slice(0, 50);

function useAppStore() {
  const [state, setState] = useState<AppState>(initialState);
  const ref = useRef(state);
  ref.current = state;
  const set = useCallback((fn: (s: AppState) => AppState) => setState(fn), []);

  // Persist device prefs per user.
  useEffect(() => {
    if (!state.userId) return;
    try { localStorage.setItem(prefsKey(state.userId), JSON.stringify(pickPrefs(state))); } catch { /* ignore */ }
  }, [state]);

  const fail = useCallback((e: unknown) => {
    const msg = e instanceof Error ? e.message : String((e as { message?: string })?.message ?? e);
    console.error("[supabase]", e);
    set((s) => ({ ...s, syncError: msg }));
  }, [set]);

  /** Sign-in restore order mirrors iOS: profile → progress. */
  const hydrate = useCallback(async (session: Session) => {
    const u = session.user;
    const prefs = readPrefs(u.id);
    try {
      const [profile, progress, tutorMemory] = await Promise.all([db.loadProfile(u), db.loadProgress(u.id), db.loadTutorMemory(u.id)]);
      const base = resolveLanguage(profile?.base_language, guessBase());
      const target = resolveLanguage(profile?.target_language, LANGUAGES[2]);
      set((s) => ({
        ...s, ...prefs,
        phase: s.phase === "recovery" ? "recovery" : "signedIn",
        userId: u.id, email: u.email ?? "", name: profile?.display_name || db.displayNameOf(u),
        onboarded: !!profile?.has_completed_placement,
        baseLang: base, targetLang: target,
        placement: widerPlacement(profile?.placement_level ?? null, progress.placementLevel),
        tier: db.effectiveTier(profile),
        xp: progress.totalXP, streak: progress.streak, longestStreak: progress.longestStreak,
        lastStudyDate: progress.lastStudyDate, studySeconds: progress.studySeconds,
        layers: withLessons(progress.layers, prefs.lessons),
        // Tutor + pace follow the account across devices (profiles columns, also written by iOS).
        tutorId: profile?.tutor_personality_id ?? prefs.tutorId,
        pace: profile?.learning_pace ?? prefs.pace,
        tutorMemory,
        progressLoaded: true,
        syncError: null,
      }));
    } catch (e) {
      fail(e);
      set((s) => ({ ...s, ...prefs, phase: "signedIn", userId: u.id, email: u.email ?? "", name: db.displayNameOf(u) }));
    }
  }, [set, fail]);

  useEffect(() => {
    // Dev-only: /?preview=<base>-<target> renders the signed-in app against real decks without an account.
    const preview = new URLSearchParams(location.search).get("preview");
    if (preview && db.enablePreview()) {
      const [b, t] = preview.split("-");
      set((s) => ({
        ...s, ...readPrefs("preview"), phase: "signedIn", userId: "preview", email: "preview@localhost", name: "Preview",
        onboarded: true, placement: "L1",
        baseLang: LANGUAGES.find((l) => l.code === b) ?? s.baseLang, targetLang: LANGUAGES.find((l) => l.code === t) ?? s.targetLang,
      }));
      return;
    }
    if (!db.supabaseConfigured) { set((s) => ({ ...s, phase: "signedOut", syncError: "Supabase is not configured (VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY)." })); return; }
    const { data: sub } = db.supabase.auth.onAuthStateChange((event, session) => {
      if (event === "PASSWORD_RECOVERY") set((s) => ({ ...s, phase: "recovery" }));
      if (event === "SIGNED_OUT" || !session) { set(() => ({ ...initialState(), phase: "signedOut" })); return; }
      if (event === "INITIAL_SESSION" || event === "SIGNED_IN") setTimeout(() => hydrate(session), 0);
      // A saved session the server no longer accepts (revoked/expired refresh token) would leave
      // the app looking signed in while every call fails: confirm it once and sign out if dead.
      if (event === "INITIAL_SESSION") {
        setTimeout(async () => {
          const { error } = await db.supabase.auth.getUser();
          if (error && (error.status === 401 || error.status === 403 || /session|jwt|token/i.test(error.message))) {
            await db.supabase.auth.signOut({ scope: "local" });
          }
        }, 0);
      }
    });
    return () => sub.subscription.unsubscribe();
  }, [hydrate, set]);

  // Load the curriculum decks whenever the language pair changes.
  const pair = `${state.baseLang.code}>${state.targetLang.code}`;
  useEffect(() => {
    if (state.phase !== "signedIn") return;
    let live = true;
    set((s) => ({ ...s, decksLoading: true }));
    db.loadDecks(state.baseLang.code, state.targetLang.code)
      .then((decks) => live && set((s) => ({ ...s, decks, decksLoading: false })))
      .catch((e) => { if (live) { fail(e); set((s) => ({ ...s, decks: {}, decksLoading: false })); } });
    return () => { live = false; };
  }, [pair, state.phase, set, fail]); // eslint-disable-line react-hooks/exhaustive-deps

  const pushFluency = useCallback((layers: Record<string, LayerProgress>, placement: string | null) => {
    const score = fluencyScore(layers, placement);
    const today = todayKey();
    set((s) => ({ ...s, fluencyHistory: s.fluencyHistory.filter((h) => h.date !== today).concat({ date: today, score }).slice(-30) }));
    const uid = ref.current.userId;
    if (uid) db.saveFluency(uid, score, fluencyLevel(score)).catch(() => { /* optional RPC */ });
  }, [set]);

  const actions = useMemo(() => ({
    set: (patch: Partial<AppState>) => set((s) => ({ ...s, ...patch })),
    dismissError: () => set((s) => ({ ...s, syncError: null })),
    signOut: () => db.signOut(),
    doneRecovery: () => set((s) => ({ ...s, phase: s.userId ? "signedIn" : "signedOut" })),

    /** savePlacementStatus + saveLanguagePreferences. */
    completeOnboarding: async (p: { base: Language; target: Language; placement: string; about?: { experience?: string; speaking?: string; methods: string[] } }) => {
      const s = ref.current;
      set((x) => ({ ...x, baseLang: p.base, targetLang: p.target, placement: p.placement, onboarded: true }));
      try {
        await db.saveProfile(s.userId!, {
          has_completed_placement: true, placement_level: p.placement,
          target_language: p.target.tts, target_language_name: p.target.name,
          base_language: p.base.code, base_language_name: p.base.name,
        });
      } catch (e) { fail(e); }
      // iOS discards the "About you" answers; keep them for the tutor (tutor_memory.personal_notes).
      if (s.userId && p.about?.experience) {
        const m = s.tutorMemory ?? {};
        // iOS decodes personal_notes as a JSON *string* of flat [String: String] — keep that exact shape.
        const notes = {
          ...db.parsePersonalNotes(m.personal_notes),
          onboarding_experience: p.about.experience,
          onboarding_speaking_comfort: p.about.speaking ?? "",
          onboarding_past_methods: p.about.methods.join(","),
        };
        const next: db.TutorMemory = { ...m, personal_notes: JSON.stringify(notes) };
        set((x) => ({ ...x, tutorMemory: next }));
        db.saveTutorMemory(s.userId, next);
      }
      pushFluency(s.layers, p.placement);
    },

    setLanguages: async (base: Language, target: Language) => {
      set((x) => ({ ...x, baseLang: base, targetLang: target }));
      try {
        await db.saveProfile(ref.current.userId!, { target_language: target.tts, target_language_name: target.name, base_language: base.code, base_language_name: base.name });
      } catch (e) { fail(e); }
    },

    retakePlacement: () => set((s) => ({ ...s, onboarded: false })),

    setTutor: (tutorId: string) => {
      set((x) => ({ ...x, tutorId }));
      const uid = ref.current.userId;
      if (uid) db.saveProfile(uid, { tutor_personality_id: tutorId }).catch(fail);
    },

    setPace: (pace: Pace) => {
      set((x) => ({ ...x, pace }));
      const uid = ref.current.userId;
      if (uid) db.saveProfile(uid, { learning_pace: pace }).catch(fail);
    },

    /** One card_memory row per review (same as iOS CardMemoryService). */
    recordCardReview: (row: db.CardMemoryRow) => {
      const uid = ref.current.userId;
      if (uid) db.saveCardMemory(uid, row);
    },

    /** RPC save_layer_progress + save_study_session (ProgressService). */
    finishLayerStudy: async (code: string, r: { reviewed: number; correct: number; total: number; xp: number; seconds: number; drills: Drill[] }) => {
      const s = ref.current;
      const prev = s.layers[code] ?? emptyProgress();
      const accuracy = r.reviewed ? r.correct / r.reviewed : 0;
      const full = r.reviewed >= r.total && accuracy >= 0.9;
      const progress = Math.max(prev.progress, full ? 0.9 : Math.min(accuracy * 0.89, 0.89));
      const score = Math.round(accuracy * 100);
      const xp = r.xp + 50 + (score >= 90 ? 100 : 0);
      const next: LayerProgress = { ...prev, progress, cardsCorrect: prev.cardsCorrect + r.correct, cardsReviewed: prev.cardsReviewed + r.reviewed, bestScore: Math.max(prev.bestScore, score), cardIndex: r.total, strugglingWords: r.drills.map((d) => d.expected), updatedAt: new Date().toISOString() };
      const layers = { ...s.layers, [code]: next };
      const drillKeys = new Set(r.drills.map((d) => d.expected));
      set((x) => ({
        ...x, layers, xp: x.xp + xp, studySeconds: x.studySeconds + r.seconds,
        streak: x.lastStudyDate === todayKey() ? x.streak : Math.max(x.streak, 1), lastStudyDate: todayKey(),
        drills: [...r.drills, ...x.drills.filter((d) => !drillKeys.has(d.expected))].slice(0, 30),
        today: { ...x.today, words: x.today.words + r.reviewed, decks: x.today.decks + 1 },
        sessions: log(x, "study", code, xp),
      }));
      try {
        await db.saveLayerProgress(s.userId!, code, next, r.total, r.drills.map((d) => d.expected));
        const res = await db.saveStudySession(s.userId!, code, { reviewed: r.reviewed, correct: r.correct, xp, seconds: r.seconds, score });
        if (res) set((x) => ({ ...x, xp: res.total_xp ?? x.xp, streak: res.current_streak ?? x.streak, longestStreak: res.longest_streak ?? x.longestStreak }));
      } catch (e) { fail(e); }
      pushFluency(layers, s.placement);
      return { xp, passed: full };
    },

    /**
     * Part-done deck: remember the card position (layer_progress.card_index) so the deck reopens
     * there on any device. Everything else in the row is sent back as loaded (the RPC overwrites
     * counts and struggling words; progress only ever goes up), so only the position changes.
     */
    saveDeckPosition: (code: string, cardIndex: number) => {
      const s = ref.current;
      if (!s.userId || !s.progressLoaded) return;
      const prev = s.layers[code] ?? emptyProgress();
      const next: LayerProgress = { ...prev, cardIndex, updatedAt: new Date().toISOString() };
      set((x) => ({ ...x, layers: { ...x.layers, [code]: { ...(x.layers[code] ?? emptyProgress()), cardIndex, updatedAt: next.updatedAt } } }));
      db.saveLayerProgress(s.userId, code, next, cardIndex, prev.strugglingWords ?? []).catch((e) => console.warn("[deck position]", e?.message ?? e));
    },

    /** Review-queue session: counts toward today's words and the streak (history is saved per card). */
    finishReview: (count: number, _xp: number) =>
      set((x) => ({
        ...x,
        streak: x.lastStudyDate === todayKey() ? x.streak : Math.max(x.streak, 1),
        lastStudyDate: todayKey(),
        today: { ...x.today, words: x.today.words + count },
        sessions: log(x, "review", String(count), 0),
      })),

    completeLesson: async (code: string) => {
      const s = ref.current;
      set((x) => ({
        ...x,
        layers: { ...x.layers, [code]: { ...(x.layers[code] ?? emptyProgress()), lessonCompleted: true } },
        today: { ...x.today, lessons: x.today.lessons + 1 },
        sessions: log(x, "lesson", code, 0),
      }));
      const saved = await db.saveLessonCompleted(s.userId!, code);
      if (!saved) set((x) => ({ ...x, lessons: x.lessons.includes(code) ? x.lessons : [...x.lessons, code] }));
    },

    /** RPC complete_cafe_session + layer_progress.cafe_completed. */
    finishCafe: async (code: string, completed: boolean, words: string[], rate: number, extra?: { used: { target: string; base: string }[]; total: number; topics?: string[]; highlight?: string }) => {
      const s = ref.current;
      if (s.userId && extra) {
        // Same writes iOS makes at endSession: vocabulary_progress + tutor_memory summary.
        const sessionId = crypto.randomUUID();
        db.saveVocabularyUsed(s.userId, code, extra.used, sessionId);
        const m = s.tutorMemory ?? {};
        const summary = `Practiced ${extra.used.length} of ${extra.total} words${extra.topics?.length ? `. Topics: ${extra.topics.join(", ")}` : ""}.`;
        const nextMemory: db.TutorMemory = {
          ...m,
          session_count: (m.session_count ?? 0) + 1,
          last_session_date: new Date().toISOString(),
          last_session_summary: summary,
          conversation_highlights: extra.highlight ? [extra.highlight, ...(m.conversation_highlights ?? [])].slice(0, 10) : m.conversation_highlights,
        };
        set((x) => ({ ...x, tutorMemory: nextMemory }));
        db.saveTutorMemory(s.userId, nextMemory);
      }
      let layers = s.layers;
      if (completed) layers = { ...layers, [code]: { ...(layers[code] ?? emptyProgress()), cafeCompleted: true } };
      set((x) => ({ ...x, layers, today: { ...x.today, cafe: x.today.cafe + 1 }, sessions: log(x, completed ? "cafe_done" : "cafe", code, 0) }));
      if (completed) {
        try { await db.completeCafe(s.userId!, code, words, rate); } catch (e) { fail(e); }
        pushFluency(layers, s.placement);
      }
    },

    finishGame: (game: string, score: number) =>
      set((x) => ({ ...x, gameBest: { ...x.gameBest, [game]: Math.max(x.gameBest[game] ?? 0, score) }, today: { ...x.today, games: x.today.games + 1 }, sessions: log(x, "game", game, 0) })),

    /** Redeem a friends & family code; on success the new tier applies immediately. */
    redeemCode: async (code: string) => {
      const r = await db.redeemPromoCode(code);
      if (r.ok && r.tier) set((x) => ({ ...x, tier: r.tier! }));
      return r;
    },

    removeDrill: (expected: string) => set((x) => ({ ...x, drills: x.drills.filter((d) => d.expected !== expected) })),

    resetProgress: async () => {
      const s = ref.current;
      try {
        await db.resetProgress(s.userId!);
        set((x) => ({ ...x, xp: 0, streak: 0, longestStreak: 0, lastStudyDate: null, studySeconds: 0, layers: {}, lessons: [], drills: [], sessions: [], fluencyHistory: [], today: freshToday() }));
      } catch (e) { fail(e); }
    },
  }), [set, fail, pushFluency]);

  return { state, ...actions };
}

type Store = ReturnType<typeof useAppStore>;
const Ctx = createContext<Store | null>(null);

export function StoreProvider({ children }: { children: ReactNode }) {
  const store = useAppStore();
  return <Ctx.Provider value={store}>{children}</Ctx.Provider>;
}

export function useStore() {
  const s = useContext(Ctx);
  if (!s) throw new Error("useStore outside StoreProvider");
  return s;
}
