import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Link } from "react-router-dom";
import { Check as CheckIcon, CheckCircle2, Globe2, Lightbulb, Volume2, X, XCircle } from "lucide-react";
import { tutorById } from "../data/content";
import { firstForm, type Card } from "../lib/cards";
import { brain, shared, type Check, type LessonPlan, type Phrase, type SessionEvents } from "../lib/brain";
import { normalize, wordMatchScore } from "../lib/rules";
import { Cancelled, errorKey, useConversation, type LearnerAnswer, type Outcome } from "../lib/conversation";
import { weakWords, type PronunciationScore } from "../lib/azureSpeech";
import { supabase, previewMode } from "../lib/supabase";
import { loadSession, useSessionSaver, type LessonSessionState } from "../lib/sessions";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import type { TutorMood } from "../components/TutorAvatar";
import { CallComposer, CallStatus, PronunciationWords } from "../components/Call";
import Rich from "../components/Rich";

const TutorAvatar = lazy(() => import("../components/LiveTutor"));

const MAX_RETEACH = 2;

interface Verdict { correct: boolean; feedback: string; given: LearnerAnswer; chosen: number | null; final: boolean }
interface Board {
  stage: number;
  phrases: Phrase[];
  culture: boolean;
  extras: boolean;
  reteach: { text: string; example: { target: string; base: string } } | null;
  check: Check | null;
  verdict: Verdict | null;
}
const emptyBoard = (stage: number): Board => ({ stage, phrases: [], culture: false, extras: false, reteach: null, check: null, verdict: null });

/** Sentences of a teach text, keeping **bold** marks intact. */
function sentences(text: string): string[] {
  return text.split(/(?<=[.!?…。！？])\s+(?=\S)/).map((s) => s.trim()).filter(Boolean);
}

/** Whether a sentence of the teach text introduces this phrase. */
function mentions(sentence: string, target: string): boolean {
  const n = normalize(target);
  if (!n) return false;
  if (normalize(sentence).includes(n)) return true;
  return [...sentence.matchAll(/\*\*(.+?)\*\*/g)].some((m) => {
    const b = normalize(m[1]);
    return b.length > 2 && (b === n || n.includes(b) || b.includes(n));
  });
}

/** "A, B and C" in the learner's language (plain commas where Intl.ListFormat is missing). */
function listOf(items: string[], lang: string): string {
  const LF = (Intl as unknown as { ListFormat?: new (l: string, o: { type: string }) => { format: (x: string[]) => string } }).ListFormat;
  try { if (LF) return new LF(lang, { type: "conjunction" }).format(items); } catch { /* unsupported locale */ }
  return items.join(", ");
}

/** The answer of a check, for "the answer is…". */
const answerOf = (c: Check) => (c.kind === "choose" ? c.options[c.correctIndex] : c.expected[0]);

/**
 * Classroom: a spoken 1-on-1 lesson ("call + whiteboard", CONTRACT.md "Phase 3"). The tutor is on
 * top (portrait, or live video for Premium); the whiteboard under her shows the stages, each phrase
 * as she says it, and the current check. The learner answers hands-free, by tap-to-talk, by tapping
 * an option or by typing. Failures pause honestly and retry — there is no fallback lesson.
 */
export default function ClassroomLesson({ code, cards, onClose }: {
  code: string; cards: Card[]; onClose: () => void;
  /** No longer used: the lesson never falls back to an older one (end-game spec #6). */
  onUnavailable?: () => void;
}) {
  const t = useT();
  const { state, completeLesson } = useStore();
  const tutor = tutorById(state.tutorId);
  const target = state.targetLang;
  const base = useMemo(() => shared(state, code, cards), [code, cards.length, state.tutorId, state.baseLang.tts, state.targetLang.tts]); // eslint-disable-line react-hooks/exhaustive-deps

  const voice = useCallback(async () => ({
    lang: state.targetLang.tts, personalityId: state.tutorId, targetLocale: state.targetLang.tts, rate: state.speechRate,
    accessToken: previewMode ? undefined : (await supabase.auth.getSession()).data.session?.access_token,
  }), [state.tutorId, state.speechRate, state.targetLang.tts]);
  const [engine, snap] = useConversation({ locale: target.tts, voice });

  const [plan, setPlan] = useState<LessonPlan | null>(null);
  const [board, setBoard] = useState<Board>(emptyBoard(0));
  const [checking, setChecking] = useState(false);
  const [done, setDone] = useState(false);
  const [fatal, setFatal] = useState<string | null>(null);
  const [runId, setRunId] = useState(0);
  /** Stages done (this visit or before it); and the ones done before a resume, shown on the whiteboard. */
  const [doneIds, setDoneIds] = useState<Set<string>>(new Set());
  const [resumedIds, setResumedIds] = useState<string[]>([]);
  const best = useRef<Record<string, PronunciationScore>>({});
  const started = useRef(Date.now());
  // Resume where you left off (CONTRACT.md): what the saved `lesson` session holds.
  const prog = useRef({
    planStageIds: [] as string[], stageIndex: 0, checkIndex: 0, completed: [] as string[], learnerLines: [] as string[],
    priorElapsed: 0, restoredBest: {} as Record<string, number>, dirty: false, done: false,
  });
  const ev = useRef<SessionEvents & { checks: { firstTry: number; afterReteach: number; failed: number }; retaughtStages: string[] }>({
    durationSec: 0, stagesCompleted: 0, stagesTotal: 0, checks: { firstTry: 0, afterReteach: 0, failed: 0 },
    retaughtStages: [], mistakes: [], inputs: { spoken: 0, typed: 0 }, reteachHelped: false,
  });

  /** The `lesson` session state (v 1), or null when there's nothing worth keeping yet. */
  const snapshot = (): LessonSessionState | null => {
    const g = prog.current;
    if (!g.dirty || g.done || !g.planStageIds.length) return null;
    const bestScores = { ...g.restoredBest };
    for (const [k, v] of Object.entries(best.current)) bestScores[k] = Math.max(bestScores[k] ?? 0, Math.round(v.overall || v.accuracy));
    return {
      v: 1, planStageIds: g.planStageIds, stageIndex: g.stageIndex, completedStageIds: g.completed, checkIndex: g.checkIndex,
      counts: { ...ev.current.checks }, mistakes: ev.current.mistakes.slice(-30), retaughtStages: [...ev.current.retaughtStages],
      bestScores, learnerLines: g.learnerLines.slice(-30),
      elapsedSec: g.priorElapsed + Math.round((Date.now() - started.current) / 1000),
    };
  };
  const saver = useSessionSaver(state.userId, "lesson", code, target.tts, snapshot);
  const save = () => { const s = snapshot(); if (s) saver.save(s); };

  // ---- The lesson, as one script. Screens decide WHAT is said; the engine decides HOW. ----
  useEffect(() => {
    let alive = true;
    const live = () => { if (!alive) throw new Cancelled(); };
    const say = async (text: string) => { live(); await engine.say(text); live(); };
    const patch = (p: Partial<Board>) => { if (alive) setBoard((b) => ({ ...b, ...p })); };

    /** One learner turn: re-prompts kindly once after silence, then waits for a tap. */
    const turn = async (reference: string | null): Promise<LearnerAnswer> => {
      let out: Outcome = await engine.listen({ reference });
      live();
      if (out.kind === "silent") {
        await say(t("conversation.reprompt"));
        out = await engine.listen({ reference });
        live();
      }
      while (out.kind === "silent") {
        out = await engine.listen({ reference, openMic: false });
        live();
      }
      return out.answer;
    };

    /** Local match first; `check_answer` only when that is inconclusive. Never primes recognition. */
    const grade = async (check: Check, a: LearnerAnswer): Promise<{ correct: boolean; feedback: string; chosen: number | null }> => {
      if (check.kind === "choose") {
        let idx = check.options.findIndex((o) => normalize(o) === normalize(a.text) || normalize(o) === normalize(a.display));
        if (idx < 0 && a.spoken) {
          const scores = check.options.map((o) => Math.max(wordMatchScore(o, a.text), wordMatchScore(o, a.display)));
          const top = Math.max(...scores);
          if (top >= 0.8 && scores.filter((s) => s === top).length === 1) idx = scores.indexOf(top);
        }
        if (idx >= 0) return { correct: idx === check.correctIndex, feedback: idx === check.correctIndex ? "" : check.explanation, chosen: idx };
        const r = await engine.retrying(() => brain.checkAnswer({ targetLang: target.code, baseLang: state.baseLang.code, prompt: check.prompt, expected: [answerOf(check)], learnerAnswer: a.display, region: target.tts }));
        return { correct: r.correct, feedback: r.feedback || (r.correct ? "" : check.explanation), chosen: null };
      }
      const said = [a.text, a.display];
      if (check.expected.some((e) => e.split(/[/|]/).some((alt) => said.some((s) => normalize(alt) === normalize(s))))) return { correct: true, feedback: "", chosen: null };
      // Never wrong locally: a native colloquial answer can share no words with the deck's.
      const r = await engine.retrying(() => brain.checkAnswer({ targetLang: target.code, baseLang: state.baseLang.code, prompt: check.prompt, expected: check.expected, learnerAnswer: a.display, region: target.tts }));
      return { correct: r.correct, feedback: r.feedback || (r.correct ? "" : check.hint), chosen: null };
    };

    const runCheck = async (stageId: string, first: Check) => {
      let check = first;
      for (let reteaches = 0; ; reteaches++) {
        patch({ check, verdict: null });
        await say(check.prompt);
        // `produce`: reference = expected[0], used ONLY to score pronunciation.
        const reference = check.kind === "produce" ? check.expected[0] : null;
        const answer = await turn(reference);
        ev.current.inputs[answer.spoken ? "spoken" : "typed"]++;
        prog.current.learnerLines.push(answer.display);
        if (alive) setChecking(true);
        let v: { correct: boolean; feedback: string; chosen: number | null };
        try { v = await grade(check, answer); } finally { if (alive) setChecking(false); }
        live();
        if (answer.pronunciation && reference) {
          const key = normalize(reference);
          const prev = best.current[key];
          if (!prev || answer.pronunciation.overall > prev.overall) best.current[key] = answer.pronunciation;
        }
        const final = v.correct || reteaches >= MAX_RETEACH;
        patch({ verdict: { ...v, given: answer, final } });

        if (v.correct) {
          if (reteaches === 0) ev.current.checks.firstTry++;
          else { ev.current.checks.afterReteach++; ev.current.reteachHelped = true; }
          await say(v.feedback || t("tutor.lesson.classroom.feedback_correct"));
          // Coach the weakest word in one short sentence.
          const weakest = weakWords(answer.pronunciation).sort((a, b) => a.accuracy - b.accuracy)[0];
          if (weakest?.word) await say(t("conversation.coach_word", { word: weakest.word }));
          return;
        }
        ev.current.mistakes.push({ expected: answerOf(check), said: answer.display });
        if (reteaches >= MAX_RETEACH) {
          // She gives the answer and moves on — a miss is never a dead end.
          ev.current.checks.failed++;
          await say(`${t("web.lesson.answer_is")} **${answerOf(check)}**`);
          return;
        }
        if (!ev.current.retaughtStages.includes(stageId)) ev.current.retaughtStages.push(stageId);
        if (v.feedback) await say(v.feedback);
        const r = await engine.retrying(() => brain.reteach(base, stageId, check, answer.display));
        live();
        patch({ reteach: { text: r.text, example: r.example } });
        engine.prefetch([r.text, r.example?.target ?? "", r.check?.prompt ?? ""]);
        await say(r.text);
        if (r.example?.target) await say(r.example.target);
        if (r.check) check = r.check;
      }
    };

    (async () => {
      const saved = await loadSession(state.userId, "lesson", code, target.tts);
      live();
      const p = await engine.retrying(() => brain.lessonPlan(base));
      live();
      if (!p?.stages?.length) throw new Error("empty lesson plan");
      setPlan(p);
      ev.current.stagesTotal = p.stages.length;
      const ids = p.stages.map((s) => s.id);
      const g = prog.current;
      g.planStageIds = ids;

      // Resume: same plan → continue at stageIndex / checkIndex; plan changed → keep the counts and
      // start at the first stage not completed.
      const completed = new Set<string>();
      let startStage = 0;
      let startCheck = 0;
      if (saved) {
        const sv = saved.state;
        ev.current.checks = { ...sv.counts };
        ev.current.mistakes = [...sv.mistakes];
        ev.current.retaughtStages = [...sv.retaughtStages];
        g.learnerLines = [...sv.learnerLines];
        g.restoredBest = { ...sv.bestScores };
        g.priorElapsed = sv.elapsedSec;
        started.current = Date.now();
        g.dirty = true;
        const same = sv.planStageIds.length === ids.length && sv.planStageIds.every((id, i) => id === ids[i]);
        sv.completedStageIds.filter((id) => ids.includes(id)).forEach((id) => completed.add(id));
        if (same) {
          startStage = Math.min(Math.max(0, sv.stageIndex), ids.length);
          ids.slice(0, startStage).forEach((id) => completed.add(id));
          startCheck = Math.max(0, sv.checkIndex);
        }
        if (startStage >= ids.length || completed.has(ids[startStage])) { startStage = ids.findIndex((id) => !completed.has(id)); startCheck = 0; }
        if (startStage < 0) { completed.clear(); startStage = 0; startCheck = 0; } // nothing left: start over
        if (startCheck >= p.stages[startStage].checks.length) { completed.add(ids[startStage]); startCheck = 0; startStage = ids.findIndex((id) => !completed.has(id)); if (startStage < 0) { completed.clear(); startStage = 0; } }
      }
      g.completed = ids.filter((id) => completed.has(id));
      g.stageIndex = startStage;
      g.checkIndex = startCheck;
      ev.current.stagesCompleted = completed.size;
      setDoneIds(new Set(completed));
      const resuming = completed.size > 0 || startCheck > 0;
      setResumedIds(resuming ? g.completed : []);

      if (resuming) {
        // One short welcome-back line instead of the intro.
        const next = p.stages[startStage].title;
        const doneTitles = p.stages.filter((s) => completed.has(s.id)).map((s) => s.title);
        await say(doneTitles.length
          ? t("resume.welcome_back_lesson", { done: listOf(doneTitles, state.baseLang.code), next })
          : t("resume.web.welcome_back_lesson_next", { next }));
      } else {
        engine.prefetch([p.intro, ...sentences(p.stages[0].teach.text).slice(0, 2)]);
        await say(p.intro);
      }

      for (let si = 0; si < p.stages.length; si++) {
        const st = p.stages[si];
        if (completed.has(st.id)) continue;
        const firstCheck = si === startStage ? startCheck : 0;
        g.stageIndex = si;
        g.checkIndex = firstCheck;
        setBoard(emptyBoard(si));
        if (firstCheck > 0) {
          // Back mid-stage: the stage's phrases are already on the board; carry on with the checks.
          patch({ phrases: st.teach.phrases, culture: !!st.teach.culture, extras: !!st.teach.extras?.length });
        } else {
          const lines = sentences(st.teach.text);
          engine.prefetch(lines);
          const shown = new Set<number>();
          // Each phrase appears on the whiteboard as she says it.
          for (const line of lines) {
            const hits = st.teach.phrases.map((ph, i) => [ph, i] as const).filter(([ph, i]) => !shown.has(i) && mentions(line, ph.target));
            if (hits.length) {
              hits.forEach(([, i]) => shown.add(i));
              patch({ phrases: st.teach.phrases.filter((_, i) => shown.has(i)) });
            }
            await say(line);
          }
          for (let i = 0; i < st.teach.phrases.length; i++) {
            if (shown.has(i)) continue;
            shown.add(i);
            patch({ phrases: st.teach.phrases.filter((_, k) => shown.has(k)) });
            await say(st.teach.phrases[i].target);
          }
          patch({ culture: !!st.teach.culture, extras: !!st.teach.extras?.length });
        }
        engine.prefetch(st.checks.slice(firstCheck).map((c) => c.prompt));
        for (let ci = firstCheck; ci < st.checks.length; ci++) {
          await runCheck(st.id, st.checks[ci]);
          // Saved after every answered check…
          g.checkIndex = ci + 1;
          g.dirty = true;
          save();
        }
        // …and after every completed stage.
        completed.add(st.id);
        g.completed = ids.filter((id) => completed.has(id));
        g.stageIndex = si + 1;
        g.checkIndex = 0;
        ev.current.stagesCompleted = completed.size;
        if (alive) setDoneIds(new Set(completed));
        save();
      }

      // Finish: recap, then save exactly as before (lesson completed + learner profile).
      live();
      // Completed: the session is deleted; the completion saves are the same as before.
      g.done = true;
      saver.remove();
      setDone(true);
      completeLesson(code);
      ev.current.durationSec = g.priorElapsed + Math.round((Date.now() - started.current) / 1000);
      brain.profileUpdate("lesson", code, state.baseLang.code, target.code, ev.current);
    })().catch((e) => {
      if (!alive || e instanceof Cancelled) return;
      console.warn("[lesson]", e);
      setFatal(errorKey(e));
    });
    return () => { alive = false; };
  }, [engine, runId]); // eslint-disable-line react-hooks/exhaustive-deps

  const stage = plan?.stages[board.stage];
  const check = board.check;
  const verdict = board.verdict;
  const progress = plan ? (done ? 1 : (doneIds.size + (check ? 0.5 : 0)) / plan.stages.length) : 0;
  const donePhrases = plan ? plan.stages.filter((s) => resumedIds.includes(s.id)).flatMap((s) => s.teach.phrases) : [];
  const lastTutor = [...snap.captions].reverse().find((c) => c.speaker === "tutor");
  const k = snap.phase.kind;
  const mood: TutorMood = done ? "happy" : verdict ? (verdict.correct ? "happy" : "encouraging") : k === "listening" || k === "learnerSpeaking" ? "listening" : k === "thinking" ? "thinking" : "neutral";
  const replay = (text: string) => engine.replay(text);
  const canAnswer = snap.turnOpen && !checking;

  const recap = plan ? (plan.recap.length ? plan.recap : plan.stages.flatMap((s) => s.teach.phrases)) : cards.slice(0, 10).map((c) => ({ target: firstForm(c.back), base: c.front }));
  const scoreFor = (target: string) => {
    const n = normalize(target);
    return best.current[n] ?? Object.entries(best.current).find(([key]) => key.includes(n) || n.includes(key))?.[1];
  };

  return (
    <div className="ambient theme-gold">
      <div className="main focus call">
        <div className="topbar">
          <button className="close" onClick={onClose} aria-label={t("tutor.lesson.exit")}><X size={22} /></button>
          <div className="bar"><span style={{ width: `${progress * 100}%` }} /></div>
          {plan && !done && <span className="caption">{t("web.lesson.stage_of", { current: board.stage + 1, total: plan.stages.length })}</span>}
        </div>

        <div className="call-presence" aria-hidden>
          <Suspense fallback={<div style={{ height: 220 }} />}>
            <TutorAvatar personalityId={tutor.id} mood={mood} height={220} background="classroom" />
          </Suspense>
        </div>
        <div className="call-under">
          <div className="eyebrow">{tutor.name} · {t(tutor.nameKey)}</div>
          <CallStatus snap={snap} />
        </div>
        {lastTutor && !done && (
          <button className="caption-line" onClick={() => replay(lastTutor.text)} aria-label={t("study.listen")}>
            <Rich text={lastTutor.text} lang={target.code} />
          </button>
        )}

        {fatal && (
          <div className="card stack" role="alert">
            <div className="notice">{t(fatal)}</div>
            <div className="grid grid-2">
              <button className="btn btn-ghost" onClick={onClose}>{t("common.back")}</button>
              <button className="btn btn-gold" onClick={() => { setFatal(null); setPlan(null); setBoard(emptyBoard(0)); engine.reopen(); setRunId((n) => n + 1); }}>{t("web.lesson.try_again")}</button>
            </div>
          </div>
        )}

        {!plan && !fatal && (
          <div className="card stack" style={{ textAlign: "center", alignItems: "center" }}>
            <div className="spinner" />
            <div className="subhead">{t("web.lesson.preparing", { name: tutor.name })}</div>
          </div>
        )}

        {plan && !done && (
          <section className="whiteboard" aria-label={plan.title}>
            <div className="wb-head">
              <div className="headline">{plan.title}</div>
              <ol className="stage-chips" aria-label={t("conversation.lesson_stages")}>
                {plan.stages.map((s, i) => (
                  <li key={s.id} className={doneIds.has(s.id) ? "done" : i === board.stage ? "now" : ""} title={s.title}>
                    <span className="n">{doneIds.has(s.id) ? <CheckIcon size={12} /> : i + 1}</span><span className="t">{s.title}</span>
                  </li>
                ))}
              </ol>
            </div>

            {donePhrases.length > 0 && (
              <div className="stack" style={{ gap: 6 }}>
                <div className="caption" style={{ fontWeight: 600, color: "var(--olive)" }}><CheckIcon size={13} style={{ verticalAlign: "-2px" }} /> {t("resume.web.done_so_far")}</div>
                <div className="row wrap" style={{ gap: 6 }}>
                  {donePhrases.map((ph, i) => (
                    <button key={i} className="chip on" lang={target.code} onClick={() => replay(ph.target)} title={ph.base}><Volume2 size={14} /> {ph.target}</button>
                  ))}
                </div>
              </div>
            )}

            {stage && board.phrases.length > 0 && (
              <div className="wb-phrases">
                {board.phrases.map((ph, i) => (
                  <button key={`${board.stage}-${i}`} className="wb-phrase" onClick={() => replay(ph.target)} aria-label={`${t("study.listen")}: ${ph.target}`}>
                    <span style={{ minWidth: 0 }}>
                      <strong className="target-text" lang={target.code}>{ph.target}</strong>
                      <span className="subhead" style={{ display: "block" }}>{ph.base}</span>
                      {ph.note && <span className="caption" style={{ display: "block" }}><Rich text={ph.note} lang={target.code} /></span>}
                    </span>
                    <Volume2 size={18} color="var(--olive)" />
                  </button>
                ))}
              </div>
            )}

            {stage && board.extras && !!stage.teach.extras?.length && (
              <div className="stack" style={{ gap: 6 }}>
                <div className="caption" style={{ fontWeight: 600, color: "var(--olive)" }}>{t("web.lesson.extras")}</div>
                <div className="row wrap" style={{ gap: 6 }}>
                  {stage.teach.extras.map((ex, i) => (
                    <button key={i} className="chip" lang={target.code} onClick={() => replay(ex.target)} title={ex.base}><Volume2 size={14} /> {ex.target} · {ex.base}</button>
                  ))}
                </div>
              </div>
            )}

            {stage?.teach.culture && board.culture && (
              <div className="notice row wb-culture" style={{ alignItems: "flex-start" }}><Globe2 size={18} style={{ flexShrink: 0, marginTop: 2 }} /><span><strong>{t("web.lesson.culture")}</strong> <Rich text={stage.teach.culture} lang={target.code} /></span></div>
            )}

            {board.reteach && (
              <div className="wb-reteach stack" style={{ gap: 8 }}>
                <div className="row" style={{ gap: 8 }}><Lightbulb size={18} color="var(--olive)" /><span className="headline">{t("web.lesson.another_way")}</span></div>
                <p style={{ margin: 0, lineHeight: 1.5 }}><Rich text={board.reteach.text} lang={target.code} /></p>
                {board.reteach.example?.target && (
                  <button className="wb-phrase" onClick={() => replay(board.reteach!.example.target)}>
                    <span><strong className="target-text" lang={target.code}>{board.reteach.example.target}</strong><span className="subhead" style={{ display: "block" }}>{board.reteach.example.base}</span></span>
                    <Volume2 size={18} color="var(--olive)" />
                  </button>
                )}
              </div>
            )}

            {check && (
              <div className="wb-check stack" style={{ gap: 10 }}>
                <div className="pill olive" style={{ alignSelf: "flex-start" }}>{t("web.lesson.check_understanding")}</div>
                <div className="headline"><Rich text={check.prompt} lang={target.code} /></div>
                {check.kind === "choose" && check.options.map((o, i) => {
                  const cls = !verdict ? "" : verdict.final && i === check.correctIndex ? "correct" : verdict.chosen === i ? (verdict.correct ? "correct" : "wrong") : "";
                  return (
                    <button key={i} lang={target.code} className={`choice target-text ${cls}`} disabled={!canAnswer} onClick={() => engine.submitTyped(o)}>{o}</button>
                  );
                })}
                {checking && <div className="caption row" style={{ gap: 6 }}><span className="spinner" style={{ width: 16, height: 16, margin: 0, borderWidth: 2 }} /> {t("conversation.thinking")}</div>}
                {verdict && (
                  <div className={`grade ${verdict.correct ? "great" : "practice"}`} style={{ textAlign: "left" }}>
                    <div className="row" style={{ gap: 8, alignItems: "flex-start" }}>
                      {verdict.correct ? <CheckCircle2 size={20} style={{ flexShrink: 0 }} /> : <XCircle size={20} style={{ flexShrink: 0 }} />}
                      <div style={{ minWidth: 0 }}>
                        <strong>{t(verdict.correct ? "tutor.lesson.classroom.feedback_correct" : "tutor.lesson.classroom.feedback_incorrect")}</strong>{" "}
                        {verdict.feedback && <Rich text={verdict.feedback} lang={target.code} />}
                        <div className="caption" style={{ marginTop: 6 }}>{t("conversation.you_said")} <PronunciationWords score={verdict.given.pronunciation} fallback={verdict.given.display} lang={target.code} /></div>
                        {!!weakWords(verdict.given.pronunciation).length && <div className="caption">{t("voice.weak_words", { words: weakWords(verdict.given.pronunciation).map((w) => w.word).join(", ") })}</div>}
                        {!verdict.correct && verdict.final && <div className="target-text" lang={target.code} style={{ marginTop: 6 }}>{t("web.lesson.answer_is")} <strong>{answerOf(check)}</strong></div>}
                      </div>
                    </div>
                  </div>
                )}
                {check.kind === "produce" && check.hint && verdict && !verdict.correct && !verdict.final && (
                  <div className="caption"><Lightbulb size={13} style={{ verticalAlign: "-2px" }} /> <Rich text={check.hint} lang={target.code} /></div>
                )}
              </div>
            )}
          </section>
        )}

        {done && plan && (
          <div className="card stack" style={{ textAlign: "center" }}>
            <div className="confetti">📚</div>
            <h2 className="display">{t("tutor.lesson.classroom.lesson_complete")}</h2>
            <p className="subhead" style={{ margin: 0 }}>{t("web.lesson.done_body")}</p>
            <div className="caption">{t("tutor.lesson.classroom.vocabulary_recap_heading")}{Object.keys(best.current).length > 0 ? ` · ${t("conversation.best_pronunciation")}` : ""}</div>
            <div className="list-card" style={{ textAlign: "left" }}>
              {recap.map((r, i) => {
                const sc = scoreFor(r.target);
                return (
                  <button key={i} className="list-row" style={{ width: "100%", background: "none", border: 0, textAlign: "left" }} onClick={() => replay(r.target)}>
                    <span style={{ minWidth: 0, flex: 1 }}>
                      <span className="headline target-text" lang={target.code} style={{ display: "block" }}>{sc ? <PronunciationWords score={sc} lang={target.code} /> : r.target}</span>
                      <span className="subhead">{r.base}</span>
                    </span>
                    <Volume2 size={18} color="var(--olive)" />
                  </button>
                );
              })}
            </div>
            <Link className="btn btn-primary btn-lg" to={`/study/${code}`}><CheckIcon size={20} /> {t("web.lesson.practise_deck")}</Link>
            <Link className="btn btn-ghost" to="/classroom">{t("common.back")}</Link>
          </div>
        )}

        {plan && !done && !fatal && (
          <CallComposer engine={engine} snap={snap} lang={target.code} />
        )}
      </div>
    </div>
  );
}
