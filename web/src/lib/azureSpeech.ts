// Speech → text (+ pronunciation) with Azure Speech, the web twin of iOS `Core/SpeechService.swift`
// (CONTRACT.md "Phase 3" → Speech). The Azure key never reaches the browser: a short-lived token
// comes from the `speech-token` edge function.
//
// Honest by design: what the learner said always comes from an UNBIASED recognition. A reference
// text (the phrase being practised) is only used in a second, parallel request whose scores are
// kept and whose words are thrown away — Azure biases its transcript toward the reference.
import { supabase, previewMode } from "./supabase";

export interface PronunciationWord {
  word: string;
  /** 0–100 */
  accuracy: number;
  /** null/"None", "Mispronunciation", "Omission", "Insertion" */
  error: string | null;
}

export interface PronunciationScore {
  /** 0–100 (PronScore) */
  overall: number;
  accuracy: number;
  fluency: number;
  completeness: number;
  words: PronunciationWord[];
}

export interface SpeechResult {
  /** Lexical form ("quiero un mesa para tres") — use for answer matching. */
  text: string;
  /** Formatted for captions ("Quiero un mesa para 3."). */
  display: string;
  pronunciation?: PronunciationScore;
}

export type SpeechErrorKind = "not_signed_in" | "not_configured" | "unavailable" | "nothing_heard";

export class SpeechError extends Error {
  constructor(readonly kind: SpeechErrorKind, message?: string, readonly status?: number) {
    super(message ?? kind);
    this.name = "SpeechError";
  }
}

/** Words worth coaching: scored below 60 or flagged by Azure. */
export function weakWords(p: PronunciationScore | null | undefined): PronunciationWord[] {
  if (!p) return [];
  return p.words.filter((w) => w.accuracy < 60 || (!!w.error && w.error !== "None"));
}

// ---------- Token ----------

interface Token { token: string; region: string; pronunciation: boolean; expires: number }
let token: Token | null = null;
let pendingToken: Promise<Token> | null = null;

async function statusAndBody(error: unknown): Promise<{ status?: number; code?: string }> {
  const ctx = (error as { context?: unknown })?.context;
  if (ctx instanceof Response) {
    let code: string | undefined;
    try { code = ((await ctx.clone().json()) as { code?: string })?.code; } catch { /* not JSON */ }
    return { status: ctx.status, code };
  }
  return {};
}

async function fetchToken(): Promise<Token> {
  if (previewMode) throw new SpeechError("not_configured", "preview mode");
  const { data, error } = await supabase.functions.invoke("speech-token", { body: {} });
  if (error) {
    const { status, code } = await statusAndBody(error);
    if (status === 503 && code === "not_configured") throw new SpeechError("not_configured", "Azure Speech is not configured on the server", 503);
    if (status === 401) throw new SpeechError("not_signed_in", "not signed in", 401);
    throw new SpeechError("unavailable", `speech-token ${status ?? "network"}${code ? ` ${code}` : ""}`, status);
  }
  const d = data as { token?: string; region?: string; expiresInSeconds?: number; pronunciation?: boolean } | null;
  if (!d?.token || !d.region) throw new SpeechError("unavailable", "speech-token: empty response");
  const ttl = typeof d.expiresInSeconds === "number" ? d.expiresInSeconds : 600;
  return { token: d.token, region: d.region, pronunciation: !!d.pronunciation, expires: Date.now() + (ttl - 60) * 1000 };
}

/** The cached token, refreshed ~60 s before it expires. */
async function currentToken(): Promise<Token> {
  if (token && token.expires > Date.now()) return token;
  if (!pendingToken) {
    pendingToken = fetchToken().then((t) => { token = t; return t; }).finally(() => { pendingToken = null; });
  }
  return pendingToken;
}

/** Whether this learner's plan includes pronunciation scoring (Pro / Premium). */
export async function pronunciationAvailable(): Promise<boolean> {
  try { return (await currentToken()).pronunciation; } catch { return false; }
}

// ---------- Recognition ----------

/** UTF-8 safe base64. */
function b64(s: string): string {
  const bytes = new TextEncoder().encode(s);
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin);
}

type Json = Record<string, unknown>;
const num = (d: Json, k: string) => (typeof d[k] === "number" ? (d[k] as number) : Number(d[k]) || 0);

/** Azure returns the scores either flat on the NBest item or nested under "PronunciationAssessment". */
export function parseScore(best: Json | undefined): PronunciationScore | undefined {
  if (!best) return undefined;
  const pa = (best.PronunciationAssessment as Json | undefined) ?? best;
  if (pa.AccuracyScore === undefined && pa.PronScore === undefined) return undefined;
  const words = ((best.Words as Json[] | undefined) ?? []).map((w) => {
    const wa = (w.PronunciationAssessment as Json | undefined) ?? w;
    return { word: String(w.Word ?? ""), accuracy: num(wa, "AccuracyScore"), error: typeof wa.ErrorType === "string" ? (wa.ErrorType as string) : null };
  });
  return { overall: num(pa, "PronScore"), accuracy: num(pa, "AccuracyScore"), fluency: num(pa, "FluencyScore"), completeness: num(pa, "CompletenessScore"), words };
}

async function azureRecognize(wav: Blob, locale: string, reference: string | null, t: Token): Promise<SpeechResult> {
  const url = `https://${t.region}.stt.speech.microsoft.com/speech/recognition/conversation/cognitiveservices/v1?language=${encodeURIComponent(locale)}&format=detailed`;
  const headers: Record<string, string> = {
    Authorization: `Bearer ${t.token}`,
    "Content-Type": "audio/wav; codecs=audio/pcm; samplerate=16000",
    Accept: "application/json",
  };
  if (reference) {
    headers["Pronunciation-Assessment"] = b64(JSON.stringify({
      ReferenceText: reference, GradingSystem: "HundredMark", Granularity: "Phoneme", Dimension: "Comprehensive", EnableMiscue: true,
    }));
  }
  // Azure throttles bursts (429 — the free tier allows ~20 requests a minute, and a scored turn
  // uses two): wait as long as it asks (capped) and try again before reporting an outage.
  let res!: Response;
  for (let attempt = 0; attempt < 3; attempt++) {
    const abort = new AbortController();
    const timer = window.setTimeout(() => abort.abort(), 15000);
    try {
      res = await fetch(url, { method: "POST", headers, body: wav, signal: abort.signal });
    } catch (e) {
      throw new SpeechError("unavailable", `azure: ${(e as Error)?.message ?? e}`);
    } finally {
      window.clearTimeout(timer);
    }
    if (res.status !== 429 || attempt === 2) break;
    const wait = Math.min(Math.max(Number(res.headers.get("Retry-After")) || attempt + 1, 0.5), 4);
    await new Promise((r) => window.setTimeout(r, wait * 1000));
  }
  if (res.status === 401) token = null; // expired early: the retry fetches a new one
  // 400 = audio Azure can't use (retrying won't help): treat as "didn't catch that". Everything
  // else (401 expired token, 429 throttling, 5xx) is an outage: the engine retries.
  if (res.status === 400) throw new SpeechError("nothing_heard", "azure 400");
  if (!res.ok) throw new SpeechError("unavailable", `azure ${res.status}`);
  let obj: Json;
  try { obj = (await res.json()) as Json; } catch { throw new SpeechError("unavailable", "azure: bad JSON"); }
  const status = obj.RecognitionStatus as string | undefined;
  if (status !== "Success") {
    if (status === "NoMatch" || status === "InitialSilenceTimeout" || status === "BabbleTimeout") throw new SpeechError("nothing_heard");
    throw new SpeechError("unavailable", `azure ${status ?? "?"}`);
  }
  const best = (obj.NBest as Json[] | undefined)?.[0];
  const display = String(best?.Display ?? obj.DisplayText ?? "").trim();
  // Lexical spells numbers out as words, without punctuation or casing — best for matching.
  const lexical = String(best?.Lexical ?? display).trim();
  // Silence / noise comes back as "Success" with empty text.
  if (!lexical && !display) throw new SpeechError("nothing_heard");
  return { text: lexical || display, display: display || lexical, pronunciation: reference ? parseScore(best) : undefined };
}

/**
 * Recognises one turn. `locale` is the language being spoken (the target TTS code, e.g. "es-ES").
 * `reference`, when given, is the phrase being practised — used ONLY to score pronunciation, and
 * only when the plan includes it. Throws SpeechError("nothing_heard") for silence.
 */
export async function recognize(wav: Blob, locale: string, reference?: string | null): Promise<SpeechResult> {
  const t = await currentToken();
  if (!reference || !t.pronunciation) return azureRecognize(wav, locale, null, t);
  const [plain, scored] = await Promise.all([
    azureRecognize(wav, locale, null, t),
    azureRecognize(wav, locale, reference, t).catch(() => null),
  ]);
  return { text: plain.text, display: plain.display, pronunciation: scored?.pronunciation };
}

/**
 * Pronunciation of an unscripted turn (Café): scored against what was recognised, AFTER the
 * unbiased recognition, so it can't change the transcript. Null when not on the plan or on failure.
 */
export async function scoreAgainst(wav: Blob, locale: string, text: string): Promise<PronunciationScore | null> {
  try {
    const t = await currentToken();
    if (!t.pronunciation || !text.trim()) return null;
    return (await azureRecognize(wav, locale, text, t)).pronunciation ?? null;
  } catch {
    return null;
  }
}
