// elevenlabs-tts — server-side proxy for ElevenLabs text-to-speech.
// Requires a signed-in Supabase user (Authorization: Bearer <access token>).
// Secret: ELEVENLABS_API_KEY (set with `supabase secrets set`).
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.41.1";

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
const ALLOWED_VOICES = new Set(Object.values(VOICES));

const MAX_TEXT = 1000;
const MAX_BODY_BYTES = 16 * 1024;
const MODEL_QUALITY = "eleven_multilingual_v2";
const MODEL_FAST = "eleven_turbo_v2_5";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function requireUser(req: Request): Promise<Response | null> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader || !authHeader.startsWith("Bearer ")) {
    return json({ error: "Missing auth header" }, 401);
  }
  const userClient = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authHeader } } },
  );
  const { data: { user }, error } = await userClient.auth.getUser();
  if (error || !user || (user as { is_anonymous?: boolean }).is_anonymous) {
    return json({ error: "Sign in required" }, 401);
  }
  return null;
}

function resolveVoice(voiceId: unknown, personalityId: unknown): string {
  if (typeof voiceId === "string" && ALLOWED_VOICES.has(voiceId)) return voiceId;
  if (typeof personalityId === "string" && VOICES[personalityId]) return VOICES[personalityId];
  return FALLBACK_VOICE;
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
    const authFail = await requireUser(req);
    if (authFail) return authFail;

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

    const text = typeof body.text === "string" ? body.text.trim() : "";
    if (!text) return json({ error: "text is required" }, 400);
    if (text.length > MAX_TEXT) {
      return json({ error: `text exceeds ${MAX_TEXT} characters` }, 400);
    }

    const voiceId = resolveVoice(body.voiceId, body.personalityId);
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
    console.error("elevenlabs-tts error", e);
    return json({ error: "Internal error" }, 500);
  }
});
