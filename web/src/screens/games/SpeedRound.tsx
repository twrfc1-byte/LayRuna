import { useCallback, useEffect, useRef, useState } from "react";
import { useStore } from "../../lib/store";
import { useT } from "../../lib/i18n";
import { distractors, first, shuffle, useGameVocab, type GameCard } from "./useGameVocab";
import { GameFrame, LevelSelect, ResultCard, VocabGate } from "../../components/games/GameUI";
import { useFinishGame, useGameSpeech, useMissRecorder, type GameResult } from "../../components/games/hooks";
import { timeLimit } from "../../components/games/progress";

interface Question { card: GameCard; options: GameCard[]; reverse: boolean }

const multiplierFor = (streak: number) => (streak >= 6 ? 3 : streak >= 3 ? 2 : 1);

// Timed quiz (SpeedRoundGameView): right = +1s and a growing streak multiplier,
// wrong = −2s, the right answer is shown, and the word comes back a few
// questions later so it's practised again before the round ends.
export default function SpeedRound() {
  const t = useT();
  const { state } = useStore();
  const vocab = useGameVocab();
  const speak = useGameSpeech();
  const { miss, reset } = useMissRecorder();
  const finish = useFinishGame("speed_round");

  const [level, setLevel] = useState<number | null>(null);
  const [time, setTime] = useState(60);
  const [score, setScore] = useState(0);
  const [correct, setCorrect] = useState(0);
  const [streak, setStreak] = useState(0);
  const [bestStreak, setBestStreak] = useState(0);
  const [question, setQuestion] = useState<Question | null>(null);
  const [picked, setPicked] = useState<string | null>(null);
  const [missed, setMissed] = useState<GameCard[]>([]);
  const [recovered, setRecovered] = useState<Set<string>>(new Set());
  const [result, setResult] = useState<GameResult | null>(null);
  const queue = useRef<GameCard[]>([]);
  const limit = level ? timeLimit(level) : 60;

  const nextQuestion = useCallback((lv: number) => {
    const pool = vocab ?? [];
    if (!queue.current.length) queue.current = shuffle(pool);
    const card = queue.current.shift()!;
    const opts = distractors(card, pool, 3, lv >= 5);
    setQuestion({ card, options: shuffle([card, ...opts]), reverse: lv >= 3 && Math.random() < 0.5 });
    setPicked(null);
  }, [vocab]);

  const start = (lv: number) => {
    reset();
    queue.current = shuffle(vocab ?? []);
    setTime(timeLimit(lv)); setScore(0); setCorrect(0); setStreak(0); setBestStreak(0);
    setMissed([]); setRecovered(new Set()); setResult(null);
    setLevel(lv);
    nextQuestion(lv);
  };

  // Clock.
  useEffect(() => {
    if (!level || result) return;
    if (time <= 0) {
      const stars = correct >= 15 ? 3 : correct >= 10 ? 2 : correct >= 5 ? 1 : 0;
      setResult(finish(level, stars, score));
      return;
    }
    const id = setTimeout(() => setTime((x) => x - 1), 1000);
    return () => clearTimeout(id);
  }, [level, time, result]); // eslint-disable-line react-hooks/exhaustive-deps

  const pick = (o: GameCard) => {
    if (!question || picked || !level || result) return;
    setPicked(o.id);
    const card = question.card;
    if (o.id === card.id) {
      const s = streak + 1;
      setStreak(s);
      setBestStreak((b) => Math.max(b, s));
      setScore((x) => x + 10 * multiplierFor(s));
      setCorrect((c) => c + 1);
      setTime((x) => Math.min(limit, x + 1));
      if (missed.some((m) => m.id === card.id)) setRecovered((r) => new Set(r).add(card.id));
      setTimeout(() => nextQuestion(level), 250);
    } else {
      setStreak(0);
      setTime((x) => Math.max(0, x - 2));
      miss(card);
      setMissed((m) => (m.some((c) => c.id === card.id) ? m : [...m, card]));
      // Bring it back after two other questions.
      queue.current.splice(Math.min(2, queue.current.length), 0, card);
      speak(first(card.back));
      setTimeout(() => nextQuestion(level), 1100);
    }
  };

  // Keys 1–4 answer.
  useEffect(() => {
    if (!question || result) return;
    const on = (e: KeyboardEvent) => {
      const n = Number(e.key);
      if (n >= 1 && n <= question.options.length && !(e.target instanceof HTMLInputElement)) pick(question.options[n - 1]);
    };
    window.addEventListener("keydown", on);
    return () => window.removeEventListener("keydown", on);
  });

  const mult = multiplierFor(streak);
  const target = state.targetLang.code;
  const base = state.baseLang.code;

  return (
    <GameFrame
      game="speed_round"
      progress={level ? time / limit : 0}
      badge={level && !result ? <span className="level-badge" style={{ color: time < 10 ? "var(--error)" : undefined }} aria-live="off">{t("speed_round.seconds", { count: time })}</span> : undefined}
    >
      <VocabGate vocab={vocab} min={6}>
        {level === null ? (
          <LevelSelect game="speed_round" intro={t("games.answer_fast_get_2_stars_to_unlock_next_level")} info={(lv) => t("games.time_limit", { seconds: timeLimit(lv) })} onStart={start} />
        ) : result ? (
          <ResultCard
            game="speed_round"
            result={result}
            detail={<>{t("games.correct_count", { count: correct })} · {t("web.games.best_streak", { count: bestStreak })}{missed.length ? ` · ${t("web.games.recovered", { count: recovered.size, total: missed.length })}` : ""}</>}
            missed={missed}
            onReplay={() => start(level)}
            onLevel={start}
            onLevels={() => setLevel(null)}
          />
        ) : question && (
          <div className="stack">
            <div className="row between">
              <span className="level-badge" style={{ color: "var(--success)" }}>{t("games.score")} {score}</span>
              <span className="level-badge" style={{ color: mult > 1 ? "#ff9500" : "var(--olive)" }} aria-label={t("web.games.streak_multiplier", { count: streak, mult })}>
                🔥 {streak}{mult > 1 ? ` · ×${mult}` : ""}
              </span>
            </div>
            <div className="flash" style={{ minHeight: 150, borderColor: picked ? (picked === question.card.id ? "var(--success)" : "var(--error)") : undefined }}>
              <div className="caption">{question.reverse ? t("web.games.what_does_it_mean") : t("web.games.how_do_you_say")}</div>
              <div className="prompt" style={{ fontSize: 34 }} lang={question.reverse ? target : base}>{question.reverse ? first(question.card.back) : question.card.front}</div>
            </div>
            <div className="grid grid-2" role="group" aria-label={t("games.choose_correct_answer")}>
              {question.options.map((o, i) => {
                const state_ = !picked ? "" : o.id === question.card.id ? "correct" : o.id === picked ? "wrong" : "";
                return (
                  <button key={o.id} className={`choice ${state_}`} lang={question.reverse ? base : target} style={{ justifyContent: "center", minHeight: 64 }} onClick={() => pick(o)} disabled={!!picked}>
                    <span className="caption" aria-hidden style={{ marginRight: 4 }}>{i + 1}</span>
                    {question.reverse ? o.front : first(o.back)}
                  </button>
                );
              })}
            </div>
          </div>
        )}
      </VocabGate>
    </GameFrame>
  );
}
