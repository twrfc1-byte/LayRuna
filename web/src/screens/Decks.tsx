import { useNavigate } from "react-router-dom";
import { GROUPS, layerByCode } from "../data/curriculum";
import { langName } from "../data/languages";
import { derive } from "../lib/derived";
import { useLang, useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import GroupSection, { useCollapseAll } from "../components/GroupSection";
import LayerRow from "../components/LayerRow";
import CustomDecks from "../components/CustomDecks";
import { resumeLabel, resumePath, useOpenSessions } from "../lib/sessions";

// LayerDeckListView: groups with progress rings, sequential unlocks, collapsible
// sections. Decks come from Supabase for the current base → target pair.
export default function Decks() {
  const t = useT();
  const ui = useLang();
  const { state } = useStore();
  const d = derive(state);
  const nav = useNavigate();
  const lang = langName(state.targetLang.code, ui);
  const isSpanish = state.targetLang.code === "es";
  const { collapseAll, expandAll, v } = useCollapseAll("decks", GROUPS.map((g) => g.id));
  const open = useOpenSessions(state.userId, state.targetLang.tts);

  return (
    <div>
      <div className="page-head">
        <div className="eyebrow">{state.baseLang.flag} → {state.targetLang.flag}</div>
        <h1 className="display" style={{ marginTop: 6 }}>{t("curriculum.title", { language: lang })}</h1>
        <p>{t("curriculum.subtitle", { language: lang })}</p>
      </div>

      <CustomDecks />

      <div className="page-tools">
        <button className="link-btn" onClick={expandAll}>{t("web.pages.expand_all")}</button>
        <button className="link-btn" onClick={collapseAll}>{t("web.pages.collapse_all")}</button>
      </div>
      {state.decksLoading && <div className="card">{t("common.loading")}</div>}
      {GROUPS.map((g) => {
        const done = g.layerCodes.filter((c) => d.progressOf(c).progress >= 0.9).length;
        const pct = g.layerCodes.reduce((a, c) => a + Math.min(d.progressOf(c).progress / 0.9, 1), 0) / g.layerCodes.length;
        const active = g.layerCodes.some((c) => !d.lock(c) && d.progressOf(c).progress < 0.9);
        return (
          <GroupSection key={`${g.id}-${v}`} page="decks" id={g.id} title={t(g.nameKey)} description={t(!isSpanish && g.descKeyOther ? g.descKeyOther : g.descKey)}
            color={g.color} done={done} total={g.layerCodes.length} progress={pct} defaultOpen={active}>
            {g.layerCodes.map((code) => {
              const p = d.progressOf(code);
              const lock = d.lock(code);
              return (
                <LayerRow key={code} onOpen={() => nav(open[code] ? resumePath(open[code]) : d.deckOpen(code) ? `/study/${code}` : `/lesson/${code}`)} s={{
                  code, name: t(layerByCode(code)!.nameKey), color: g.color,
                  locked: !!lock, lockText: lock ? t(lock.key, { layer: lock.layer }) : undefined,
                  unavailable: !d.available(code) && !state.decksLoading,
                  lessonDone: p.lessonCompleted, deckPct: p.progress, cafeDone: p.cafeCompleted,
                  isNext: d.next?.code === code,
                  resume: open[code] ? resumeLabel(t, open[code], true) : undefined,
                  subtitle: !lock && !d.deckOpen(code) ? t("web.lock.start_with_lesson") : undefined,
                }} />
              );
            })}
          </GroupSection>
        );
      })}
    </div>
  );
}
