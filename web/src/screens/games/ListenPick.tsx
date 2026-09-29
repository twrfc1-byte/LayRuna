import { useEffect, useRef, useState } from "react";
import { ArrowRight, Play, RotateCcw, Snail, Volume2 } from "lucide-react";
import { useStore } from "../../lib/store";
import { useT } from "../../lib/i18n";
import { distractors, first, shuffle, useGameVocab, type GameCard } from "./useGameVocab";
import { Feedback, GameFrame, LevelSelect, ResultCard, VocabGate } from "../../components/games/GameUI";
import { useFinishGame, useGameSpeech, useMissRecorder, type GameResult } from "../../components/games/hooks";
import { starsFromRatio } from "../../components/games/progress";
import { TUTORS } from "../../data/content";

type Mode = "hear" | "choose";
interface Question { card: GameCard; options: GameCard[]; mode: Mode }

const ROUND = 10;
/** Level 1: hear → meaning. 2–3: alternate. 4+: mostly meaning → pick the sound, with look-alike options. */
const modeFor = (level: number, i: number): Mode => (level === 1 ? "hear" : level <= 3 ? (i % 2 ? "choose" : "hear") : Math.random() < 0.7 ? "choose" : "hear");

// Listening (ListeningGameView): the tutor says a word or phrase and the
// learner picks the meaning; from level 2 it also runs the other way round.
export default function ListenPick() {
  const t = useT();
  const { state } = useStore();
  const vocab = useGameVocab();
  const speak = useGameSpeech();
  const { miss, reset } = useMissRecorder();
  const finish = useFinishGame("listen_pick");

  const [level, setLevel] = useState<number | null>(null);
  const [questions, setQuestions] = useState<Question[]>([]);
  const [idx, setIdx] = useState(0);
  const [picked, setPicked] = useState<string | null>(null);
  const [correct, setCorrect] = useState(0);
  const [slow, setSlow] = useState(false);
  const [missed, setMissed] = useState<GameCard[]>([]);
  const [result, setResult] = useState<GameResult | null>(null);
  const nextBtn = useRef<HTMLButtonElement>(null);

  const q = questions[idx];
  const target = state.targetLang.code;
  const base = state.baseLang.code;

  const start = (lv: number) => {
    const pool = vocab ?? [];
    const cards = shuffle(pool).slice(0, Math.min(ROUND, pool.length));
    setQuestions(cards.map((card, i) => ({ card, mode: modeFor(lv, i), options: shuffle([card, ...distractors(card, pool, 3, lv >= 4)]) })));
    reset();
    setIdx(0); setPicked(null); setCorrect(0); setSlow(false); setMissed([]); setResult(null);
    setLevel(lv);
  };

  // Say the word when a "hear" question appears.
  useEffect(() => {
    if (!q || result || q.mode !== "hear") return;
    const id = setTimeout(() => speak(first(q.card.back), { slow }), 300);
    return () => clearTimeout(id);
  }, [q, result]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { if (picked) nextBtn.current?.focus(); }, [picked]);

  const answer = (o: GameCard) => {
    if (!q || picked) return;
    setPicked(o.id);
    if (o.id === q.card.id) {
      setCorrect((c) => c + 1);
      setSlow(false);
      if (q.mode === "choose") speak(first(q.card.back));
    } else {
      miss(q.card);
      setMissed((m) => [...m, q.card]);
      setSlow(true);
      speak(first(q.card.back), { slow: true });
    }
  };

  const next = () => {
    if (!level) return;
    if (idx + 1 >= questions.length) {
      const ratio = correct / questions.length;
      setResult(finish(level, starsFromRatio(ratio), correct * 10));
      return;
    }
    setIdx((i) => i + 1);
    setPicked(null);
  };

  const isRight = picked === q?.card.id;

  return (
    <GameFrame
      game="listen_pick"
      progress={level && questions.length ? (idx + (picked ? 1 : 0)) / questions.length : 0}
      badge={level && !result ? <span className="level-badge">{t("listening.question_of", { current: idx + 1, total: questions.length })}</span> : undefined}
    >
      <VocabGate vocab={vocab} min={4}>
        {level === null ? (
          <LevelSelect
            game="listen_pick"
            intro={t("games.listen_to_tutor", { tutor: TUTORS.find((x) => x.id === state.tutorId)?.name ?? TUTORS[0].name })}
            info={(lv) => (lv === 1 ? t("web.games.listen.mode_hear") : lv <= 3 ? t("web.games.listen.mode_mixed") : t("web.games.listen.mode_reverse"))}
            onStart={start}
          />
        ) : result ? (
          <ResultCard
            game="listen_pick"
            result={result}
            detail={<>{t("games.correct_count", { count: correct })} · {t("games.wrong_count", { count: missed.length })}</>}
            missed={missed}
            onReplay={() => start(level)}
            onLevel={start}
            onLevels={() => setLevel(null)}
          />
        ) : q && (
          <div className="stack">
            {q.mode === "hear" ? (
              <div className="flash" style={{ minHeight: 180 }}>
                <div className="caption">{t("web.games.listen.pick_meaning")}</div>
                <div className="row" style={{ justifyContent: "center" }}>
                  <button className="mic" onClick={() => speak(first(q.card.back), { slow })} aria-label={t("study.listen_again")}>
                    <Volume2 size={36} aria-hidden />
                  </button>
                  <button className="btn btn-ghost" style={{ minHeight: 44 }} onClick={() => speak(first(q.card.back), { slow: true })} aria-label={t("web.games.listen.slower")}>
                    <Snail size={20} aria-hidden /> {t("web.games.listen.slower")}
                  </button>
                </div>
                {picked && <div className="answer" lang={target}>{first(q.card.back)}</div>}
              </div>
            ) : (
              <div className="flash" style={{ minHeight: 150 }}>
                <div className="caption">{t("web.games.listen.pick_sound")}</div>
                <div className="prompt" style={{ fontSize: 32 }} lang={base}>{q.card.front}</div>
              </div>
            )}

            <div className="grid grid-2" role="group" aria-label={t("games.choose_correct_answer")}>
              {q.options.map((o, i) => {
                const cls = !picked ? "" : o.id === q.card.id ? "correct" : o.id === picked ? "wrong" : "";
                if (q.mode === "hear")
                  return (
                    <button key={o.id} className={`choice ${cls}`} lang={base} style={{ justifyContent: "center", minHeight: 64 }} disabled={!!picked} onClick={() => answer(o)}>
                      {o.front}
                    </button>
                  );
                return (
                  <div key={o.id} className={`choice ${cls}`} style={{ padding: 8, gap: 8 }}>
                    <button className="btn btn-ghost" style={{ minWidth: 48, minHeight: 48, padding: 8 }} onClick={() => speak(first(o.back), { slow })} aria-label={t("web.games.listen.play_option", { n: i + 1 })}>
                      <Play size={20} aria-hidden />
                    </button>
                    <span style={{ flex: 1, minWidth: 0 }}>
                      {picked ? <span lang={target} style={{ fontWeight: 600 }}>{first(o.back)}</span> : <span className="caption">{t("web.games.listen.option", { n: i + 1 })}</span>}
                    </span>
                    {!picked && (
                      <button className="btn btn-primary" style={{ minHeight: 44, padding: "8px 14px" }} onClick={() => answer(o)} aria-label={t("web.games.listen.choose_option", { n: i + 1 })}>
                        {t("common.select")}
                      </button>
                    )}
                  </div>
                );
              })}
            </div>

            {picked && (
              <>
                <Feedback tone={isRight ? "ok" : "bad"}>
                  <div style={{ fontWeight: 600 }}>{isRight ? t("games.correct") : t("web.games.not_quite")}</div>
                  <div><b lang={target}>{first(q.card.back)}</b> = <span lang={base}>{q.card.front}</span></div>
                  {!isRight && <div className="caption" style={{ marginTop: 4 }}>{t("web.games.listen.slowed")}</div>}
                </Feedback>
                <div className="row" style={{ justifyContent: "center" }}>
                  <button className="btn btn-ghost" onClick={() => speak(first(q.card.back), { slow: true })}><RotateCcw size={18} aria-hidden /> {t("study.listen_again")}</button>
                  <button ref={nextBtn} className="btn btn-primary" onClick={next}>{t("common.next")} <ArrowRight size={18} aria-hidden /></button>
                </div>
              </>
            )}
          </div>
        )}
      </VocabGate>
    </GameFrame>
  );
}
