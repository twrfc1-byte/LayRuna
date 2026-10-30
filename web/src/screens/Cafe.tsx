import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useSearchParams } from "react-router-dom";
import { CheckCircle2, Clock, Coffee, Languages, Lightbulb, ListChecks, Lock, MessageSquareText, Sparkles, X } from "lucide-react";
import { tutorById } from "../data/content";
import { LAYERS } from "../data/curriculum";
import { langName } from "../data/languages";
import type { TutorMood } from "../components/TutorAvatar";
import { wordsUsed } from "../lib/tutor";
import { firstForm, useLayerCards, type Card } from "../lib/cards";
import { brain, shared, type Correction, type KeyPhrase } from "../lib/brain";
import { cafeUnlocked, TIER_LIMITS } from "../lib/rules";
import { derive } from "../lib/derived";
import { Cancelled, errorKey, useConversation, type Caption, type Outcome } from "../lib/conversation";
import { weakWords, type PronunciationScore } from "../lib/azureSpeech";
import { supabase, previewMode } from "../lib/supabase";
import { translateIn, useLang, useT } from "../lib/i18n";
import { normalize } from "../lib/rules";
import { loadSession, rememberCafeStages, useSessionSaver, type CafeMessage, type CafeSessionState } from "../lib/sessions";
import { useStore } from "../lib/store";
import { CallComposer, CallStatus, PronunciationWords } from "../components/Call";
import Rich from "../components/Rich";

const TutorAvatar = lazy(() => import("../components/LiveTutor"));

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

interface SupportCards { corrections: Correction[]; coachTip: string | null; suggestions: string[] }

/**
 * The Café: a role-play call with live captions (CONTRACT.md "Phase 3"). The tutor is large on
 * screen; captions show both sides (tap hers to translate); the scene's stages and key phrases sit
 * above them; corrections, tips and suggestions are small dismissible cards. Complete = the scene
 * is over AND every key phrase has been said.
 */
function CafeSession({ code, vocab, picker }: { code: string; vocab: Card[]; picker: ReactNode }) {
  const t = useT();
  const ui = useLang();
  const nav = useNavigate();
  const { state, finishCafe } = useStore();
  const tutor = tutorById(state.tutorId);
  const target = state.targetLang;
  const base = state.baseLang;
  const brainBase = useMemo(() => shared(state, code, vocab), [code, vocab.length, state.tutorId, state.baseLang.tts, state.targetLang.tts]); // eslint-disable-line react-hooks/exhaustive-deps

  const voice = useCallback(async () => ({
    lang: state.targetLang.tts, personalityId: state.tutorId, targetLocale: state.targetLang.tts, rate: state.speechRate,
    accessToken: previewMode ? undefined : (await supabase.auth.getSession()).data.session?.access_token,
  }), [state.tutorId, state.speechRate, state.targetLang.tts]);
  const [engine, snap] = useConversation({ locale: target.tts, voice, scoreFreeTurns: true });

  const [started, setStarted] = useState(false);
  const [stages, setStages] = useState<{ id: string; title: string }[]>([]);
  const [stageIndex, setStageIndex] = useState(0);
  const [stagesDone, setStagesDone] = useState(0);
  const [sceneOver, setSceneOver] = useState(false);
  const [keyPhrases, setKeyPhrases] = useState<KeyPhrase[]>([]);
  const [used, setUsed] = useState<Set<string>>(new Set());
  const [support, setSupport] = useState<SupportCards>({ corrections: [], coachTip: null, suggestions: [] });
  const [dismissed, setDismissed] = useState<{ corrections?: boolean; coach?: boolean; suggestions?: boolean }>({});
  const [silentHelp, setSilentHelp] = useState(false);
  const [showTr, setShowTr] = useState<Record<string, boolean>>({});
  const [transcriptOpen, setTranscriptOpen] = useState(false);
  const [ended, setEnded] = useState<null | { completed: boolean }>(null);
  const [fatal, setFatal] = useState<string | null>(null);
  const [seconds, setSeconds] = useState(0);
  const allCorrections = useRef<Correction[]>([]);
  const events = useRef({ spoken: 0, typed: 0, mistakes: [] as { expected: string; said: string }[] });
  const translations = useRef<Record<string, string>>({}); // caption id → translation
  const limit = TIER_LIMITS[state.tier].cafeMinutes;
  const secondsRef = useRef(0);
  secondsRef.current = seconds;
  // Resume where you left off (CONTRACT.md): the scene so far, as the `cafe` session holds it.
  const scene = useRef({
    stage: 0, keySaid: [] as string[], usedWords: [] as string[], messages: [] as CafeMessage[], learnerTurns: 0,
    pronunciation: {} as Record<string, number>, ended: false,
  });

  /** The `cafe` session state (v 1), or null before the learner's first turn (nothing is kept). */
  const snapshot = (): CafeSessionState | null => {
    const g = scene.current;
    if (g.ended || g.learnerTurns === 0) return null;
    const pronunciation = { ...g.pronunciation };
    for (const c of engine.getSnapshot().captions) {
      if (c.speaker === "learner" && c.pronunciation) pronunciation[normalize(c.text)] = Math.round(c.pronunciation.overall || c.pronunciation.accuracy);
    }
    return {
      v: 1, stageIndex: g.stage, keySaid: [...g.keySaid], usedWords: [...g.usedWords], messages: g.messages.slice(-16),
      corrections: allCorrections.current.slice(-30), pronunciation: Object.fromEntries(Object.entries(pronunciation).slice(-16)),
      elapsedSec: secondsRef.current, learnerTurns: g.learnerTurns,
    };
  };
  const saver = useSessionSaver(state.userId, "cafe", code, target.tts, snapshot);
  const save = () => { const s = snapshot(); if (s) saver.save(s); };

  const allKeySaid = keyPhrases.length > 0 && keyPhrases.every((k) => k.said);
  const completed = sceneOver && (keyPhrases.length === 0 || allKeySaid);
  const endRef = useRef<(complete?: boolean) => void>(() => {});

  useEffect(() => {
    if (ended) return;
    const id = setInterval(() => setSeconds((s) => s + 1), 1000);
    return () => clearInterval(id);
  }, [ended]);

  // ---- The scene, as one script: opening (or resume), then learner turn ↔ cafe_turn until complete. ----
  useEffect(() => {
    let alive = true;
    const live = () => { if (!alive) throw new Cancelled(); };
    const g = scene.current;
    const messages: { role: "user" | "assistant"; content: string }[] = [];
    let stage = 0;
    let keySaid: string[] = [];
    const usedIds = new Set<string>();

    const apply = (turn: Awaited<ReturnType<typeof brain.cafeTurn>>) => {
      if (turn.keyPhrases) { setKeyPhrases(turn.keyPhrases); saver.setExtras({ keyPhrases: turn.keyPhrases }); }
      if (turn.keySaid) keySaid = turn.keySaid;
      setSupport({ corrections: turn.corrections ?? [], coachTip: turn.coachTip || turn.localTip || null, suggestions: turn.suggestions ?? [] });
      setDismissed({});
      setSilentHelp(false);
      if (turn.corrections?.length) {
        allCorrections.current.push(...turn.corrections);
        events.current.mistakes.push(...turn.corrections.map((c) => ({ expected: c.right, said: c.wrong })));
      }
      if (turn.stageComplete) setStagesDone((n) => Math.max(n, stage + 1));
      if (turn.sceneOver) setSceneOver(true);
      if (typeof turn.nextStageIndex === "number" && turn.nextStageIndex !== stage) { stage = turn.nextStageIndex; setStageIndex(stage); }
      messages.push({ role: "assistant", content: turn.reply });
      g.messages.push({ role: "assistant", content: turn.reply, ...(turn.translation ? { translation: turn.translation } : {}) });
      g.stage = stage;
      g.keySaid = [...keySaid];
      return turn;
    };

    /** cafe_turn on the conversation so far, then she says her reply. True when the scene is complete. */
    const respond = async (): Promise<boolean> => {
      const usedWords = vocab.filter((c) => usedIds.has(c.id)).map((c) => firstForm(c.back));
      const turn = await engine.retrying(() => brain.cafeTurn(brainBase, stage, messages, usedWords, keySaid));
      live();
      apply(turn);
      save(); // after each turn
      await engine.say(turn.reply, { translation: turn.translation });
      live();
      return turn.sceneOver && (!turn.keyPhrases?.length || turn.keyPhrases.every((k) => k.said));
    };

    (async () => {
      const saved = await loadSession(state.userId, "cafe", code, target.tts);
      live();
      if (saved && saved.state.messages.length) {
        // Resume: captions, stage strip and key-phrase chips as they were; the clock carries on.
        const sv = saved.state;
        const sc = await engine.retrying(() => brain.scenario(code, brainBase.uiLang));
        live();
        setStages(sc.stages);
        rememberCafeStages(code, sc.stages.length);
        saver.setExtras({ stagesTotal: sc.stages.length });
        stage = sv.stageIndex;
        keySaid = [...sv.keySaid];
        const words = new Set(sv.usedWords.map((w) => normalize(w)));
        vocab.forEach((c) => { if (words.has(normalize(firstForm(c.back)))) usedIds.add(c.id); });
        setUsed(new Set(usedIds));
        setStageIndex(stage);
        setStagesDone(stage);
        const keys = saved.extras?.keyPhrases?.map((k) => ({ ...k, said: k.said || sv.keySaid.includes(k.cardId) }));
        if (keys?.length) { setKeyPhrases(keys); saver.setExtras({ keyPhrases: keys }); }
        allCorrections.current = [...sv.corrections];
        events.current.mistakes = sv.corrections.map((c) => ({ expected: c.right, said: c.wrong }));
        Object.assign(g, { stage, keySaid: [...keySaid], usedWords: [...sv.usedWords], messages: [...sv.messages], learnerTurns: sv.learnerTurns, pronunciation: { ...sv.pronunciation } });
        setSeconds(sv.elapsedSec);
        for (const m of sv.messages) {
          messages.push({ role: m.role, content: m.content });
          engine.addCaption({ speaker: m.role === "assistant" ? "tutor" : "learner", text: m.content, translation: m.translation });
        }
        setStarted(true);
        const last = sv.messages[sv.messages.length - 1];
        if (last.role === "assistant") {
          // Her line was last: she says it again (after "so, where were we…" if it's been a while).
          if (Date.now() - Date.parse(saved.updatedAt) > 10 * 60_000) {
            await engine.say(await translateIn(target.code, "resume.where_were_we"));
            live();
          }
          await engine.say(last.content, { translation: last.translation, caption: false });
          live();
        } else if (await respond()) { endRef.current(true); return; }
      } else {
        const [sc, open] = await Promise.all([
          engine.retrying(() => brain.scenario(code, brainBase.uiLang)),
          engine.retrying(() => brain.cafeTurn(brainBase, 0, [], [], [])),
        ]);
        live();
        setStages(sc.stages);
        rememberCafeStages(code, sc.stages.length);
        saver.setExtras({ stagesTotal: sc.stages.length });
        setStarted(true);
        apply(open);
        await engine.say(open.reply, { translation: open.translation });
        live();
      }

      for (;;) {
        let out: Outcome = await engine.listen();
        live();
        if (out.kind === "silent") {
          // Silence after her line: show the suggestions, listen once more, then wait for a tap.
          // Never auto-send.
          setSilentHelp(true);
          setDismissed((d) => ({ ...d, suggestions: false }));
          out = await engine.listen();
          live();
          while (out.kind === "silent") { out = await engine.listen({ openMic: false }); live(); }
        }
        const a = out.answer;
        events.current[a.spoken ? "spoken" : "typed"]++;
        wordsUsed(a.text + " " + a.display, vocab, target.code).forEach((c) => usedIds.add(c.id));
        setUsed(new Set(usedIds));
        messages.push({ role: "user", content: a.display });
        g.messages.push({ role: "user", content: a.display });
        g.usedWords = vocab.filter((c) => usedIds.has(c.id)).map((c) => firstForm(c.back));
        g.learnerTurns++;
        save(); // from the first learner turn on, the scene is kept
        if (await respond()) { endRef.current(true); return; }
      }
    })().catch((e) => {
      if (!alive || e instanceof Cancelled) return;
      console.warn("[cafe]", e);
      setFatal(errorKey(e));
    });
    return () => { alive = false; };
  }, [engine]); // eslint-disable-line react-hooks/exhaustive-deps

  // Remember translations by caption so tapping a tutor caption can show it.
  snap.captions.forEach((c) => { if (c.translation) translations.current[c.id] = c.translation; });

  const end = (complete?: boolean) => {
    if (ended) { nav(-1); return; }
    const learnerLines = engine.getSnapshot().captions.filter((c) => c.speaker === "learner").map((c) => c.text);
    const isComplete = complete ?? completed;
    // Closing mid-scene: keep the session (saved on unmount) and leave — no completion saves.
    // Nothing said yet: nothing is kept either.
    if (!isComplete || !learnerLines.length) { engine.close(); nav(-1); return; }
    engine.close();
    // Complete: the session is deleted, then the same saves as before.
    scene.current.ended = true;
    saver.remove();
    const usedCards = vocab.filter((c) => used.has(c.id));
    const words = usedCards.map((c) => firstForm(c.back));
    const lastUser = learnerLines[learnerLines.length - 1];
    // Same saves as before: learner profile, then vocabulary + tutor memory + Café completion.
    brain.profileUpdate("cafe", code, base.code, target.code, {
      durationSec: seconds, stagesCompleted: stagesDone, stagesTotal: stages.length,
      mistakes: events.current.mistakes.slice(-20), inputs: { spoken: events.current.spoken, typed: events.current.typed },
      learnerLines: learnerLines.slice(-12),
    });
    finishCafe(code, isComplete, words, vocab.length ? used.size / vocab.length : 0, {
      used: usedCards.map((c) => ({ target: firstForm(c.back), base: c.front })),
      total: vocab.length,
      highlight: lastUser ? `${new Date().toISOString().slice(0, 10)} ${code.toUpperCase()}: "${lastUser.slice(0, 80)}"` : undefined,
    });
    setEnded({ completed: isComplete });
  };
  endRef.current = end;

  const mm = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
  const k = snap.phase.kind;
  const mood: TutorMood = completed ? "happy" : support.corrections.length || support.coachTip ? "encouraging" : k === "listening" || k === "learnerSpeaking" ? "listening" : k === "thinking" ? "thinking" : "neutral";
  const recent = snap.captions.slice(-3);
  const keyIds = new Set(keyPhrases.map((p) => p.cardId));
  const bonus = vocab.filter((c) => used.has(c.id) && !keyIds.has(c.id));
  const sayIt = (s: string) => { if (snap.turnOpen) engine.submitTyped(s); };
  // Suggestions are a small dismissible card; after a silent turn they come back as a nudge.
  const showSuggestions = support.suggestions.length > 0 && !dismissed.suggestions;

  const captionView = (c: Caption) => (
    <div key={c.id} className={`cap ${c.speaker}`}>
      {c.speaker === "tutor" ? (
        <button className="cap-text target-text" lang={target.code} onClick={() => setShowTr((s) => ({ ...s, [c.id]: !s[c.id] }))} aria-expanded={!!showTr[c.id]} title={t("conversation.tap_translate")}>
          {c.text}
          {showTr[c.id] && translations.current[c.id] && <span className="tr" lang={base.code}>{translations.current[c.id]}</span>}
        </button>
      ) : (
        <div className="cap-text">
          {c.pronunciation ? <PronunciationWords score={c.pronunciation} lang={target.code} /> : <span className="target-text" lang={target.code}>{c.text}</span>}
        </div>
      )}
    </div>
  );

  return (
    <div className="stack call cafe-call" style={{ gap: 12, maxWidth: 680 }}>
      <div className="cafe-head">
        <button className="round-x red" onClick={() => end()} aria-label={t("cafe.end_session")}><X size={24} strokeWidth={2.5} /></button>
        <div style={{ textAlign: "center" }}>
          <div style={{ fontSize: 20, fontWeight: 600 }}>{tutor.name}</div>
          <div className="subhead">{t("study.layer", { layer: code.toUpperCase() })} · {mm}{Number.isFinite(limit) ? ` / ${limit} ${t("time.minutes")}` : ""}</div>
        </div>
        <button className="round-x white" onClick={() => setTranscriptOpen(true)} aria-label={t("conversation.transcript")} disabled={!snap.captions.length}><MessageSquareText size={22} /></button>
      </div>
      {picker && !started && <div style={{ textAlign: "center" }}>{picker}</div>}

      <div className={`call-presence large ${completed ? "complete" : ""}`} aria-hidden>
        <Suspense fallback={<div className="cafe-scene"><span className="avatar">{tutor.emoji}</span></div>}>
          <TutorAvatar personalityId={tutor.id} mood={mood} height={280} background="cafe" />
        </Suspense>
      </div>
      <CallStatus snap={snap} />

      {stages.length > 0 && (
        <div className="card tight stack" style={{ gap: 8 }}>
          <div className="row between">
            <span className="eyebrow">{t("web.cafe.scene_of", { current: Math.min(stageIndex + 1, stages.length), total: stages.length })}</span>
            {keyPhrases.length > 0 && <span className="caption">{t("conversation.key_progress", { said: keyPhrases.filter((p) => p.said).length, total: keyPhrases.length })}</span>}
          </div>
          <div className="headline">{stages[Math.min(stageIndex, stages.length - 1)]?.title}</div>
          <div className="row" style={{ gap: 6 }} aria-hidden>
            {stages.map((st, i) => (
              <span key={st.id} title={st.title} style={{ flex: 1, height: 6, borderRadius: 99, background: i < stagesDone ? "var(--success)" : i === stageIndex ? "var(--blue)" : "rgba(4,77,104,0.15)" }} />
            ))}
          </div>
          {keyPhrases.length > 0 && (
            <div className="row wrap" style={{ gap: 6 }} aria-label={t("conversation.key_phrases")}>
              {keyPhrases.map((p) => (
                <span key={p.cardId} className={`chip ${p.said ? "on" : ""}`} lang={target.code} title={p.base}>{p.said && <CheckCircle2 size={14} />}{p.target}</span>
              ))}
            </div>
          )}
          {sceneOver && !allKeySaid && !ended && <div className="caption">{t("conversation.finish_hint")}</div>}
        </div>
      )}

      {fatal && (
        <div className="card stack" role="alert">
          <div className="notice">{t(fatal)}</div>
          <button className="btn btn-ghost" onClick={() => nav(-1)}>{t("common.back")}</button>
        </div>
      )}

      {!started && !fatal && <div className="card" style={{ textAlign: "center" }}><div className="spinner" /></div>}

      {!ended && recent.length > 0 && <div className="captions" aria-live="polite">{recent.map(captionView)}</div>}

      {!ended && (
        <div className="support">
          {support.corrections.length > 0 && !dismissed.corrections && (
            <div className="support-card">
              <button className="dismiss" onClick={() => setDismissed((d) => ({ ...d, corrections: true }))} aria-label={t("conversation.dismiss")}><X size={16} /></button>
              {support.corrections.map((c, i) => (
                <div key={i}><Lightbulb size={14} style={{ verticalAlign: "-2px" }} /> <s lang={target.code}>{c.wrong}</s> → <strong lang={target.code}>{c.right}</strong>{c.tip && <div className="caption">{c.tip}</div>}</div>
              ))}
            </div>
          )}
          {support.coachTip && !dismissed.coach && (
            <div className="support-card coach">
              <button className="dismiss" onClick={() => setDismissed((d) => ({ ...d, coach: true }))} aria-label={t("conversation.dismiss")}><X size={16} /></button>
              <strong>{t("web.cafe.quick_tip")}</strong> <Rich text={support.coachTip} lang={target.code} />
            </div>
          )}
          {showSuggestions && started && (
            <div className={`support-card suggest ${silentHelp ? "nudge" : ""}`}>
              <button className="dismiss" onClick={() => setDismissed((d) => ({ ...d, suggestions: true }))} aria-label={t("conversation.dismiss")}><X size={16} /></button>
              <div className="caption row" style={{ gap: 4, marginBottom: 6 }}><Sparkles size={14} /> {silentHelp ? t("conversation.need_a_hand") : t("web.cafe.try_saying")}</div>
              <div className="row wrap" style={{ gap: 6 }}>
                {support.suggestions.slice(0, 3).map((sg) => (
                  <button key={sg} className="chip" lang={target.code} onClick={() => sayIt(sg)} disabled={!snap.turnOpen}>{sg}</button>
                ))}
              </div>
            </div>
          )}
        </div>
      )}

      {ended ? (
        <Recap
          tutorName={tutor.name} code={code} seconds={seconds} completed={ended.completed}
          stagesDone={stagesDone} stagesTotal={stages.length} keyPhrases={keyPhrases} bonus={bonus}
          corrections={allCorrections.current} targetCode={target.code}
          scores={snap.captions.filter((c) => c.speaker === "learner" && c.pronunciation).map((c) => c.pronunciation!)}
          onAgain={() => nav(0)}
        />
      ) : started && !fatal && (
        <CallComposer engine={engine} snap={snap} lang={target.code} placeholder={t("cafe.type_in", { language: langName(target.code, ui) })} />
      )}

      {transcriptOpen && (
        <div className="overlay" onClick={() => setTranscriptOpen(false)}>
          <div className="modal transcript" role="dialog" aria-label={t("conversation.transcript")} onClick={(e) => e.stopPropagation()}>
            <div className="row between" style={{ marginBottom: 12 }}>
              <h2 className="title">{t("conversation.transcript")}</h2>
              <button className="close" onClick={() => setTranscriptOpen(false)} aria-label={t("common.close")}><X size={20} /></button>
            </div>
            <div className="chat">
              {snap.captions.map((c) => (
                <div key={c.id} className={`bubble ${c.speaker === "learner" ? "me" : "tutor"} target-text`} lang={target.code}>
                  {c.text}
                  {c.speaker === "tutor" && translations.current[c.id] && (
                    <>
                      {showTr[c.id] && <div className="tr" lang={base.code}>{translations.current[c.id]}</div>}
                      <div className="bubble-tools">
                        <button onClick={() => setShowTr((s) => ({ ...s, [c.id]: !s[c.id] }))}><Languages size={16} /> {showTr[c.id] ? t("common.hide") : t("web.translate")}</button>
                      </div>
                    </>
                  )}
                </div>
              ))}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

/** End-of-session recap: time, stages, key phrases said vs missed, bonus words, corrections, pronunciation. */
function Recap(p: {
  tutorName: string; code: string; seconds: number; completed: boolean; stagesDone: number; stagesTotal: number;
  keyPhrases: KeyPhrase[]; bonus: Card[]; corrections: Correction[]; scores: PronunciationScore[]; targetCode: string; onAgain: () => void;
}) {
  const t = useT();
  const mins = Math.max(1, Math.round(p.seconds / 60));
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => { ref.current?.scrollIntoView({ behavior: "smooth", block: "start" }); }, []);
  const said = p.keyPhrases.filter((k) => k.said);
  const missed = p.keyPhrases.filter((k) => !k.said);
  const avg = p.scores.length ? Math.round(p.scores.reduce((s, x) => s + (x.overall || x.accuracy), 0) / p.scores.length) : null;
  const weak = [...new Map(p.scores.flatMap((s) => weakWords(s)).sort((a, b) => a.accuracy - b.accuracy).map((w) => [w.word.toLowerCase(), w])).values()].slice(0, 6);
  return (
    <div ref={ref} className="card stack" style={{ padding: 22, gap: 16, scrollMarginTop: 16 }}>
      <div className="row" style={{ gap: 14 }}>
        <span className="icon-circle teal" style={{ width: 56, height: 56, margin: 0, ...(p.completed ? { background: "var(--success)", color: "white" } : {}) }}>{p.completed ? <CheckCircle2 size={28} /> : <Coffee size={28} />}</span>
        <div>
          <h2 className="title">{p.completed ? t("conversation.cafe_complete") : t("web.cafe.recap_title")}</h2>
          <div className="subhead row wrap" style={{ gap: 6 }}><Clock size={14} /> {mins} {t("time.minutes")} · {p.tutorName} · {t("study.layer", { layer: p.code.toUpperCase() })}</div>
        </div>
      </div>
      {p.stagesTotal > 0 && (
        <div>
          <div className="row between"><span className="headline">{t("conversation.stages")}</span><span className="mono">{Math.min(p.stagesDone, p.stagesTotal)}/{p.stagesTotal}</span></div>
          <div className="bar green" style={{ marginTop: 8 }}><span style={{ width: `${Math.min(p.stagesDone / p.stagesTotal, 1) * 100}%` }} /></div>
        </div>
      )}
      {p.keyPhrases.length > 0 && (
        <div className="stack" style={{ gap: 8 }}>
          <div className="row between"><span className="headline">{t("conversation.key_phrases")}</span><span className="mono">{said.length}/{p.keyPhrases.length}</span></div>
          {said.length > 0 && <div className="row wrap" style={{ gap: 6 }} aria-label={t("conversation.said")}>{said.map((k) => <span key={k.cardId} className="chip on" lang={p.targetCode} title={k.base}><CheckCircle2 size={14} />{k.target}</span>)}</div>}
          {missed.length > 0 && (
            <>
              <div className="caption">{t("conversation.missed")}</div>
              <div className="row wrap" style={{ gap: 6 }}>{missed.map((k) => <span key={k.cardId} className="chip" lang={p.targetCode} title={k.base}>{k.target} · {k.base}</span>)}</div>
            </>
          )}
        </div>
      )}
      {p.bonus.length > 0 && (
        <div className="stack" style={{ gap: 8 }}>
          <div className="row between"><span className="headline"><ListChecks size={18} style={{ verticalAlign: "-3px" }} /> {t("conversation.bonus_words")}</span><span className="mono">{p.bonus.length}</span></div>
          <div className="row wrap" style={{ gap: 6 }}>{p.bonus.map((c) => <span key={c.id} className="chip on" lang={p.targetCode} title={c.front}>{firstForm(c.back)}</span>)}</div>
        </div>
      )}
      {p.corrections.length > 0 && (
        <div>
          <div className="headline" style={{ marginBottom: 6 }}>{t("web.cafe.corrections")}</div>
          <div className="list-card">
            {p.corrections.map((c, i) => <div key={i} className="list-row" style={{ display: "block" }}><s className="subhead" lang={p.targetCode}>{c.wrong}</s> → <strong lang={p.targetCode}>{c.right}</strong>{c.tip && <div className="caption">{c.tip}</div>}</div>)}
          </div>
        </div>
      )}
      {avg !== null && (
        <div className="stack" style={{ gap: 6 }}>
          <div className="headline">{t("conversation.pron_highlights")}</div>
          <div className="subhead">{t("conversation.avg_pronunciation", { score: avg })}</div>
          {weak.length ? (
            <div className="caption">{t("voice.weak_words", { words: weak.map((w) => w.word).join(", ") })}</div>
          ) : <div className="caption">{t("conversation.no_weak_words")}</div>}
        </div>
      )}
      <div className="grid grid-2">
        <button className="btn btn-ghost" onClick={p.onAgain}>{t("study_hub.practice_all")}</button>
        <Link className="btn btn-primary" to="/decks">{t("complete.back_to_decks")}</Link>
      </div>
    </div>
  );
}
