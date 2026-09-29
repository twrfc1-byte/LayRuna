import { useEffect, useRef, useState, type FormEvent } from "react";
import { ArrowRight, Eye, Lightbulb, Mic, Square, Volume2 } from "lucide-react";
import { useStore } from "../../lib/store";
import { useT } from "../../lib/i18n";
import { canListen, useListener, type Heard } from "../../lib/speech";
import { wordMatchScore } from "../../lib/rules";
import { first, shuffle, useGameVocab, type GameCard } from "./useGameVocab";
import { Feedback, GameFrame, LevelSelect, ResultCard, VocabGate, defOf } from "../../components/games/GameUI";
import { useFinishGame, useGameSpeech, useMissRecorder, type GameResult } from "../../components/games/hooks";
import { starsFromRatio } from "../../components/games/progress";

const ROUND = 8;
const HAN_KANA = /[぀-ヿ㐀-鿿]/;
const wordCount = (s: string) => first(s).split(/\s+/).filter(Boolean).length;
const passFor = (level: number) => (level === 1 ? 0.7 : 0.8);

/** First-letter hint: "¿C···· e····?" (or the first character for CJK phrases). */
function hintOf(target: string) {
  const s = first(target);
  if (HAN_KANA.test(s) && !/\s/.test(s)) return s.slice(0, 1) + " …";
  return s.split(/\s+/).map((w) => w.replace(/(\p{L})(\p{L}*)/u, (_, a: string, rest: string) => a + "·".repeat(rest.length))).join(" ");
}

type Status = null | "right" | "retry" | "revealed";

// Say It!: see the meaning, say it in the target language. Recall + speaking
// in one step; hints after a miss keep it encouraging.
export default function SayIt() {
  const t = useT();
  const { state } = useStore();
  const vocab = useGameVocab();
  const speak = useGameSpeech();
  const { miss, reset } = useMissRecorder();
  const finish = useFinishGame("say_it");
  const color = defOf("say_it").color;

  const [level, setLevel] = useState<number | null>(null);
  const [cards, setCards] = useState<GameCard[]>([]);
  const [idx, setIdx] = useState(0);
  const [attempts, setAttempts] = useState(0);
  const [heard, setHeard] = useState<string | null>(null);
  const [typed, setTyped] = useState("");
  const [status, setStatus] = useState<Status>(null);
  const [points, setPoints] = useState(0);
  const [missed, setMissed] = useState<GameCard[]>([]);
  const [result, setResult] = useState<GameResult | null>(null);
  const [typing, setTyping] = useState(!canListen);
  const nextBtn = useRef<HTMLButtonElement>(null);

  const card = cards[idx];
  const target = state.targetLang.code;
  const base = state.baseLang.code;
  const done = status === "right" || status === "revealed";

  const evaluate = (h: Heard, spoke: boolean) => {
    if (!card || done || !level) return;
    setHeard(h.text);
    const score = wordMatchScore(card.back, h.text);
    const a = attempts + 1;
    setAttempts(a);
    if (score >= passFor(level)) {
      setStatus("right");
      setPoints((p) => p + (a === 1 ? 2 : 1));
      speak(first(card.back));
    } else if (a < 2) {
      setStatus("retry");
    } else {
      setStatus("revealed");
      miss(card, score, spoke);
      setMissed((m) => [...m, card]);
      speak(first(card.back), { slow: true });
    }
  };

  const mic = useListener(state.targetLang.tts, (h) => evaluate(h, true));

  const start = (lv: number) => {
    const pool = vocab ?? [];
    const short = pool.filter((c) => wordCount(c.back) <= 2);
    const long = pool.filter((c) => wordCount(c.back) >= 3);
    const band = lv <= 2 && short.length >= ROUND ? short : lv >= 6 && long.length >= ROUND ? long : pool;
    setCards(shuffle(band).slice(0, ROUND));
    reset();
    setIdx(0); setAttempts(0); setHeard(null); setTyped(""); setStatus(null); setPoints(0); setMissed([]); setResult(null);
    setLevel(lv);
  };

  useEffect(() => { if (done) nextBtn.current?.focus(); }, [done]);

  const submitTyped = (e: FormEvent) => {
    e.preventDefault();
    if (typed.trim()) evaluate({ text: typed, confidence: 1 }, false);
  };

  const reveal = () => {
    if (!card || done) return;
    setStatus("revealed");
    miss(card);
    setMissed((m) => [...m, card]);
    speak(first(card.back), { slow: true });
  };

  const next = () => {
    if (!level) return;
    if (idx + 1 >= cards.length) {
      setResult(finish(level, starsFromRatio(points / (cards.length * 2)), points * 10));
      return;
    }
    setIdx((i) => i + 1); setAttempts(0); setHeard(null); setTyped(""); setStatus(null);
  };

  return (
    <GameFrame
      game="say_it"
      progress={level && cards.length ? (idx + (done ? 1 : 0)) / cards.length : 0}
      badge={level && !result ? <span className="level-badge">{t("games.question_count", { current: idx + 1, total: cards.length })}</span> : undefined}
    >
      <VocabGate vocab={vocab} min={4}>
        {level === null ? (
          <LevelSelect
            game="say_it"
            intro={t("web.games.say_it.intro")}
            info={(lv) => (lv <= 2 ? t("web.games.say_it.level_short") : lv >= 6 ? t("web.games.say_it.level_long") : t("web.games.say_it.level_mixed"))}
            onStart={start}
          />
        ) : result ? (
          <ResultCard
            game="say_it"
            result={result}
            detail={<>{t("games.correct_count", { count: cards.length - missed.length })} · {t("games.wrong_count", { count: missed.length })}</>}
            missed={missed}
            onReplay={() => start(level)}
            onLevel={start}
            onLevels={() => setLevel(null)}
          />
        ) : card && (
          <div className="stack">
            <div className="flash" style={{ minHeight: 160 }}>
              <div className="caption">{t("web.games.say_it.prompt")}</div>
              <div className="prompt" style={{ fontSize: 32 }} lang={base}>{card.front}</div>
              {status === "retry" && (
                <div aria-live="polite">
                  <div className="caption"><Lightbulb size={14} aria-hidden /> {t("web.games.hint")}</div>
                  <div className="answer" style={{ fontSize: 26, letterSpacing: "0.04em" }} lang={target}>{hintOf(card.back)}</div>
                </div>
              )}
              {done && <div className="answer" lang={target}>{first(card.back)}</div>}
            </div>

            {!done && (
              <div className="stack" style={{ alignItems: "center" }}>
                {!typing && (
                  <>
                    <button
                      className={`mic ${mic.listening ? "on" : ""}`}
                      style={mic.listening ? undefined : { background: color }}
                      onClick={() => (mic.listening ? mic.stop() : mic.start())}
                      aria-label={mic.listening ? t("study.recording_tap_to_stop") : t("games.tap_to_speak")}
                      aria-pressed={mic.listening}
                    >
                      {mic.listening ? <Square size={30} aria-hidden /> : <Mic size={34} aria-hidden />}
                    </button>
                    <div className="caption">{mic.listening ? t("tutor.listening") : t("games.tap_to_speak")}</div>
                  </>
                )}
                {mic.error && <div className="notice">{t(mic.error)}</div>}
                {typing ? (
                  <form onSubmit={submitTyped} className="row" style={{ width: "100%" }}>
                    <input
                      className="text-input"
                      lang={target}
                      value={typed}
                      onChange={(e) => setTyped(e.target.value)}
                      placeholder={t("web.games.say_it.type_placeholder")}
                      aria-label={t("web.games.say_it.type_placeholder")}
                      autoComplete="off"
                      autoCapitalize="off"
                      spellCheck={false}
                    />
                    <button className="btn btn-primary" type="submit" disabled={!typed.trim()}>{t("games.story_quiz_check")}</button>
                  </form>
                ) : null}
                <div className="row" style={{ justifyContent: "center", flexWrap: "wrap" }}>
                  {canListen && (
                    <button className="btn btn-ghost" onClick={() => setTyping((x) => !x)}>
                      {typing ? <><Mic size={18} aria-hidden /> {t("games.tap_to_speak")}</> : t("web.games.say_it.type_instead")}
                    </button>
                  )}
                  <button className="btn btn-ghost" onClick={reveal}><Eye size={18} aria-hidden /> {t("web.games.show_answer")}</button>
                </div>
              </div>
            )}

            {heard !== null && <p className="caption" style={{ textAlign: "center", margin: 0 }}>{t("games.you_said", { text: heard })}</p>}
            {status === "retry" && <Feedback tone="info">{t("web.games.say_it.try_again")}</Feedback>}
            {status === "right" && <Feedback tone="ok"><b>{t("games.correct")}</b></Feedback>}
            {status === "revealed" && <Feedback tone="bad">{t("web.games.say_it.listen_repeat")}</Feedback>}

            {done && (
              <div className="row" style={{ justifyContent: "center" }}>
                <button className="btn btn-ghost" onClick={() => speak(first(card.back))}><Volume2 size={18} aria-hidden /> {t("study.listen_again")}</button>
                <button ref={nextBtn} className="btn btn-primary" onClick={next}>{t("common.next")} <ArrowRight size={18} aria-hidden /></button>
              </div>
            )}
          </div>
        )}
      </VocabGate>
    </GameFrame>
  );
}
