// verify-purchase — records the learner's App Store subscription on the server.
//
// The iOS app sends the StoreKit 2 signed transactions (JWS) of its current entitlements. Each one
// is verified here: the x5c certificate chain must end at Apple Root CA - G3 (pinned fingerprint),
// every certificate must sign the next, the JWS signature must verify with the leaf key, and the
// payload must be for this app's bundle id, a known product, unexpired and not revoked.
// The highest verified tier is written to profiles.store_tier/store_expires_at with the service
// role (clients can't write those columns). An empty list means "no active subscription" → free.
//
// POST { transactions: string[] }  →  { tier, expiresAt, productId }
import { X509Certificate } from "node:crypto";
import { Buffer } from "node:buffer";
import { compactVerify, importSPKI } from "https://esm.sh/jose@5.9.6";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.41.1";
import { GuardError, requireMember } from "../_shared/guard.ts";

const APPLE_ROOT_G3_SHA256 = "63:34:3A:BF:B8:9A:6A:03:EB:B5:7E:9B:3F:5F:A7:BE:7C:4F:5C:75:6F:30:17:B3:A8:C4:88:C3:65:3E:91:79";
const BUNDLE_ID = Deno.env.get("APPLE_BUNDLE_ID") || "com.necole.LayRuna";
// Must match LayRunaConfig.storeKitProductToTier in the iOS app.
const PRODUCT_TIER: Record<string, "pro" | "premium"> = {
  "com.necole.LayRuna.pro.monthly": "pro",
  "com.necole.LayRuna.pro.yearly": "pro",
  "com.necole.LayRuna.premium.monthly": "premium",
  "com.necole.LayRuna.premium.yearly": "premium",
};
const RANK = { free: 0, pro: 1, premium: 2 } as const;

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

interface Verified { tier: "pro" | "premium"; expires: Date; productId: string; originalTransactionId: string; environment: string }

function b64urlJSON(part: string): Record<string, unknown> {
  return JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(part.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0))));
}

/** Verifies one StoreKit 2 JWS transaction. Returns null if it isn't a valid, active entitlement. */
async function verifyTransaction(jws: string): Promise<Verified | null> {
  const parts = jws.split(".");
  if (parts.length !== 3) return null;
  const header = b64urlJSON(parts[0]);
  const x5c = Array.isArray(header.x5c) ? header.x5c as string[] : [];
  if (header.alg !== "ES256" || x5c.length < 3) return null;

  const certs = x5c.map((c) => new X509Certificate(Buffer.from(c, "base64")));
  const root = certs[certs.length - 1];
  if (root.fingerprint256 !== APPLE_ROOT_G3_SHA256) return null;
  const now = new Date();
  for (let i = 0; i < certs.length; i++) {
    const c = certs[i];
    if (new Date(c.validFrom) > now || new Date(c.validTo) < now) return null;
    const issuer = certs[Math.min(i + 1, certs.length - 1)];
    if (!c.verify(issuer.publicKey)) return null;
  }

  const leafPem = certs[0].publicKey.export({ type: "spki", format: "pem" }).toString();
  const key = await importSPKI(leafPem, "ES256");
  const { payload } = await compactVerify(jws, key);
  const tx = JSON.parse(new TextDecoder().decode(payload)) as Record<string, unknown>;

  if (tx.bundleId !== BUNDLE_ID) return null;
  const productId = String(tx.productId ?? "");
  const tier = PRODUCT_TIER[productId];
  if (!tier) return null;
  if (tx.revocationDate) return null;
  const expires = typeof tx.expiresDate === "number" ? new Date(tx.expiresDate) : null;
  if (!expires || expires < now) return null;
  return { tier, expires, productId, originalTransactionId: String(tx.originalTransactionId ?? tx.transactionId ?? ""), environment: String(tx.environment ?? "") };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const member = await requireMember(req);
    const body = await req.json().catch(() => ({}));
    const list = Array.isArray(body?.transactions) ? (body.transactions as unknown[]).filter((t): t is string => typeof t === "string").slice(0, 10) : null;
    if (!list) return json({ error: "transactions must be an array of signed transactions" }, 400);

    let best: Verified | null = null;
    for (const jws of list) {
      try {
        const v = await verifyTransaction(jws);
        if (v && (!best || RANK[v.tier] > RANK[best.tier] || (v.tier === best.tier && v.expires > best.expires))) best = v;
      } catch (e) {
        console.warn("verify-purchase: rejected a transaction:", (e as Error)?.message);
      }
    }

    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // One App Store subscription belongs to one LayRuna account: refuse a transaction that's
    // already active on a different account (stops sharing someone else's signed receipt).
    if (best?.originalTransactionId) {
      const { data: other } = await admin.from("profiles").select("id")
        .eq("store_original_transaction_id", best.originalTransactionId).neq("id", member.userId)
        .gt("store_expires_at", new Date().toISOString()).limit(1);
      if (other && other.length) {
        console.warn("verify-purchase: transaction already linked to another account");
        return json({ error: "This App Store subscription is linked to another LayRuna account", code: "linked_elsewhere" }, 409);
      }
    }

    const update = best
      ? { store_tier: best.tier, store_expires_at: best.expires.toISOString(), store_product_id: best.productId, store_original_transaction_id: best.originalTransactionId, store_verified_at: new Date().toISOString() }
      : { store_tier: "free", store_expires_at: null, store_product_id: null, store_verified_at: new Date().toISOString() };
    const { error } = await admin.from("profiles").update(update).eq("id", member.userId);
    if (error) {
      console.error("verify-purchase: profile update failed", error.message);
      return json({ error: "Could not record the subscription" }, 500);
    }
    if (best) console.log(`verify-purchase: ${best.tier} until ${best.expires.toISOString()} (${best.environment})`);
    return json({ tier: best?.tier ?? "free", expiresAt: best?.expires.toISOString() ?? null, productId: best?.productId ?? null });
  } catch (e) {
    if (e instanceof GuardError) return json({ error: e.message, code: e.code }, e.status);
    console.error("verify-purchase error", (e as Error)?.message);
    return json({ error: "Internal error" }, 500);
  }
});
