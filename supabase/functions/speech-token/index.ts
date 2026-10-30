// speech-token — short-lived Azure Speech credentials for the apps (end-game spec #11).
//
// The apps never hold the Azure key. They call this function and get a 10-minute authorization
// token plus the region, then talk to Azure Speech directly for real-time recognition (hands-free
// turns, live captions) and pronunciation assessment.
//
// Secrets: AZURE_SPEECH_KEY, AZURE_SPEECH_REGION (e.g. "westeurope").
// POST {}  →  { token, region, expiresInSeconds, pronunciation }
//   pronunciation: whether this learner's plan includes pronunciation scoring (Pro and Premium).
import { consume, GuardError, requireMember } from "../_shared/guard.ts";

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const member = await requireMember(req);
    const key = Deno.env.get("AZURE_SPEECH_KEY");
    const region = Deno.env.get("AZURE_SPEECH_REGION");
    if (!key || !region) return json({ error: "Speech service not configured", code: "not_configured" }, 503);

    await consume(member, "speech");

    const res = await fetch(`https://${region}.api.cognitive.microsoft.com/sts/v1.0/issueToken`, {
      method: "POST",
      headers: { "Ocp-Apim-Subscription-Key": key, "Content-Length": "0" },
    });
    if (!res.ok) {
      console.error("speech-token: Azure issueToken failed", res.status, (await res.text().catch(() => "")).slice(0, 200));
      return json({ error: `Speech token failed (${res.status})` }, 502);
    }
    const token = await res.text();
    return json({
      token,
      region,
      expiresInSeconds: 600,
      pronunciation: member.tier === "pro" || member.tier === "premium",
    });
  } catch (e) {
    if (e instanceof GuardError) return json({ error: e.message, code: e.code }, e.status);
    console.error("speech-token error", (e as Error)?.message);
    return json({ error: "Internal error" }, 500);
  }
});
