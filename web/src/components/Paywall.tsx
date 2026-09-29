import { CheckCircle2, X } from "lucide-react";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import type { Tier } from "../lib/rules";
import { LogoFull } from "./Brand";
import RedeemCode from "./RedeemCode";

// LayRunaPaywallView (App Store screenshot 08). Purchases happen in the iOS app
// (StoreKit); friends & family codes can be redeemed here.
const PLANS: { tier: Tier; price: string; per: string; desc: string; features: string[] }[] = [
  { tier: "free", price: "€0", per: "web.paywall.forever_free", desc: "web.paywall.free_desc", features: ["web.plan.free.1", "web.plan.free.2", "web.plan.free.3"] },
  { tier: "pro", price: "€9.99", per: "web.paywall.billed_monthly", desc: "web.paywall.pro_desc", features: ["web.plan.pro.1", "paywall.all_ai_tutors", "web.plan.pro.2", "web.plan.pro.3"] },
  { tier: "premium", price: "€19.99", per: "web.paywall.billed_monthly", desc: "web.paywall.premium_desc", features: ["web.plan.premium.1", "web.plan.premium.2", "profile.weekly_ai_report", "paywall.offline_mode"] },
];

export default function Paywall({ onClose }: { onClose: () => void }) {
  const t = useT();
  const { state } = useStore();
  return (
    <div className="overlay" onClick={onClose} role="dialog" aria-modal="true" aria-label={t("paywall.unlock_title")}>
      <div className="modal theme-gold" onClick={(e) => e.stopPropagation()} style={{ background: "#f1ede4" }}>
        <div className="row" style={{ justifyContent: "flex-end" }}>
          <button className="round-x" style={{ background: "#c9d7da", color: "var(--blue)", width: 44, height: 44 }} onClick={onClose} aria-label={t("common.close")}><X size={22} strokeWidth={2.5} /></button>
        </div>
        <LogoFull width={190} />
        <h2 style={{ fontSize: 30, fontWeight: 400, textAlign: "center", margin: "18px 0 6px" }}>{t("paywall.unlock_title")}</h2>
        <p className="subhead" style={{ textAlign: "center", fontSize: 17, margin: 0 }}>{t("paywall.unlock_subtitle")}</p>
        <div style={{ fontSize: 20, margin: "22px 0 12px" }}>{t("paywall.choose_plan")}</div>
        <div className="stack" style={{ gap: 12 }}>
          {PLANS.map((p) => (
            <div key={p.tier} className={`plan ${state.tier === p.tier ? "current" : ""}`}>
              <div className="row between" style={{ alignItems: "flex-start" }}>
                <div>
                  <div style={{ fontSize: 24 }}>{t(`subscription.${p.tier}`)}</div>
                  <div className="subhead">{t(p.desc)}</div>
                </div>
                <div>
                  <div className="price">{p.price}</div>
                  <div className="subhead" style={{ textAlign: "right" }}>{t(p.per)}</div>
                </div>
              </div>
              <ul>
                {p.features.map((f) => <li key={f}><CheckCircle2 size={20} color="white" fill="var(--success)" />{t(f)}</li>)}
              </ul>
            </div>
          ))}
        </div>
        <div style={{ marginTop: 16 }}><RedeemCode /></div>
        <p className="subhead" style={{ textAlign: "center", margin: "16px 0 4px" }}>{t("web.paywall.ios_only")}</p>
        <div style={{ textAlign: "center" }}><button className="link-btn" style={{ color: "var(--blue)", fontSize: 19 }} onClick={onClose}>{t("web.paywall.not_now")}</button></div>
      </div>
    </div>
  );
}
