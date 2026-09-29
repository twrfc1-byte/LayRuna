// Anam live avatar (server side; ANAM_API_KEY never reaches the app).
//
// POST {mode:"avatars", search?}  → the avatars this Anam account can use (for choosing one per tutor).
// POST {mode:"session", tutorId}  → a 1-hour session token for that tutor's avatar, Premium only.
//
// The avatar only moves its face: LayRuna keeps its own tutor brain (ai-tutor) and ElevenLabs
// voices, and the app streams that audio into the avatar (audio passthrough), so web and iOS
// sound the same whether or not the live avatar is on.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.41.1";

const ANAM_API = "https://api.anam.ai/v1";
const MAX_SESSION_SECONDS = 20 * 60;

/** Tutor personality → Anam avatar id. Overridable with the ANAM_TUTOR_AVATARS secret (JSON). */
const DEFAULT_TUTOR_AVATARS: Record<string, string> = {
  // friendly (Sofia), direct (George), playful (Kayla), calm (Claudia), business (Fred)
  friendly: "bd674af8-8a61-4649-b003-877d5445f570", // "Sophia" — custom 3D Sofia in the classroom
};

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
}

function tutorAvatars(): Record<string, string> {
  try {
    const env = JSON.parse(Deno.env.get("ANAM_TUTOR_AVATARS") ?? "{}");
    return { ...DEFAULT_TUTOR_AVATARS, ...(env && typeof env === "object" ? env : {}) };
  } catch {
    return DEFAULT_TUTOR_AVATARS;
  }
}

/** Same rule as the apps: a paid tier counts until subscription_expires_at. */
function effectiveTier(p: { subscription_tier?: string | null; subscription_expires_at?: string | null } | null): string {
  const tier = p?.subscription_tier ?? "free";
  if (tier !== "free" && p?.subscription_expires_at && new Date(p.subscription_expires_at) < new Date()) return "free";
  return tier;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const auth = req.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) return json({ error: "Missing auth header" }, 401);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
  });
  const { data: { user } } = await db.auth.getUser();
  if (!user) return json({ error: "Not signed in" }, 401);

  const key = Deno.env.get("ANAM_API_KEY");
  if (!key) return json({ error: "Live avatar not configured", code: "not_configured" }, 503);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON" }, 400);
  }

  try {
    if (body.mode === "avatars") {
      const search = typeof body.search === "string" ? body.search.slice(0, 60) : "";
      const res = await fetch(`${ANAM_API}/avatars?perPage=100${search ? `&search=${encodeURIComponent(search)}` : ""}`, {
        headers: { Authorization: `Bearer ${key}` },
      });
      if (!res.ok) return json({ error: `Anam avatars failed (${res.status})` }, 502);
      const out = await res.json();
      const list = Array.isArray(out?.data) ? out.data : Array.isArray(out) ? out : [];
      return json({
        mapped: tutorAvatars(),
        avatars: list.map((a: Record<string, unknown>) => ({
          id: a.id, name: a.displayName, variant: a.variantName, image: a.imageUrl ?? a.portraitImageUrl,
          style: a.renderStyle, description: a.description,
        })),
      });
    }

    if (body.mode === "session") {
      const tutorId = typeof body.tutorId === "string" ? body.tutorId : "friendly";
      const { data: profile } = await db.from("profiles").select("subscription_tier, subscription_expires_at").eq("id", user.id).maybeSingle();
      if (effectiveTier(profile) !== "premium") return json({ error: "Premium only", code: "premium_required" }, 403);
      const avatarId = tutorAvatars()[tutorId] ?? Deno.env.get("ANAM_AVATAR_ID");
      if (!avatarId) return json({ error: "No avatar for this tutor", code: "no_avatar" }, 404);

      const res = await fetch(`${ANAM_API}/auth/session-token`, {
        method: "POST",
        headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          personaConfig: {
            name: `LayRuna ${tutorId}`,
            avatarId,
            enableAudioPassthrough: true,
            skipGreeting: true,
            maxSessionLengthSeconds: MAX_SESSION_SECONDS,
          },
        }),
      });
      if (!res.ok) {
        console.error("anam session", res.status, (await res.text().catch(() => "")).slice(0, 200));
        return json({ error: `Anam session failed (${res.status})` }, 502);
      }
      const { sessionToken } = await res.json();
      return json({ sessionToken, maxSeconds: MAX_SESSION_SECONDS });
    }

    return json({ error: "mode must be avatars or session" }, 400);
  } catch (e) {
    console.error("anam-session-token", (e as Error)?.message);
    return json({ error: "Internal error" }, 500);
  }
});
