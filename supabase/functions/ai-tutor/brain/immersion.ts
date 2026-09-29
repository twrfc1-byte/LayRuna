// Immersion math (pure). See CONTRACT.md "Immersion".
import { clamp } from "./http.ts";

export const DEFAULT_IMMERSION_LEVEL = 0.2;

/** Group index 1..13 from a layer code like "3f" or "10a" (leading integer). */
export function layerGroup(layerCode: string): number {
  const m = /^\s*(\d+)/.exec(layerCode ?? "");
  const n = m ? parseInt(m[1], 10) : 1;
  return clamp(Number.isFinite(n) ? n : 1, 1, 13);
}

export function bucketOf(immersion: number): 0 | 1 | 2 {
  if (immersion < 0.34) return 0;
  if (immersion < 0.67) return 1;
  return 2;
}

/**
 * base = clamp((group-1)/12, 0, 1) * 0.7
 * immersion = clamp(0.5*base + 0.5*profileLevel, 0, 1)   (profileLevel defaults to 0.2)
 */
export function immersionFor(layerCode: string, profileLevel?: number | null): { immersion: number; bucket: 0 | 1 | 2 } {
  const g = layerGroup(layerCode);
  const base = clamp((g - 1) / 12, 0, 1) * 0.7;
  const lvl = typeof profileLevel === "number" && Number.isFinite(profileLevel)
    ? clamp(profileLevel, 0, 1)
    : DEFAULT_IMMERSION_LEVEL;
  const immersion = Math.round(clamp(0.5 * base + 0.5 * lvl, 0, 1) * 100) / 100;
  return { immersion, bucket: bucketOf(immersion) };
}

export function lessonImmersionRule(bucket: 0 | 1 | 2, base: string, target: string): string {
  switch (bucket) {
    case 0:
      return `IMMERSION LOW: write explanations mostly in ${base}; show ${target} only as the key phrases (in **bold**).`;
    case 1:
      return `IMMERSION MEDIUM: mix languages — short, simple ${target} sentences, each followed by a brief ${base} gloss in parentheses; the framing stays in ${base}.`;
    default:
      return `IMMERSION HIGH: write explanations mostly in simple ${target}, adding short ${base} glosses in parentheses only for the harder bits.`;
  }
}

export function cafeImmersionRule(bucket: 0 | 1 | 2, target: string): string {
  switch (bucket) {
    case 0:
      return `The learner is a beginner: speak ONLY ${target}, but in very short, simple sentences (max ~8 words each, 1–2 sentences), slow and clear, using the listed phrases; the translation field carries the meaning.`;
    case 1:
      return `The learner is intermediate: speak ONLY ${target}, in short natural sentences (2–3 sentences), everyday vocabulary.`;
    default:
      return `The learner is advanced for this level: speak ONLY ${target} at natural speed and length (2–4 sentences), idiomatic but clear.`;
  }
}
