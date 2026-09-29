// Per-game level progress (GameProgressManager): stars per level, 2+ stars
// unlocks the next level. Stored per user in localStorage (best effort).
import type { GameBestKey } from "./catalog";

export const MAX_LEVEL = 13;
export const STARS_TO_UNLOCK = 2;

/** GameLevel.pairsCount / timeLimit (GameEngine.swift). */
export const pairsCount = (level: number) => Math.min(6 + Math.floor((level - 1) / 2), 10);
export const timeLimit = (level: number) => Math.max(60 - Math.floor((level - 1) / 2) * 2, 40);

export interface GameProgress { unlocked: number; stars: Record<number, number>; best: Record<number, number> }

const key = (game: GameBestKey, userId: string | null) => `layruna.games.${userId ?? "anon"}.${game}`;
const empty = (): GameProgress => ({ unlocked: 1, stars: {}, best: {} });

export function loadProgress(game: GameBestKey, userId: string | null): GameProgress {
  try {
    const raw = localStorage.getItem(key(game, userId));
    if (!raw) return empty();
    const p = JSON.parse(raw) as Partial<GameProgress>;
    return { unlocked: Math.min(Math.max(1, Number(p.unlocked) || 1), MAX_LEVEL), stars: p.stars ?? {}, best: p.best ?? {} };
  } catch {
    return empty();
  }
}

/** Save a finished level; returns whether it unlocked the next one. */
export function saveLevelResult(game: GameBestKey, userId: string | null, level: number, stars: number, score: number) {
  const p = loadProgress(game, userId);
  const unlockedNext = stars >= STARS_TO_UNLOCK && level + 1 <= MAX_LEVEL && p.unlocked < level + 1;
  const next: GameProgress = {
    unlocked: unlockedNext ? level + 1 : p.unlocked,
    stars: { ...p.stars, [level]: Math.max(p.stars[level] ?? 0, stars) },
    best: { ...p.best, [level]: Math.max(p.best[level] ?? 0, score) },
  };
  try { localStorage.setItem(key(game, userId), JSON.stringify(next)); } catch { /* storage unavailable */ }
  return { unlockedNext, progress: next };
}

/** Stars from a 0–1 ratio: 3 at ≥ .9, 2 at ≥ .7, 1 at ≥ .4. */
export const starsFromRatio = (r: number) => (r >= 0.9 ? 3 : r >= 0.7 ? 2 : r >= 0.4 ? 1 : 0);
