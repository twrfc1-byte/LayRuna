import { lazy, Suspense, useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import { CheckCircle2, ChevronDown, ChevronUp, Clock, Coffee, Languages, Lightbulb, ListChecks, Lock, Mic, Send, Sparkles, Volume2, X } from "lucide-react";
import { tutorById } from "../data/content";
import { LAYERS } from "../data/curriculum";
import { langName } from "../data/languages";
import { canListen, useListener } from "../lib/speech";
import { useTutorVoice, stopTutor } from "../lib/tutorVoice";
import { onSpeaking } from "../lib/voice";
import type { TutorMood } from "../components/TutorAvatar";

const TutorAvatar = lazy(() => import("../components/LiveTutor"));
import { buildSystemPrompt, openingLine, tutorReply, wordsUsed, type ChatMsg, type Correction } from "../lib/tutor";
import { firstForm, useLayerCards, type Card } from "../lib/cards";
import { brain, shared } from "../lib/brain";
import { cafeUnlocked, TIER_LIMITS } from "../lib/rules";
import { derive } from "../lib/derived";
import { useLang, useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import Rich from "../components/Rich";

const uid = () => Math.random().toString(36).slice(2);

export default function Cafe() {
  const t = useT();
  const { state } = useStore();
  const d = derive(state);
  const [params, setParams] = useSearchParams();
  const eligible = LAYERS.filter((l) => d.progressOf(l.code).progress >= 0.9 && d.available(l.code));
  const requested = params.get("layer");
  const code = eligible.find((l) => l.code === requested)?.code ?? eligible.find((l) => !d.progressOf(l.code).cafeCompleted)?.code ?? eligible[0]?.code;
  const { cards } = useLayerCards(code ?? null);

  if (!cafeUnlocked(state.layers) || !code) {
    return (
      <div className="card stack" style={{ textAlign: "center", maxWidth: 520, margin: "40px auto", padding: 28, alignItems: "center" }}>
        <div className="icon-circle teal" style={{ width: 72, height: 72 }}><Lock size={32} /></div>
        <h1 className="title">{t("cafe.locked")}</h1>
        <p className="subhead" style={{ margin: 0 }}>{t("cafe.lock.first_layer")}</p>
        <Link className="btn btn-primary btn-block" to="/decks">{t("tabs.decks")}</Link>
      </div>
    );
  }

  const picker = eligible.length > 1 && (
    <select className="text-input" style={{ width: "auto", minHeight: 40, padding: "6px 12px", fontSize: 15 }} value={code} onChange={(e) => setParams({ layer: e.target.value })} aria-label={t("tabs.decks")}>
      {eligible.map((l) => <option key={l.code} value={l.code}>{l.code.toUpperCase()} · {t(l.nameKey)}{d.progressOf(l.code).cafeCompleted ? " ✓" : ""}</option>)}
    </select>
  );

  return cards ? <CafeSession key={code} code={code} vocab={cards} picker={picker} /> : <div className="card"><div className="spinner" /></div>;
}

function CafeSession({ code, vocab, picker }: { code: string; vocab: Card[]; picker: ReactNode }) {
  const t = useT();
  const ui = useLang();
  const nav = useNavigate();
  const { state, finishCafe } = useStore();
  const tutor = tutorById(state.tutorId);
  const tutorName = tutor.name;
  const target = state.targetLang;
  const base = state.baseLang;
  const system = useMemo(() => buildSystemPrompt({ tutorName, persona: t(tutor.nameKey), target, base, layerCode: code, vocab, memory: state.tutorMemory }), [tutorName, target.tts, base.tts, code, vocab]); // eslint-disable-line react-hooks/exhaustive-deps
  const [msgs, setMsgs] = useState<ChatMsg[]>(() => {
    const o = openingLine(tutorName, vocab[0], target.code, base.code);
    return [{ id: uid(), fromUser: false, text: o.text, translation: o.translation }];
  });
  const [used, setUsed] = useState<Set<string>>(new Set());
  const [corrections, setCorrections] = useState<Record<string, Correction[]>>({});
  const [suggestions, setSuggestions] = useState<string[]>(() => vocab.slice(0, 3).map((c) => firstForm(c.back)));
  const [input, setInput] = useState("");
  const [thinking, setThinking] = useState(false);
  const [showTr, setShowTr] = useState<Record<string, boolean>>({});
  const [wordsOpen, setWordsOpen] = useState(false);
  const [ended, setEnded] = useState<null | { completed: boolean }>(null);
  const [seconds, setSeconds] = useState(0);
  const say = useTutorVoice();
  const [speaking, setSpeaking] = useState(false);
  const [mood, setMood] = useState<TutorMood>("happy");
  useEffect(() => onSpeaking(setSpeaking), []);
  const endRef = useRef<HTMLDivElement>(null);
  const needed = Math.ceil(vocab.length * 0.9);

  // Guided role-play from the shared tutor brain (falls back to the scripted tutor if unavailable).
  const brainBase = useMemo(() => shared(state, code, vocab), [code, vocab.length, state.tutorId, state.baseLang.tts, state.targetLang.tts]); // eslint-disable-line react-hooks/exhaustive-deps
  const [roleplay, setRoleplay] = useState<"pending" | "on" | "off">("pending");
  const [stageIndex, setStageIndex] = useState(0);
  const [stages, setStages] = useState<{ id: string; title: string }[]>([]);
  const [stagesDone, setStagesDone] = useState(0);
  const [coachTips, setCoachTips] = useState<Record<string, string>>({});
  const events = useRef({ spoken: 0, typed: 0, mistakes: [] as { expected: string; said: string }[] });
  const completed = roleplay === "on" ? stagesDone >= stages.length && stages.length > 0 && used.size >= needed : used.size >= needed;
  const limit = TIER_LIMITS[state.tier].cafeMinutes;

  useEffect(() => {
    let live = true;
    setThinking(true);
    Promise.all([brain.scenario(code, brainBase.uiLang), brain.cafeTurn(brainBase, 0, [], [])])
      .then(([sc, open]) => {
        if (!live) return;
        setStages(sc.stages);
        setRoleplay("on");
        setMsgs([{ id: uid(), fromUser: false, text: open.reply, translation: open.translation }]);
        setSuggestions(open.suggestions ?? []);
        say(open.reply, target.tts);
      })
      .catch(() => { if (live) { setRoleplay("off"); say(msgs[0].text, target.tts); } })
      .finally(() => live && setThinking(false));
    return () => { live = false; };
  }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { endRef.current?.scrollIntoView({ behavior: "smooth", block: "nearest" }); }, [msgs, thinking]);
  useEffect(() => {
    if (ended) return;
    const id = setInterval(() => setSeconds((s) => s + 1), 1000);
    return () => clearInterval(id);
  }, [ended]);

  const send = async (text: string, spoken = false) => {
    const msg = text.trim();
    if (!msg || thinking || ended) return;
    events.current[spoken ? "spoken" : "typed"]++;
    setInput("");
    const hits = wordsUsed(msg, vocab, target.code);
    const nextUsed = new Set(used);
    hits.forEach((c) => nextUsed.add(c.id));
    setUsed(nextUsed);
    const history = [...msgs, { id: uid(), fromUser: true, text: msg }];
    setMsgs(history);
    setThinking(true);
    setMood("thinking");
    if (roleplay === "on") {
      try {
        const turn = await brain.cafeTurn(
          brainBase, stageIndex,
          history.map((m) => ({ role: m.fromUser ? "user" as const : "assistant" as const, content: m.text })),
          vocab.filter((c) => nextUsed.has(c.id)).map((c) => firstForm(c.back)),
        );
        const id = uid();
        if (turn.corrections?.length) {
          setCorrections((c) => ({ ...c, [id]: turn.corrections }));
          events.current.mistakes.push(...turn.corrections.map((c) => ({ expected: c.right, said: c.wrong })));
        }
        if (turn.coachTip) setCoachTips((c) => ({ ...c, [id]: turn.coachTip! }));
        if (turn.stageComplete) setStagesDone((n) => Math.max(n, stageIndex + 1));
        if (turn.nextStageIndex !== stageIndex && turn.nextStageIndex < Math.max(stages.length, 1)) setStageIndex(turn.nextStageIndex);
        setSuggestions(turn.suggestions ?? []);
        setMsgs((m) => [...m, { id, fromUser: false, text: turn.reply, translation: turn.translation }]);
        setThinking(false);
        setMood(turn.corrections?.length || turn.coachTip ? "encouraging" : turn.stageComplete || hits.length ? "happy" : "neutral");
        say(turn.reply, target.tts);
        return;
      } catch {
        setRoleplay("off"); // brain unreachable mid-session: continue with the scripted tutor
      }
    }
    const reply = await tutorReply({
      system, history, message: msg, used: hits, remaining: vocab.filter((c) => !nextUsed.has(c.id)),
      target: target.code, base: base.code, targetName: langName(target.code, ui), baseName: langName(base.code, ui), justCompleted: !completed && nextUsed.size >= needed, code,
    });
    const replyId = uid();
    if (reply.corrections?.length) setCorrections((c) => ({ ...c, [replyId]: reply.corrections! }));
    setSuggestions(reply.suggestions ?? []);
    setMsgs((m) => [...m, { id: replyId, fromUser: false, text: reply.text, translation: reply.translation }]);
    setThinking(false);
    setMood(reply.corrections?.length ? "encouraging" : hits.length ? "happy" : "neutral");
    say(reply.text, target.tts);
  };

  const mic = useListener(target.tts, (h) => send(h.text, true));
  const startMic = () => { stopTutor(); setMood("listening"); mic.start(); };

  const end = () => {
    if (ended) { nav(-1); return; }
    const usedCards = vocab.filter((c) => used.has(c.id));
    const words = usedCards.map((c) => firstForm(c.back));
    const lastUser = [...msgs].reverse().find((m) => m.fromUser)?.text;
    brain.profileUpdate("cafe", code, base.code, target.code, {
      durationSec: seconds, stagesCompleted: stagesDone, stagesTotal: stages.length,
      mistakes: events.current.mistakes.slice(-20), inputs: { spoken: events.current.spoken, typed: events.current.typed },
      learnerLines: msgs.filter((m) => m.fromUser).slice(-12).map((m) => m.text),
    });
    finishCafe(code, completed, words, vocab.length ? used.size / vocab.length : 0, {
      used: usedCards.map((c) => ({ target: firstForm(c.back), base: c.front })),
      total: vocab.length,
      highlight: lastUser ? `${new Date().toISOString().slice(0, 10)} ${code.toUpperCase()}: "${lastUser.slice(0, 80)}"` : undefined,
    });
    setEnded({ completed });
  };

  const submit = (e: FormEvent) => { e.preventDefault(); send(input); };
  const mm = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;

  return (
    <div className="stack" style={{ gap: 14, maxWidth: 680 }}>
      <div className="cafe-head">
        <button className="round-x red" onClick={end} aria-label={t("cafe.end_session")}><X size={24} strokeWidth={2.5} /></button>
        <div style={{ textAlign: "center" }}>
          <div style={{ fontSize: 22 }}>{tutorName}</div><div className="subhead">{t(tutor.nameKey)}</div>
          <div className="subhead" style={{ color: thinking ? "var(--olive)" : mic.listening ? "var(--blue)" : undefined }}>
            {thinking ? "…" : mic.listening ? t("cafe.listening") : speaking ? t("cafe.speaking") : t("cafe.ready")}
          </div>
          <div className="subhead">{t("study.layer", { layer: code.toUpperCase() })} · {mm}{Number.isFinite(limit) ? ` / ${limit} ${t("time.minutes")}` : ""}</div>
        </div>
        <div className="row" style={{ gap: 6 }}>
          <ListChecks size={20} /><span className="mono" style={{ fontSize: 17 }}>{used.size}/{needed}</span>
        </div>
      </div>
      {roleplay === "on" && stages.length > 0 && (
        <div className="card tight stack" style={{ gap: 8 }} aria-label={t("web.cafe.scene_of", { current: Math.min(stageIndex + 1, stages.length), total: stages.length })}>
          <div className="row between">
            <span className="eyebrow">{t("web.cafe.scene_of", { current: Math.min(stageIndex + 1, stages.length), total: stages.length })}</span>
            {stagesDone >= stages.length && <span className="pill green">{t("cafe.complete")}</span>}
          </div>
          <div className="headline">{stages[Math.min(stageIndex, stages.length - 1)]?.title}</div>
          <div className="row" style={{ gap: 6 }}>
            {stages.map((st, i) => (
              <span key={st.id} title={st.title} style={{ flex: 1, height: 6, borderRadius: 99, background: i < stagesDone ? "var(--success)" : i === stageIndex ? "var(--blue)" : "rgba(4,77,104,0.15)" }} />
            ))}
          </div>
        </div>
      )}
      {picker && <div style={{ textAlign: "center" }}>{picker}</div>}

      <div style={{ borderRadius: 24, overflow: "hidden", border: `3px solid ${completed ? "var(--success)" : "rgba(255,255,255,0.7)"}`, boxShadow: "var(--shadow)" }} aria-hidden>
        <Suspense fallback={<div className="cafe-scene"><span className="avatar">{tutor.emoji}</span></div>}>
          <TutorAvatar personalityId={tutor.id} mood={mood} height={220} background="cafe" />
        </Suspense>
      </div>

      <div className="chat">
        {msgs.map((m) => (
          <div key={m.id} className={`bubble ${m.fromUser ? "me" : "tutor"} target-text`} lang={target.code}>
            {m.text}
            {!m.fromUser && (
              <>
                {showTr[m.id] && m.translation && <div className="tr" lang={base.code}>{m.translation}</div>}
                {coachTips[m.id] && (
                  <div className="success-banner" style={{ marginTop: 8, fontSize: 14, padding: "8px 12px", background: "#e8f1fb", color: "var(--blue)" }} lang={base.code}>
                    <strong>{t("web.cafe.quick_tip")}</strong> <Rich text={coachTips[m.id]} lang={state.targetLang.code} />
                  </div>
                )}
                {corrections[m.id]?.map((c, i) => (
                  <div key={i} className="notice" style={{ marginTop: 8, fontSize: 14, padding: "8px 12px" }}>
                    <Lightbulb size={14} style={{ verticalAlign: "-2px" }} /> <s>{c.wrong}</s> → <strong>{c.right}</strong>{c.tip ? <div className="caption">{c.tip}</div> : null}
                  </div>
                ))}
                <div className="bubble-tools">
                  <button onClick={() => say(m.text, target.tts)} aria-label={t("study.listen")}><Volume2 size={16} /> {t("study.listen")}</button>
                  {m.translation && <button onClick={() => setShowTr((s) => ({ ...s, [m.id]: !s[m.id] }))}><Languages size={16} /> {showTr[m.id] ? t("common.hide") : t("web.translate")}</button>}
                </div>
              </>
            )}
          </div>
        ))}
        {thinking && <div className="bubble tutor subhead">…</div>}
        <div ref={endRef} />
      </div>

      <div className="card tight" style={{ padding: 0 }}>
        <button className="row between" style={{ width: "100%", background: "none", border: 0, padding: "14px 18px" }} onClick={() => setWordsOpen((o) => !o)} aria-expanded={wordsOpen}>
          <span className="row" style={{ gap: 10 }}><ListChecks size={22} /> <span>{t("cafe.words_label")}</span> <span className="mono">({used.size}/{vocab.length})</span></span>
          {wordsOpen ? <ChevronUp size={20} /> : <ChevronDown size={20} />}
        </button>
        {wordsOpen && (
          <div style={{ padding: "0 18px 16px" }}>
            <div className="bar green" style={{ marginBottom: 12 }}><span style={{ width: `${Math.min(used.size / needed, 1) * 100}%` }} /></div>
            <div className="row wrap" style={{ gap: 6 }}>
              {vocab.map((c) => <span key={c.id} lang={target.code} className={`chip ${used.has(c.id) ? "on" : ""}`} title={c.front}>{firstForm(c.back)}</span>)}
            </div>
          </div>
        )}
      </div>

      {ended ? (
        <Recap
          tutorName={tutorName} code={code} seconds={seconds} completed={ended.completed} needed={needed}
          usedWords={vocab.filter((c) => used.has(c.id))} missedWords={vocab.filter((c) => !used.has(c.id))}
          corrections={Object.values(corrections).flat()} targetCode={target.code} onAgain={() => nav(0)}
        />
      ) : (
        <>
          {suggestions.length > 0 && !thinking && (
            <div className="row wrap" style={{ gap: 8 }} aria-label={t("web.cafe.try_saying")}>
              <span className="caption row" style={{ gap: 4 }}><Sparkles size={14} /> {t("web.cafe.try_saying")}</span>
              {suggestions.map((sg) => (
                <button key={sg} className="chip" lang={target.code} onClick={() => setInput(sg)}>{sg}</button>
              ))}
            </div>
          )}
          <form className="row" onSubmit={submit}>
            <input className="text-input" placeholder={t("cafe.type_in", { language: langName(target.code, ui) })} value={input} onChange={(e) => setInput(e.target.value)} lang={target.code} />
            <button className="btn btn-primary" type="submit" disabled={!input.trim() || thinking} aria-label={t("cafe.send_to_tutor")}><Send size={20} /></button>
          </form>
          {canListen && (
            <button className="btn btn-primary btn-lg btn-block btn-pill" onClick={mic.listening ? mic.stop : startMic} style={mic.listening ? { background: "var(--error)" } : undefined}>
              <Mic size={24} /> {mic.listening ? t("cafe.stop") : t("cafe.tap_to_speak")}
            </button>
          )}
          {mic.error && <div className="notice">{t(mic.error)}</div>}
        </>
      )}
    </div>
  );
}

/** End-of-session recap (iOS has none): time, words used/missed, corrections. */
function Recap(p: { tutorName: string; code: string; seconds: number; completed: boolean; needed: number; usedWords: Card[]; missedWords: Card[]; corrections: Correction[]; targetCode: string; onAgain: () => void }) {
  const t = useT();
  const mins = Math.max(1, Math.round(p.seconds / 60));
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => { ref.current?.scrollIntoView({ behavior: "smooth", block: "start" }); }, []);
  return (
    <div ref={ref} className="card stack" style={{ padding: 24, gap: 16, scrollMarginTop: 16 }}>
      <div className="row" style={{ gap: 14 }}>
        <span className="icon-circle teal" style={{ width: 56, height: 56, margin: 0, ...(p.completed ? { background: "var(--success)", color: "white" } : {}) }}>{p.completed ? <CheckCircle2 size={28} /> : <Coffee size={28} />}</span>
        <div>
          <h2 className="title">{p.completed ? t("cafe.vocabulary_complete") : t("web.cafe.recap_title")}</h2>
          <div className="subhead row" style={{ gap: 6 }}><Clock size={14} /> {mins} {t("time.minutes")} · {p.tutorName} · {t("study.layer", { layer: p.code.toUpperCase() })}</div>
        </div>
      </div>
      <div>
        <div className="row between"><span className="headline">{t("cafe.words_practiced")}</span><span className="mono">{p.usedWords.length}/{p.usedWords.length + p.missedWords.length}</span></div>
        <div className="bar green" style={{ margin: "8px 0 10px" }}><span style={{ width: `${Math.min(p.usedWords.length / p.needed, 1) * 100}%` }} /></div>
        <div className="row wrap" style={{ gap: 6 }}>
          {p.usedWords.map((c) => <span key={c.id} className="chip on" lang={p.targetCode}>{firstForm(c.back)}</span>)}
        </div>
        {!p.completed && p.missedWords.length > 0 && (
          <>
            <div className="subhead" style={{ margin: "12px 0 6px" }}>{t("web.cafe.next_time")}</div>
            <div className="row wrap" style={{ gap: 6 }}>{p.missedWords.slice(0, 8).map((c) => <span key={c.id} className="chip" lang={p.targetCode} title={c.front}>{firstForm(c.back)}</span>)}</div>
          </>
        )}
      </div>
      {p.corrections.length > 0 && (
        <div>
          <div className="headline" style={{ marginBottom: 6 }}>{t("web.cafe.corrections")}</div>
          <div className="list-card">
            {p.corrections.map((c, i) => <div key={i} className="list-row" style={{ display: "block" }}><s className="subhead">{c.wrong}</s> → <strong>{c.right}</strong>{c.tip && <div className="caption">{c.tip}</div>}</div>)}
          </div>
        </div>
      )}
      {!p.completed && <p className="subhead" style={{ margin: 0 }}>{t("web.cafe_need", { count: p.needed })}</p>}
      <div className="grid grid-2">
        <button className="btn btn-ghost" onClick={p.onAgain}>{t("study_hub.practice_all")}</button>
        <Link className="btn btn-primary" to="/decks">{t("complete.back_to_decks")}</Link>
      </div>
    </div>
  );
}
