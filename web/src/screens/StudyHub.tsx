import { useState } from "react";
import { Link } from "react-router-dom";
import { ChevronRight, RotateCcw, Flame, PenLine, Volume2, Check, Lightbulb, Target } from "lucide-react";
import { derive } from "../lib/derived";
import { useTutorVoice } from "../lib/tutorVoice";
import { TIER_LIMITS } from "../lib/rules";
import { firstForm } from "../lib/cards";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import { useReviewQueue } from "../lib/review";
import { GAMES } from "../components/games/catalog";
import GroupSection from "../components/GroupSection";
import Paywall from "../components/Paywall";

const TIPS = [["⏰", "tip.spread"], ["🔁", "tip.variety"], ["😴", "tip.sleep"]];

// StudyHubView + GamesHubView: review first, then drills, games and tips.
export default function StudyHub() {
  const t = useT();
  const { state, removeDrill } = useStore();
  const review = useReviewQueue(20);
  const say = useTutorVoice();
  const d = derive(state);
  const [paywall, setPaywall] = useState(false);
  const limit = TIER_LIMITS[state.tier].games;
  const gamesLeft = Math.max(limit - state.today.games, 0);
  const outOfGames = Number.isFinite(limit) && gamesLeft === 0;

  return (
    <div>
      <div className="page-head">
        <h1 className="large-title">{t("study_hub.title")}</h1>
        <p>{t("study_hub.subtitle")}</p>
      </div>

      <div className="hub-hero">
        <div className="stat"><div className="v">🔥 {state.streak}</div><div className="l">{t("home.day_streak")}</div></div>
        <div className="stat"><div className="v">{d.correct}</div><div className="l">{t("study_hub.mastered")}</div></div>
        <div className="stat"><div className="v">{review.total + state.drills.length}</div><div className="l">{t("study_hub.to_review")}</div></div>
      </div>

      <div className="grid grid-2 stack-sm" style={{ gap: 10, marginTop: 14 }}>
        <Link to="/review" className="layer-row" aria-disabled={review.total === 0}>
          <span className="layer-code" style={{ background: "#fff4c7", color: "#b58300" }}><RotateCcw size={24} /></span>
          <span style={{ flex: 1 }}>
            <span style={{ display: "block", fontWeight: 600, fontSize: 18 }}>{t("quick_review.title")}</span>
            <span className="caption">{review.total > 0 ? t("quick_review.words_count", { count: review.total }) : t("study_hub.all_caught_up")}</span>
          </span>
          <ChevronRight size={20} color="var(--text-2)" />
        </Link>
        <Link to="/decks" className="layer-row">
          <span className="layer-code" style={{ background: "rgba(135,112,44,0.14)", color: "var(--olive)" }}><PenLine size={22} /></span>
          <span style={{ flex: 1 }}>
            <span style={{ display: "block", fontWeight: 600, fontSize: 18 }}>{t("decks.my_decks")}</span>
            <span className="caption">{t("web.pages.your_decks_hint")}</span>
          </span>
          <ChevronRight size={20} color="var(--text-2)" />
        </Link>
      </div>

      <section className="section">
        <h2 className="display" style={{ marginBottom: 2 }}>{t("games.subtitle")}</h2>
        <p className="subhead" style={{ margin: "0 0 16px", fontSize: 17 }}>{t("games.description")}</p>
        <Link to={outOfGames ? "#" : "/games/speed-round"} onClick={(e) => { if (outOfGames) { e.preventDefault(); setPaywall(true); } }} className="daily-card">
          <span className="daily-icon"><Flame size={30} fill="currentColor" /></span>
          <span style={{ flex: 1 }}>
            <span style={{ display: "block", fontSize: 20, fontWeight: 700 }}>{t("games.daily_challenge")}</span>
            <span style={{ fontSize: 16, opacity: 0.9 }}>{t("games.beat_high_score")}</span>
          </span>
          <ChevronRight size={22} />
        </Link>
        <div className="games-grid">
          {GAMES.map((g) => {
            const Icon = g.icon;
            const best = g.bestKey ? state.gameBest[g.bestKey] : 0;
            const body = (
              <>
                <span className="icon-sq" style={{ background: `${g.color}1f`, color: g.color }}><Icon size={34} fill={g.filled ? "currentColor" : "none"} /></span>
                <span className="name">{t(g.nameKey)}</span>
                <span className="sub">{t(g.descKey)}</span>
                <span className="skill"><Target size={13} aria-hidden /> {t(g.skill)}</span>
                {g.live && best ? <span className="pill olive" style={{ marginTop: 6 }}>{t("games.high_score")}: {best}</span> : null}
                {!g.live && <span className="pill teal" style={{ marginTop: 6 }}>{t("study_hub.coming_soon")}</span>}
              </>
            );
            if (!g.live) return <div key={g.id} className="game-tile soon" style={{ borderColor: `${g.color}30` }}>{body}</div>;
            return outOfGames
              ? <button key={g.id} className="game-tile" style={{ borderColor: `${g.color}40` }} onClick={() => setPaywall(true)}>{body}</button>
              : <Link key={g.id} to={g.route} className="game-tile" style={{ borderColor: `${g.color}40` }}>{body}</Link>;
          })}
        </div>
        {Number.isFinite(limit) && (
          <p className="caption" style={{ marginTop: 10 }}>{outOfGames ? t("web.pages.games_limit") : t("web.pages.games_left", { count: gamesLeft })}</p>
        )}
      </section>

      <div className="section">
        <GroupSection page="hub" id="drills" title={t("drills.title")} description={state.drills.length ? t("drills.open") : t("web.drills_empty")} color="#bf40bf"
          done={state.drills.length} total={state.drills.length} progress={0} defaultOpen={state.drills.length > 0}
          icon={<span className="group-icon" style={{ background: "rgba(191,64,191,0.12)", color: "#bf40bf" }}><Volume2 size={22} /></span>}
          badge={<span className="pill teal" style={{ flexShrink: 0 }}>{state.drills.length}</span>}>
          {state.drills.length === 0 ? <div className="card tight muted">{t("web.drills_empty")}</div> : state.drills.slice(0, 8).map((dr) => (
            <div key={dr.expected} className="card tight row">
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{ fontWeight: 600 }} lang={state.targetLang.code}>{firstForm(dr.expected)}</div>
                <div className="caption">{dr.front} · {t("drills.you_said", { said: dr.said })}</div>
              </div>
              <button className="btn btn-ghost" style={{ padding: "8px 12px" }} onClick={() => say(dr.expected, state.targetLang.tts, true)} aria-label={t("drills.listen")}><Volume2 size={20} /></button>
              <button className="btn btn-ghost" style={{ padding: "8px 12px" }} onClick={() => removeDrill(dr.expected)} aria-label={t("study_hub.clear_from_drills")}><Check size={20} /></button>
            </div>
          ))}
        </GroupSection>

        <GroupSection page="hub" id="tips" title={t("study_hub.tips_resources")} description={t(TIPS[0][1])} color="#87702c"
          done={0} total={0} progress={0} defaultOpen={false}
          icon={<span className="group-icon"><Lightbulb size={22} /></span>} badge={<span />}>
          {TIPS.map(([i, k]) => (
            <div key={k} className="card tight row" style={{ alignItems: "flex-start" }}>
              <div style={{ fontSize: 24 }} aria-hidden>{i}</div>
              <div style={{ color: "var(--text-2)", fontSize: 15 }}>{t(k)}</div>
            </div>
          ))}
        </GroupSection>
      </div>
      {paywall && <Paywall onClose={() => setPaywall(false)} />}
    </div>
  );
}
