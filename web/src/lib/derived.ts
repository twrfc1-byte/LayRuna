import { LAYERS } from "../data/curriculum";
import { deckOpen, fluencyLevel, fluencyScore, levelFromXP, lockReason, placementNumber, emptyProgress } from "./rules";
import type { AppState } from "./store";

export function derive(s: AppState) {
  const progressOf = (code: string) => s.layers[code] ?? emptyProgress();
  const lock = (code: string) => lockReason(code, s.layers, s.placement);
  const available = (code: string) => !!s.decks[code];
  const unlocked = LAYERS.filter((l) => !lock(l.code));
  const next = unlocked.find((l) => progressOf(l.code).progress < 0.9 && available(l.code));
  /** Lesson → Deck → Café: what the learner should do next in a layer. */
  const nextStep = (code: string): "lesson" | "deck" | "cafe" | "done" => {
    const p = progressOf(code);
    if (!deckOpen(code, s.layers, s.placement)) return "lesson";
    if (p.progress < 0.9) return "deck";
    if (!p.cafeCompleted) return "cafe";
    return "done";
  };
  const fluency = fluencyScore(s.layers, s.placement);
  const vals = Object.values(s.layers);
  const reviewed = vals.reduce((a, p) => a + p.cardsReviewed, 0);
  const correct = vals.reduce((a, p) => a + p.cardsCorrect, 0);
  return {
    progressOf, lock, available, unlocked, next, nextStep,
    deckOpen: (code: string) => deckOpen(code, s.layers, s.placement),
    level: levelFromXP(s.xp),
    fluency, fluencyLevel: fluencyLevel(fluency),
    placementN: placementNumber(s.placement),
    reviewed, correct, accuracy: reviewed ? Math.min(correct / reviewed, 1) : 0,
    layersDone: vals.filter((p) => p.progress >= 0.9).length,
  };
}

export function greetingKey() {
  const h = new Date().getHours();
  if (h < 5) return "home.good_night";
  if (h < 12) return "home.good_morning";
  if (h < 18) return "home.good_afternoon";
  if (h < 22) return "home.good_evening";
  return "home.good_night";
}
