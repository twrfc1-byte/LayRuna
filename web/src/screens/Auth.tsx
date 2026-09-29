import { useState, type FormEvent } from "react";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import * as db from "../lib/supabase";
import { LogoFull } from "../components/Brand";

type Mode = "login" | "register" | "forgot";

// LayRunaAuthFlow → Supabase Auth (same project and accounts as the iOS app).
export default function Auth() {
  const t = useT();
  const { state } = useStore();
  const [mode, setMode] = useState<Mode>("login");
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  // OAuth errors come back on the URL (e.g. provider not configured for web).
  const [error, setError] = useState<string | null>(() => {
    const q = new URLSearchParams(window.location.search + "&" + window.location.hash.slice(1));
    return q.get("error_description") ?? q.get("error");
  });
  const [info, setInfo] = useState<string | null>(null);

  const apple = async () => {
    setError(null);
    setBusy(true);
    try { await db.signInWithApple(); } // navigates to Apple, then back here signed in
    catch (err) { setError(err instanceof Error ? err.message : String(err)); setBusy(false); }
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError(null);
    setInfo(null);
    if (!/^\S+@\S+\.\S+$/.test(email)) return setError(t("web.auth.invalid_email"));
    if (mode !== "forgot" && password.length < 6) return setError(t("auth.password_min"));
    setBusy(true);
    try {
      if (mode === "login") await db.signIn(email, password);
      else if (mode === "register") {
        const r = await db.signUp(email, password, name.trim() || email.split("@")[0]);
        if (r.needsConfirmation) { setInfo(t("auth.account_created")); setMode("login"); }
      } else {
        await db.sendReset(email);
        setInfo(t("auth.reset_sent"));
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="ambient theme-gold onb">
      <div className="onb-card stack" style={{ gap: 20 }}>
        <div style={{ textAlign: "center" }}>
          <LogoFull width={180} />
          <p className="muted" style={{ marginTop: 14, marginBottom: 0 }}>{t("brand.tagline")}</p>
        </div>
        <form className="card stack" onSubmit={submit} noValidate>
          <h1 className="title" style={{ textAlign: "center" }}>
            {mode === "login" ? t("auth.welcome_back") : mode === "register" ? t("auth.create_account_header") : t("auth.reset_password")}
          </h1>
          {mode !== "forgot" && (
            <>
              <button type="button" className="btn btn-lg btn-block btn-apple" onClick={apple} disabled={busy || !db.supabaseConfigured}>
                <svg width="18" height="18" viewBox="0 0 814 1000" aria-hidden fill="currentColor"><path d="M788 341c-6 4-104 60-104 183 0 143 125 193 129 195-1 3-20 69-66 136-41 59-84 118-150 118s-83-38-159-38c-74 0-100 39-160 39s-102-55-150-122C72 773 25 645 25 524c0-194 126-297 250-297 66 0 121 43 162 43 40 0 102-46 177-46 29 0 131 3 199 99zM554 159c31-37 53-88 53-139 0-7-1-14-2-20-51 2-111 34-147 76-28 32-55 83-55 135 0 8 1 15 2 18 3 1 9 2 14 2 45 0 102-31 135-72z"/></svg>
                {t("auth.continue_with_apple")}
              </button>
              <div className="row" style={{ gap: 10 }}><span className="divider" /><span className="caption">{t("auth.or")}</span><span className="divider" /></div>
            </>
          )}
          {mode === "forgot" && <p className="muted" style={{ margin: 0, textAlign: "center" }}>{t("auth.reset_instructions")}</p>}
          {mode === "register" && (
            <label className="stack" style={{ gap: 6 }}>
              <span className="caption">{t("auth.your_name")}</span>
              <input className="text-input" value={name} onChange={(e) => setName(e.target.value)} autoComplete="given-name" />
            </label>
          )}
          <label className="stack" style={{ gap: 6 }}>
            <span className="caption">{t("auth.email")}</span>
            <input className="text-input" type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" required />
          </label>
          {mode !== "forgot" && (
            <label className="stack" style={{ gap: 6 }}>
              <span className="caption">{mode === "register" ? t("auth.password_min") : t("auth.password")}</span>
              <input className="text-input" type="password" value={password} onChange={(e) => setPassword(e.target.value)} autoComplete={mode === "login" ? "current-password" : "new-password"} required />
            </label>
          )}
          {error && <div className="error-banner" role="alert" style={{ margin: 0 }}>{error}</div>}
          {info && <div className="notice" role="status">{info}</div>}
          {!db.supabaseConfigured && <div className="error-banner">{state.syncError}</div>}
          <button className="btn btn-gold btn-lg btn-block" type="submit" disabled={busy || !db.supabaseConfigured}>
            {busy ? t("common.loading") : mode === "login" ? t("auth.sign_in") : mode === "register" ? t("auth.create_account") : t("auth.send_reset_link")}
          </button>
          {mode === "login" && <button type="button" className="link-btn" onClick={() => setMode("forgot")}>{t("auth.forgot_password")}</button>}
          <div className="row" style={{ justifyContent: "center", gap: 6 }}>
            <span className="caption">{mode === "register" ? t("auth.already_have_account") : mode === "login" ? t("auth.dont_have_account") : ""}</span>
            <button type="button" className="link-btn" onClick={() => { setMode(mode === "login" ? "register" : "login"); setError(null); }}>
              {mode === "login" ? t("auth.sign_up") : t("auth.sign_in")}
            </button>
          </div>
        </form>
        <p className="caption" style={{ textAlign: "center", margin: 0 }}>{t("web.auth.same_account")}</p>
      </div>
    </div>
  );
}

/** Shown after following a password-reset email link (Supabase PASSWORD_RECOVERY). */
export function ResetPassword() {
  const t = useT();
  const { doneRecovery } = useStore();
  const [pw, setPw] = useState("");
  const [pw2, setPw2] = useState("");
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (pw.length < 6) return setErr(t("auth.new_password"));
    if (pw !== pw2) return setErr(t("auth.passwords_dont_match"));
    try {
      await db.updatePassword(pw);
      setMsg(t("auth.password_updated_successfully"));
      setTimeout(doneRecovery, 1200);
    } catch (e2) {
      setErr(e2 instanceof Error ? e2.message : String(e2));
    }
  };

  return (
    <div className="ambient theme-gold onb">
      <form className="onb-card card stack" onSubmit={submit}>
        <LogoFull width={140} />
        <h1 className="title" style={{ textAlign: "center" }}>{t("auth.set_new_password")}</h1>
        <p className="muted" style={{ margin: 0, textAlign: "center" }}>{t("auth.enter_your_new_password_below")}</p>
        <input className="text-input" type="password" placeholder={t("auth.new_password")} value={pw} onChange={(e) => setPw(e.target.value)} autoComplete="new-password" />
        <input className="text-input" type="password" placeholder={t("auth.confirm_password")} value={pw2} onChange={(e) => setPw2(e.target.value)} autoComplete="new-password" />
        {err && <div className="error-banner" style={{ margin: 0 }}>{err}</div>}
        {msg && <div className="notice">{msg}</div>}
        <button className="btn btn-gold btn-lg" type="submit">{t("auth.update_password")}</button>
      </form>
    </div>
  );
}
