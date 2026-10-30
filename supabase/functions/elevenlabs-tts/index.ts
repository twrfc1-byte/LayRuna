// elevenlabs-tts — server-side proxy for ElevenLabs text-to-speech.
// Requires a signed-in Supabase user (Authorization: Bearer <access token>).
// Secret: ELEVENLABS_API_KEY (set with `supabase secrets set`).
import { consume, GuardError, requireMember } from "../_shared/guard.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// Must match the iOS app's personality -> voice map.
const VOICES: Record<string, string> = {
  friendly: "EXAVITQu4vr4xnSDxMaL", // Bella / Sofia
  direct: "onwK4e9ZLuTAKqWW03F9", // Daniel / George
  playful: "jBpfuIE2acCO8z3wKNLl", // Gigi / Kayla
  calm: "pFZP5JQG7iQjIQuC4Bku", // Lily / Claudia
  business: "nPczCjzI2devNBz1zQrb", // Brian / Fred
};
const FALLBACK_VOICE = "EXAVITQu4vr4xnSDxMaL";

// Native-dialect voices: target locale (or 2-letter language) → personality → ElevenLabs voice id.
// The tutor is a native speaker of the dialect being learned and keeps that voice (and accent)
// even when explaining in the learner's own language. Missing entries use the defaults above.
// Overridable without a deploy via the TUTOR_DIALECT_VOICES secret (same JSON shape).
const DIALECT_VOICES: Record<string, Record<string, string>> = {
  // Spanish (Spain) — Castilian voices from the ElevenLabs Voice Library.
  "es-ES": {
    friendly: "AxFLn9byyiDbMn5fmyqu", // Sofia   · Aitana — warm, friendly, expressive
    playful: "Sp57wugtIMQc3lhms94f",  // Kayla   · Cora — relaxed & natural
    calm: "KHCvMklQZZo0O30ERnVn",     // Claudia · Sara Martín — gentle and layered
    direct: "Xdk5eWaS3lO6Yz2HBOBv",   // George  · Gabriel Blanco — measured and relatable
    business: "6xftrpatV0jGmFHxDjUv", // Fred    · Martín Osborne — mature and polished
  },
  // Spanish (Mexico)
  "es-MX": {
    friendly: "twZzvyYIl5ntDHC1Vatv", // Sofia   · Angélica — friendly, energetic
    playful: "ewn5JTa3lNPY8QVuZJi6",  // Kayla   · Ana Sofía — conversational
    calm: "TjzGVFe6ML7YmlZPwRGG",     // Claudia · Dany
    direct: "vPrtQbTwtAoP87VnQmID",   // George  · Mateo Aragón — warm, clear
    business: "iDEmt5MnqUotdwCIVplo", // Fred    · Enrique Mondragón — elegant
  },
};

function dialectVoices(): Record<string, Record<string, string>> {
  try {
    const env = JSON.parse(Deno.env.get("TUTOR_DIALECT_VOICES") ?? "{}");
    return { ...DIALECT_VOICES, ...(env && typeof env === "object" ? env : {}) };
  } catch {
    return DIALECT_VOICES;
  }
}
const ALLOWED_VOICES = () => new Set([
  ...Object.values(VOICES),
  ...Object.values(dialectVoices()).flatMap((m) => Object.values(m)),
]);

const MAX_TEXT = 2000;
const MAX_BODY_BYTES = 32 * 1024;
const MODEL_QUALITY = "eleven_multilingual_v2";
const MODEL_FAST = "eleven_turbo_v2_5";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function resolveVoice(voiceId: unknown, personalityId: unknown, targetLocale: unknown): string {
  // 1) A native voice for the dialect being learned always wins.
  if (typeof personalityId === "string" && typeof targetLocale === "string" && targetLocale) {
    const map = dialectVoices();
    const exact = Object.keys(map).find((k) => k.toLowerCase() === targetLocale.toLowerCase());
    const lang = targetLocale.slice(0, 2).toLowerCase();
    const hit = (exact && map[exact]?.[personalityId]) || map[lang]?.[personalityId];
    if (hit) return hit;
  }
  if (typeof voiceId === "string" && ALLOWED_VOICES().has(voiceId)) return voiceId;
  if (typeof personalityId === "string" && VOICES[personalityId]) return VOICES[personalityId];
  return FALLBACK_VOICE;
}

// Only these accounts may add Voice Library voices to the ElevenLabs account (uses paid voice slots).
const ADMIN_USER_IDS = new Set(["e1fc2e7b-d952-426c-9d81-88b7e592fd35", ...(Deno.env.get("ADMIN_USER_IDS") ?? "").split(",").map((x) => x.trim()).filter(Boolean)]);

/** Admin: adds Voice Library voices to the account so the API can use them. body.voices: [{owner, id, name}] */
async function addVoices(apiKey: string, body: Record<string, unknown>): Promise<Response> {
  const list = Array.isArray(body.voices) ? (body.voices as Record<string, unknown>[]).slice(0, 10) : [];
  const results: Record<string, unknown>[] = [];
  for (const v of list) {
    const owner = typeof v.owner === "string" ? v.owner : "", id = typeof v.id === "string" ? v.id : "";
    const name = typeof v.name === "string" ? v.name.slice(0, 60) : id;
    if (!owner || !id) { results.push({ id, error: "owner and id required" }); continue; }
    const r = await fetch(`https://api.elevenlabs.io/v1/voices/add/${encodeURIComponent(owner)}/${encodeURIComponent(id)}`, {
      method: "POST",
      headers: { "xi-api-key": apiKey, "Content-Type": "application/json" },
      body: JSON.stringify({ new_name: name }),
    });
    const out = await r.json().catch(() => ({}));
    results.push({ id, name, status: r.status, voice_id: out?.voice_id ?? null, detail: r.ok ? null : JSON.stringify(out).slice(0, 200) });
  }
  return json({ results });
}

/** Voices on this ElevenLabs account plus a Voice Library search, for choosing native-dialect tutors. */
async function listVoices(apiKey: string, body: Record<string, unknown>): Promise<Response> {
  const q = (k: string) => (typeof body[k] === "string" ? (body[k] as string).slice(0, 40) : "");
  const headers = { "xi-api-key": apiKey };
  const mine = await fetch("https://api.elevenlabs.io/v1/voices", { headers }).then((r) => r.ok ? r.json() : { voices: [] }).catch(() => ({ voices: [] }));
  const params = new URLSearchParams({ page_size: "30", sort: "trending" });
  for (const k of ["language", "accent", "gender", "age", "search", "use_cases"]) if (q(k)) params.set(k, q(k));
  const lib = await fetch(`https://api.elevenlabs.io/v1/shared-voices?${params}`, { headers }).then((r) => r.ok ? r.json() : { voices: [] }).catch(() => ({ voices: [] }));
  const sub = await fetch("https://api.elevenlabs.io/v1/user/subscription", { headers }).then((r) => r.ok ? r.json() : null).catch(() => null);
  return json({
    plan: sub ? { tier: sub.tier, characters_used: sub.character_count, characters_limit: sub.character_limit, voice_slots_used: sub.voice_slots_used, voice_limit: sub.voice_limit, resets_unix: sub.next_character_count_reset_unix } : null,
    mapped: dialectVoices(),
    account: (mine.voices ?? []).map((v: Record<string, unknown>) => ({ id: v.voice_id, name: v.name, category: v.category, labels: v.labels, preview: v.preview_url })),
    library: (lib.voices ?? []).map((v: Record<string, unknown>) => ({
      id: v.voice_id, owner: v.public_owner_id, name: v.name, language: v.language, accent: v.accent, gender: v.gender, age: v.age,
      descriptive: v.descriptive, use_case: v.use_case, category: v.category, description: typeof v.description === "string" ? v.description.slice(0, 160) : null,
      preview: v.preview_url, free_users_allowed: v.free_users_allowed,
    })),
  });
}

function clampSpeed(speed: unknown): number {
  const n = typeof speed === "number" && Number.isFinite(speed) ? speed : 1.0;
  return Math.min(1.1, Math.max(0.8, n));
}

async function synthesize(
  apiKey: string,
  voiceId: string,
  text: string,
  modelId: string,
  speed: number,
  pcm = false,
): Promise<Response> {
  return await fetch(
    `https://api.elevenlabs.io/v1/text-to-speech/${voiceId}?output_format=${pcm ? "pcm_16000" : "mp3_44100_128"}`,
    {
      method: "POST",
      headers: {
        "xi-api-key": apiKey,
        "Content-Type": "application/json",
        "Accept": pcm ? "audio/pcm" : "audio/mpeg",
      },
      body: JSON.stringify({
        text,
        model_id: modelId,
        voice_settings: {
          stability: 0.5,
          similarity_boost: 0.75,
          style: 0,
          use_speaker_boost: true,
          speed,
        },
      }),
    },
  );
}

async function upstreamError(res: Response): Promise<string> {
  let detail = "";
  try {
    detail = (await res.text()).slice(0, 300);
  } catch { /* ignore */ }
  console.error(`ElevenLabs error ${res.status}: ${detail}`);
  return `ElevenLabs request failed (${res.status})`;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  try {
    const member = await requireMember(req);

    const apiKey = Deno.env.get("ELEVENLABS_API_KEY");
    if (!apiKey) return json({ error: "TTS not configured" }, 500);

    const raw = await req.text();
    if (raw.length > MAX_BODY_BYTES) return json({ error: "Request too large" }, 413);

    let body: Record<string, unknown>;
    try {
      body = JSON.parse(raw);
    } catch {
      return json({ error: "Invalid JSON" }, 400);
    }
    if (!body || typeof body !== "object") return json({ error: "Invalid JSON" }, 400);

    if (body.mode === "voices") return await listVoices(apiKey, body);
    if (body.mode === "add_voices") {
      if (!ADMIN_USER_IDS.has(member.userId)) return json({ error: "Not allowed", code: "admin_only" }, 403);
      return await addVoices(apiKey, body);
    }

    const text = typeof body.text === "string" ? body.text.trim() : "";
    if (!text) return json({ error: "text is required" }, 400);
    if (text.length > MAX_TEXT) {
      return json({ error: `text exceeds ${MAX_TEXT} characters` }, 400);
    }
    // Daily fair-use allowance, charged by characters (ElevenLabs bills per character).
    await consume(member, "tts_chars", text.length);

    const voiceId = resolveVoice(body.voiceId, body.personalityId, body.targetLocale);
    const speed = clampSpeed(body.speed);
    const fast = body.model === "fast";
    // "pcm16": raw 16 kHz mono 16-bit PCM for the Anam live avatar (audio passthrough).
    const pcm = body.format === "pcm16";

    let res = await synthesize(apiKey, voiceId, text, fast ? MODEL_FAST : MODEL_QUALITY, speed, pcm);
    if (!res.ok && fast) {
      await upstreamError(res);
      res = await synthesize(apiKey, voiceId, text, MODEL_QUALITY, speed, pcm);
    }
    if (!res.ok) {
      return json({ error: await upstreamError(res) }, 502);
    }

    const audio = await res.arrayBuffer();
    return new Response(audio, {
      status: 200,
      headers: {
        ...corsHeaders,
        "Content-Type": pcm ? "audio/pcm" : "audio/mpeg",
        "Cache-Control": "private, max-age=86400",
      },
    });
  } catch (e) {
    if (e instanceof GuardError) return json({ error: e.message, code: e.code }, e.status);
    console.error("elevenlabs-tts error", e);
    return json({ error: "Internal error" }, 500);
  }
});
