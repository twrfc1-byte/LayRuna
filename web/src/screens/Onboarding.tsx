import { useEffect, useMemo, useState, type FormEvent, type ReactNode } from "react";
import { BarChart3, Book, Brain, Check, CheckCircle2, Clock, Coffee, Ear, Flame, Gamepad2, Layers, Lightbulb, MessagesSquare, Mic, Sparkles, Star, Target, Waves, X, Zap } from "lucide-react";
import { PLACEMENT_LABEL_KEYS, TUTORS } from "../data/content";
import { FALLBACK_PAIRS, langName, regionsFor, uniqueLanguages, type Language } from "../data/languages";
import placementData from "../data/placement.json";
import { useLang, useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import { loadPairs } from "../lib/supabase";
import { scoreStaircase, staircaseQuestions } from "../lib/placement";
import { canListen, useListener } from "../lib/speech";
import { useTutorVoice } from "../lib/tutorVoice";
import { wordMatchScore } from "../lib/rules";
import { LogoFull } from "../components/Brand";

// Mirrors LayRunaOnboardingFlow (OnboardingScreen) step for step.
type Step = "splash" | "welcome" | "base" | "target" | "region" | "journey" | "tutorial" | "pre" | "comfort" | "test" | "result";

/** "Good morning" in any pair, from the placement translation dictionary (iOS hard-codes Spanish). */
function demoPhrase(code: string) {
  const dict = (placementData as { translations: Record<string, Record<string, string>> }).translations["Good morning! How are you?"];
  return code === "en" ? "Good morning! How are you?" : dict?.[code] ?? "Good morning! How are you?";
}

export default function Onboarding() {
  const t = useT();
  const ui = useLang();
  const { state, set, completeOnboarding } = useStore();
  const retake = !!state.placement || state.xp > 0;
  const [step, setStep] = useState<Step>(retake ? "pre" : "splash");
  const [pairs, setPairs] = useState(FALLBACK_PAIRS);
  const [target, setTarget] = useState<Language>(state.targetLang);
  const [about, setAbout] = useState<{ experience?: string; speaking?: string; methods: string[] }>({ methods: [] });
  const [level, setLevel] = useState(0);
  const say = useTutorVoice();
  const base = state.baseLang;
  const targetName = langName(target.code, ui);

  useEffect(() => { loadPairs().then((p) => p && setPairs(p)); }, []);
  useEffect(() => {
    if (step !== "splash") return;
    const id = setTimeout(() => setStep("welcome"), 2000);
    return () => clearTimeout(id);
  }, [step]);

  const targetCodes = pairs[base.code] ?? [];
  useEffect(() => {
    if (targetCodes.length && !targetCodes.includes(target.code)) setTarget(uniqueLanguages(targetCodes)[0]);
  }, [base.code, targetCodes.join()]); // eslint-disable-line react-hooks/exhaustive-deps

  const finish = (lvl: number) => completeOnboarding({ base, target, placement: `L${lvl}`, about });
  const go = (s: Step) => () => setStep(s);

  if (step === "splash") {
    return <div className="ambient theme-gold loading-screen"><div className="confetti" style={{ fontSize: "inherit" }}><LogoFull width={220} /></div></div>;
  }

  return (
    <div className="ambient theme-gold onb">
      <div className="onb-card stack" style={{ gap: 20 }}>
        {step === "welcome" && (
          <div className="stack" style={{ textAlign: "center", alignItems: "center", gap: 18 }}>
            <LogoFull width={190} />
            <h1 className="display" style={{ whiteSpace: "pre-line", fontWeight: 600 }}>{t("brand.tagline_full")}</h1>
            <div className="stack" style={{ gap: 10, width: "100%" }}>
              {[[Brain, "onboarding.feature_ai_tutor", "onboarding.feature_ai_desc"], [MessagesSquare, "onboarding.feature_conversations", "onboarding.feature_cafe_desc"], [Lightbulb, "onboarding.feature_tips", ""]].map(([Icon, tk, dk]) => {
                const I = Icon as typeof Brain;
                return (
                  <div key={tk as string} className="card tight row" style={{ textAlign: "left" }}>
                    <span className="icon-circle olive" style={{ width: 44, height: 44, margin: 0 }}><I size={22} /></span>
                    <div><div className="headline">{t(tk as string)}</div>{dk && <div className="subhead">{t(dk as string)}</div>}</div>
                  </div>
                );
              })}
            </div>
            <button className="btn btn-gold btn-lg btn-block" onClick={go("base")}>{t("onboarding.get_started")}</button>
          </div>
        )}

        {step === "base" && (
          <Card dots={[1, 2]}>
            <Head title={t("onboarding.initialize_profile")} sub={t("onboarding.which_language_fluent")} />
            <div className="grid grid-2 stack-sm" style={{ gap: 10 }}>
              {uniqueLanguages(Object.keys(pairs)).map((l) => (
                <button key={l.code} className={`choice ${base.code === l.code ? "selected" : ""}`} onClick={() => set({ baseLang: regionsFor(l.code).find((r) => r.tts === base.tts) ?? l })} lang={l.code}>
                  <span className="flag">{l.flag}</span><span style={{ flex: 1 }}>{l.native.replace(/\s*\(.*\)/, "")}</span>
                  {base.code === l.code && <Check size={20} color="var(--olive)" />}
                </button>
              ))}
            </div>
            <button className="btn btn-gold btn-lg btn-block" onClick={go("target")}>{t("onboarding.continue")}</button>
          </Card>
        )}

        {step === "target" && (
          <Card dots={[2, 2]}>
            <Head title={t("onboarding.choose_goal")} sub={t("onboarding.what_language_learn")} />
            <div className="grid grid-2 stack-sm" style={{ gap: 10 }}>
              {uniqueLanguages(targetCodes).map((l) => (
                <button key={l.code} className={`choice ${target.code === l.code ? "selected" : ""}`} onClick={() => setTarget(l)} lang={l.code}>
                  <span className="flag">{l.flag}</span><span style={{ flex: 1 }}>{l.native.replace(/\s*\(.*\)/, "")}</span>
                  {target.code === l.code && <Check size={20} color="var(--olive)" />}
                </button>
              ))}
            </div>
            <button className="btn btn-gold btn-lg btn-block" onClick={go(regionsFor(target.code).length > 1 ? "region" : "journey")}>{t("onboarding.continue")}</button>
          </Card>
        )}

        {step === "region" && (
          <Card>
            <Head title={t("onboarding.which_region")} sub={t("onboarding.which_region_subtitle", { language: targetName })} />
            {regionsFor(target.code).map((l) => (
              <button key={l.tts} className={`choice ${target.tts === l.tts ? "selected" : ""}`} onClick={() => { setTarget(l); say(demoPhrase(l.code), l.tts, true); }}>
                <span className="flag">{l.flag}</span><span style={{ flex: 1 }}>{l.native}</span>
                {target.tts === l.tts && <Check size={20} color="var(--olive)" />}
              </button>
            ))}
            <button className="btn btn-gold btn-lg btn-block" onClick={go("journey")}>{t("onboarding.continue")}</button>
          </Card>
        )}

        {step === "journey" && (
          <Card>
            <div className="eyebrow" style={{ textAlign: "center" }}>{t("onboarding.journey.title")}</div>
            <p className="subhead" style={{ textAlign: "center", margin: 0, fontSize: 17 }}>{t("onboarding.journey.subtitle", { language: targetName })}</p>
            {([[CheckCircle2, 1, true], [Book, 2, false], [Waves, 3, false], [Sparkles, 4, false]] as const).map(([Icon, n, done]) => (
              <div key={n} className="row" style={{ alignItems: "flex-start", gap: 14, padding: "6px 0" }}>
                <span className={`icon-circle ${done ? "teal" : "olive"}`} style={{ width: 42, height: 42, margin: 0, flexShrink: 0, ...(done ? { background: "var(--success)", color: "white" } : {}) }}><Icon size={22} /></span>
                <div><div className="headline">{t(`onboarding.journey.step${n}`)}</div><div className="subhead">{t(`onboarding.journey.step${n}_detail`)}</div></div>
              </div>
            ))}
            <button className="btn btn-gold btn-lg btn-block" onClick={go("tutorial")}>{t("onboarding.continue")}</button>
          </Card>
        )}

        {step === "tutorial" && <Tutorial base={base} target={target} onDone={go("pre")} />}

        {step === "pre" && (
          <Card>
            <div style={{ textAlign: "center" }}>
              <div className="subhead" style={{ fontSize: 20 }}>{t("placement.find_your_level")}</div>
              <h2 className="display">{t("placement.level", { language: targetName })}</h2>
            </div>
            <div className="eyebrow">{t("placement.what_to_expect")}</div>
            <div className="list-card">
              <div className="list-row"><span className="row"><Clock size={20} color="var(--olive)" /> {t("placement.duration")}</span></div>
              <div className="list-row"><span className="row"><Ear size={20} color="var(--olive)" /> {t("placement.listen_speak")}</span></div>
              <div className="list-row"><span className="row"><Target size={20} color="var(--olive)" /> {t("placement.welcome.subtitle")}</span></div>
            </div>
            <button className="btn btn-gold btn-lg btn-block" onClick={go("comfort")}>{t("placement.start_assessment")}</button>
            <button className="link-btn" onClick={() => finish(0)}>{t("placement.complete_beginner")}</button>
          </Card>
        )}

        {step === "comfort" && (
          <Card>
            <div className="eyebrow">{t("placement.about_you")}</div>
            <h2 className="title">{t("placement.tell_us")} {t("placement.journey", { language: targetName })}</h2>
            <Question label={t("placement.studied_before", { language: targetName })}>
              {["never", "basics", "conversational", "advanced"].map((k) => (
                <button key={k} className={`choice ${about.experience === k ? "selected" : ""}`} onClick={() => setAbout((a) => ({ ...a, experience: k }))}>{t(`onboarding.experience_${k}`)}</button>
              ))}
            </Question>
            <Question label={t("placement.speaking_comfort")}>
              {[["not", "onboarding.speaking_not_comfortable"], ["somewhat", "onboarding.speaking_somewhat"], ["very", "onboarding.speaking_very"]].map(([k, key]) => (
                <button key={k} className={`choice ${about.speaking === k ? "selected" : ""}`} onClick={() => setAbout((a) => ({ ...a, speaking: k }))}>{t(key)}</button>
              ))}
            </Question>
            <Question label={t("placement.learned_before")}>
              <div className="row wrap" style={{ gap: 8 }}>
                {["apps", "classes", "self_study", "immersion", "none"].map((k) => {
                  const on = about.methods.includes(k);
                  return <button key={k} className={`chip filter ${on ? "on" : ""}`} onClick={() => setAbout((a) => ({ ...a, methods: on ? a.methods.filter((m) => m !== k) : [...a.methods, k] }))}>{t(`onboarding.method_${k}`)}</button>;
                })}
              </div>
            </Question>
            <button className="btn btn-gold btn-lg btn-block" disabled={!about.experience || !about.speaking} onClick={go("test")}>{t("placement.continue_to_assessment")}</button>
          </Card>
        )}

        {step === "test" && <Assessment base={base} target={target} onDone={(l) => { setLevel(l); setStep("result"); }} />}

        {step === "result" && (
          <Card>
            <div style={{ textAlign: "center" }} className="stack">
              <div className="confetti">🎯</div>
              <div className="eyebrow">{t("assessment.your_level")}</div>
              <h2 className="display">L{level} · {t(PLACEMENT_LABEL_KEYS[level])}</h2>
              <p className="subhead" style={{ margin: 0, fontSize: 17 }}>{t(level >= 2 ? `assessment.desc.level_${level}` : "assessment.desc.complete_beginner")}</p>
              <button className="btn btn-gold btn-lg btn-block" onClick={() => finish(level)}>{t("assessment.start_learning")}</button>
            </div>
          </Card>
        )}
      </div>
    </div>
  );
}

function Card({ children, dots }: { children: ReactNode; dots?: [number, number] }) {
  return (
    <div className="card stack" style={{ padding: 24, gap: 16 }}>
      {dots && <div className="dots">{Array.from({ length: dots[1] }, (_, i) => <span key={i} className={i + 1 === dots[0] ? "on" : ""} />)}</div>}
      {children}
    </div>
  );
}
function Head({ title, sub }: { title: string; sub: string }) {
  return <div><h2 className="title">{title}</h2><p className="subhead" style={{ margin: "4px 0 0", fontSize: 17 }}>{sub}</p></div>;
}
function Question({ label, children }: { label: string; children: ReactNode }) {
  return <div className="stack" style={{ gap: 8 }}><div className="headline">{label}</div>{children}</div>;
}

/** LayRunaAppTutorial: 6 pages, progress bar, Skip, interactive flashcard. */
function Tutorial({ base, target, onDone }: { base: Language; target: Language; onDone: () => void }) {
  const t = useT();
  const say = useTutorVoice();
  const ui = useLang();
  const [page, setPage] = useState(0);
  const [sim, setSim] = useState<"flip" | "rate" | "done">("flip");
  const pages = 6;
  const last = page === pages - 1;
  const lang = langName(target.code, ui);
  const next = () => (last ? onDone() : setPage(page + 1));

  const StepHead = ({ n, k }: { n: number; k: string }) => (
    <div className="row" style={{ gap: 10 }}>
      <span className="icon-circle olive" style={{ width: 30, height: 30, margin: 0, fontSize: 15, fontWeight: 600 }}>{n}</span>
      <span className="eyebrow">{t(`tutorial.${k}.step`)}</span>
    </div>
  );

  return (
    <div className="card stack" style={{ padding: 24, gap: 16, minHeight: 520 }}>
      <div className="row between">
        <div className="bar" style={{ flex: 1 }}><span style={{ width: `${((page + 1) / pages) * 100}%`, background: "var(--olive)" }} /></div>
        <button className="link-btn" style={{ marginLeft: 12 }} onClick={onDone}>{t("tutorial.button.skip")}</button>
      </div>

      {page === 0 && (
        <div className="stack" style={{ alignItems: "center", textAlign: "center", flex: 1, justifyContent: "center" }}>
          <span className="icon-circle olive" style={{ width: 84, height: 84 }}><Brain size={42} /></span>
          <h2 className="display">{t("tutorial.welcome.title")}</h2>
          <p className="subhead" style={{ margin: 0, fontSize: 17 }}>{t("tutorial.welcome.subtitle", { language: lang })}</p>
          <div className="row wrap" style={{ justifyContent: "center", gap: 8 }}>
            {([[Layers, "flashcards"], [MessagesSquare, "conversation"], [BarChart3, "progress"]] as const).map(([I, k]) => <span key={k} className="pill olive"><I size={15} /> {t(`tutorial.feature.${k}`)}</span>)}
          </div>
        </div>
      )}

      {page === 1 && (
        <div className="stack" style={{ flex: 1 }}>
          <StepHead n={1} k="flashcards" />
          <h2 className="title">{t("tutorial.flashcards.title")}</h2>
          <p className="subhead" style={{ margin: 0 }}>{t("tutorial.flashcards.instruction", { language: lang })}</p>
          <button className="flash" style={{ minHeight: 180, cursor: sim === "flip" ? "pointer" : "default" }} onClick={() => { if (sim === "flip") { setSim("rate"); say(demoPhrase(target.code), target.tts, true); } }}>
            <div className="flag">{sim === "flip" ? base.flag : target.flag}</div>
            <div className="prompt target-text" style={{ fontSize: 30 }} lang={sim === "flip" ? base.code : target.code}>{sim === "flip" ? demoPhrase(base.code) : demoPhrase(target.code)}</div>
            {sim === "flip" && <div className="subhead">👆 {t("tutorial.flashcards.hint")}</div>}
          </button>
          {sim === "rate" && (
            <div className="ease">
              <button className="hard" onClick={() => setSim("done")}><span className="dot"><X size={18} strokeWidth={3} /></span>{t("study.hard")}</button>
              <button className="good" onClick={() => setSim("done")}><span className="dot"><Check size={18} strokeWidth={3} /></span>{t("study.good")}</button>
              <button className="easy" onClick={() => setSim("done")}><span className="dot"><Star size={30} fill="currentColor" /></span>{t("study.easy")}</button>
            </div>
          )}
          {sim === "done" && <div className="success-banner">{t("tutorial.flashcards.speak_instruction")}</div>}
        </div>
      )}

      {page === 2 && (
        <div className="stack" style={{ flex: 1 }}>
          <div className="row" style={{ gap: 10 }}><span className="icon-circle olive" style={{ width: 30, height: 30, margin: 0, fontSize: 15, fontWeight: 600 }}>2</span><span className="eyebrow">{t("tabs.classroom")}</span></div>
          <h2 className="title">{t("tutor.lesson.title")}</h2>
          <p className="subhead" style={{ margin: 0 }}>{t("classroom.header_subtitle")}</p>
          <div className="card tight stack" style={{ gap: 10, background: "var(--surface-light)" }}>
            <div className="caption">{t("tutor.lesson.classroom.step_progress", { current: 1, total: 7 })}</div>
            <div className="row wrap" style={{ gap: 8 }}>
              <span className="pill olive"><Book size={15} /> {t("tabs.classroom")}</span><span aria-hidden>→</span>
              <span className="pill teal"><Layers size={15} /> {t("tabs.decks")}</span><span aria-hidden>→</span>
              <span className="pill green"><Coffee size={15} /> {t("tabs.cafe")}</span>
            </div>
          </div>
        </div>
      )}

      {page === 3 && (
        <div className="stack" style={{ flex: 1 }}>
          <StepHead n={3} k="cafe" />
          <h2 className="title">{t("tutorial.cafe.title")}</h2>
          <p className="subhead" style={{ margin: 0 }}>{t("tutorial.cafe.instruction")}</p>
          <div className="row wrap" style={{ gap: 10, justifyContent: "center" }}>
            {TUTORS.map((tu) => (
              <div key={tu.id} className="card tight" style={{ textAlign: "center", width: 96 }}>
                <div style={{ fontSize: 32 }} aria-hidden>{tu.emoji}</div>
                <div className="headline" style={{ fontSize: 15 }}>{tu.name}</div>
              </div>
            ))}
          </div>
          <div className="caption" style={{ textAlign: "center" }}>{t("tutorial.cafe.hint")}</div>
        </div>
      )}

      {page === 4 && (
        <div className="stack" style={{ flex: 1 }}>
          <StepHead n={4} k="games" />
          <h2 className="title">{t("tutorial.games.title")}</h2>
          <p className="subhead" style={{ margin: 0 }}>{t("tutorial.games.instruction")}</p>
          <div className="row" style={{ gap: 12, justifyContent: "center" }}>
            {([[Target, "#0a84ff"], [Zap, "#ff9500"], [Gamepad2, "#30b050"]] as const).map(([I, c], i) => (
              <span key={i} className="game-tile" style={{ borderColor: `${c}40`, width: 96, padding: 14 }}><span className="icon-sq" style={{ background: `${c}1f`, color: c, width: 56, height: 56, margin: 0 }}><I size={28} /></span></span>
            ))}
          </div>
          <div className="caption" style={{ textAlign: "center" }}>{t("tutorial.games.hint")}</div>
        </div>
      )}

      {page === 5 && (
        <div className="stack" style={{ flex: 1 }}>
          <StepHead n={5} k="progress" />
          <h2 className="title">{t("tutorial.progress.title")}</h2>
          <p className="subhead" style={{ margin: 0 }}>{t("tutorial.progress.instruction")}</p>
          <div className="stack" style={{ alignItems: "center", gap: 4 }}>
            <span className="icon-circle orange" style={{ width: 84, height: 84 }}><Flame size={42} fill="currentColor" /></span>
            <div style={{ fontSize: 40, fontWeight: 600 }}>7</div>
            <div className="subhead">{t("profile.day_streak")}</div>
          </div>
        </div>
      )}

      <button className="btn btn-gold btn-lg btn-block" disabled={page === 1 && sim !== "done"} onClick={next}>
        {last ? t("tutorial.button.get_started") : t("tutorial.button.continue")}
      </button>
    </div>
  );
}

/** The 20-question staircase, stopping at the first miss (later answers can't change the level). */
function Assessment({ base, target, onDone }: { base: Language; target: Language; onDone: (level: number) => void }) {
  const t = useT();
  const say = useTutorVoice();
  const questions = useMemo(() => staircaseQuestions(base.code, target.code), [base.code, target.code]);
  const [qi, setQi] = useState(0);
  const [answers, setAnswers] = useState<boolean[]>([]);
  const [picked, setPicked] = useState<number | null>(null);
  const [spoken, setSpoken] = useState<{ text: string; ok: boolean } | null>(null);
  const [typed, setTyped] = useState("");
  const q = questions[qi];

  useEffect(() => {
    setPicked(null); setSpoken(null); setTyped("");
    if (q.type === "listening") say(q.content, target.tts, true);
  }, [qi]); // eslint-disable-line react-hooks/exhaustive-deps

  const record = (ok: boolean) => {
    const all = [...answers, ok];
    setTimeout(() => {
      setAnswers(all);
      if (!ok || qi === questions.length - 1) onDone(scoreStaircase(all));
      else setQi(qi + 1);
    }, 900);
  };
  const choose = (i: number) => { if (picked === null) { setPicked(i); record(i === q.correct); } };
  const said = (text: string) => { const ok = wordMatchScore(q.content, text) > 0.5; setSpoken({ text, ok }); record(ok); };
  const mic = useListener(target.tts, (h) => said(h.text));
  const submitTyped = (e: FormEvent) => { e.preventDefault(); if (typed.trim() && !spoken) said(typed); };

  return (
    <div className="card stack" style={{ padding: 24 }}>
      <div className="row between">
        <span className="pill olive">L{q.level}</span>
        <span className="caption">{t("placement.question_of", { current: qi + 1, total: questions.length })}</span>
      </div>
      <div className="bar"><span style={{ width: `${(qi / questions.length) * 100}%`, background: "var(--olive)" }} /></div>
      <div className="subhead">{t(q.instructionKey)}</div>

      {q.type === "listening" && <button className="btn btn-ghost" onClick={() => say(q.content, target.tts, true)}>🔊 {t("assessment.play_audio")}</button>}
      {(q.type === "vocabulary" || q.type === "grammar" || q.type === "speaking") && <h2 className="title target-text" lang={target.code}>{q.content}</h2>}
      {q.type === "speaking" && q.hint && <div className="subhead">{q.hint}</div>}
      {q.type === "reading" && (
        <>
          <p className="target-text" lang={target.code} style={{ fontSize: 18, margin: 0, fontStyle: "italic" }}>“{q.passage}”</p>
          <h3 className="headline">{q.question}</h3>
        </>
      )}

      {q.type !== "speaking" && q.options.map((o, i) => (
        <button key={i} className={`choice ${picked === null ? "" : i === q.correct ? "correct" : i === picked ? "wrong" : ""}`} disabled={picked !== null} onClick={() => choose(i)}
          lang={q.type === "grammar" ? target.code : base.code}>
          {o}
        </button>
      ))}

      {q.type === "speaking" && (
        <div className="stack" style={{ alignItems: "center" }}>
          {canListen && <button className={`mic ${mic.listening ? "on" : ""}`} disabled={!!spoken} onClick={mic.listening ? mic.stop : mic.start} aria-label={t("assessment.tap_to_record")}><Mic size={34} /></button>}
          <form className="row" style={{ width: "100%" }} onSubmit={submitTyped}>
            <input className="text-input" value={typed} onChange={(e) => setTyped(e.target.value)} lang={target.code} placeholder={t("web.or_type_it")} disabled={!!spoken} />
            <button className="btn btn-primary" disabled={!typed.trim() || !!spoken}>{t("common.next")}</button>
          </form>
          {mic.error && <div className="notice">{t(mic.error)}</div>}
          {spoken && <div className={`grade ${spoken.ok ? "great" : "practice"}`}>{t("assessment.you_said", { text: spoken.text })}</div>}
        </div>
      )}
      {picked !== null && <div className={`grade ${picked === q.correct ? "great" : "practice"}`}>{t(picked === q.correct ? "placement.feedback.correct" : "placement.feedback.incorrect")}</div>}
    </div>
  );
}
