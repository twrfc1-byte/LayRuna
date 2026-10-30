import { useState } from "react";
import { useNavigate } from "react-router-dom";
import { GROUPS, layerByCode } from "../data/curriculum";
import { derive } from "../lib/derived";
import { canOpenLesson } from "../lib/rules";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import Paywall from "../components/Paywall";
import GroupSection, { useCollapseAll } from "../components/GroupSection";
import LayerRow from "../components/LayerRow";
import { resumeLabel, useOpenSessions } from "../lib/sessions";

// ClassroomHubView, laid out like Decks: every layer with its Lesson → Deck → Café status,
// grouped and collapsible, so it's clear what's done and what's next.
export default function Classroom() {
  const t = useT();
  const { state } = useStore();
  const d = derive(state);
  const nav = useNavigate();
  const [paywall, setPaywall] = useState(false);
  const open = useOpenSessions(state.userId, state.targetLang.tts);
  const { collapseAll, expandAll, v } = useCollapseAll("classroom", GROUPS.map((g) => g.id));
  const total = GROUPS.reduce((a, g) => a + g.layerCodes.length, 0);
  const lessonsDone = GROUPS.reduce((a, g) => a + g.layerCodes.filter((c) => d.progressOf(c).lessonCompleted).length, 0);
  // The next lesson to take: first unlocked layer whose lesson isn't done.
  const nextLesson = GROUPS.flatMap((g) => g.layerCodes).find((c) => !d.lock(c) && d.available(c) && !d.progressOf(c).lessonCompleted);

  return (
    <div>
      <div className="page-head">
        <h1 className="large-title">{t("classroom.header_title")}</h1>
        <p>{t("classroom.header_subtitle")}</p>
        <div className="row wrap" style={{ gap: 8, marginTop: 10 }}>
          <span className="pill olive">{t("web.pages.lessons_done", { done: lessonsDone, total })}</span>
        </div>
      </div>
      <div className="page-tools">
        <button className="link-btn" style={{ fontSize: 15 }} onClick={expandAll}>{t("web.pages.expand_all")}</button>
        <button className="link-btn" style={{ fontSize: 15 }} onClick={collapseAll}>{t("web.pages.collapse_all")}</button>
      </div>
      {state.decksLoading && <div className="card"><div className="spinner" /></div>}
      {GROUPS.map((g) => {
        const done = g.layerCodes.filter((c) => d.progressOf(c).lessonCompleted).length;
        const active = g.layerCodes.some((c) => !d.lock(c) && !d.progressOf(c).lessonCompleted);
        return (
          <GroupSection key={`${g.id}-${v}`} page="classroom" id={g.id} title={t(g.nameKey)} description={t(g.descKey)}
            color={g.color} done={done} total={g.layerCodes.length} progress={done / g.layerCodes.length} defaultOpen={active}>
            {g.layerCodes.map((code) => {
              const p = d.progressOf(code);
              const lock = d.lock(code);
              const pro = !canOpenLesson(code, state.tier);
              return (
                <LayerRow key={code} onOpen={() => (pro ? setPaywall(true) : nav(`/lesson/${code}`))} s={{
                  code, name: t(layerByCode(code)!.nameKey), color: g.color,
                  locked: !!lock, lockText: lock ? t(lock.key, { layer: lock.layer }) : undefined,
                  unavailable: !d.available(code) && !state.decksLoading,
                  lessonDone: p.lessonCompleted, deckPct: p.progress, cafeDone: p.cafeCompleted,
                  isNext: nextLesson === code, pro: pro && !lock,
                  resume: open[code]?.kind === "lesson" && !pro ? resumeLabel(t, open[code]) : undefined,
                  subtitle: p.lessonCompleted ? `✓ ${t("tutor.lesson.classroom.lesson_complete")} · ${t("classroom.review_lesson")}` : nextLesson === code ? t("web.pages.start_here") : undefined,
                }} />
              );
            })}
          </GroupSection>
        );
      })}
      {paywall && <Paywall onClose={() => setPaywall(false)} />}
    </div>
  );
}
