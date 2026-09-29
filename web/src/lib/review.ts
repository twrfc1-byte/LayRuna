// Smart review queue: spaced repetition from card_memory (the review history both
// iOS and web write). Each card's next review is scheduled from its recent streak
// of mastered reviews; misses and "hard" bring it back the same day.
import { useEffect, useState } from "react";
import { supabase, loadCardMemory, type Card, type CardMemoryRow } from "./supabase";
import { useStore } from "./store";

const DAY = 86_400_000;
/** Days until next review after N consecutive mastered reviews. */
const INTERVALS = [0, 1, 3, 7, 14, 30, 60];

export interface DueCard extends Card { layer_code: string; overdueDays: number; streak: number }

export function scheduleFromHistory(rows: CardMemoryRow[], now = Date.now()): DueCard[] {
  const byCard = new Map<string, CardMemoryRow[]>();
  for (const r of rows) (byCard.get(r.card_id) ?? byCard.set(r.card_id, []).get(r.card_id)!).push(r); // rows arrive newest first
  const due: DueCard[] = [];
  for (const [id, hist] of byCard) {
    const latest = hist[0];
    let streak = 0;
    for (const r of hist) { if (r.is_mastered && r.user_perceived_ease !== "hard") streak++; else break; }
    let days = INTERVALS[Math.min(streak, INTERVALS.length - 1)];
    if (latest.user_perceived_ease === "easy" && streak > 0) days = Math.round(days * 1.5);
    const dueAt = new Date(latest.timestamp).getTime() + days * DAY;
    if (dueAt <= now) {
      due.push({ id, front: latest.base_phrase, back: latest.target_phrase, layer_code: latest.layer_code, overdueDays: (now - dueAt) / DAY, streak });
    }
  }
  // Weakest first (lowest streak), then most overdue.
  return due.sort((a, b) => a.streak - b.streak || b.overdueDays - a.overdueDays);
}

/** Keep only cards from the current language pair (card_memory has no language column). */
async function inCurrentPair(cards: DueCard[], deckIds: string[]): Promise<DueCard[]> {
  if (!cards.length || !deckIds.length) return [];
  const keep = new Set<string>();
  const ids = cards.map((c) => c.id);
  for (let i = 0; i < ids.length; i += 150) {
    const { data } = await supabase.from("cards").select("id").in("id", ids.slice(i, i + 150)).in("deck_id", deckIds);
    for (const r of data ?? []) keep.add(r.id as string);
  }
  return cards.filter((c) => keep.has(c.id));
}

/** Due cards for the signed-in learner in the current language pair. */
export function useReviewQueue(max = 20) {
  const { state } = useStore();
  const [cards, setCards] = useState<DueCard[] | null>(null);
  const [total, setTotal] = useState(0);
  const deckIds = Object.values(state.decks).map((d) => d.id);
  const key = `${state.userId}|${deckIds.length}|${state.targetLang.code}|${state.sessions.length}`;

  useEffect(() => {
    if (!state.userId || state.userId === "preview" || !deckIds.length) { setCards([]); setTotal(0); return; }
    let live = true;
    (async () => {
      const history = await loadCardMemory(state.userId!);
      const due = await inCurrentPair(scheduleFromHistory(history), deckIds);
      if (!live) return;
      setTotal(due.length);
      setCards(due.slice(0, max));
    })();
    return () => { live = false; };
  }, [key]); // eslint-disable-line react-hooks/exhaustive-deps

  return { cards, total, loading: cards === null };
}
