// Supabase access, mirroring the iOS calls (LayRunaAuthService, DeckRepository,
// ProgressService, FluencyService, CafeLockHelper). RPC params are sent as
// strings exactly as the Swift client does.
import { createClient, type User } from "@supabase/supabase-js";
import type { LayerProgress, Tier } from "./rules";

const url = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const key = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;
export const supabaseConfigured = !!(url && key);
export const supabase = createClient(url ?? "http://localhost", key ?? "missing", {
  auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
});

const S = (v: unknown) => String(v);

/** Dev-only preview (?preview=ca-es): reads real decks, never writes. Always off in production builds (import.meta.env.DEV is false). */
export let previewMode = false;
export const enablePreview = () => { previewMode = import.meta.env.DEV; return previewMode; };

// ---------- Auth ----------

export async function signUp(email: string, password: string, displayName: string) {
  const { data, error } = await supabase.auth.signUp({
    email,
    password,
    options: { data: { display_name: displayName }, emailRedirectTo: window.location.origin },
  });
  if (error) throw error;
  return { needsConfirmation: !data.session };
}

export async function signIn(email: string, password: string) {
  const { error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw error;
}

export async function sendReset(email: string) {
  const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: `${window.location.origin}/reset-password` });
  if (error) throw error;
}

export async function updatePassword(password: string) {
  const { error } = await supabase.auth.updateUser({ password });
  if (error) throw error;
}

export const signOut = () => supabase.auth.signOut();

/**
 * Sign in with Apple via Supabase OAuth (web flow). Same Apple ID ⇒ same Supabase
 * user as the iOS app, provided the Apple Services ID is grouped with the app's
 * primary App ID and listed in the Supabase Apple provider (see web/README.md).
 */
export async function signInWithApple() {
  const { data, error } = await supabase.auth.signInWithOAuth({ provider: "apple", options: { redirectTo: window.location.origin, skipBrowserRedirect: true } });
  if (error) throw error;
  // Pre-flight: if the Apple provider isn't set up for web (no Services ID / secret), Supabase
  // answers 400 JSON instead of redirecting. Surface that rather than stranding the user on it.
  try {
    const res = await fetch(data.url, { redirect: "manual" });
    if (res.type !== "opaqueredirect" && !res.ok) {
      const body = await res.json().catch(() => ({}));
      throw new Error(body.msg ?? `Apple sign-in failed (${res.status})`);
    }
  } catch (e) {
    if (e instanceof Error && !/Failed to fetch|NetworkError|Load failed/i.test(e.message)) throw e;
  }
  window.location.assign(data.url);
}

/** A name the user actually gave (iOS writes display_name; Apple OAuth may send full_name once). */
const explicitName = (u: User) =>
  ((u.user_metadata?.display_name || u.user_metadata?.full_name || u.user_metadata?.name) as string | undefined)?.trim() || undefined;

/** Never derive a name from Apple private-relay addresses (xyz@privaterelay.appleid.com). */
export const displayNameOf = (u: User) =>
  explicitName(u) || (u.email && !u.email.endsWith("privaterelay.appleid.com") ? u.email.split("@")[0] : "") || "";

// ---------- Profile ----------

export interface Profile {
  display_name: string | null;
  has_completed_placement: boolean | null;
  placement_level: string | null;
  target_language: string | null;
  target_language_name: string | null;
  base_language: string | null;
  base_language_name: string | null;
  subscription_tier: Tier | null;
  subscription_expires_at: string | null;
  /** Verified App Store purchase (written by the verify-purchase edge function). */
  store_tier?: Tier | null;
  store_expires_at?: string | null;
  tutor_personality_id: string | null;
  learning_pace: "explorer" | "committed" | "focused" | null;
}

/** syncUserProfile + restore (LayRunaAuthService :1108 / :444). */
export async function loadProfile(u: User): Promise<Profile | null> {
  // Only send display_name when the user explicitly has one, so we never overwrite
  // a name set on iOS with an email-derived fallback.
  const name = explicitName(u);
  await supabase.from("profiles").upsert({ id: u.id, email: u.email, ...(name ? { display_name: name } : {}), updated_at: new Date().toISOString() });
  const cols = "display_name, has_completed_placement, placement_level, target_language, target_language_name, base_language, base_language_name, subscription_tier, subscription_expires_at, tutor_personality_id, learning_pace";
  let { data, error } = await supabase.from("profiles").select(`${cols}, store_tier, store_expires_at`).eq("id", u.id).maybeSingle();
  // Before the store_* columns exist (phase-1 migration), read without them.
  if (error) ({ data, error } = await supabase.from("profiles").select(cols).eq("id", u.id).maybeSingle());
  if (error) throw error;
  return data as Profile | null;
}

/** savePlacementStatus + saveLanguagePreferences. */
export async function saveProfile(userId: string, patch: Partial<Profile>) {
  if (previewMode) return;
  const { error } = await supabase.from("profiles").update({ ...patch, updated_at: new Date().toISOString() }).eq("id", userId);
  if (error) throw error;
}

const RANK: Record<Tier, number> = { free: 0, pro: 1, premium: 2 };
const active = (tier: Tier | null | undefined, expires: string | null | undefined): Tier =>
  !tier || tier === "free" || (expires && new Date(expires) < new Date()) ? "free" : tier;

/** Higher of the server grant (comps, promo codes) and the verified App Store purchase. */
export function effectiveTier(p: Profile | null): Tier {
  const grant = active(p?.subscription_tier, p?.subscription_expires_at);
  const store = active(p?.store_tier, p?.store_expires_at);
  return RANK[store] > RANK[grant] ? store : grant;
}

// ---------- Decks & cards (DeckRepository) ----------

export interface Card { id: string; front: string; back: string; tip?: string | null }
export interface DeckRef { id: string; layer_code: string; title: string }

/** All curriculum decks for a language pair (2-letter codes), keyed by layer code. */
export async function loadDecks(base: string, target: string): Promise<Record<string, DeckRef>> {
  const { data, error } = await supabase
    .from("decks")
    .select("id, layer_code, title")
    .eq("base_language", base)
    .eq("language_code", target)
    .is("owner_id", null)
    .not("layer_code", "is", null);
  if (error) throw error;
  return Object.fromEntries((data ?? []).map((d) => [d.layer_code, d as DeckRef]));
}

const cardCache = new Map<string, Card[]>();
export async function loadCards(deckId: string): Promise<Card[]> {
  if (cardCache.has(deckId)) return cardCache.get(deckId)!;
  const { data, error } = await supabase.from("cards").select("id, front, back").eq("deck_id", deckId).order("sort_order", { ascending: true });
  if (error) throw error;
  const cards = (data ?? []) as Card[];
  cardCache.set(deckId, cards);
  return cards;
}

/** Which base → target pairs have curriculum decks (one row per pair at layer 1a). */
export async function loadPairs(): Promise<Record<string, string[]> | null> {
  const { data, error } = await supabase.from("decks").select("base_language, language_code").eq("layer_code", "1a").is("owner_id", null);
  if (error || !data?.length) return null;
  const pairs: Record<string, string[]> = {};
  for (const r of data) (pairs[r.base_language] ??= []).includes(r.language_code) || pairs[r.base_language].push(r.language_code);
  return pairs;
}

// ---------- Progress (ProgressService) ----------

export interface CloudProgress {
  totalXP: number;
  streak: number;
  longestStreak: number;
  lastStudyDate: string | null;
  studySeconds: number;
  placementLevel: string | null;
  layers: Record<string, LayerProgress>;
  lessonColumn: boolean; // does layer_progress have lesson_completed yet?
}

export async function loadProgress(userId: string): Promise<CloudProgress> {
  const [up, lp] = await Promise.all([
    supabase.from("user_progress").select("*").eq("user_id", userId).maybeSingle(),
    supabase.from("layer_progress").select("*").eq("user_id", userId),
  ]);
  const u = (up.data ?? {}) as Record<string, any>;
  const rows = (lp.data ?? []) as Record<string, any>[];
  const lessonColumn = rows.some((r) => "lesson_completed" in r);
  const layers: Record<string, LayerProgress> = {};
  for (const r of rows) {
    layers[r.layer_code] = {
      progress: Number(r.progress ?? 0),
      cardsCorrect: Number(r.cards_correct ?? 0),
      cardsReviewed: Number(r.cards_reviewed ?? 0),
      bestScore: Number(r.best_score ?? 0),
      lessonCompleted: !!r.lesson_completed,
      cafeCompleted: !!r.cafe_completed,
      cardIndex: Number(r.card_index ?? 0),
      strugglingWords: Array.isArray(r.struggling_words) ? (r.struggling_words as unknown[]).map(String) : [],
      updatedAt: r.updated_at ?? undefined,
    };
  }
  return {
    totalXP: Number(u.total_xp ?? 0),
    streak: Number(u.current_streak ?? 0),
    longestStreak: Number(u.longest_streak ?? 0),
    lastStudyDate: u.last_study_date ?? null,
    studySeconds: Number(u.total_study_time_seconds ?? 0),
    placementLevel: u.placement_level ?? null,
    layers,
    lessonColumn,
  };
}

export async function saveLayerProgress(userId: string, code: string, p: LayerProgress, cardIndex: number, struggling: string[]) {
  if (previewMode) return;
  const arr = `{${struggling.map((w) => `"${w.replace(/["\\]/g, "")}"`).join(",")}}`;
  const { error } = await supabase.rpc("save_layer_progress", {
    p_user_id: userId, p_layer_code: code, p_progress: S(p.progress), p_card_index: S(cardIndex),
    p_cards_correct: S(p.cardsCorrect), p_cards_reviewed: S(p.cardsReviewed), p_struggling_words: arr,
  });
  if (error) throw error;
}

export interface SessionResult { total_xp?: number; current_level?: number; current_streak?: number; longest_streak?: number }
export async function saveStudySession(userId: string, code: string, r: { reviewed: number; correct: number; xp: number; seconds: number; score: number }): Promise<SessionResult | null> {
  if (previewMode) return null;
  const { data, error } = await supabase.rpc("save_study_session", {
    p_user_id: userId, p_layer_code: code, p_cards_reviewed: S(r.reviewed), p_cards_correct: S(r.correct),
    p_xp_earned: S(r.xp), p_duration_seconds: S(r.seconds), p_score: S(r.score),
  });
  if (error) throw error;
  return (Array.isArray(data) ? data[0] : data) ?? null;
}

export async function completeCafe(userId: string, code: string, words: string[], successRate: number) {
  if (previewMode) return;
  const { error } = await supabase.rpc("complete_cafe_session", {
    p_user_id: userId, p_layer_code: code, p_words_used: `{${words.map((w) => `"${w.replace(/["\\]/g, "")}"`).join(",")}}`, p_success_rate: S(successRate),
  });
  if (error) throw error;
  // CafeLockHelper also upserts the flag directly.
  await supabase.from("layer_progress").upsert({ user_id: userId, layer_code: code, cafe_completed: true, updated_at: new Date().toISOString() }, { onConflict: "user_id,layer_code" });
}

/** Needs migration 20260927120000_add_lesson_completed.sql; returns false if the column isn't there yet. */
export async function saveLessonCompleted(userId: string, code: string): Promise<boolean> {
  if (previewMode) return false;
  const { error } = await supabase.from("layer_progress").upsert({ user_id: userId, layer_code: code, lesson_completed: true, updated_at: new Date().toISOString() }, { onConflict: "user_id,layer_code" });
  return !error;
}

export async function saveFluency(userId: string, score: number, level: string) {
  if (previewMode) return;
  await supabase.rpc("save_fluency", { p_user_id: userId, p_score: S(score), p_level: level });
}

export async function resetProgress(userId: string) {
  if (previewMode) return;
  const { error } = await supabase.rpc("reset_user_progress", { p_user_id: userId });
  if (error) throw error;
}

// ---------- Promo codes (migration 20260928120000_promo_codes) ----------

export interface RedeemResult { ok: boolean; tier?: Tier; expires_at?: string | null; error?: string }

/** Friends & family codes. Server validates and raises profiles.subscription_tier (never downgrades). */
export async function redeemPromoCode(code: string): Promise<RedeemResult> {
  if (previewMode) return { ok: false, error: "not_signed_in" };
  const { data, error } = await supabase.rpc("redeem_promo_code", { p_code: code.trim() });
  if (error) return { ok: false, error: /function .*redeem_promo_code|PGRST202/i.test(error.message) ? "unavailable" : "generic" };
  return data as RedeemResult;
}

// ---------- Shared learning history (same tables the iOS app writes) ----------

/** One row per card review, like CardMemoryService.saveCardMemory on iOS. */
export interface CardMemoryRow {
  card_id: string;
  layer_code: string;
  target_phrase: string;
  base_phrase: string;
  tutor_final_score: number;
  word_match_score: number;
  pronunciation_score: number;
  user_perceived_ease: "hard" | "moderate" | "easy";
  is_mastered: boolean;
  spoke_before_reveal: boolean;
  processing_time_ms: number;
  confidence_mismatch?: string | null;
  timestamp: string;
}

export async function saveCardMemory(userId: string, row: CardMemoryRow) {
  if (previewMode) return;
  const { error } = await supabase.from("card_memory").insert({ ...row, user_id: userId });
  if (error) console.warn("[card_memory]", error.message);
}

/** Recent review history (newest first) for the review queue. */
export async function loadCardMemory(userId: string, limit = 1500): Promise<CardMemoryRow[]> {
  const { data, error } = await supabase
    .from("card_memory")
    .select("card_id, layer_code, target_phrase, base_phrase, tutor_final_score, word_match_score, pronunciation_score, user_perceived_ease, is_mastered, spoke_before_reveal, processing_time_ms, timestamp")
    .eq("user_id", userId)
    .order("timestamp", { ascending: false })
    .limit(limit);
  if (error) { console.warn("[card_memory]", error.message); return []; }
  return (data ?? []) as CardMemoryRow[];
}

/** VocabularyRepository: Café words the learner produced (upsert on user_id,word_text). */
export async function saveVocabularyUsed(userId: string, layerCode: string, words: { target: string; base: string }[], sessionId: string) {
  if (previewMode || !words.length) return;
  const now = new Date().toISOString();
  const { error } = await supabase.from("vocabulary_progress").upsert(
    words.map((w) => ({ user_id: userId, word_text: w.target, base_text: w.base, layer_code: layerCode, was_used: true, last_practiced: now, last_used_at: now, session_id: sessionId, updated_at: now })),
    { onConflict: "user_id,word_text" },
  );
  if (error) console.warn("[vocabulary_progress]", error.message);
}

export interface TutorMemory {
  student_name?: string | null;
  interests?: string[] | null;
  occupation?: string | null;
  learning_goals?: string[] | null;
  weak_areas?: string[] | null;
  strong_areas?: string[] | null;
  session_count?: number | null;
  last_session_date?: string | null;
  last_session_summary?: string | null;
  preferred_topics?: string[] | null;
  conversation_highlights?: string[] | null;
  family_info?: string | null;
  location?: string | null;
  /** JSON string of flat string pairs — the format iOS TutorMemoryService reads/writes. */
  personal_notes?: string | null;
}

export function parsePersonalNotes(v: unknown): Record<string, string> {
  try {
    const o = typeof v === "string" ? JSON.parse(v) : v;
    if (!o || typeof o !== "object") return {};
    return Object.fromEntries(Object.entries(o as Record<string, unknown>).map(([k, x]) => [k, String(x)]));
  } catch { return {}; }
}

/** TutorMemoryService: what the tutor remembers about the learner (shared with iOS). */
export async function loadTutorMemory(userId: string): Promise<TutorMemory | null> {
  const { data, error } = await supabase.from("tutor_memory").select("*").eq("user_id", userId).maybeSingle();
  if (error) { console.warn("[tutor_memory]", error.message); return null; }
  return data as TutorMemory | null;
}

export async function saveTutorMemory(userId: string, patch: TutorMemory) {
  if (previewMode) return;
  const { error } = await supabase.from("tutor_memory").upsert({ ...patch, user_id: userId, updated_at: new Date().toISOString() }, { onConflict: "user_id" });
  if (error) console.warn("[tutor_memory]", error.message);
}

// ---------- Your own decks (custom_phrases + AI decks, shared with iOS) ----------

export interface CustomPhrase { id: string; front: string; back: string; added_at: string }
export interface OwnDeck { id: string; title: string; created_at?: string }

export async function loadCustomPhrases(userId: string): Promise<CustomPhrase[]> {
  if (previewMode) return [];
  const { data, error } = await supabase.from("custom_phrases").select("id, front, back, added_at").eq("user_id", userId).order("added_at", { ascending: false });
  if (error) throw error;
  return (data ?? []) as CustomPhrase[];
}

export async function addCustomPhrase(userId: string, front: string, back: string): Promise<CustomPhrase> {
  const row = { id: crypto.randomUUID(), user_id: userId, front, back, added_at: new Date().toISOString() };
  if (previewMode) return row;
  const { error } = await supabase.from("custom_phrases").insert(row);
  if (error) throw error;
  return row;
}

export async function deleteCustomPhrase(id: string) {
  if (previewMode) return;
  const { error } = await supabase.from("custom_phrases").delete().eq("id", id);
  if (error) throw error;
}

/** AI decks the member generated (owner_id = user, no layer), newest first — same query as iOS. */
export async function loadOwnDecks(userId: string): Promise<OwnDeck[]> {
  if (previewMode) return [];
  const { data, error } = await supabase.from("decks").select("id, title, created_at, layer_code").eq("owner_id", userId).is("layer_code", null).order("created_at", { ascending: false });
  if (error) throw error;
  return (data ?? []) as OwnDeck[];
}

export async function deleteOwnDeck(id: string) {
  if (previewMode) return;
  await supabase.from("cards").delete().eq("deck_id", id);
  const { error } = await supabase.from("decks").delete().eq("id", id);
  if (error) throw error;
}

/** Existing `generate_deck` edge function (same payload as iOS AIContentService). */
export async function generateDeck(p: { topic: string; baseLang: string; targetLang: string; level: string; cardCount: number; userId: string }) {
  const { data, error } = await supabase.functions.invoke("generate_deck", {
    body: { topic: p.topic, deck_title: p.topic, base_lang: p.baseLang, target_lang: p.targetLang, level: p.level, card_count: p.cardCount, user_id: p.userId },
  });
  if (error) throw error;
  const r = data as { success?: boolean; deck_id?: string; message?: string; error?: string };
  if (!r?.success) throw new Error(r?.message ?? r?.error ?? "failed");
  return r.deck_id ?? null;
}
