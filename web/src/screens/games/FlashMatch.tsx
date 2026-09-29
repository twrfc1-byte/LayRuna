import { useRef, useState } from "react";
import { Volume2 } from "lucide-react";
import { useStore } from "../../lib/store";
import { useT } from "../../lib/i18n";
import { first, shuffle, useGameVocab, type GameCard } from "./useGameVocab";
import { GameFrame, LevelSelect, ResultCard, VocabGate } from "../../components/games/GameUI";
import { useFinishGame, useGameSpeech, useMissRecorder, type GameResult } from "../../components/games/hooks";
import { pairsCount } from "../../components/games/progress";

interface Tile { key: string; card: GameCard; side: "base" | "target"; text: string }

const partnerKey = (k: string) => (k.endsWith("-b") ? k.slice(0, -2) + "-t" : k.slice(0, -2) + "-b");

// Memory grid (FlashMatchGameView): pairs grow with the level, stars reward
// move efficiency. A pair counts as "missed" when the learner had already seen
// both halves but still paired one with the wrong meaning.
export default function FlashMatch() {
  const t = useT();
  const { state } = useStore();
  const vocab = useGameVocab();
  const speak = useGameSpeech();
  const { miss, reset } = useMissRecorder();
  const finish = useFinishGame("flash_match");

  const [level, setLevel] = useState<number | null>(null);
  const [tiles, setTiles] = useState<Tile[]>([]);
  const [open, setOpen] = useState<string[]>([]);
  const [matched, setMatched] = useState<Set<string>>(new Set());
  const [moves, setMoves] = useState(0);
  const [lastMatch, setLastMatch] = useState<GameCard | null>(null);
  const [result, setResult] = useState<GameResult | null>(null);
  const [missed, setMissed] = useState<GameCard[]>([]);
  const seen = useRef(new Set<string>());
  const busy = useRef(false);

  const pairs = tiles.length / 2;

  const start = (lv: number) => {
    const chosen = shuffle(vocab ?? []).slice(0, pairsCount(lv));
    setTiles(shuffle(chosen.flatMap((c) => [
      { key: `${c.id}-b`, card: c, side: "base" as const, text: c.front },
      { key: `${c.id}-t`, card: c, side: "target" as const, text: first(c.back) },
    ])));
    reset();
    seen.current = new Set();
    busy.current = false;
    setOpen([]); setMatched(new Set()); setMoves(0); setLastMatch(null); setResult(null); setMissed([]);
    setLevel(lv);
  };

  const flip = (tile: Tile) => {
    if (busy.current || open.includes(tile.key) || matched.has(tile.card.id)) return;
    if (open.length === 0) { setOpen([tile.key]); return; }
    const a = tiles.find((x) => x.key === open[0])!;
    const b = tile;
    setOpen([a.key, b.key]);
    const nMoves = moves + 1;
    setMoves(nMoves);
    busy.current = true;
    const isMatch = a.card.id === b.card.id;
    if (!isMatch && seen.current.has(partnerKey(a.key))) {
      // They had seen a's partner already, yet chose another meaning.
      miss(a.card);
      setMissed((m) => (m.some((c) => c.id === a.card.id) ? m : [...m, a.card]));
    }
    seen.current.add(a.key).add(b.key);
    if (isMatch) speak(first(a.card.back));
    setTimeout(() => {
      busy.current = false;
      setOpen([]);
      if (!isMatch) return;
      const nm = new Set(matched).add(a.card.id);
      setMatched(nm);
      setLastMatch(a.card);
      if (nm.size === pairs) {
        const efficiency = pairs / nMoves;
        const stars = efficiency >= 0.8 ? 3 : efficiency >= 0.5 ? 2 : efficiency >= 0.3 ? 1 : 0;
        const score = Math.max(10, 100 + pairs * 10 - Math.max(0, nMoves - pairs) * 5);
        setResult(finish(level ?? 1, stars, score));
      }
    }, isMatch ? 450 : 1000);
  };

  return (
    <GameFrame
      game="flash_match"
      progress={level && pairs ? matched.size / pairs : 0}
      badge={level ? <span className="level-badge">{t("games.moves")}: {moves}</span> : undefined}
    >
      <VocabGate vocab={vocab} min={6}>
        {level === null ? (
          <LevelSelect game="flash_match" intro={t("flash_match.description")} info={(lv) => t("games.pairs_to_match", { pairs: Math.min(pairsCount(lv), vocab?.length ?? 0) })} onStart={start} />
        ) : result ? (
          <ResultCard
            game="flash_match"
            result={result}
            detail={<>{t("games.moves")}: {moves} · {t("games.perfect_moves", { moves: pairs })}</>}
            missed={missed}
            onReplay={() => start(level)}
            onLevel={start}
            onLevels={() => setLevel(null)}
          />
        ) : (
          <div className="stack">
            <div className="row between">
              <span className="caption">{t("games.level", { level })} · {t("games.pairs_to_match", { pairs })}</span>
              <span className="caption">{t("games.matches")}: {matched.size}/{pairs}</span>
            </div>
            <div className="memory-grid" role="group" aria-label={t("games.match_pairs")}>
              {tiles.map((tile, i) => {
                const up = open.includes(tile.key);
                const done = matched.has(tile.card.id);
                const lang = tile.side === "target" ? state.targetLang.code : state.baseLang.code;
                return (
                  <button
                    key={tile.key}
                    className={`tile ${done ? "done" : up ? "up" : ""}`}
                    onClick={() => flip(tile)}
                    aria-disabled={done}
                    aria-label={up || done ? tile.text : t("web.games.card_face_down", { n: i + 1 })}
                    lang={up || done ? lang : undefined}
                    style={{ overflowWrap: "anywhere", lineHeight: 1.2, fontSize: tile.text.length > 18 ? 13 : 15 }}
                  >
                    {up || done ? tile.text : "?"}
                  </button>
                );
              })}
            </div>
            {lastMatch && (
              <div className="success-banner row" role="status" aria-live="polite" style={{ justifyContent: "space-between" }}>
                <span>✓ <b lang={state.targetLang.code}>{first(lastMatch.back)}</b> = <span lang={state.baseLang.code}>{lastMatch.front}</span></span>
                <button className="btn btn-ghost" style={{ minWidth: 44, minHeight: 44, padding: 8 }} onClick={() => speak(first(lastMatch.back))} aria-label={`${t("study.listen")}: ${first(lastMatch.back)}`}>
                  <Volume2 size={20} aria-hidden />
                </button>
              </div>
            )}
          </div>
        )}
      </VocabGate>
    </GameFrame>
  );
}
