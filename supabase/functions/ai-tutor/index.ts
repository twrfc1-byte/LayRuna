// ai-tutor — the LayRuna "tutor brain" (see CONTRACT.md).
// v1 modes: chat, lesson, transcribe (kept for backward compatibility).
// v2 modes: scenario, lesson_plan, lesson_reteach, check_answer, cafe_turn, profile_update.
// Requires a signed-in Supabase user (Authorization: Bearer <access token>).
// Secret: OPENAI_API_KEY (set with `supabase secrets set`). SUPABASE_URL, SUPABASE_ANON_KEY and
// SUPABASE_SERVICE_ROLE_KEY are provided automatically to Edge Functions.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.41.1";
import { handleCafeTurn } from "./brain/cafe.ts";
import type { Auth } from "./brain/context.ts";
import { corsHeaders, HttpError, json, str } from "./brain/http.ts";
import { handleLessonPlan, handleLessonReteach } from "./brain/lesson.ts";
import { handleCheckAnswer, handleProfileUpdate, handleScenario, handleTranslate } from "./brain/misc.ts";
import { type ChatMsg, chatJSON as brainChatJSON, OPENAI_TIMEOUT_MS, openAIKey } from "./brain/openai.ts";

const CHAT_MODEL = "gpt-4o-mini";
const MAX_JSON_BODY = 128 * 1024;
const MAX_AUDIO_BYTES = 5 * 1024 * 1024;
const MAX_MESSAGES = 12;
const MAX_MESSAGE_CHARS = 2000;
const MAX_SYSTEM_CHARS = 6000;
const MAX_CARDS = 30;
const MAX_CARD_CHARS = 200;
const ALLOWED_AUDIO = ["audio/webm", "audio/mp4", "audio/ogg", "audio/mpeg", "audio/m4a", "audio/x-m4a", "video/webm", "video/mp4"];

// ---------- helpers ----------

async function requireUser(req: Request): Promise<Auth> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader || !authHeader.startsWith("Bearer ")) {
    throw new HttpError(401, "Missing auth header");
  }
  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    },
  );
  const { data: { user }, error } = await userClient.auth.getUser();
  if (error || !user || (user as { is_anonymous?: boolean }).is_anonymous) {
    throw new HttpError(401, "Sign in required");
  }
  return { userId: user.id, client: userClient };
}

// Very small in-memory per-user limiter (per edge-function instance; best effort only).
// v1 modes: 30/min. v2 modes (tutor brain turns): 60/min, counted separately.
const RATE_WINDOW_MS = 60_000;
const limits = { v1: { max: 30, hits: new Map<string, number[]>() }, v2: { max: 60, hits: new Map<string, number[]>() } };
function rateLimit(userId: string, bucket: "v1" | "v2") {
  const { max, hits } = limits[bucket];
  const now = Date.now();
  const recent = (hits.get(userId) ?? []).filter((t) => now - t < RATE_WINDOW_MS);
  if (recent.length >= max) throw new HttpError(429, "Too many requests, slow down");
  recent.push(now);
  hits.set(userId, recent);
  if (hits.size > 5000) hits.clear();
}

async function chatJSON(system: string, messages: { role: string; content: string }[], maxTokens: number, temperature: number): Promise<Record<string, unknown>> {
  return await brainChatJSON(system, messages as ChatMsg[], { model: CHAT_MODEL, temperature, maxTokens, tag: "v1" });
}

// ---------- mode: chat ----------

async function handleChat(body: Record<string, unknown>): Promise<Response> {
  const baseLang = str(body.baseLanguageName, 60) || "English";
  const targetLang = str(body.targetLanguageName, 60);
  if (!targetLang) throw new HttpError(400, "targetLanguageName is required");
  const system = str(body.system, MAX_SYSTEM_CHARS);

  if (!Array.isArray(body.messages)) throw new HttpError(400, "messages must be an array");
  const messages = body.messages
    .filter((m): m is { role: string; content: string } =>
      !!m && typeof m === "object" &&
      ((m as { role?: unknown }).role === "user" || (m as { role?: unknown }).role === "assistant") &&
      typeof (m as { content?: unknown }).content === "string"
    )
    .map((m) => ({ role: m.role, content: m.content.slice(0, MAX_MESSAGE_CHARS) }))
    .slice(-MAX_MESSAGES);
  if (messages.length === 0) throw new HttpError(400, "messages is empty");

  const fullSystem = `${system}

RESPONSE FORMAT (mandatory): Respond with a single JSON object only, no prose outside it:
{
  "reply": string — your reply in ${targetLang}, 2-3 short sentences,
  "translation": string — the reply translated into ${baseLang},
  "corrections": [{"wrong": string, "right": string, "tip": string (in ${baseLang})}] — 0 to 2 items, only genuine mistakes from the student's LAST message; empty array if none,
  "suggestions": [string] — 2 to 3 short things the student could say next, in ${targetLang}
}`;

  const out = await chatJSON(fullSystem, messages, 220, 0.8);

  const reply = typeof out.reply === "string" ? out.reply.trim() : "";
  if (!reply) throw new HttpError(502, "AI reply missing");
  const translation = typeof out.translation === "string" ? out.translation.trim() : "";
  const corrections = (Array.isArray(out.corrections) ? out.corrections : [])
    .filter((c): c is Record<string, unknown> => !!c && typeof c === "object")
    .map((c) => ({
      wrong: typeof c.wrong === "string" ? c.wrong.trim() : "",
      right: typeof c.right === "string" ? c.right.trim() : "",
      tip: typeof c.tip === "string" ? c.tip.trim() : "",
    }))
    .filter((c) => c.wrong && c.right && c.wrong !== c.right)
    .slice(0, 2);
  const suggestions = (Array.isArray(out.suggestions) ? out.suggestions : [])
    .filter((s): s is string => typeof s === "string" && s.trim().length > 0)
    .map((s) => s.trim())
    .slice(0, 3);

  return json({ reply, translation, corrections, suggestions });
}

// ---------- mode: lesson ----------

type Segment =
  | { kind: "instruction"; text: string }
  | { kind: "mcq"; prompt: string; options: string[]; correctIndex: number; explanation: string };

async function handleLesson(body: Record<string, unknown>): Promise<Response> {
  const baseLang = str(body.baseLanguageName, 60) || "English";
  const targetLang = str(body.targetLanguageName, 60);
  if (!targetLang) throw new HttpError(400, "targetLanguageName is required");
  const layerCode = str(body.layerCode, 40);
  const layerName = str(body.layerName, 120);
  const tutorName = str(body.tutorName, 60) || "your tutor";

  if (!Array.isArray(body.cards)) throw new HttpError(400, "cards must be an array");
  const cards = body.cards
    .filter((c): c is Record<string, unknown> => !!c && typeof c === "object")
    .map((c) => ({ front: str(c.front, MAX_CARD_CHARS), back: str(c.back, MAX_CARD_CHARS) }))
    .filter((c) => c.front || c.back)
    .slice(0, MAX_CARDS);
  if (cards.length === 0) throw new HttpError(400, "cards is empty");

  const system = `You are ${tutorName}, a warm, clear language tutor. You write short guided lessons for a student whose base language is ${baseLang}, learning ${targetLang}.
Respond with a single JSON object only, exactly this shape:
{
  "title": string (in ${baseLang}),
  "segments": [
    {"kind":"instruction","text": string},
    {"kind":"instruction","text": string},
    {"kind":"instruction","text": string},
    {"kind":"mcq","prompt": string,"options":[string,string,string,string],"correctIndex": 0-3,"explanation": string},
    ... exactly 4 "mcq" segments in total
  ]
}
Rules:
- Exactly 3 "instruction" segments followed by exactly 4 "mcq" segments.
- Instruction "text" is written in ${baseLang}, 80-140 words, and highlights ${targetLang} phrases with **bold**.
- MCQ "prompt" and "explanation" are in ${baseLang}; the 4 "options" are ${targetLang} strings, exactly one correct.
- Vary the position of the correct answer. Use only the vocabulary provided plus very common words.`;

  const cardList = cards.map((c, i) => `${i + 1}. ${c.front} — ${c.back}`).join("\n");
  const user = `Lesson layer: ${layerCode}${layerName ? ` (${layerName})` : ""}
Vocabulary cards (${targetLang} — ${baseLang}, either side may be first):
${cardList}`;

  const out = await chatJSON(system, [{ role: "user", content: user }], 1800, 0.7);

  const title = typeof out.title === "string" && out.title.trim() ? out.title.trim() : (layerName || "Lesson");
  const rawSegs = Array.isArray(out.segments) ? out.segments : [];
  const instructions: Segment[] = [];
  const mcqs: Segment[] = [];
  for (const s of rawSegs) {
    if (!s || typeof s !== "object") continue;
    const seg = s as Record<string, unknown>;
    if (seg.kind === "instruction" && typeof seg.text === "string" && seg.text.trim()) {
      instructions.push({ kind: "instruction", text: seg.text.trim() });
    } else if (seg.kind === "mcq") {
      const options = Array.isArray(seg.options) ? seg.options.filter((o): o is string => typeof o === "string").map((o) => o.trim()) : [];
      const idx = typeof seg.correctIndex === "number" ? seg.correctIndex : Number(seg.correctIndex);
      if (
        typeof seg.prompt === "string" && seg.prompt.trim() &&
        options.length === 4 && options.every((o) => o.length > 0) &&
        Number.isInteger(idx) && idx >= 0 && idx <= 3
      ) {
        mcqs.push({
          kind: "mcq",
          prompt: seg.prompt.trim(),
          options,
          correctIndex: idx,
          explanation: typeof seg.explanation === "string" ? seg.explanation.trim() : "",
        });
      }
    }
  }
  if (instructions.length < 1 || mcqs.length < 1) {
    throw new HttpError(502, "AI returned an invalid lesson");
  }

  return json({ title, segments: [...instructions.slice(0, 3), ...mcqs.slice(0, 4)] });
}

// ---------- mode: transcribe ----------

async function handleTranscribe(req: Request): Promise<Response> {
  const len = Number(req.headers.get("content-length") ?? "0");
  if (len > MAX_AUDIO_BYTES + 64 * 1024) throw new HttpError(413, "Audio too large (max 5MB)");

  let form: FormData;
  try {
    form = await req.formData();
  } catch {
    throw new HttpError(400, "Invalid multipart body");
  }
  const file = form.get("file");
  if (!(file instanceof File)) throw new HttpError(400, "file is required");
  if (file.size === 0) throw new HttpError(400, "file is empty");
  if (file.size > MAX_AUDIO_BYTES) throw new HttpError(413, "Audio too large (max 5MB)");
  const type = (file.type || "").split(";")[0].trim().toLowerCase();
  if (type && !ALLOWED_AUDIO.includes(type)) throw new HttpError(415, `Unsupported audio type: ${type}`);

  const language = str(form.get("language"), 5).toLowerCase();
  const prompt = str(form.get("prompt"), 500);

  // Whisper infers format from the filename extension.
  const ext = type.includes("mp4") || type.includes("m4a") ? "mp4"
    : type.includes("ogg") ? "ogg"
    : type.includes("mpeg") ? "mp3"
    : "webm";
  const upstream = new FormData();
  upstream.append("file", file, `audio.${ext}`);
  upstream.append("model", "whisper-1");
  upstream.append("response_format", "json");
  if (/^[a-z]{2}$/.test(language)) upstream.append("language", language);
  if (prompt) upstream.append("prompt", prompt);

  let res: Response;
  try {
    res = await fetch("https://api.openai.com/v1/audio/transcriptions", {
      method: "POST",
      headers: { "Authorization": `Bearer ${openAIKey()}` },
      body: upstream,
      signal: AbortSignal.timeout(OPENAI_TIMEOUT_MS),
    });
  } catch (e) {
    if (e instanceof HttpError) throw e;
    console.error("OpenAI transcription: timeout/network error");
    throw new HttpError(502, "Transcription failed");
  }
  if (!res.ok) {
    const detail = (await res.text().catch(() => "")).slice(0, 300);
    console.error(`OpenAI transcription error ${res.status}: ${detail}`);
    throw new HttpError(502, `Transcription failed (${res.status})`);
  }
  const data = await res.json();
  return json({ text: typeof data?.text === "string" ? data.text.trim() : "" });
}

// ---------- entry ----------

const V2_MODES = new Set(["scenario", "lesson_plan", "lesson_reteach", "check_answer", "cafe_turn", "profile_update", "translate"]);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const auth = await requireUser(req);

    const contentType = (req.headers.get("content-type") ?? "").toLowerCase();
    if (contentType.startsWith("multipart/form-data")) {
      rateLimit(auth.userId, "v1");
      return await handleTranscribe(req);
    }

    const raw = await req.text();
    if (raw.length > MAX_JSON_BODY) throw new HttpError(413, "Request too large");
    let body: Record<string, unknown>;
    try {
      body = JSON.parse(raw);
    } catch {
      throw new HttpError(400, "Invalid JSON");
    }
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new HttpError(400, "Invalid JSON");

    const mode = typeof body.mode === "string" ? body.mode : "";
    rateLimit(auth.userId, V2_MODES.has(mode) ? "v2" : "v1");

    switch (mode) {
      case "chat":
        return await handleChat(body);
      case "lesson":
        return await handleLesson(body);
      case "transcribe":
        throw new HttpError(400, "transcribe must be sent as multipart/form-data");
      case "scenario":
        return handleScenario(body);
      case "lesson_plan":
        return await handleLessonPlan(body, auth);
      case "lesson_reteach":
        return await handleLessonReteach(body, auth);
      case "check_answer":
        return await handleCheckAnswer(body);
      case "cafe_turn":
        return await handleCafeTurn(body, auth);
      case "profile_update":
        return await handleProfileUpdate(body, auth);
      case "translate":
        return await handleTranslate(body);
      default:
        throw new HttpError(400, `mode must be one of: chat, lesson, transcribe, ${[...V2_MODES].join(", ")}`);
    }
  } catch (e) {
    if (e instanceof HttpError) return json({ error: e.message }, e.status);
    console.error("ai-tutor error", (e as Error)?.name ?? "unknown", String((e as Error)?.message ?? "").slice(0, 120));
    return json({ error: "Internal error" }, 500);
  }
});
