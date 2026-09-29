import { lazy, Suspense, useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { Check as CheckIcon, Globe2, Lightbulb, Mic, Volume2, X } from "lucide-react";
import { tutorById } from "../data/content";
import { firstForm, type Card } from "../lib/cards";
import { brain, shared, type Check, type LessonPlan, type LessonStage, type SessionEvents } from "../lib/brain";
import { wordMatchScore } from "../lib/rules";
import { canListen, useListener } from "../lib/speech";
import { useTutorVoice, stopTutor } from "../lib/tutorVoice";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import type { TutorMood } from "../components/TutorAvatar";

const TutorAvatar = lazy(() => import("../components/LiveTutor"));

type Phase = "loading" | "intro" | "teach" | "check" | "reteach" | "done";
const strip = (s: string) => s.replace(/\*\*/g, "");
import Rich from "../components/Rich";

const MAX_RETEACH = 2;


/**
 * Classroom lesson from the shared tutor brain: scenario stages, each taught then checked
 * (choose + produce), with a different re-explanation after a miss. Completes only when
 * every stage is passed. Falls back (onUnavailable) if the brain can't be reached.
 */
export default function ClassroomLesson({ code, cards, onClose, onUnavailable }: { code: string; cards: Card[]; onClose: () => void; onUnavailable: () => void }) {
  const t = useT();
  const { state, completeLesson } = useStore();
  const say = useTutorVoice();
  const tutor = tutorById(state.tutorId);
  const base = useMemo(() => shared(state, code, cards), [code, cards.length, state.tutorId, state.baseLang.tts, state.targetLang.tts]); // eslint-disable-line react-hooks/exhaustive-deps

  const [plan, setPlan] = useState<LessonPlan | null>(null);
  const [phase, setPhase] = useState<Phase>("loading");
  const [si, setSi] = useState(0); // stage index
  const [ci, setCi] = useState(0); // check index within stage
  const [check, setCheck] = useState<Check | null>(null); // current check (may be a reteach replacement)
  const [reteachCount, setReteachCount] = useState(0);
  const [reteach, setReteach] = useState<{ text: string; example: { target: string; base: string } } | null>(null);
  const [answer, setAnswer] = useState<{ correct: boolean; feedback: string; given: string } | null>(null);
  const [typed, setTyped] = useState("");
  const [grading, setGrading] = useState(false);
  const [mood, setMood] = useState<TutorMood>("happy");
  const started = useRef(Date.now());
  const ev = useRef<SessionEvents & { checks: { firstTry: number; afterReteach: number; failed: number }; retaughtStages: string[] }>({
    durationSec: 0, stagesCompleted: 0, stagesTotal: 0, checks: { firstTry: 0, afterReteach: 0, failed: 0 },
    retaughtStages: [], mistakes: [], inputs: { spoken: 0, typed: 0 }, reteachHelped: false,
  });

  useEffect(() => {
    let live = true;
    brain.lessonPlan(base).then((p) => {
      if (!live) return;
      if (!p?.stages?.length) return onUnavailable();
      setPlan(p);
      ev.current.stagesTotal = p.stages.length;
      setPhase("intro");
      say(strip(p.intro), state.baseLang.tts, true);
    }).catch(() => live && onUnavailable());
    return () => { live = false; stopTutor(); };
  }, [code]); // eslint-disable-line react-hooks/exhaustive-deps

  const stage: LessonStage | undefined = plan?.stages[si];
  const target = state.targetLang;

  const startTeach = (idx: number) => {
    const st = plan!.stages[idx];
    setSi(idx); setCi(0); setReteachCount(0); setReteach(null); setAnswer(null); setTyped("");
    setPhase("teach"); setMood("neutral");
    say(strip(st.teach.text), state.baseLang.tts, true);
  };

  const startChecks = () => { setCheck(stage!.checks[0]); setCi(0); setPhase("check"); setMood("thinking"); setAnswer(null); setTyped(""); };

  const recordResult = (correct: boolean, given: string, feedback: string) => {
    setAnswer({ correct, feedback, given });
    setMood(correct ? "happy" : "encouraging");
    if (correct) {
      if (reteachCount === 0) ev.current.checks.firstTry++;
      else { ev.current.checks.afterReteach++; ev.current.reteachHelped = true; }
    } else {
      const exp = check!.kind === "choose" ? check!.options[check!.correctIndex] : check!.expected[0];
      ev.current.mistakes.push({ expected: exp, said: given });
    }
  };

  const choose = (i: number) => {
    if (answer || check?.kind !== "choose") return;
    const ok = i === check.correctIndex;
    recordResult(ok, check.options[i], check.explanation);
    say(check.options[check.correctIndex], target.tts, true);
  };

  const grade = async (text: string, spoken: boolean) => {
    if (check?.kind !== "produce" || !text.trim() || answer) return;
    ev.current.inputs[spoken ? "spoken" : "typed"]++;
    const best = Math.max(...check.expected.map((e) => wordMatchScore(e, text)));
    if (best >= 0.85) return recordResult(true, text, "");
    if (best < 0.35) return recordResult(false, text, check.hint);
    setGrading(true);
    try {
      const r = await brain.checkAnswer({ targetLang: target.code, baseLang: state.baseLang.code, prompt: check.prompt, expected: check.expected, learnerAnswer: text });
      recordResult(r.correct, text, r.feedback);
    } catch {
      recordResult(best >= 0.6, text, check.hint);
    } finally {
      setGrading(false);
    }
  };

  const mic = useListener(target.tts, (h) => grade(h.text, true));

  /** After a miss: re-explain differently (brain), then a fresh check on the same skill. */
  const doReteach = async () => {
    if (!check || !stage) return;
    if (reteachCount >= MAX_RETEACH) {
      // Show the answer and move on; the stage still counts as practised, the miss is remembered.
      ev.current.checks.failed++;
      return nextCheck();
    }
    setPhase("reteach"); setMood("encouraging"); setReteach(null);
    if (!ev.current.retaughtStages.includes(stage.id)) ev.current.retaughtStages.push(stage.id);
    try {
      const r = await brain.reteach(base, stage.id, check, answer?.given ?? "");
      setReteach({ text: r.text, example: r.example });
      setCheck(r.check);
      say(strip(r.text), state.baseLang.tts, true);
    } catch {
      setReteach({ text: stage.teach.text, example: stage.teach.phrases[0] ?? { target: "", base: "" } });
    }
    setReteachCount((n) => n + 1);
  };

  const nextCheck = () => {
    setAnswer(null); setTyped(""); setReteachCount(0);
    if (ci + 1 < stage!.checks.length) { setCi(ci + 1); setCheck(stage!.checks[ci + 1]); setPhase("check"); setMood("thinking"); return; }
    ev.current.stagesCompleted++;
    if (si + 1 < plan!.stages.length) return startTeach(si + 1);
    finish();
  };

  const finish = () => {
    setPhase("done"); setMood("happy");
    completeLesson(code);
    ev.current.durationSec = Math.round((Date.now() - started.current) / 1000);
    brain.profileUpdate("lesson", code, state.baseLang.code, target.code, ev.current);
  };

  const progress = plan ? (phase === "done" ? 1 : (si + (phase === "check" || phase === "reteach" ? 0.5 : 0)) / plan.stages.length) : 0;

  return (
    <div className="ambient theme-gold">
      <div className="main focus">
        <div className="topbar">
          <button className="close" onClick={onClose} aria-label={t("tutor.lesson.exit")}><X size={22} /></button>
          <div className="bar"><span style={{ width: `${progress * 100}%` }} /></div>
          {plan && phase !== "done" && <span className="caption">{t("web.lesson.stage_of", { current: si + 1, total: plan.stages.length })}</span>}
        </div>

        <div style={{ borderRadius: 24, overflow: "hidden", marginBottom: 14, boxShadow: "var(--shadow)" }} aria-hidden>
          <Suspense fallback={<div style={{ height: 200 }} />}>
            <TutorAvatar personalityId={tutor.id} mood={mood} height={200} background="classroom" />
          </Suspense>
        </div>

        <div style={{ marginBottom: 14 }}>
          <div className="eyebrow">{tutor.name} · {t(tutor.nameKey)}</div>
          <div className="headline">{plan?.title ?? t("tutor.lesson.title")}</div>
          {stage && phase !== "intro" && phase !== "done" && <div className="subhead">{stage.title}</div>}
        </div>

        {phase === "loading" && (
          <div className="card stack" style={{ textAlign: "center", alignItems: "center" }}>
            <div className="spinner" />
            <div className="subhead">{t("web.lesson.preparing", { name: tutor.name })}</div>
          </div>
        )}

        {phase === "intro" && plan && (
          <div className="card stack">
            <p style={{ fontSize: 18, lineHeight: 1.6, margin: 0 }}><Rich text={plan.intro} lang={target.code} /></p>
            <div className="list-card">
              {plan.stages.map((s, i) => <div key={s.id} className="list-row"><span className="row"><span className="pill olive">{i + 1}</span>{s.title}</span></div>)}
            </div>
            <button className="btn btn-gold btn-lg" onClick={() => startTeach(0)}>{t("tutor.lesson.continue")}</button>
          </div>
        )}

        {phase === "teach" && stage && (
          <div className="card stack">
            <p style={{ fontSize: 18, lineHeight: 1.6, margin: 0 }}><Rich text={stage.teach.text} lang={target.code} /></p>
            <div className="list-card">
              {stage.teach.phrases.map((ph, i) => (
                <button key={i} className="list-row" style={{ width: "100%", background: "none", border: 0, textAlign: "left" }} onClick={() => say(ph.target, target.tts, true)}>
                  <span style={{ minWidth: 0 }}>
                    <span className="headline target-text" lang={target.code} style={{ display: "block" }}>{ph.target}</span>
                    <span className="subhead">{ph.base}{ph.note ? ` · ${ph.note}` : ""}</span>
                  </span>
                  <Volume2 size={20} color="var(--olive)" />
                </button>
              ))}
            </div>
            {!!stage.teach.extras?.length && (
              <div className="stack" style={{ gap: 6 }}>
                <div className="caption" style={{ fontWeight: 600, color: "var(--olive)" }}>{t("web.lesson.extras")}</div>
                <div className="list-card">
                  {stage.teach.extras.map((ex, i) => (
                    <button key={i} className="list-row" style={{ width: "100%", background: "none", border: 0, textAlign: "left" }} onClick={() => say(ex.target, target.tts, true)}>
                      <span style={{ minWidth: 0 }}>
                        <span className="target-text" lang={target.code} style={{ display: "block", fontWeight: 600 }}>{ex.target}</span>
                        <span className="subhead">{ex.base}</span>
                      </span>
                      <Volume2 size={18} color="var(--olive)" />
                    </button>
                  ))}
                </div>
              </div>
            )}
            {stage.teach.culture && (
              <div className="notice row" style={{ alignItems: "flex-start" }}><Globe2 size={18} style={{ flexShrink: 0, marginTop: 2 }} /><span><strong>{t("web.lesson.culture")}</strong> <Rich text={stage.teach.culture} lang={target.code} /></span></div>
            )}
            <div className="row between">
              <button className="link-btn" onClick={() => say(strip(stage.teach.text), state.baseLang.tts, true)}><Volume2 size={16} style={{ verticalAlign: "-3px" }} /> {t("study.listen_again")}</button>
              <button className="btn btn-gold" onClick={startChecks}>{t("web.lesson.check_understanding")}</button>
            </div>
          </div>
        )}

        {(phase === "check" || phase === "reteach") && stage && check && (
          <div className="card stack">
            {phase === "reteach" && (
              <div className="stack" style={{ gap: 10 }}>
                <div className="row" style={{ gap: 8 }}><Lightbulb size={20} color="var(--olive)" /><span className="headline">{t("web.lesson.another_way")}</span></div>
                {reteach ? (
                  <>
                    <p style={{ fontSize: 17, lineHeight: 1.6, margin: 0 }}><Rich text={reteach.text} lang={target.code} /></p>
                    {reteach.example.target && (
                      <button className="list-row list-card" style={{ width: "100%", textAlign: "left" }} onClick={() => say(reteach.example.target, target.tts, true)}>
                        <span><span className="headline target-text" lang={target.code} style={{ display: "block" }}>{reteach.example.target}</span><span className="subhead">{reteach.example.base}</span></span>
                        <Volume2 size={20} color="var(--olive)" />
                      </button>
                    )}
                    <button className="btn btn-gold" onClick={() => { setPhase("check"); setAnswer(null); setTyped(""); setMood("thinking"); }}>{t("web.lesson.try_again")}</button>
                  </>
                ) : <div className="spinner" />}
              </div>
            )}

            {phase === "check" && (
              <>
                <div className="pill olive" style={{ alignSelf: "flex-start" }}>{t("web.lesson.check_understanding")}</div>
                <h2 className="headline"><Rich text={check.prompt} lang={target.code} /></h2>

                {check.kind === "choose" && check.options.map((o, k) => (
                  <button key={k} lang={target.code} className={`choice target-text ${!answer ? "" : k === check.correctIndex ? "correct" : answer.given === o ? "wrong" : ""}`} disabled={!!answer} onClick={() => choose(k)}>{o}</button>
                ))}

                {check.kind === "produce" && !answer && (
                  <div className="stack" style={{ gap: 10 }}>
                    <form className="row" onSubmit={(e: FormEvent) => { e.preventDefault(); grade(typed, false); }}>
                      <input className="text-input" value={typed} onChange={(e) => setTyped(e.target.value)} lang={target.code} placeholder={t("web.or_type_it")} disabled={grading} aria-label={check.prompt} />
                      <button className="btn btn-gold" disabled={!typed.trim() || grading}>{grading ? "…" : t("common.next")}</button>
                    </form>
                    {canListen && (
                      <button className="btn btn-primary btn-block btn-pill" disabled={grading} onClick={mic.listening ? mic.stop : () => { stopTutor(); mic.start(); }} style={mic.listening ? { background: "var(--error)" } : undefined}>
                        <Mic size={20} /> {mic.listening ? t("study.recording_tap_to_stop") : t("study.speak_now")}
                      </button>
                    )}
                    {mic.error && <div className="notice">{t(mic.error)}</div>}
                    {check.hint && <div className="caption"><Lightbulb size={13} style={{ verticalAlign: "-2px" }} /> <Rich text={check.hint} lang={target.code} /></div>}
                  </div>
                )}

                {answer && (
                  <>
                    <div className={`grade ${answer.correct ? "great" : "practice"}`} style={{ textAlign: "left" }}>
                      <strong>{t(answer.correct ? "tutor.lesson.classroom.feedback_correct" : "tutor.lesson.classroom.feedback_incorrect")}</strong>{" "}
                      <Rich text={answer.feedback} lang={target.code} />
                      {!answer.correct && check.kind === "produce" && <div className="target-text" lang={target.code} style={{ marginTop: 6 }}>{t("web.lesson.answer_is")} <strong>{check.expected[0]}</strong></div>}
                    </div>
                    {answer.correct
                      ? <button className="btn btn-gold" onClick={nextCheck}>{t("tutor.lesson.classroom.next_beat")}</button>
                      : <button className="btn btn-gold" onClick={doReteach}>{reteachCount >= MAX_RETEACH ? t("common.continue") : t("web.lesson.explain_again")}</button>}
                  </>
                )}
              </>
            )}
          </div>
        )}

        {phase === "done" && plan && (
          <div className="card stack" style={{ textAlign: "center" }}>
            <div className="confetti">📚</div>
            <h2 className="display">{t("tutor.lesson.classroom.lesson_complete")}</h2>
            <p className="subhead" style={{ margin: 0 }}>{t("web.lesson.done_body")}</p>
            <div className="caption">{t("tutor.lesson.classroom.vocabulary_recap_heading")}</div>
            <div className="row wrap" style={{ justifyContent: "center", gap: 8 }}>
              {(plan.recap.length ? plan.recap : cards.slice(0, 10).map((c) => ({ target: firstForm(c.back), base: c.front }))).map((r, i) => (
                <button key={i} className="chip" lang={target.code} onClick={() => say(r.target, target.tts, true)}>{r.target} · {r.base}</button>
              ))}
            </div>
            <Link className="btn btn-primary btn-lg" to={`/study/${code}`}><CheckIcon size={20} /> {t("web.lesson.practise_deck")}</Link>
            <Link className="btn btn-ghost" to="/classroom">{t("common.back")}</Link>
          </div>
        )}
      </div>
    </div>
  );
}
