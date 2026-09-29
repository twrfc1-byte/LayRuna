#!/usr/bin/env node
// Generates the "Secret Key (for OAuth)" that Supabase's Apple provider needs for
// web sign-in. Apple caps its lifetime at 6 months, so re-run and re-paste it
// into Supabase before it expires (the expiry date is printed below).
//
// Usage:
//   node web/scripts/apple_client_secret.mjs <TEAM_ID> <KEY_ID> <SERVICES_ID> <path/to/AuthKey_KEYID.p8>
//
// TEAM_ID     Apple Developer → Membership (10 characters)
// KEY_ID      Keys → your "Sign in with Apple" key (10 characters)
// SERVICES_ID Identifiers → Services IDs, e.g. com.necole.layruna.com
// .p8         downloaded once when the key was created. Keep it private; don't commit it.
import { createPrivateKey, sign } from "node:crypto";
import { readFileSync } from "node:fs";

const [teamId, keyId, servicesId, p8Path] = process.argv.slice(2);
if (!teamId || !keyId || !servicesId || !p8Path) {
  console.error("Usage: node web/scripts/apple_client_secret.mjs <TEAM_ID> <KEY_ID> <SERVICES_ID> <AuthKey.p8>");
  process.exit(1);
}

const b64url = (buf) => Buffer.from(buf).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const exp = now + 180 * 24 * 60 * 60; // 180 days (Apple's max is ~6 months)
const header = { alg: "ES256", kid: keyId, typ: "JWT" };
const claims = { iss: teamId, iat: now, exp, aud: "https://appleid.apple.com", sub: servicesId };
const input = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(claims))}`;
const key = createPrivateKey(readFileSync(p8Path));
const sig = sign("sha256", Buffer.from(input), { key, dsaEncoding: "ieee-p1363" });

console.log(`${input}.${b64url(sig)}`);
console.error(`\nExpires ${new Date(exp * 1000).toISOString().slice(0, 10)}. Paste the line above into Supabase → Authentication → Providers → Apple → Secret Key.`);
