import { useEffect, useState } from "react";
import { LAYERS } from "../../data/curriculum";
import { firstForm } from "../../lib/cards";
import { derive } from "../../lib/derived";
import { useStore } from "../../lib/store";
import { loadCards, type Card, type DeckRef } from "../../lib/supabase";

/** A vocabulary card plus the layer it came from (for card_memory rows). */
export interface GameCard extends Card { layer_code: string }

const norm = (s: string) => firstForm(s).toLowerCase().replace(/[\s¿¡?!.,;:。、！？「」"'«»]+/g, " ").trim();

/**
 * Words from the learner's unlocked layers in the current pair (GameEngine
 * cumulative layers), tagged with their layer code. `null` while loading.
 */
export function useGameVocab(max = 160): GameCard[] | null {
  const { state } = useStore();
  const d = derive(state);
  const codes = LAYERS.filter((l) => !d.lock(l.code) && d.available(l.code)).map((l) => l.code);
  const refs = (codes.length ? codes : ["1a"]).slice(-8).map((c) => state.decks[c]).filter(Boolean) as DeckRef[];
  const key = refs.map((r) => r.id).join(",");
  const [cards, setCards] = useState<GameCard[] | null>(null);

  useEffect(() => {
    if (!refs.length) { setCards(state.decksLoading ? null : []); return; }
    let live = true;
    setCards(null);
    Promise.all(refs.map((r) => loadCards(r.id).then((cs) => cs.map((c) => ({ ...c, layer_code: r.layer_code }))).catch(() => [] as GameCard[])))
      .then((all) => {
        if (!live) return;
        // One card per target phrase so a question never has two right answers.
        const seen = new Set<string>();
        const out = all.flat().filter((c) => {
          const k = norm(c.back);
          if (!k || !c.front.trim() || seen.has(k)) return false;
          seen.add(k);
          return true;
        });
        setCards(out.slice(-max));
      });
    return () => { live = false; };
  }, [key, state.decksLoading]); // eslint-disable-line react-hooks/exhaustive-deps

  return cards;
}

/** Fisher–Yates shuffle (returns a copy). */
export function shuffle<T>(xs: T[]): T[] {
  const a = [...xs];
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

export const first = firstForm;

/**
 * Up to `n` wrong options for `card`: never the same meaning or the same
 * target text. At `hard`, prefer look-alikes (similar length / same first letter)
 * so the learner has to really understand, not just eliminate.
 */
export function distractors(card: GameCard, pool: GameCard[], n: number, hard = false): GameCard[] {
  const t = norm(card.back);
  const f = norm(card.front);
  const others = pool.filter((c) => c.id !== card.id && norm(c.back) !== t && norm(c.front) !== f);
  if (!hard) return shuffle(others).slice(0, n);
  const target = first(card.back);
  const score = (c: GameCard) => {
    const o = first(c.back);
    return Math.abs(o.length - target.length) + (o[0]?.toLowerCase() === target[0]?.toLowerCase() ? -3 : 0) + Math.random() * 2;
  };
  return [...others].sort((a, b) => score(a) - score(b)).slice(0, n);
}
