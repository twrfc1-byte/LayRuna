import { useEffect, useMemo, useRef, useState, type FormEvent } from "react";
import { Check, Mic, RotateCcw, Star, X, Zap } from "lucide-react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { layerByCode, nextLayer } from "../data/curriculum";
import { langName } from "../data/languages";
import { firstForm, useLayerCards, type Card } from "../lib/cards";
import { useListener, canListen, type Heard } from "../lib/speech";
import { useTutorVoice, stopTutor } from "../lib/tutorVoice";
import { tutorScore, wordMatchScore, type Grade } from "../lib/rules";
import { useStore, type Drill } from "../lib/store";
import { useReviewQueue } from "../lib/review";
import { derive } from "../lib/derived";
import * as db from "../lib/supabase";
import { useLang, useT } from "../lib/i18n";

type Phase = "ready" | "result" | "summary" | "done";
interface Result { heard: string; final: number; mastered: boolean; grade: Grade; spoken: boolean }

const shuffle = <T,>(xs: T[]) => [...xs].sort(() => Math.random() - 0.5);

/** Loads the layer's deck from Supabase, then runs a session keyed by run so "review again" starts fresh. */
export default function LayerStudy() {
  const { code = "1a" } = useParams();
  const t = useT();
  const nav = useNavigate();
  const { state } = useStore();
  const { cards, error, missing } = useLayerCards(code);
  const [run, setRun] = useState(0);
  const d = derive(state);

  // Lesson → Deck → Café: the deck opens after the layer's Classroom lesson.
  if (!d.deckOpen(code)) {
    return (
      <div className="ambient"><div className="main focus">
        <div className="topbar"><button className="close" onClick={() => nav(-1)} aria-label={t("common.close")}>✕</button></div>
        <div className="card stack" style={{ textAlign: "center", padding: 28 }}>
          <div className="confetti">📚</div>
          <h2 className="title">{t("web.lock.start_with_lesson")}</h2>
          <p className="subhead" style={{ margin: 0 }}>{t("web.lock.lesson_first_body")}</p>
          <Link className="btn btn-gold btn-lg" to={`/lesson/${code}`}>{t("tutor.lesson.title")}</Link>
        </div>
      </div></div>
    );
  }

  if (!cards || !cards.length) {
    const msg = error
      ? t("deck.failed_load", { error })
      : missing || (cards && !cards.length)
        ? t("deck.no_cards_for_layer", { code: code.toUpperCase(), base: state.baseLang.name, target: state.targetLang.name })
        : t("common.loading_deck");
    return (
      <div className="ambient"><div className="main focus">
        <div className="topbar"><button className="close" onClick={() => nav(-1)} aria-label={t("common.close")}>✕</button></div>
        <div className="card" style={{ whiteSpace: "pre-line" }}>{msg}{!error && !missing && !cards && <div className="spinner" />}</div>
      </div></div>
    );
  }
  return <StudySession key={`${code}-${run}`} code={code} deck={cards} restart={() => setRun((r) => r + 1)} />;
}

/** Smart review: due cards from the shared history, mixed across layers. */
export function ReviewSession() {
  const t = useT();
  const nav = useNavigate();
  const { cards, loading } = useReviewQueue(20);
  const [run, setRun] = useState(0);
  if (loading || !cards?.length) {
    return (
      <div className="ambient"><div className="main focus">
        <div className="topbar"><button className="close" onClick={() => nav(-1)} aria-label={t("common.close")}><X size={22} /></button></div>
        <div className="card stack" style={{ textAlign: "center", padding: 28 }}>
          {loading ? <div className="spinner" /> : <><div className="confetti">✅</div><h2 className="title">{t("study_hub.all_caught_up")}</h2><Link className="btn btn-primary" to="/hub">{t("common.back")}</Link></>}
        </div>
      </div></div>
    );
  }
  return <StudySession key={run} code="review" deck={cards} review restart={() => setRun((r) => r + 1)} />;
}

/** Your own decks: Custom Phrases (`/study/custom/phrases`) or an AI deck (`/study/custom/<deckId>`). */
export function CustomStudy() {
  const t = useT();
  const nav = useNavigate();
  const { deckId = "phrases" } = useParams();
  const { state } = useStore();
  const [cards, setCards] = useState<Card[] | null>(null);
  const [title, setTitle] = useState("");
  const [run, setRun] = useState(0);
  useEffect(() => {
    if (!state.userId) return;
    if (deckId === "phrases") {
      setTitle(t("decks.custom_phrases"));
      db.loadCustomPhrases(state.userId).then((r) => setCards(shuffle(r.map((p) => ({ id: p.id, front: p.front, back: p.back }))))).catch(() => setCards([]));
    } else {
      db.loadOwnDecks(state.userId).then((ds) => setTitle(ds.find((x) => x.id === deckId)?.title ?? "")).catch(() => {});
      db.loadCards(deckId).then(setCards).catch(() => setCards([]));
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [deckId, state.userId]);
  if (!cards?.length) {
    return (
      <div className="ambient"><div className="main focus">
        <div className="topbar"><button className="close" onClick={() => nav(-1)} aria-label={t("common.close")}><X size={22} /></button></div>
        <div className="card stack" style={{ textAlign: "center", padding: 28 }}>
          {cards === null ? <div className="spinner" /> : <><p>{t("decks.custom_phrases_empty")}</p><Link className="btn btn-primary" to="/decks">{t("common.back")}</Link></>}
        </div>
      </div></div>
    );
  }
  return <StudySession key={`${deckId}-${run}`} code="custom" deck={cards} review title={title} restart={() => setRun((r) => r + 1)} />;
}

function StudySession({ code, deck, restart, review, title }: { code: string; deck: (Card & { layer_code?: string })[]; restart: () => void; review?: boolean; title?: string }) {
  const t = useT();
  const ui = useLang();
  const nav = useNavigate();
  const { state, finishLayerStudy, finishReview, recordCardReview } = useStore();
  const layer = layerByCode(code);
  const flip = state.showTargetFirst;
  const answerLang = flip ? state.baseLang : state.targetLang;
  const promptLang = flip ? state.targetLang : state.baseLang;

  const [queue, setQueue] = useState<Card[]>(deck);
  const [idx, setIdx] = useState(0);
  const [reviewing, setReviewing] = useState(false);
  const [phase, setPhase] = useState<Phase>("ready");
  const [peeked, setPeeked] = useState(false);
  const [attempts, setAttempts] = useState(0);
  const [typed, setTyped] = useState("");
  const [result, setResult] = useState<Result | null>(null);
  const [xp, setXp] = useState(0);
  const [firstPass, setFirstPass] = useState<Record<string, boolean>>({});
  const [reviewQueue, setReviewQueue] = useState<Card[]>([]);
  const drills = useRef<Drill[]>([]);
  const started = useRef(Date.now());
  const cardShownAt = useRef(Date.now());
  const [completion, setCompletion] = useState<{ correct: number; reviewed: number; xp: number; passed: boolean } | null>(null);

  const card = queue[idx];
  const prompt = card ? (flip ? firstForm(card.back) : card.front) : "";
  const expected = card ? (flip ? card.front : card.back) : "";

  const evaluate = (h: Heard, spoken = true) => {
    const wm = wordMatchScore(expected, h.text);
    const s = tutorScore({ wordMatch: wm, pronunciation: Math.min(h.confidence, wm || h.confidence), peeked, attempts: attempts + 1 });
    setAttempts((a) => a + 1);
    setResult({ heard: h.text, final: s.final, mastered: s.mastered, grade: s.grade, spoken });
    setPhase("result");
    if (!s.mastered && h.text.trim()) drills.current.push({ front: card.front, expected: card.back, said: h.text, addedAt: Date.now() });
  };
  const mic = useListener(answerLang.tts, (h) => evaluate(h, true));
  const say = useTutorVoice();

  useEffect(() => { setTyped(""); setPeeked(false); setAttempts(0); setResult(null); cardShownAt.current = Date.now(); }, [idx, reviewing]);

  const submitTyped = (e: FormEvent) => {
    e.preventDefault();
    if (typed.trim()) evaluate({ text: typed, confidence: 1 }, false);
  };

  /** Self-grade (Hard/Good/Easy) → honesty bonus → advance. */
  const selfGrade = (ease: "hard" | "good" | "easy") => {
    const mastered = !!result?.mastered;
    // Shared history (card_memory), identical fields to iOS so the review queue works on both.
    recordCardReview({
      card_id: card.id, layer_code: (card as { layer_code?: string }).layer_code ?? code, target_phrase: card.back, base_phrase: card.front,
      tutor_final_score: result?.final ?? 0, word_match_score: result?.final ?? 0, pronunciation_score: result?.spoken ? result.final : 0,
      user_perceived_ease: ease === "good" ? "moderate" : ease, is_mastered: mastered, spoke_before_reveal: !!result?.spoken && !peeked,
      processing_time_ms: Date.now() - cardShownAt.current,
      confidence_mismatch: ease === "easy" && !mastered ? "overconfident" : ease === "hard" && mastered ? "underconfident" : null,
      timestamp: new Date().toISOString(),
    });
    let gained = result?.grade.xp ?? 0;
    if (ease === "hard") gained += mastered ? 5 : 3;
    setXp((x) => x + gained);
    if (!reviewing) setFirstPass((f) => ({ ...f, [card.id]: mastered }));
    const needsReview = !mastered || ease === "hard";
    const rest = reviewQueue.filter((c) => c.id !== card.id);
    const nextReview = needsReview ? [...rest, card] : rest;
    setReviewQueue(nextReview);
    advance(nextReview);
  };

  const advance = (rq: Card[]) => {
    if (idx + 1 < queue.length) { setIdx(idx + 1); setPhase("ready"); return; }
    if (!reviewing) { setPhase("summary"); return; }
    if (rq.length) { setQueue(shuffle(rq)); setIdx(0); setPhase("ready"); } else complete();
  };

  const firstPassCorrect = useMemo(() => Object.values(firstPass).filter(Boolean).length, [firstPass]);

  const complete = async () => {
    setPhase("done");
    if (review) {
      finishReview(deck.length, xp);
      setCompletion({ correct: firstPassCorrect, reviewed: deck.length, xp, passed: false });
      return;
    }
    const r = await finishLayerStudy(code, { reviewed: deck.length, correct: firstPassCorrect, total: deck.length, xp, seconds: Math.round((Date.now() - started.current) / 1000), drills: drills.current });
    setCompletion({ correct: firstPassCorrect, reviewed: deck.length, xp: r.xp, passed: r.passed });
  };

  if (!layer && !review) return null;
  const d = derive(state);
  const nextCode = nextLayer(code);
  const nextOpen = nextCode && !d.lock(nextCode) && d.available(nextCode);
  const pct = Math.round((firstPassCorrect / deck.length) * 100);
  const answered = Object.keys(firstPass).length;
  const runningPct = answered ? Math.round((firstPassCorrect / answered) * 100) : 0;

  // The tutor's coaching line (same strings as the iOS tutor bubble).
  const tutorLine = (() => {
    if (mic.listening) return { emoji: "👂", text: t("tutor.listening") };
    if (phase === "result" && result) {
      if (!result.heard) return { emoji: "💪", text: t("tutor.heres_the_answer") };
      if (result.mastered) return result.spoken ? { emoji: "✨", text: t("tutor.excellent_speaking") } : { emoji: "🎯", text: t("tutor.good_recall_speak_next_time") };
      if (peeked) return { emoji: "💪", text: t("tutor.heres_the_answer") };
      return { emoji: "📚", text: t("tutor.almost_practice_more") };
    }
    if (peeked) return { emoji: "💪", text: t("tutor.heres_the_answer") };
    if (reviewing && idx === 0) return { emoji: "🔁", text: t("tutor.review_cards", { count: queue.length }) };
    return { emoji: "👋", text: idx === 0 ? t("tutor.intro_ready", { language: langName(answerLang.code, ui) }) : t("tutor.intro_your_turn") };
  })();

  return (
    <div className="ambient">
      <div className="main focus">
        <div className="study-top">
          <button className="close" onClick={() => nav(-1)} aria-label={t("common.close")}><X size={22} /></button>
          <div className="center">
            <div className="mono" style={{ color: "var(--blue)", fontSize: 15 }}>{title || (review ? t("study.review") : t("study.layer", { layer: code.toUpperCase() }))}</div>
            <div style={{ fontSize: 19 }}>{review ? t("quick_review.title") : t(layer!.nameKey)}</div>
          </div>
          <div className="right">
            <div style={{ fontSize: 19 }}>{runningPct}%</div>
            <div className="caption">{Math.min(idx + 1, queue.length)} / {queue.length}</div>
          </div>
        </div>
        <div className="topline" style={{ marginBottom: 18 }}><span style={{ width: `${phase === "done" ? 100 : (idx / Math.max(queue.length, 1)) * 100}%` }} /></div>

        {(phase === "ready" || phase === "result") && card && (
          <div className="stack" style={{ gap: 18 }}>
            <div className="tutor-note" role="status"><span className="emoji" aria-hidden>{tutorLine.emoji}</span><span>{tutorLine.text.replace(/\s*\p{Extended_Pictographic}\uFE0F?$/u, "")}</span></div>

            <div className="flash">
              <div className="flag" aria-hidden>{promptLang.flag}</div>
              <div className="prompt target-text" lang={promptLang.code}>{prompt}</div>
              {(peeked || phase === "result") && (
                <>
                  <div className="answer target-text" lang={answerLang.code}>{answerLang.flag} {expected.replace(/\//g, " / ")}</div>
                  {result?.heard && <div className="subhead">{t("study.you_said")} “{result.heard}” · {t("study.percent_match", { percent: Math.round(result.final * 100) })}</div>}
                </>
              )}
              {phase === "ready" && canListen && (
                <button className={`btn btn-soft btn-block ${mic.listening ? "" : ""}`} style={{ maxWidth: 360, marginTop: 10, borderRadius: 16 }} onClick={mic.listening ? mic.stop : () => { stopTutor(); mic.start(); }}>
                  <Mic size={20} color={mic.listening ? "var(--error)" : undefined} /> {mic.listening ? t("study.recording_tap_to_stop") : t("study.speak_now")}
                </button>
              )}
              {phase === "result" && !result?.mastered && (
                <button className="btn btn-soft btn-block" style={{ maxWidth: 360, marginTop: 10, borderRadius: 16 }} onClick={() => setPhase("ready")}>
                  <Mic size={20} /> {t("common.try_again")}
                </button>
              )}
            </div>

            {phase === "ready" && (
              <div className="stack" style={{ gap: 10 }}>
                {mic.error && <div className="notice">{t(mic.error)}</div>}
                <form onSubmit={submitTyped} className="row">
                  <input className="text-input" placeholder={t("web.or_type_it")} value={typed} onChange={(e) => setTyped(e.target.value)} lang={answerLang.code} aria-label={t("study.answer")} />
                  <button className="btn btn-primary" type="submit" disabled={!typed.trim()}>{t("study.next")}</button>
                </form>
                <div className="row" style={{ justifyContent: "center", gap: 20 }}>
                  {!peeked && <button className="link-btn" onClick={() => setPeeked(true)}>{t("study.show_answer")}</button>}
                  <button className="link-btn" style={{ color: "var(--muted)" }} onClick={() => { setResult({ heard: "", final: 0, mastered: false, grade: { key: "tutor.grade.lets_practice", xp: 0, tone: "practice" }, spoken: false }); setPeeked(true); setPhase("result"); }}>{t("onboarding.skip")}</button>
                </div>
              </div>
            )}

            {phase === "result" && result && (
              <div className="stack" style={{ gap: 14 }}>
                {result.heard && <div className={`grade ${result.grade.tone}`}><strong>{t(result.grade.key)}</strong></div>}
                <div className="subhead" style={{ textAlign: "center" }}>{t("study.how_feel")}</div>
                <div className="ease">
                  <button className="hard" onClick={() => selfGrade("hard")}><span className="dot"><X size={18} strokeWidth={3} /></span>{t("study.hard")}</button>
                  <button className="good" onClick={() => selfGrade("good")}><span className="dot"><Check size={18} strokeWidth={3} /></span>{t("study.good")}</button>
                  <button className="easy" onClick={() => selfGrade("easy")}><span className="dot"><Star size={30} fill="currentColor" /></span>{t("study.easy")}</button>
                </div>
                <button className="btn btn-sand btn-block" onClick={() => say(expected, answerLang.tts, true)}><RotateCcw size={20} /> {t("study.listen_again")}</button>
              </div>
            )}

            <div className="xp-foot"><Zap size={20} fill="currentColor" /> {t("study.session_xp", { xp })}</div>
          </div>
        )}

        {phase === "summary" && (
          <div className="card stack" style={{ textAlign: "center", padding: 28 }}>
            <div className="eyebrow">{t("study.main_phase_done")}</div>
            <h2 className="display">{t("study.main_phase_score", { correct: firstPassCorrect, total: deck.length, percent: pct })}</h2>
            {reviewQueue.length > 0 && <p className="subhead" style={{ margin: 0 }}>{t("study.main_phase_review_hint", { count: reviewQueue.length })}</p>}
            {reviewQueue.length > 0 ? (
              <button className="btn btn-primary btn-lg" onClick={() => { setReviewing(true); setQueue(shuffle(reviewQueue)); setIdx(0); setPhase("ready"); }}>
                {t("study.review_cards_button", { count: reviewQueue.length })}
              </button>
            ) : (
              <button className="btn btn-primary btn-lg" onClick={complete}>{t("common.continue")}</button>
            )}
          </div>
        )}

        {phase === "done" && (
          <div className="card stack" style={{ textAlign: "center", padding: 28 }}>
            {!completion ? <div className="spinner" /> : (
              <>
                <div className="confetti">🎉</div>
                <h2 className="display">{t("complete.x_of_y_correct", { correct: completion.correct, reviewed: completion.reviewed })}</h2>
                {!review && <div className="xp-foot" style={{ fontSize: 20 }}><Zap size={22} fill="currentColor" /> +{completion.xp} {t("complete.xp_earned")}</div>}
                {!review && (completion.passed ? <div className="headline" style={{ color: "var(--success)" }}>☕ {t("complete.cafe_unlocked")}</div> : <p className="subhead" style={{ margin: 0 }}>{t("web.need_90")}</p>)}
                <div className="stack" style={{ gap: 10 }}>
                  {completion.passed && !d.progressOf(code).lessonCompleted && <Link className="btn btn-gold btn-lg" to={`/lesson/${code}`}>{t("tutor.lesson.title")}</Link>}
                  {completion.passed && <Link className="btn btn-primary btn-lg" to={`/cafe?layer=${code}`}>{t("complete.practice_cafe")}</Link>}
                  {nextOpen && !review && <Link className="btn btn-ghost" to={`/study/${nextCode}`}>{t("complete.continue_to_next_deck")}</Link>}
                  {!review && <button className="btn btn-ghost" onClick={restart}>{t("complete.review_deck_again")}</button>}
                  <Link className="btn btn-ghost" to={review ? "/hub" : "/decks"}>{review ? t("common.done") : t("complete.back_to_decks")}</Link>
                </div>
              </>
            )}
          </div>
        )}
      </div>
    </div>
  );
}
