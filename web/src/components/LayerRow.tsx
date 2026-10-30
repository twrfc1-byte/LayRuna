import { BookOpen, Coffee, Layers, Lock } from "lucide-react";
import { useT } from "../lib/i18n";

export interface LayerStatus {
  code: string; name: string; color: string;
  locked: boolean; lockText?: string; unavailable?: boolean;
  lessonDone: boolean; deckPct: number; cafeDone: boolean;
  isNext?: boolean; pro?: boolean; subtitle?: string;
  /** An open lesson / Café session: "Continue · Scene 2 of 3". */
  resume?: string;
}

/**
 * One layer in Decks or Classroom: code tile, name, status line and the three
 * steps of a layer (Lesson → Deck → Café), each shown done / current / to do.
 */
export default function LayerRow({ s, onOpen }: { s: LayerStatus; onOpen: () => void }) {
  const t = useT();
  const deckDone = s.deckPct >= 0.9;
  const current = !s.lessonDone ? "lesson" : !deckDone ? "deck" : !s.cafeDone ? "cafe" : null;
  const dot = (done: boolean, now: boolean, Icon: typeof BookOpen, label: string) => (
    <span className={`step-dot ${done ? "done" : now ? "now" : ""}`} title={label} aria-label={`${label}: ${done ? "✓" : now ? "…" : "–"}`}><Icon size={13} /></span>
  );
  const disabled = s.locked || s.unavailable;
  return (
    <button className={`layer-row ${disabled ? "locked" : ""}`} disabled={disabled} onClick={onOpen} style={s.isNext ? { borderColor: "var(--olive)", borderWidth: 2 } : undefined}>
      <span className="layer-code" style={{ background: `${s.color}26`, color: "var(--text)" }}>{s.locked ? <Lock size={18} /> : s.code.toUpperCase()}</span>
      <span style={{ flex: 1, minWidth: 0 }}>
        <span style={{ fontWeight: 600, display: "block" }}>{s.name}</span>
        {(s.isNext || s.pro || (s.resume && !disabled)) && (
          <span style={{ display: "flex", flexWrap: "wrap", gap: 4, margin: "3px 0 2px" }}>
            {s.resume && !disabled && <span className="pill olive" style={{ padding: "1px 8px", fontSize: 12 }}>{s.resume}</span>}
            {s.isNext && !s.resume && <span className="pill olive" style={{ padding: "1px 8px", fontSize: 12 }}>{t("web.pages.next")}</span>}
            {s.pro && <span className="pill teal" style={{ padding: "1px 8px", fontSize: 12 }}>PRO</span>}
          </span>
        )}
        <span className="caption" style={{ display: "block" }}>
          {s.locked ? s.lockText : s.unavailable ? t("web.not_available_pair") : s.subtitle ?? (current === null ? t("web.pages.layer_complete") : t("learning_path.percent_complete", { percent: Math.round(s.deckPct * 100) }))}
        </span>
      </span>
      {!disabled && (
        <span className="step-dots" aria-label={t("web.pages.steps")}>
          {dot(s.lessonDone, current === "lesson", BookOpen, t("tabs.classroom"))}
          {dot(deckDone, current === "deck", Layers, t("tabs.decks"))}
          {dot(s.cafeDone, current === "cafe", Coffee, t("tabs.cafe"))}
        </span>
      )}
    </button>
  );
}
