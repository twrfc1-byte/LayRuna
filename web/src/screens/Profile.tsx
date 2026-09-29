import { useState } from "react";
import { Link } from "react-router-dom";
import { PLACEMENT_LABEL_KEYS, tutorById } from "../data/content";
import { langName } from "../data/languages";
import { derive } from "../lib/derived";
import { hasFeature, levelTitleKey } from "../lib/rules";
import { useLang, useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import FluencyCard from "../components/FluencyCard";
import Paywall from "../components/Paywall";

// ProfileView + ProgressDashboardView combined.
export default function Profile() {
  const t = useT();
  const ui = useLang();
  const { state, retakePlacement } = useStore();
  const d = derive(state);
  const tutor = tutorById(state.tutorId);
  const [paywall, setPaywall] = useState(false);
  const week = Array.from({ length: 7 }, (_, i) => {
    const dt = new Date(Date.now() - (6 - i) * 86400000);
    const key = dt.toISOString().slice(0, 10);
    return { label: dt.toLocaleDateString(ui, { weekday: "narrow" }), active: state.sessions.some((s) => s.date.startsWith(key)) || state.lastStudyDate === key };
  });
  const kindLabel: Record<string, string> = { review: "study.review", study: "tabs.decks", lesson: "tabs.classroom", cafe: "tabs.cafe", cafe_done: "tabs.cafe", game: "tabs.games" };

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="hero row wrap" style={{ gap: 16 }}>
        <div style={{ width: 64, height: 64, borderRadius: 99, background: "rgba(255,255,255,.2)", display: "grid", placeItems: "center", fontSize: 28, fontWeight: 700 }} aria-hidden>
          {(state.name || "?").slice(0, 1).toUpperCase()}
        </div>
        <div style={{ flex: 1 }}>
          <h1 className="title">{state.name || t("home.learner")}</h1>
          <div className="muted">{state.email}</div>
          <div className="row wrap" style={{ gap: 6, marginTop: 8 }}>
            <span className="level-badge" style={{ color: "white", background: "rgba(255,255,255,.18)", borderColor: "rgba(255,255,255,.3)" }}>L{d.placementN} · {t(PLACEMENT_LABEL_KEYS[d.placementN])}</span>
            <span className="level-badge" style={{ color: "white", background: "rgba(255,255,255,.18)", borderColor: "rgba(255,255,255,.3)" }}>{state.targetLang.flag} {t("profile.learning", { language: langName(state.targetLang.code, ui) })}</span>
            <span className="level-badge" style={{ color: "#3d3212", background: "#f3d98b", borderColor: "#f3d98b" }}>{t(`subscription.${state.tier}`)}</span>
          </div>
        </div>
      </div>

      <div className="grid grid-4">
        {[["progress.total_xp", state.xp], ["home.level", `${d.level.level} · ${t(levelTitleKey(d.level.level))}`], ["profile.layers_done", d.layersDone], ["profile.minutes", Math.round(state.studySeconds / 60)], ["progress.cards_studied", d.reviewed], ["progress.accuracy", `${Math.round(d.accuracy * 100)}%`], ["home.day_streak", `🔥 ${state.streak}`], ["progress.best_streak", state.longestStreak]].map(([k, v]) => (
          <div key={k as string} className="card tight stat"><div className="v" style={{ fontSize: 20 }}>{v}</div><div className="l">{t(k as string)}</div></div>
        ))}
      </div>

      <div className="grid grid-2 stack-sm">
        <div className="card">
          <div className="eyebrow">{t("goal.this_week")}</div>
          <div className="row between" style={{ marginTop: 14 }}>
            {week.map((w, i) => (
              <div key={i} style={{ textAlign: "center" }}>
                <div style={{ width: 34, height: 34, borderRadius: 99, display: "grid", placeItems: "center", background: w.active ? "var(--grad-streak)" : "var(--surface-light)", color: "white", border: "1px solid var(--border)" }}>{w.active ? "🔥" : ""}</div>
                <div className="caption" style={{ marginTop: 4 }}>{w.label}</div>
              </div>
            ))}
          </div>
        </div>
        <FluencyCard />
      </div>

      <div className="grid grid-2 stack-sm">
        <div className="card stack">
          <div className="eyebrow">{t("settings.current_tutor")}</div>
          <div className="row">
            <span style={{ fontSize: 36 }} aria-hidden>{tutor.emoji}</span>
            <div><div style={{ fontWeight: 600 }}>{tutor.name} · {t(tutor.nameKey)}</div><div className="caption">{t(tutor.descKey)}</div></div>
          </div>
          <Link to="/about-me" className="link-btn">{t("web.about.title", { name: tutor.name })} →</Link>
          <Link to="/settings" className="link-btn">{t("profile.change_tutor")} →</Link>
        </div>
        <div className="card stack">
          <div className="eyebrow">{t("profile.quick_actions")}</div>
          <button className="layer-row" onClick={() => (hasFeature(state.tier, "weeklyAIReports") ? undefined : setPaywall(true))}>
            <span style={{ flex: 1 }}><span style={{ fontWeight: 600, display: "block" }}>{t("profile.weekly_ai_report")}</span><span className="caption">{t("profile.weekly_ai_report_subtitle")}</span></span>
            {!hasFeature(state.tier, "weeklyAIReports") && <span className="level-badge" style={{ color: "var(--olive)" }}>🔒</span>}
          </button>
          <button className="layer-row" onClick={() => confirm(`${t("profile.retake_quiz_title")}\n\n${t("profile.retake_quiz_message")}`) && retakePlacement()}>
            <span style={{ flex: 1 }}><span style={{ fontWeight: 600, display: "block" }}>{t("profile.retake_placement")}</span><span className="caption">{t("profile.start_fresh_with_a_new_assessment")}</span></span>
          </button>
          <Link to="/settings" className="layer-row" style={{ textDecoration: "none" }}>
            <span style={{ flex: 1 }}><span style={{ fontWeight: 600, display: "block" }}>{t("profile.settings_about")}</span><span className="caption">{t("profile.notifications_language")}</span></span>
          </Link>
        </div>
      </div>

      <div className="card">
        <div className="eyebrow" style={{ marginBottom: 8 }}>{t("progress.session_history")}</div>
        {state.sessions.length === 0 ? <p className="muted">{t("progress.complete_a_study_session_to_see_your_history_here")}</p> : (
          <table className="plain">
            <tbody>
              {state.sessions.slice(0, 12).map((s, i) => (
                <tr key={i}>
                  <td className="caption" style={{ width: 110 }}>{new Date(s.date).toLocaleDateString(ui)}</td>
                  <td><span className="level-badge">{t(kindLabel[s.kind] ?? "tabs.study")}</span> {s.kind === "review" ? t("quick_review.words_count", { count: s.label }) : /^\d+[a-z]$/.test(s.label) ? s.label.toUpperCase() : t(`games.${s.label}`)}{s.kind === "cafe_done" ? " ✓" : ""}</td>
                  <td style={{ textAlign: "right", color: "var(--olive)", fontWeight: 600 }}>{s.xp ? `+${s.xp}` : ""}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
      {paywall && <Paywall onClose={() => setPaywall(false)} />}
    </div>
  );
}
