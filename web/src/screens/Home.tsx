import { Link, useNavigate } from "react-router-dom";
import { BookOpen, Check, RotateCcw, ChevronDown, ChevronRight, Coffee, Flame, Gamepad2, Globe, GraduationCap, Leaf, Library, Star, Zap, UserRound } from "lucide-react";
import { PACES } from "../data/content";
import { langName } from "../data/languages";
import { derive, greetingKey } from "../lib/derived";
import { todayKey } from "../lib/rules";
import { useLang, useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import { useReviewQueue } from "../lib/review";
import FluencyCard from "../components/FluencyCard";
import { InstallPrompt } from "../components/InstallPrompt";
import { layerByCode } from "../data/curriculum";
import { resumeLabel, resumePath, useOpenSessions } from "../lib/sessions";

const compact = (n: number) => (n >= 1000 ? `${(n / 1000).toFixed(n >= 10000 ? 0 : 1)}K` : String(n));

// Mirrors HomeDashboardView as shipped (App Store screenshot 01).
export default function Home() {
  const t = useT();
  const ui = useLang();
  const { state } = useStore();
  const d = derive(state);
  const nav = useNavigate();
  const review = useReviewQueue(20);
  // Open lessons / Café scenes, newest first: "Continue where you left off".
  const open = Object.values(useOpenSessions(state.userId, state.targetLang.tts))
    .filter((o) => layerByCode(o.layerCode) && !d.lock(o.layerCode) && d.available(o.layerCode))
    .sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt)).slice(0, 3);
  const pace = PACES[state.pace];
  const tasks = [
    { Icon: BookOpen, label: t("task.study_words", { count: pace.words }), done: state.today.words, goal: pace.words, to: d.next ? `/study/${d.next.code}` : "/decks" },
    { Icon: Library, label: t("task.complete_classroom_lesson", { count: pace.lessons }), done: state.today.lessons, goal: pace.lessons, to: "/classroom" },
    { Icon: Gamepad2, label: t("task.play_game", { count: pace.games }), done: state.today.games, goal: pace.games, to: "/hub" },
    { Icon: Coffee, label: t("task.cafe_conversation", { count: pace.cafe }), done: state.today.cafe, goal: pace.cafe, to: "/cafe" },
  ];
  const next = d.next;
  const nextPct = next ? Math.round(d.progressOf(next.code).progress * 100) : 0;
  // Lesson → Deck → Café: send the learner to the right step of their next layer.
  const step = next ? d.nextStep(next.code) : "done";
  const nextTo = !next ? "/decks" : step === "lesson" ? `/lesson/${next.code}` : step === "cafe" ? `/cafe?layer=${next.code}` : `/study/${next.code}`;
  const stepLabel = step === "lesson" ? t("tutor.lesson.title") : step === "cafe" ? t("cafe.practice_cafe") : t("tabs.decks");

  return (
    <div className="stack" style={{ gap: 18 }}>
      <div className="row between">
        <Link to="/settings" className="lang-pill" style={{ flex: 1, maxWidth: 520 }}>
          <Globe size={22} color="var(--blue)" />
          <span className="from">{langName(state.baseLang.code, ui)}</span>
          <span aria-hidden>→</span>
          <span>{state.targetLang.flag}</span>
          <span className="to">{langName(state.targetLang.code, ui)}</span>
          <span style={{ flex: 1 }} />
          <ChevronDown size={20} color="var(--text-2)" />
        </Link>
        <Link to="/profile" className="round-x white" aria-label={t("profile.title")}><UserRound size={22} /></Link>
      </div>

      <div>
        <div className="subhead">{t(greetingKey())}</div>
        <h1 className="display" style={{ marginTop: 2 }}>{state.name || t("home.learner")}</h1>
      </div>

      {state.lastStudyDate !== todayKey() && <div className="notice">{t("home.no_practice_today")}</div>}

      <div className="grid grid-3">
        <div className="stat-card"><div className="icon-circle olive"><Zap size={26} fill="currentColor" /></div><div className="v">Lv {d.level.level}</div><div className="l">{t("home.level")}</div></div>
        <div className="stat-card"><div className="icon-circle orange"><Flame size={26} fill="currentColor" /></div><div className="v">{state.streak}</div><div className="l">{t("profile.day_streak")}</div></div>
        <div className="stat-card"><div className="icon-circle yellow"><Star size={26} fill="currentColor" /></div><div className="v">{compact(state.xp)}</div><div className="l">XP</div></div>
      </div>

      <div className="glass">
        <div className="row" style={{ gap: 10, marginBottom: 10 }}>
          <Leaf size={20} color="var(--olive)" />
          <span className="eyebrow">{t("home.daily_goal")}: {t(`pace.${state.pace}`)}</span>
        </div>
        <div className="stack" style={{ gap: 6 }}>
          {tasks.map(({ Icon, label, done, goal, to }) => {
            const complete = done >= goal;
            return (
              <Link key={label} to={to} className="goal-row">
                <span className="icon-circle"><Icon size={22} /></span>
                <span>
                  <span className="label"><span>{label}</span><span className="count">{done}/{goal}</span></span>
                  <span className="bar green" style={{ display: "block" }}><span style={{ width: `${Math.min(done / goal, 1) * 100}%` }} /></span>
                </span>
                <span className={`check ${complete ? "on" : "off"}`}>{complete && <Check size={17} strokeWidth={3} />}</span>
              </Link>
            );
          })}
        </div>
        <button className="btn btn-primary btn-lg btn-block" style={{ marginTop: 16 }} onClick={() => nav("/hub")}>
          <GraduationCap size={24} /> {t("home.go_to_study_hub")}
        </button>
      </div>

      <section>
        <h2 className="section-title">{t("home.whats_next")}</h2>
        {open.map((o) => (
          <Link key={o.layerCode} to={resumePath(o)} className="layer-row" style={{ marginBottom: 12, borderColor: "var(--olive)", borderWidth: 2 }}>
            <span className="layer-code" style={{ background: "#e3edf1" }}>{o.kind === "lesson" ? <Library size={24} /> : <Coffee size={24} />}</span>
            <span style={{ flex: 1, minWidth: 0 }}>
              <span style={{ display: "block", fontSize: 19 }}>{t(layerByCode(o.layerCode)!.nameKey)}</span>
              <span className="pill olive" style={{ margin: "4px 0" }}>{resumeLabel(t, o, true)}</span>
            </span>
            <ChevronRight size={20} color="var(--text-2)" />
          </Link>
        ))}
        {review.total > 0 && (
          <Link to="/review" className="layer-row" style={{ marginBottom: 12 }}>
            <span className="layer-code" style={{ background: "#fff4c7", color: "#b58300" }}><RotateCcw size={24} /></span>
            <span style={{ flex: 1 }}>
              <span style={{ display: "block", fontSize: 19 }}>{t("quick_review.title")}</span>
              <span className="subhead">{t("quick_review.words_count", { count: review.total })}</span>
            </span>
            <ChevronRight size={20} color="var(--text-2)" />
          </Link>
        )}
        {state.decksLoading ? (
          <div className="card"><div className="spinner" /></div>
        ) : next ? (
          <Link to={nextTo} className="layer-row">
            <span className="layer-code" style={{ background: "#e3edf1" }}><BookOpen size={24} fill="currentColor" /></span>
            <span style={{ flex: 1, minWidth: 0 }}>
              <span style={{ display: "block", fontSize: 19 }}>{t(next.nameKey)}</span>
              <span className="pill olive" style={{ margin: "4px 0" }}>{stepLabel}</span>
              <span className="subhead" style={{ display: "block" }}>{t("learning_path.percent_complete", { percent: nextPct })}</span>
              <span className="subhead" style={{ display: "block" }}>
                {nextPct > 0 ? t("learning_path.reason.percent_layer", { percent: nextPct, name: t(next.nameKey) }) : t("learning_path.reason.start_layer", { name: t(next.nameKey) })}
              </span>
            </span>
            <ChevronRight size={20} color="var(--text-2)" />
          </Link>
        ) : (
          <div className="card subhead">
            {Object.keys(state.decks).length ? t("study_hub.all_caught_up") : t("web.no_decks_for_pair", { base: langName(state.baseLang.code, ui), target: langName(state.targetLang.code, ui) })}
          </div>
        )}
      </section>

      <FluencyCard />
      <InstallPrompt title={t("web.pwa.install_title")} body={t("web.pwa.install_body")} installLabel={t("web.pwa.install")} iosHint={t("web.pwa.ios_hint")} />
    </div>
  );
}
