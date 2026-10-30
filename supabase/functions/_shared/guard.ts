// Shared guard for every LayRuna edge function (end-game spec, phase 1):
// sign-in, effective membership tier, layer gating and daily fair-use limits.
//
// Effective tier = the higher of the server grant (profiles.subscription_tier — comps / promo codes)
// and the verified App Store purchase (profiles.store_tier), each honouring its own expiry.
//
// Enforcement switch: plan gating only blocks when the secret ENFORCE_TIERS = "1". Until then it
// logs what it would block, so App Store subscribers on older builds (whose purchases aren't on
// the server yet) are never locked out. Daily limits always apply (they're generous).
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.41.1";

export type Tier = "free" | "pro" | "premium";
const RANK: Record<Tier, number> = { free: 0, pro: 1, premium: 2 };

export class GuardError extends Error {
  constructor(public status: number, message: string, public code: string) {
    super(message);
  }
}

export interface Member {
  userId: string;
  tier: Tier;
  client: SupabaseClient;
}

function activeTier(tier: unknown, expires: unknown): Tier {
  const t = (tier === "pro" || tier === "premium") ? tier : "free";
  if (t !== "free" && typeof expires === "string" && new Date(expires) < new Date()) return "free";
  return t;
}

/** Signed-in user plus their effective tier. Throws GuardError(401) if not signed in. */
export async function requireMember(req: Request): Promise<Member> {
  const auth = req.headers.get("Authorization");
  if (!auth?.startsWith("Bearer ")) throw new GuardError(401, "Missing auth header", "unauthenticated");
  const client = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user }, error } = await client.auth.getUser();
  if (error || !user || (user as { is_anonymous?: boolean }).is_anonymous) {
    throw new GuardError(401, "Sign in required", "unauthenticated");
  }
  let tier: Tier = "free";
  const { data: p, error: pErr } = await client
    .from("profiles")
    .select("subscription_tier, subscription_expires_at, store_tier, store_expires_at")
    .eq("id", user.id)
    .maybeSingle();
  if (pErr) {
    // Before the phase-1 migration the store_* columns don't exist: fall back to the grant only.
    const { data: p2 } = await client.from("profiles").select("subscription_tier, subscription_expires_at").eq("id", user.id).maybeSingle();
    tier = activeTier(p2?.subscription_tier, p2?.subscription_expires_at);
  } else if (p) {
    const grant = activeTier(p.subscription_tier, p.subscription_expires_at);
    const store = activeTier(p.store_tier, p.store_expires_at);
    tier = RANK[store] > RANK[grant] ? store : grant;
  }
  return { userId: user.id, tier, client };
}

const enforcing = () => Deno.env.get("ENFORCE_TIERS") === "1";

/** Requires at least `min` tier. Logs instead of blocking until ENFORCE_TIERS=1. */
export function requireTier(m: Member, min: Tier, what: string) {
  if (RANK[m.tier] >= RANK[min]) return;
  if (enforcing()) throw new GuardError(403, `${what} needs ${min}`, `${min}_required`);
  console.log(`tier-gate (not enforced): ${what} needs ${min}, user is ${m.tier}`);
}

/** Free covers all of Layer 1; Layer 2+ needs Pro. */
export function requireLayerAccess(m: Member, layerCode: string) {
  const n = parseInt(layerCode, 10);
  if (!Number.isFinite(n) || n <= 1) return;
  requireTier(m, "pro", `layer ${layerCode}`);
}

/** Daily fair-use allowances per tier. `amount` lets TTS charge by characters. */
export const LIMITS: Record<string, Record<Tier, number>> = {
  brain: { free: 150, pro: 800, premium: 1500 },          // ai-tutor brain calls
  speech: { free: 150, pro: 800, premium: 1500 },         // transcriptions / speech tokens
  tts_chars: { free: 20_000, pro: 120_000, premium: 250_000 },
  live_sessions: { free: 0, pro: 0, premium: 12 },        // Anam live-tutor sessions (20 min cap each)
};

/** Charges today's allowance; throws GuardError(429) when it's used up. Never blocks if the
 *  phase-1 migration isn't applied yet (consume_quota missing). */
export async function consume(m: Member, kind: keyof typeof LIMITS, amount = 1) {
  const limit = LIMITS[kind][m.tier];
  const { data, error } = await m.client.rpc("consume_quota", { p_kind: kind, p_limit: limit, p_amount: Math.max(1, Math.round(amount)) });
  if (error) {
    console.warn(`consume_quota unavailable (${error.code ?? ""}): allowing ${kind}`);
    return;
  }
  if (data === false) throw new GuardError(429, `Daily ${kind} limit reached`, "daily_limit");
}
