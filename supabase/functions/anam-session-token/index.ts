// Anam live avatar (server side; ANAM_API_KEY never reaches the app).
//
// POST {mode:"avatars", search?}  → the avatars this Anam account can use (for choosing one per tutor).
// POST {mode:"personas"}          → dashboard personas with their avatar ids.
// POST {mode:"session", tutorId}  → a 1-hour session token for that tutor's avatar, Premium only.
//
// The avatar only moves its face: LayRuna keeps its own tutor brain (ai-tutor) and ElevenLabs
// voices, and the app streams that audio into the avatar (audio passthrough), so web and iOS
// sound the same whether or not the live avatar is on.
import { consume, GuardError, requireMember } from "../_shared/guard.ts";

const ANAM_API = "https://api.anam.ai/v1";
const MAX_SESSION_SECONDS = 20 * 60;

/** Tutor personality → Anam avatar id. Overridable with the ANAM_TUTOR_AVATARS secret (JSON). */
const DEFAULT_TUTOR_AVATARS: Record<string, string> = {
  // friendly (Sofia), direct (George), playful (Kayla), calm (Claudia), business (Fred)
  friendly: "bd674af8-8a61-4649-b003-877d5445f570", // "Sophia" — custom 3D Sofia in the classroom
  direct: "84d3c1b2-2d9b-4108-9739-c88395474e53",   // "Finn" — the George persona
  playful: "02452157-b9d8-4d28-a16a-d81a50fad1f3",  // "Kayla"
  calm: "08a1b296-c200-44c4-941f-bddf05f5baf2",     // "Cara" — the Claudia persona
  business: "e9c3bd6f-88fa-4ea3-a7c3-ece8bd337c49", // "Fred"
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  let member;
  try {
    member = await requireMember(req);
  } catch (e) {
    if (e instanceof GuardError) return json({ error: e.message, code: e.code }, e.status);
    throw e;
  }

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

    if (body.mode === "personas") {
      // Personas made in the Anam dashboard (e.g. George, Claudia) — we only need their avatar ids.
      const res = await fetch(`${ANAM_API}/personas?perPage=100`, { headers: { Authorization: `Bearer ${key}` } });
      if (!res.ok) return json({ error: `Anam personas failed (${res.status})` }, 502);
      const out = await res.json();
      const list = Array.isArray(out?.data) ? out.data : Array.isArray(out) ? out : [];
      return json({
        personas: list.map((p: Record<string, unknown>) => {
          const av = (p.avatar ?? {}) as Record<string, unknown>;
          return {
            id: p.id, name: p.name, avatarId: p.avatarId ?? av.id, avatarName: av.displayName,
            image: av.landscapeImageUrl ?? av.imageUrl ?? av.portraitImageUrl,
          };
        }),
      });
    }

    if (body.mode === "session") {
      const tutorId = typeof body.tutorId === "string" ? body.tutorId : "friendly";
      // Premium only (grant or verified App Store purchase), plus a daily session allowance.
      if (member.tier !== "premium") return json({ error: "Premium only", code: "premium_required" }, 403);
      try {
        await consume(member, "live_sessions");
      } catch (e) {
        if (e instanceof GuardError) return json({ error: e.message, code: e.code }, e.status);
        throw e;
      }
      const avatarId = tutorAvatars()[tutorId] ?? Deno.env.get("ANAM_AVATAR_ID");
      if (!avatarId) return json({ error: "No avatar for this tutor", code: "no_avatar" }, 404);

      // Still image of the same avatar, shown while the live video connects (fetched in parallel).
      const imageP = fetch(`${ANAM_API}/avatars/${avatarId}`, { headers: { Authorization: `Bearer ${key}` } })
        .then(async (a) => {
          if (!a.ok) return null;
          const av = await a.json();
          return (av?.landscapeImageUrl ?? av?.imageUrl ?? av?.portraitImageUrl ?? null) as string | null;
        })
        .catch(() => null);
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
      return json({ sessionToken, maxSeconds: MAX_SESSION_SECONDS, image: await imageP });
    }

    return json({ error: "mode must be avatars, personas or session" }, 400);
  } catch (e) {
    console.error("anam-session-token", (e as Error)?.message);
    return json({ error: "Internal error" }, 500);
  }
});
