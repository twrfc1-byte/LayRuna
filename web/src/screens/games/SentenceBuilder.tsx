import { useEffect, useMemo, useRef, useState } from "react";
import { ArrowRight, Eraser, Volume2 } from "lucide-react";
import { useStore } from "../../lib/store";
import { useT } from "../../lib/i18n";
import { first, shuffle, useGameVocab, type GameCard } from "./useGameVocab";
import { Feedback, GameFrame, LevelSelect, ResultCard, VocabGate, defOf } from "../../components/games/GameUI";
import { useFinishGame, useGameSpeech, useMissRecorder, type GameResult } from "../../components/games/hooks";
import { starsFromRatio } from "../../components/games/progress";

interface Tile { id: string; word: string }
interface Item { card: GameCard; words: string[]; tiles: Tile[] }

const ROUND = 6;
const MIN_CARDS = 3;
const EDGE_PUNCT = /^[\s¿¡"'«»“”‘’()（）「」『』.,;:!?。、，！？…]+|[\s¿¡"'«»“”‘’()（）「」『』.,;:!?。、，！？…]+$/g;
const norm = (w: string) => w.toLocaleLowerCase();

/** Word tiles of a real card sentence (space-separated; CJK without spaces is skipped). */
function sentenceWords(target: string): string[] {
  return first(target).split(/\s+/).map((w) => w.replace(EDGE_PUNCT, "")).filter(Boolean);
}
const extrasFor = (level: number) => (level === 1 ? 0 : level <= 4 ? 1 : 2);

// Sentence Builder: see the meaning, rebuild the target sentence from shuffled
// word tiles (plus look-alike extras at higher levels). Builds word order and
// grammar understanding from the learner's own card phrases.
export default function SentenceBuilder() {
  const t = useT();
  const { state } = useStore();
  const vocab = useGameVocab();
  const speak = useGameSpeech();
  const { miss, reset } = useMissRecorder();
  const finish = useFinishGame("sentence_builder");
  const color = defOf("sentence_builder").color;

  const eligible = useMemo(() => (vocab ?? []).map((card) => ({ card, words: sentenceWords(card.back) })).filter((x) => x.words.length >= 3 && x.words.length <= 10), [vocab]);

  const [level, setLevel] = useState<number | null>(null);
  const [items, setItems] = useState<Item[]>([]);
  const [idx, setIdx] = useState(0);
  const [placed, setPlaced] = useState<Tile[]>([]);
  const [attempts, setAttempts] = useState(0);
  const [hinted, setHinted] = useState(false);
  const [status, setStatus] = useState<null | "right" | "retry" | "revealed">(null);
  const [points, setPoints] = useState(0);
  const [missed, setMissed] = useState<GameCard[]>([]);
  const [result, setResult] = useState<GameResult | null>(null);
  const nextBtn = useRef<HTMLButtonElement>(null);

  const item = items[idx];
  const target = state.targetLang.code;
  const base = state.baseLang.code;

  const start = (lv: number) => {
    // Shorter sentences at low levels, longer ones later.
    const byLen = [...eligible].sort((a, b) => a.words.length - b.words.length);
    const half = Math.ceil(byLen.length / 2);
    const band = lv <= 2 ? byLen.slice(0, Math.max(half, ROUND)) : lv >= 6 ? byLen.slice(-Math.max(half, ROUND)) : byLen;
    const picked = shuffle(band).slice(0, ROUND);
    const allWords = [...new Set(eligible.flatMap((x) => x.words))];
    setItems(picked.map(({ card, words }, i) => {
      const own = new Set(words.map(norm));
      const extras = shuffle(allWords.filter((w) => !own.has(norm(w)))).slice(0, extrasFor(lv));
      // A capital on the first word would give the answer away (not for German nouns or "I").
      const shown = words.map((w, j) => (j === 0 && state.targetLang.code !== "de" && w !== "I" && w.slice(1) === w.slice(1).toLocaleLowerCase() ? w.charAt(0).toLocaleLowerCase() + w.slice(1) : w));
      const tiles = [...shown, ...extras].map((word, j) => ({ id: `${i}-${j}`, word }));
      // Never start in the right order.
      let mixed = shuffle(tiles);
      for (let k = 0; k < 5 && mixed.slice(0, words.length).every((x, j) => norm(x.word) === norm(words[j])); k++) mixed = shuffle(tiles);
      return { card, words, tiles: mixed };
    }));
    reset();
    setIdx(0); setPlaced([]); setAttempts(0); setHinted(false); setStatus(null); setPoints(0); setMissed([]); setResult(null);
    setLevel(lv);
  };

  useEffect(() => { if (status === "right" || status === "revealed") nextBtn.current?.focus(); }, [status]);

  const bank = item ? item.tiles.filter((x) => !placed.some((p) => p.id === x.id)) : [];
  const done = status === "right" || status === "revealed";
  const isOk = (i: number) => !!item && placed[i] && norm(placed[i].word) === norm(item.words[i] ?? "");

  const check = () => {
    if (!item || done) return;
    const right = placed.length === item.words.length && placed.every((p, i) => norm(p.word) === norm(item.words[i]));
    const a = attempts + 1;
    setAttempts(a);
    if (right) {
      setStatus("right");
      setPoints((p) => p + (a === 1 && !hinted ? 2 : 1));
      speak(first(item.card.back));
    } else if (a < 2) {
      setStatus("retry");
    } else {
      setStatus("revealed");
      miss(item.card);
      setMissed((m) => [...m, item.card]);
      speak(first(item.card.back), { slow: true });
    }
  };

  const next = () => {
    if (!level) return;
    if (idx + 1 >= items.length) {
      setResult(finish(level, starsFromRatio(points / (items.length * 2)), points * 10));
      return;
    }
    setIdx((i) => i + 1); setPlaced([]); setAttempts(0); setHinted(false); setStatus(null);
  };

  const tileStyle = (tone?: "ok" | "bad") => ({
    minHeight: 44, padding: "8px 14px", borderRadius: 12, fontSize: 18, fontWeight: 500,
    background: tone === "ok" ? "#e2f6ee" : tone === "bad" ? "#fdecec" : "white",
    border: `1.5px solid ${tone === "ok" ? "var(--success)" : tone === "bad" ? "var(--error)" : `${color}55`}`,
    color: "var(--text)",
  });

  return (
    <GameFrame
      game="sentence_builder"
      progress={level && items.length ? (idx + (done ? 1 : 0)) / items.length : 0}
      badge={level && !result ? <span className="level-badge">{t("games.question_count", { current: idx + 1, total: items.length })}</span> : undefined}
    >
      <VocabGate vocab={vocab} min={1}>
        {eligible.length < MIN_CARDS ? (
          <div className="card stack" style={{ textAlign: "center" }}>
            <div style={{ fontSize: 44 }} aria-hidden>🧩</div>
            <p style={{ margin: 0 }}>{t("web.games.sentence.not_enough")}</p>
          </div>
        ) : level === null ? (
          <LevelSelect
            game="sentence_builder"
            intro={t("web.games.sentence.intro")}
            info={(lv) => (extrasFor(lv) ? t("web.games.sentence.extra_words", { count: extrasFor(lv) }) : t("web.games.sentence.no_extras"))}
            onStart={start}
          />
        ) : result ? (
          <ResultCard
            game="sentence_builder"
            result={result}
            detail={<>{t("games.correct_count", { count: items.length - missed.length })} · {t("games.wrong_count", { count: missed.length })}</>}
            missed={missed}
            onReplay={() => start(level)}
            onLevel={start}
            onLevels={() => setLevel(null)}
          />
        ) : item && (
          <div className="stack">
            <div className="flash" style={{ minHeight: 130 }}>
              <div className="caption">{t("web.games.sentence.build")}</div>
              <div className="prompt" style={{ fontSize: 28 }} lang={base}>{item.card.front}</div>
            </div>

            {/* Answer line */}
            <div
              className="card"
              aria-label={t("web.games.sentence.your_sentence")}
              role="group"
              style={{ minHeight: 76, display: "flex", flexWrap: "wrap", gap: 8, alignItems: "center", borderStyle: "dashed", borderColor: `${color}66` }}
            >
              {placed.length === 0 && <span className="caption">{t("web.games.sentence.tap_words")}</span>}
              {(status === "revealed" ? item.words.map((word, i) => ({ id: `r${i}`, word })) : placed).map((p, i) => (
                <button
                  key={p.id}
                  lang={target}
                  disabled={done}
                  onClick={() => { setPlaced((xs) => xs.filter((x) => x.id !== p.id)); if (status === "retry") setStatus(null); }}
                  aria-label={t("web.games.sentence.remove_word", { word: p.word })}
                  style={tileStyle(status === "retry" ? (isOk(i) ? "ok" : "bad") : done ? "ok" : undefined)}
                >
                  {p.word}
                </button>
              ))}
            </div>

            {/* Word bank */}
            {!done && (
              <div role="group" aria-label={t("web.games.sentence.word_bank")} style={{ display: "flex", flexWrap: "wrap", gap: 8, justifyContent: "center" }}>
                {bank.map((x) => (
                  <button key={x.id} lang={target} onClick={() => { setPlaced((xs) => [...xs, x]); if (status === "retry") setStatus(null); }} aria-label={t("web.games.sentence.add_word", { word: x.word })} style={tileStyle()}>
                    {x.word}
                  </button>
                ))}
              </div>
            )}

            {status === "retry" && <Feedback tone="info">{t("web.games.sentence.almost")}</Feedback>}
            {status === "right" && (
              <Feedback tone="ok">
                <div style={{ fontWeight: 600 }}>{t("games.correct")}</div>
                <div lang={target}>{first(item.card.back)}</div>
              </Feedback>
            )}
            {status === "revealed" && (
              <Feedback tone="bad">
                <div style={{ fontWeight: 600 }}>{t("web.games.sentence.correct_order")}</div>
                <div lang={target} style={{ fontSize: 20 }}>{first(item.card.back)}</div>
              </Feedback>
            )}

            {!done ? (
              <div className="row" style={{ justifyContent: "center", flexWrap: "wrap" }}>
                <button className="btn btn-ghost" disabled={!placed.length} onClick={() => { setPlaced([]); setStatus(null); }}><Eraser size={18} aria-hidden /> {t("common.clear")}</button>
                <button className="btn btn-ghost" onClick={() => { setHinted(true); speak(first(item.card.back), { slow: true }); }} aria-label={t("web.games.sentence.hint_listen")}>
                  <Volume2 size={18} aria-hidden /> {t("web.games.hint")}
                </button>
                <button className="btn btn-primary" style={{ background: color, boxShadow: "none" }} disabled={placed.length < item.words.length} onClick={check}>{t("games.story_quiz_check")}</button>
              </div>
            ) : (
              <div className="row" style={{ justifyContent: "center" }}>
                <button className="btn btn-ghost" onClick={() => speak(first(item.card.back))}><Volume2 size={18} aria-hidden /> {t("study.listen_again")}</button>
                <button ref={nextBtn} className="btn btn-primary" onClick={next}>{t("common.next")} <ArrowRight size={18} aria-hidden /></button>
              </div>
            )}
            {!done && hinted && <p className="caption" style={{ textAlign: "center", margin: 0 }}>{t("web.games.hint_cost")}</p>}
          </div>
        )}
      </VocabGate>
    </GameFrame>
  );
}
