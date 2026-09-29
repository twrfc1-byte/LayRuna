// Shared game chrome: frame + top bar, level picker with stars, results with
// the words to review. Styling reuses the app classes; tiny extras are inline.
import { useState, type ReactNode } from "react";
import { Link } from "react-router-dom";
import { Lock, Star, Volume2 } from "lucide-react";
import { useT } from "../../lib/i18n";
import { useStore } from "../../lib/store";
import { first, type GameCard } from "../../screens/games/useGameVocab";
import { GAMES, type GameBestKey } from "./catalog";
import { useGameSpeech, useReducedMotion, type GameResult } from "./hooks";
import { MAX_LEVEL, loadProgress } from "./progress";

export const defOf = (key: GameBestKey) => GAMES.find((g) => g.bestKey === key)!;

/** Full-screen game layout with the iOS-style top bar. */
export function GameFrame({ game, progress, badge, children }: { game: GameBestKey; progress?: number; badge?: ReactNode; children: ReactNode }) {
  const t = useT();
  const def = defOf(game);
  const Icon = def.icon;
  return (
    <div className="ambient">
      <main className="main focus">
        <div className="topbar">
          <Link className="close" to="/hub" aria-label={t("games.back_to_games")}>✕</Link>
          <div className="bar" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round((progress ?? 0) * 100)}>
            <span style={{ width: `${Math.min(Math.max(progress ?? 0, 0), 1) * 100}%` }} />
          </div>
          {badge}
        </div>
        <div className="row" style={{ marginBottom: 16, alignItems: "flex-start" }}>
          <span aria-hidden style={{ width: 48, height: 48, borderRadius: 14, background: `${def.color}1f`, color: def.color, display: "grid", placeItems: "center", flexShrink: 0, border: `1.5px solid ${def.color}40` }}>
            <Icon size={26} fill={def.filled ? "currentColor" : "none"} />
          </span>
          <div style={{ minWidth: 0 }}>
            <h1 className="title" style={{ margin: 0 }}>{t(def.nameKey)}</h1>
            <p className="caption" style={{ margin: "2px 0 0" }}>{t(def.skill)}</p>
          </div>
        </div>
        {children}
      </main>
    </div>
  );
}

export function Stars({ n, size = 18 }: { n: number; size?: number }) {
  const t = useT();
  return (
    <span role="img" aria-label={t("web.games.stars", { count: n })} style={{ display: "inline-flex", gap: 2 }}>
      {[0, 1, 2].map((i) => (
        <Star key={i} size={size} color={i < n ? "#f5a623" : "#c7c7cc"} fill={i < n ? "#f5a623" : "none"} aria-hidden />
      ))}
    </span>
  );
}

/** Loading / not-enough-words gate around a game. */
export function VocabGate({ vocab, min, message, children }: { vocab: GameCard[] | null; min: number; message?: string; children: ReactNode }) {
  const t = useT();
  if (!vocab) return <div className="card stack" style={{ textAlign: "center" }}><div className="spinner" /><div className="caption">{t("games.loading_vocabulary")}</div></div>;
  if (vocab.length < min)
    return (
      <div className="card stack" style={{ textAlign: "center" }}>
        <div style={{ fontSize: 44 }} aria-hidden>🌱</div>
        <p style={{ margin: 0 }}>{message ?? t("games.error.no_vocabulary")}</p>
        <Link className="btn btn-primary" to="/decks">{t("web.games.go_study")}</Link>
        <Link className="btn btn-ghost" to="/hub">{t("games.back_to_games")}</Link>
      </div>
    );
  return <>{children}</>;
}

/** Level grid (1…13) with stars; 2+ stars unlock the next level. */
export function LevelSelect({ game, info, intro, onStart }: { game: GameBestKey; info: (level: number) => string; intro?: string; onStart: (level: number) => void }) {
  const t = useT();
  const { state } = useStore();
  const def = defOf(game);
  const p = loadProgress(game, state.userId);
  const [sel, setSel] = useState(p.unlocked);
  return (
    <div className="stack">
      {intro && <p className="muted" style={{ margin: 0 }}>{intro}</p>}
      <div className="card stack">
        <div className="row between">
          <h2 className="title" style={{ margin: 0, fontSize: 19 }}>{t("games.select_level")}</h2>
          <span className="caption">{t("games.get_stars_to_unlock")}</span>
        </div>
        <div role="radiogroup" aria-label={t("games.select_level")} style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(64px, 1fr))", gap: 10 }}>
          {Array.from({ length: MAX_LEVEL }, (_, i) => i + 1).map((lv) => {
            const open = lv <= p.unlocked;
            const on = lv === sel;
            const stars = p.stars[lv] ?? 0;
            return (
              <button
                key={lv}
                role="radio"
                aria-checked={on}
                disabled={!open}
                onClick={() => setSel(lv)}
                aria-label={open ? `${t("games.level", { level: lv })}, ${t("web.games.stars", { count: stars })}` : `${t("games.level", { level: lv })}, ${t("web.games.locked")}`}
                style={{
                  minHeight: 64, borderRadius: 16, display: "flex", flexDirection: "column", alignItems: "center", justifyContent: "center", gap: 4,
                  background: !open ? "rgba(142,142,147,0.12)" : on ? def.color : `${def.color}1f`,
                  color: !open ? "#8e8e93" : on ? "white" : def.color, border: `1.5px solid ${open ? `${def.color}55` : "transparent"}`,
                  fontSize: 20, fontWeight: 700, cursor: open ? "pointer" : "not-allowed",
                }}
              >
                {open ? lv : <Lock size={18} aria-hidden />}
                {open && (
                  <span aria-hidden style={{ display: "inline-flex", gap: 1 }}>
                    {[0, 1, 2].map((i) => <Star key={i} size={10} fill={i < stars ? (on ? "white" : "#f5a623") : "none"} color={on ? "white" : i < stars ? "#f5a623" : "#c7c7cc"} />)}
                  </span>
                )}
              </button>
            );
          })}
        </div>
        <div className="row between" style={{ flexWrap: "wrap" }}>
          <div>
            <div style={{ fontWeight: 600 }}>{t("games.level", { level: sel })}</div>
            <div className="caption">{info(sel)}</div>
          </div>
          {(p.best[sel] ?? 0) > 0 && <span className="pill olive">{t("games.high_score")}: {p.best[sel]}</span>}
        </div>
        <button className="btn btn-primary btn-lg btn-block" style={{ background: def.color, boxShadow: "none" }} onClick={() => onStart(sel)}>
          {t("games.start_level", { level: sel })}
        </button>
      </div>
    </div>
  );
}

/** Words the learner missed, each with audio. They also go to the review queue. */
export function MissedList({ cards, note = true }: { cards: GameCard[]; note?: boolean }) {
  const t = useT();
  const { state } = useStore();
  const speak = useGameSpeech();
  if (!cards.length) return <div className="success-banner">{t("web.games.no_misses")}</div>;
  return (
    <div style={{ textAlign: "left" }}>
      <h3 style={{ margin: "4px 0 2px", fontSize: 17 }}>{t("web.games.missed_title")}</h3>
      {note && <p className="caption" style={{ margin: "0 0 8px" }}>{t("web.games.missed_note")}</p>}
      <div className="list-card">
        {cards.map((c) => (
          <div key={c.id} className="list-row" style={{ flexWrap: "nowrap" }}>
            <div style={{ minWidth: 0 }}>
              <div style={{ fontWeight: 600 }} lang={state.targetLang.code}>{first(c.back)}</div>
              <div className="caption" lang={state.baseLang.code}>{c.front}</div>
            </div>
            <button className="btn btn-ghost" style={{ minWidth: 44, minHeight: 44, padding: 8 }} onClick={() => speak(first(c.back))} aria-label={`${t("study.listen")}: ${first(c.back)}`}>
              <Volume2 size={20} aria-hidden />
            </button>
          </div>
        ))}
      </div>
    </div>
  );
}

/** End-of-level card: stars, score, unlock, words to review, next steps. */
export function ResultCard({ game, result, detail, missed, onReplay, onLevel, onLevels }: {
  game: GameBestKey; result: GameResult; detail?: ReactNode; missed: GameCard[];
  onReplay: () => void; onLevel: (level: number) => void; onLevels: () => void;
}) {
  const t = useT();
  const reduced = useReducedMotion();
  const def = defOf(game);
  const canNext = result.stars >= 2 && result.level < MAX_LEVEL;
  return (
    <div className="card stack" style={{ textAlign: "center" }}>
      <div className={reduced ? undefined : "confetti"} style={{ fontSize: 56 }} aria-hidden>{result.stars >= 3 ? "🏆" : result.stars >= 2 ? "⭐" : result.stars === 1 ? "👏" : "💪"}</div>
      <div className="eyebrow">{t("games.level_complete")} · {t("games.level", { level: result.level })}</div>
      <div><Stars n={result.stars} size={34} /></div>
      <div role="status" aria-live="polite">
        <div className="caption">{t("games.your_score")}</div>
        <h2 className="display" style={{ margin: 0 }}>{result.score}</h2>
        {detail && <p className="muted" style={{ margin: "4px 0 0" }}>{detail}</p>}
      </div>
      {result.newBest && <div className="success-banner">{t("games.new_high_score")}</div>}
      {result.unlockedNext && <div className="notice">🔓 {t("games.level_unlocked", { level: result.level + 1 })}</div>}
      {result.stars < 2 && <p className="caption" style={{ margin: 0 }}>{t("games.unlock_requirement")}</p>}
      <MissedList cards={missed} />
      {canNext && (
        <button className="btn btn-primary btn-lg" style={{ background: def.color, boxShadow: "none" }} onClick={() => onLevel(result.level + 1)}>
          {t("games.play_level", { level: result.level + 1 })}
        </button>
      )}
      <button className={canNext ? "btn btn-ghost" : "btn btn-primary btn-lg"} style={canNext ? undefined : { background: def.color, boxShadow: "none" }} onClick={onReplay}>{t("games.play_again")}</button>
      <button className="btn btn-ghost" onClick={onLevels}>{t("games.back_to_levels")}</button>
      <Link className="btn btn-ghost" to="/hub">{t("games.back_to_games")}</Link>
    </div>
  );
}

/** Short spoken/visual feedback line shown after each answer. */
export function Feedback({ tone, children }: { tone: "ok" | "bad" | "info"; children: ReactNode }) {
  const cls = tone === "ok" ? "grade great" : tone === "bad" ? "grade practice" : "notice";
  return <div className={cls} role="status" aria-live="polite">{children}</div>;
}
