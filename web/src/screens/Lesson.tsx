import { lazy, Suspense, useEffect, useMemo, useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { tutorById } from "../data/content";
import { layerByCode } from "../data/curriculum";
import { langName } from "../data/languages";
import { firstForm, useLayerCards, type Card } from "../lib/cards";
import { useTutorVoice } from "../lib/tutorVoice";

const TutorAvatar = lazy(() => import("../components/LiveTutor"));
import { useLang, useT, type T } from "../lib/i18n";
import { useStore } from "../lib/store";
import { supabase } from "../lib/supabase";
import ClassroomLesson from "./ClassroomLesson";
import Paywall from "../components/Paywall";
import { canOpenLesson } from "../lib/rules";

interface Instruction { kind: "instruction"; text: string }
interface MCQ { kind: "mcq"; prompt: string; options: string[]; correctIndex: number; explanation: string }
type Segment = Instruction | MCQ;

/**
 * The iOS offline lesson (TutorLessonPlanService fallback): intro, key phrases,
 * outro, then meaning questions built from the deck, all from localized
 * templates, so it works for every language pair. GPT-generated plans can
 * replace this once the AI proxy is live.
 */
function buildLesson(cards: Card[], t: T, layerLabel: string, base: string, target: string): Segment[] {
  const pick = cards.slice(0, 6);
  const pairs = pick.map((c) => `${firstForm(c.back)} (${c.front})`).join(", ");
  const segs: Segment[] = [
    { kind: "instruction", text: t("tutor.lesson.classroom.fallback_intro", { layer: layerLabel, base, target }) },
    { kind: "instruction", text: pick.length ? t("tutor.lesson.classroom.fallback_mid", { target, pairs }) : t("tutor.lesson.classroom.fallback_mid_empty") },
    { kind: "instruction", text: t("tutor.lesson.classroom.fallback_outro") },
  ];
  const pool = cards.map((c) => firstForm(c.back));
  // Skip cards that are identical in both languages (e.g. ca "Hola" → es "Hola"): trivial as questions.
  const same = (c: Card) => c.front.trim().toLowerCase() === firstForm(c.back).toLowerCase();
  for (const c of cards.filter((c) => !same(c)).sort(() => Math.random() - 0.5).slice(0, 4)) {
    const right = firstForm(c.back);
    const wrong = [...new Set(pool.filter((w) => w !== right))].sort(() => Math.random() - 0.5).slice(0, 3);
    const options = [right, ...wrong].sort(() => Math.random() - 0.5);
    segs.push({
      kind: "mcq",
      prompt: t("tutor.lesson.classroom.mcq_prompt_meaning", { targetLang: target, basePhrase: c.front }),
      options,
      correctIndex: options.indexOf(right),
      explanation: t("tutor.lesson.classroom.mcq_explain", { basePhrase: c.front, targetPhrase: right }),
    });
  }
  return segs;
}

const THINK_SECONDS = 25;

/** Classroom: the shared tutor brain's staged lesson; the template lesson is the offline fallback. */
export default function Lesson() {
  const { code = "1a" } = useParams();
  const t = useT();
  const nav = useNavigate();
  const { cards } = useLayerCards(code);
  const [fallback, setFallback] = useState(false);
  const { state } = useStore();
  if (!canOpenLesson(code, state.tier)) return <div className="ambient theme-gold"><div className="main focus"><Paywall onClose={() => nav(-1)} /></div></div>;
  if (!cards) return <div className="ambient theme-gold"><div className="main focus"><div className="card"><div className="spinner" /></div></div></div>;
  if (!fallback && cards.length) return <ClassroomLesson code={code} cards={cards} onClose={() => nav(-1)} onUnavailable={() => setFallback(true)} />;
  return <LessonPlayer code={code} cards={cards} t={t} onClose={() => nav(-1)} />;
}

function LessonPlayer({ code, cards, t, onClose }: { code: string; cards: Card[]; t: T; onClose: () => void }) {
  const ui = useLang();
  const { state, completeLesson } = useStore();
  const tutor = tutorById(state.tutorId);
  const layer = layerByCode(code)!;
  const layerLabel = t("layer.title_format", { code: code.toUpperCase(), name: t(layer.nameKey) });
  const baseName = langName(state.baseLang.code, ui);
  const targetName = langName(state.targetLang.code, ui);
  const fallback = useMemo(() => buildLesson(cards, t, layerLabel, baseName, targetName), [cards.length, ui]); // eslint-disable-line react-hooks/exhaustive-deps
  const [aiSegments, setAiSegments] = useState<Segment[] | null>(null);
  const segments = aiSegments ?? fallback;

  // AI lesson plan (ai-tutor "lesson" mode, like iOS TutorLessonPlanService). Only swaps in
  // before the learner has started; otherwise the template lesson continues.
  useEffect(() => {
    let live = true;
    supabase.functions.invoke("ai-tutor", {
      body: { mode: "lesson", layerCode: code, layerName: t(layer.nameKey), baseLanguageName: baseName, targetLanguageName: targetName, tutorName: tutor.name, cards: cards.slice(0, 30).map((c) => ({ front: c.front, back: c.back })) },
    }).then(({ data, error }) => {
      if (!live || error || !Array.isArray(data?.segments)) return;
      const segs = (data.segments as Segment[]).filter((x) => x.kind === "instruction" ? !!(x as Instruction).text : (x as MCQ).options?.length === 4);
      if (segs.some((x) => x.kind === "mcq")) setAiSegments((cur) => cur ?? segs);
    }).catch(() => { /* not deployed yet: keep the template lesson */ });
    return () => { live = false; };
  }, [code]); // eslint-disable-line react-hooks/exhaustive-deps
  const say = useTutorVoice();
  const [i, setI] = useState(0);
  const started = i > 0;
  useEffect(() => { if (started) setAiSegments((cur) => cur ?? fallback); }, [started]); // eslint-disable-line react-hooks/exhaustive-deps
  const [picked, setPicked] = useState<number | null>(null);
  const [correct, setCorrect] = useState(0);
  const [timer, setTimer] = useState(THINK_SECONDS);
  const [finished, setFinished] = useState(false);
  const seg = segments[i];
  const mcqs = segments.filter((s) => s.kind === "mcq").length;

  useEffect(() => {
    setPicked(null);
    setTimer(THINK_SECONDS);
    if (seg?.kind === "instruction") say(seg.text.replace(/\*\*/g, ""), state.baseLang.tts, true);
    return undefined;
  }, [i]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (seg?.kind !== "mcq" || picked !== null) return;
    const id = setInterval(() => setTimer((x) => Math.max(0, x - 1)), 1000);
    return () => clearInterval(id);
  }, [i, picked, seg?.kind]);

  const next = () => {
    if (i + 1 < segments.length) setI(i + 1);
    else { completeLesson(code); setFinished(true); }
  };

  return (
    <div className="ambient theme-gold">
      <div className="main focus">
        <div className="topbar">
          <button className="close" onClick={onClose} aria-label={t("tutor.lesson.exit")}>✕</button>
          <div className="bar"><span style={{ width: `${((finished ? segments.length : i) / segments.length) * 100}%` }} /></div>
          {!finished && <span className="caption">{t("tutor.lesson.classroom.step_progress", { current: i + 1, total: segments.length })}</span>}
        </div>
        <div style={{ borderRadius: 24, overflow: "hidden", marginBottom: 14, boxShadow: "var(--shadow)" }} aria-hidden>
          <Suspense fallback={<div style={{ height: 200 }} />}>
            <TutorAvatar personalityId={tutor.id} mood={seg?.kind === "mcq" && picked !== null ? (picked === seg.correctIndex ? "happy" : "encouraging") : seg?.kind === "mcq" ? "thinking" : "neutral"} height={200} background="classroom" />
          </Suspense>
        </div>
        <div className="row" style={{ marginBottom: 16 }}>
          <div>
            <div className="eyebrow">{tutor.name} · {t(tutor.nameKey)}</div>
            <div className="headline">{t("tutor.lesson.classroom.title_format", { layer: layerLabel })}</div>
          </div>
        </div>

        {!finished && seg.kind === "instruction" && (
          <div className="card stack">
            <p style={{ fontSize: 18, lineHeight: 1.6, margin: 0 }}>{seg.text.split(/\*\*(.+?)\*\*/g).map((part, k) => (k % 2 ? <strong key={k} style={{ color: "var(--olive)" }} lang={state.targetLang.code}>{part}</strong> : part))}</p>
            <div className="row between">
              <button className="link-btn" onClick={() => say(seg.text.replace(/\*\*/g, ""), state.baseLang.tts, true)}>🔊 {t("study.listen_again")}</button>
              <button className="btn btn-gold" onClick={next}>{t("tutor.lesson.continue")}</button>
            </div>
          </div>
        )}

        {!finished && seg.kind === "mcq" && (
          <div className="card stack">
            {picked === null && <div className="caption" style={{ textAlign: "right" }}>{t("tutor.lesson.classroom.time_left", { seconds: timer })}</div>}
            <h2 className="headline">{seg.prompt}</h2>
            {seg.options.map((o, k) => (
              <button key={k} lang={state.targetLang.code} className={`choice target-text ${picked === null ? "" : k === seg.correctIndex ? "correct" : k === picked ? "wrong" : ""}`} disabled={picked !== null}
                onClick={() => { setPicked(k); if (k === seg.correctIndex) setCorrect((c) => c + 1); say(seg.options[seg.correctIndex], state.targetLang.tts, true); }}>
                {o}
              </button>
            ))}
            {picked !== null && (
              <>
                <div className={`grade ${picked === seg.correctIndex ? "great" : "practice"}`}>
                  <strong>{t(picked === seg.correctIndex ? "tutor.lesson.classroom.feedback_correct" : "tutor.lesson.classroom.feedback_incorrect")}</strong> {seg.explanation}
                </div>
                <button className="btn btn-gold" onClick={next}>{t("tutor.lesson.classroom.next_beat")}</button>
              </>
            )}
          </div>
        )}

        {finished && (
          <div className="card stack" style={{ textAlign: "center" }}>
            <div className="confetti">📚</div>
            <h2 className="display">{t("tutor.lesson.classroom.lesson_complete")}</h2>
            <p className="muted" style={{ margin: 0 }}>{correct} / {mcqs} · {t("tutor.lesson.classroom.lesson_complete_hint")}</p>
            <div className="caption">{t("tutor.lesson.classroom.vocabulary_recap_heading")}</div>
            <div className="row wrap" style={{ justifyContent: "center", gap: 8 }}>
              {cards.slice(0, 10).map((c) => (
                <button key={c.id} className="chip" lang={state.targetLang.code} onClick={() => say(c.back, state.targetLang.tts, true)}>{firstForm(c.back)} · {c.front}</button>
              ))}
            </div>
            <Link className="btn btn-primary btn-lg" to={`/study/${code}`}>{t("web.lesson.practise_deck")}</Link>
            <Link className="btn btn-ghost" to="/classroom">{t("common.back")}</Link>
          </div>
        )}
      </div>
    </div>
  );
}
