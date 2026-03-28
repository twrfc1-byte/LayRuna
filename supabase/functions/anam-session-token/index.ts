// Supabase Edge Function: create Anam session token server-side (never expose ANAM_API_KEY in the app).
// Request body (JSON, from Swift): tutorId, targetLanguage, baseLanguage, userName, layerCode, layerWords[], sessionType, optional avatarId
// Builds personaConfig (systemPrompt, languageCode, audio passthrough) for POST https://api.anam.ai/v1/auth/session-token

const ANAM_SESSION_URL = "https://api.anam.ai/v1/auth/session-token";

/**
 * LayRuna Sofia — Anam avatar UUID (must appear in GET /v1/avatars for your `ANAM_API_KEY`).
 * Default: stock "Sophie" sofa (from Anam catalog). Override via body, `ANAM_AVATAR_ID`, or change here.
 */
const LAYRUNA_DEFAULT_ANAM_AVATAR_ID = "6dbc1e47-7768-403e-878a-94d7fcc3677b";

/** Resolve avatar id for `personaConfig.avatarId`. */
function resolveAvatarId(body: SessionBody): string | null {
  const fromBody =
    typeof body.avatarId === "string" && body.avatarId.trim().length > 0
      ? body.avatarId.trim()
      : null;
  if (fromBody) return fromBody;
  const fromEnv = Deno.env.get("ANAM_AVATAR_ID")?.trim();
  if (fromEnv && fromEnv.length > 0) return fromEnv;
  const fallback = LAYRUNA_DEFAULT_ANAM_AVATAR_ID.trim();
  if (fallback.length > 0) return fallback;
  return null;
}

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

type SessionBody = {
  tutorId?: string;
  targetLanguage?: string;
  baseLanguage?: string;
  userName?: string;
  layerCode?: string;
  layerWords?: string[];
  sessionType?: string;
  avatarId?: string;
};

function iso639FromLocale(code: string | undefined): string {
  if (!code || typeof code !== "string") return "en";
  const t = code.trim().toLowerCase();
  if (t.length >= 2) return t.slice(0, 2);
  return "en";
}

function buildSystemPrompt(b: SessionBody): string {
  const tutor = (b.tutorId || "sofia").slice(0, 40);
  const name = (b.userName || "Learner").slice(0, 80);
  const target = (b.targetLanguage || "es").slice(0, 32);
  const base = (b.baseLanguage || "en").slice(0, 32);
  const layer = (b.layerCode || "1a").slice(0, 16);
  const words = Array.isArray(b.layerWords)
    ? b.layerWords.map((w) => String(w).slice(0, 64)).filter(Boolean).slice(0, 60)
    : [];
  const st = (b.sessionType || "cafe").slice(0, 24);
  const vocab = words.length ? words.join(", ") : "(none listed yet)";
  return (
    `You are ${tutor}, a warm LayRuna café tutor (Sofia) helping ${name} practice conversation. ` +
    `Session type: ${st}. Learner speaks ${base} and is learning ${target}. ` +
    `Current curriculum layer: ${layer}. Vocabulary to weave in when natural: ${vocab}. ` +
    `You speak with the user in the target language (${target}) with brief, encouraging replies. ` +
    `The mobile app may also send lines for you to speak via talk(); stay consistent with this persona.`
  );
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  const rawKey = Deno.env.get("ANAM_API_KEY");
  const anamKey = rawKey?.trim();
  if (!anamKey) {
    const detail =
      rawKey === undefined
        ? "Secret ANAM_API_KEY is not set for this project (or wrong Supabase project)."
        : "ANAM_API_KEY is set but empty/whitespace — re-save the secret value.";
    return new Response(
      JSON.stringify({
        error: "ANAM_API_KEY not configured",
        detail,
      }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }

  let body: SessionBody = {};
  try {
    const text = await req.text();
    if (text && text.trim()) {
      body = JSON.parse(text) as SessionBody;
    }
  } catch {
    body = {};
  }

  const avatarId = resolveAvatarId(body);
  if (!avatarId) {
    return new Response(
      JSON.stringify({
        error: "avatar_id_required",
        detail:
          "Set a valid Anam avatar UUID: Supabase secret ANAM_AVATAR_ID and/or send avatarId from the app (LayRunaConfig.sofiaAnamAvatarId). Copy the id from Anam Dashboard → Avatars for your API key.",
      }),
      {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
  const systemPrompt = buildSystemPrompt(body);
  const languageCode = iso639FromLocale(body.targetLanguage);

  // Built-in Anam conversation + voice (no external TTS passthrough).
  const personaConfig: Record<string, unknown> = {
    name: "Sofia",
    avatarId,
    systemPrompt,
    languageCode,
    skipGreeting: true,
  };

  const defaultLlm = Deno.env.get("ANAM_DEFAULT_LLM_ID")?.trim();
  if (defaultLlm) {
    personaConfig.llmId = defaultLlm;
  }

  try {
    const payload = JSON.stringify({ personaConfig });
    console.log(
      "anam-session-token: calling Anam with avatarId (first 8 chars):",
      avatarId.slice(0, 8) + "…",
    );

    const res = await fetch(ANAM_SESSION_URL, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${anamKey}`,
        "Content-Type": "application/json",
      },
      body: payload,
    });

    const text = await res.text();
    // Echo which avatar was sent so the app / logs can confirm secrets vs stale deploys.
    if (res.ok && text.trim().startsWith("{")) {
      try {
        const parsed = JSON.parse(text) as Record<string, unknown>;
        parsed._layrunaAvatarIdUsed = avatarId;
        return new Response(JSON.stringify(parsed), {
          status: res.status,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      } catch {
        /* fall through */
      }
    }
    return new Response(text, {
      status: res.status,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
