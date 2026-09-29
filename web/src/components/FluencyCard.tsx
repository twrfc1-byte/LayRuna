import { Activity } from "lucide-react";
import { useStore } from "../lib/store";
import { derive } from "../lib/derived";
import { useT } from "../lib/i18n";

/** FluencyCardView(.full): arc gauge, score, level, 7-day trend. */
export default function FluencyCard() {
  const t = useT();
  const { state } = useStore();
  const d = derive(state);
  const days = Array.from({ length: 7 }, (_, i) => {
    const date = new Date(Date.now() - (6 - i) * 86400000).toISOString().slice(0, 10);
    const hit = [...state.fluencyHistory].reverse().find((h) => h.date <= date);
    return { date, score: hit?.score ?? 0, today: i === 6 };
  });
  // 270° arc gauge like the iOS card.
  const r = 52, c = 2 * Math.PI * r, arc = c * 0.75;
  return (
    <div className="card" style={{ padding: 22 }}>
      <div className="row" style={{ gap: 10, marginBottom: 14 }}>
        <Activity size={22} color="var(--blue)" />
        <span style={{ fontSize: 22 }}>{t("fluency.your_fluency")}</span>
      </div>
      <div className="row" style={{ gap: 24, alignItems: "center" }}>
        <svg width="130" height="120" viewBox="0 0 130 130" aria-hidden>
          <circle cx="65" cy="65" r={r} fill="none" stroke="#e1e4e6" strokeWidth="12" strokeLinecap="round" strokeDasharray={`${arc} ${c}`} transform="rotate(135 65 65)" />
          <circle cx="65" cy="65" r={r} fill="none" stroke="var(--blue)" strokeWidth="12" strokeLinecap="round" strokeDasharray={`${arc * (d.fluency / 100)} ${c}`} transform="rotate(135 65 65)" style={{ transition: "stroke-dasharray .6s" }} />
        </svg>
        <div style={{ flex: 1 }}>
          <div style={{ fontSize: 52, fontWeight: 500, lineHeight: 1 }}>{d.fluency}</div>
          <div className="subhead" style={{ marginTop: 4 }}>{t("fluency.score_out_of")} · {t(`fluency.level.${d.fluencyLevel}`)}</div>
          <div className="spark" style={{ marginTop: 12 }} aria-label={t("fluency.trend_7_days")}>
            {days.map((x) => <span key={x.date} className={x.today ? "today" : ""} style={{ height: `${Math.max(x.score, 4)}%` }} title={`${x.date}: ${x.score}`} />)}
          </div>
          <div className="caption" style={{ marginTop: 4 }}>{t("fluency.trend_7_days")}</div>
        </div>
      </div>
    </div>
  );
}
