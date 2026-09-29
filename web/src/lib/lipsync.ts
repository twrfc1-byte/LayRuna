// Audio-driven lip-sync for the Ready Player Me tutors (Oculus visemes + ARKit jawOpen/mouthClose).
//
// iOS picks a random viseme per tick; here the mouth follows the real audio level and a
// cheap spectral heuristic from the analyser (see voice.ts getMouthBands):
//   low-frequency dominant  -> rounded vowels  (viseme_O / viseme_U)
//   mid-frequency dominant  -> open vowels     (viseme_aa / viseme_E / viseme_I)
//   high-frequency dominant -> sibilants       (viseme_SS / viseme_CH)
// With no spectrum (speechSynthesis fallback), vowels cycle deterministically with the
// syllable rhythm. Smoothing mirrors iOS: attack 0.35, release 0.12 (per 60 Hz frame).
// Everything here is pure: state in, new state out.

export interface Bands { low: number; mid: number; high: number }

export const VISEMES = [
  "viseme_sil", "viseme_PP", "viseme_FF", "viseme_TH", "viseme_DD", "viseme_kk", "viseme_CH",
  "viseme_SS", "viseme_nn", "viseme_RR", "viseme_aa", "viseme_E", "viseme_I", "viseme_O", "viseme_U",
] as const;
export type Viseme = (typeof VISEMES)[number];

/** Every morph target name this module may write (so callers can zero them when idle). */
export const LIPSYNC_TARGETS: readonly string[] = [...VISEMES, "jawOpen", "mouthClose", "mouthFunnel", "mouthPucker"];

export interface LipSyncState {
  level: number; // smoothed mouth level 0..1
  weights: Record<string, number>; // smoothed morph weights
}

export interface LipSyncInput {
  /** Raw mouth level 0..1 (voice.getMouthLevel()). */
  level: number;
  /** Relative spectral shares (sum ≈ 1), or null when there is no analyser (fallback TTS). */
  bands?: Bands | null;
  /** Seconds (monotonic), used for the no-spectrum vowel cycle. */
  time: number;
  /** Frame delta in seconds. */
  dt: number;
  /** Overall amplitude multiplier; e.g. 0.6 for prefers-reduced-motion. Default 1. */
  intensity?: number;
}

export const ATTACK = 0.35;
export const RELEASE = 0.12;
const SILENCE = 0.04;

export function createLipSyncState(): LipSyncState {
  const weights: Record<string, number> = {};
  for (const n of LIPSYNC_TARGETS) weights[n] = 0;
  weights.viseme_sil = 1;
  return { level: 0, weights };
}

const clamp01 = (v: number) => (v < 0 ? 0 : v > 1 ? 1 : v);

/** Frame-rate independent version of iOS's per-frame lerp factor. */
export function smoothingFactor(perFrame: number, dt: number): number {
  return 1 - Math.pow(1 - perFrame, Math.max(0, dt) * 60);
}

/** Cheap deterministic hash → 0..1 (for syllable-stable choices without Math.random). */
function hash01(n: number): number {
  const s = Math.sin(n * 127.1 + 311.7) * 43758.5453;
  return s - Math.floor(s);
}

/** Target (unsmoothed) morph weights for a given level/spectrum. */
export function targetWeights(level: number, bands: Bands | null | undefined, time: number, intensity = 1): Record<string, number> {
  const w: Record<string, number> = {};
  for (const n of LIPSYNC_TARGETS) w[n] = 0;
  const l = clamp01(level) * intensity;

  if (l < SILENCE) {
    w.viseme_sil = 1;
    w.mouthClose = 0.12 * intensity; // lips gently together at rest
    return w;
  }

  // Jaw carries most of the opening; visemes shape the lips on top of it.
  w.jawOpen = 0.08 + l * 0.32;

  if (bands && bands.low + bands.mid + bands.high > 0.001) {
    const sum = bands.low + bands.mid + bands.high;
    const low = bands.low / sum, mid = bands.mid / sum, high = bands.high / sum;
    // Alternate between the two shapes of each family per ~syllable so it doesn't look frozen.
    const alt = hash01(Math.floor(time * 7)) > 0.5;
    w[alt ? "viseme_O" : "viseme_U"] = l * low * 0.95;
    w.mouthFunnel = l * low * 0.25;
    w[alt ? "viseme_aa" : "viseme_E"] = l * mid * 1.0;
    w.viseme_I = l * mid * 0.25;
    w[alt ? "viseme_SS" : "viseme_CH"] = l * high * 0.9;
    // Sibilants close the jaw a little.
    w.jawOpen *= 1 - high * 0.45;
  } else {
    // No spectrum: cycle vowels per syllable (~6/s), with the occasional consonant closure.
    const syl = Math.floor(time * 6.2);
    const r = hash01(syl);
    const vowels: Viseme[] = ["viseme_aa", "viseme_E", "viseme_O", "viseme_I", "viseme_aa", "viseme_U"];
    const v = vowels[Math.floor(r * vowels.length)];
    const phase = time * 6.2 - syl; // 0..1 within the syllable
    const cons = hash01(syl + 17.3);
    if (phase < 0.25 && cons < 0.35) {
      const c: Viseme = cons < 0.12 ? "viseme_PP" : cons < 0.24 ? "viseme_FF" : "viseme_DD";
      w[c] = 0.6 * intensity;
      w.jawOpen *= 0.5;
    } else {
      w[v] = l * 0.85;
    }
  }
  for (const n of LIPSYNC_TARGETS) w[n] = clamp01(w[n]);
  return w;
}

/** Advance the lip-sync state by one frame. Pure: returns a new state. */
export function stepLipSync(prev: LipSyncState, input: LipSyncInput): LipSyncState {
  const { dt, time } = input;
  const intensity = input.intensity ?? 1;
  const a = smoothingFactor(ATTACK, dt);
  const r = smoothingFactor(RELEASE, dt);

  const raw = clamp01(input.level);
  const level = prev.level + (raw - prev.level) * (raw > prev.level ? a : r);
  const target = targetWeights(level, input.bands, time, intensity);

  const weights: Record<string, number> = {};
  for (const n of LIPSYNC_TARGETS) {
    const cur = prev.weights[n] ?? 0;
    const t = target[n];
    weights[n] = cur + (t - cur) * (t > cur ? a : r);
  }
  return { level, weights };
}
