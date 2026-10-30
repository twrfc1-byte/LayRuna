import { useEffect, useState } from "react";
import { loadCards, type Card } from "./supabase";
import { useStore } from "./store";

export type { Card };

/** Cards for one layer in the current language pair (DeckRepository.fetchCards). */
export function useLayerCards(code: string | null) {
  const { state } = useStore();
  const deck = code ? state.decks[code] : undefined;
  const [cards, setCards] = useState<Card[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    setCards(null);
    setError(null);
    if (!deck) return;
    let live = true;
    loadCards(deck.id).then((c) => live && setCards(c)).catch((e) => live && setError(e.message ?? String(e)));
    return () => { live = false; };
  }, [deck?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  return { deck, cards, error, loading: !!deck && !cards && !error, missing: !state.decksLoading && !!code && !deck };
}

export const firstForm = (s: string) => s.split(/[/|]/)[0].trim();
