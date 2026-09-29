import { useState, type FormEvent } from "react";
import { Gift } from "lucide-react";
import { useLang, useT } from "../lib/i18n";
import { useStore } from "../lib/store";

/** Friends & family code entry. Redeemed tiers also apply in the iOS app (it reads profiles.subscription_tier). */
export default function RedeemCode({ compact }: { compact?: boolean }) {
  const t = useT();
  const ui = useLang();
  const { redeemCode } = useStore();
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!code.trim()) return;
    setBusy(true);
    setMsg(null);
    const r = await redeemCode(code);
    setBusy(false);
    if (r.ok) {
      const tier = t(`subscription.${r.tier}`);
      setMsg({ ok: true, text: r.expires_at ? t("web.redeem.success_until", { tier, date: new Date(r.expires_at).toLocaleDateString(ui, { dateStyle: "long" }) }) : t("web.redeem.success", { tier }) });
      setCode("");
    } else {
      setMsg({ ok: false, text: t(`web.redeem.error.${r.error ?? "generic"}`, { tier: r.tier ? t(`subscription.${r.tier}`) : "" }) });
    }
  };

  return (
    <form onSubmit={submit} className={compact ? "stack" : "card stack"} style={{ gap: 12 }}>
      <div className="row" style={{ gap: 12, alignItems: "flex-start" }}>
        <span className="icon-circle olive" style={{ width: 44, height: 44, margin: 0, flexShrink: 0 }}><Gift size={22} /></span>
        <div>
          <div className="headline">{t("web.redeem.title")}</div>
          <div className="subhead">{t("web.redeem.subtitle")}</div>
        </div>
      </div>
      <div className="row">
        <input className="text-input" value={code} onChange={(e) => setCode(e.target.value.toUpperCase())} placeholder={t("web.redeem.placeholder")}
          autoCapitalize="characters" autoComplete="off" spellCheck={false} aria-label={t("web.redeem.placeholder")} style={{ fontFamily: "var(--mono)", letterSpacing: "0.08em" }} />
        <button className="btn btn-gold" type="submit" disabled={busy || !code.trim()}>{busy ? "…" : t("web.redeem.button")}</button>
      </div>
      {msg && <div className={msg.ok ? "success-banner" : "error-banner"} style={{ margin: 0 }} role="status">{msg.text}</div>}
    </form>
  );
}
