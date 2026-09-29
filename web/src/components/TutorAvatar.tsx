// 3D talking tutor (port of iOS LayRunaSceneKitAvatar) in vanilla three.js.
// Loads /avatars/{sofia|george|kayla|claudia|fred}.glb (meshopt-compressed, see
// scripts/compress_avatars.sh), idles (blink, breathing, slight head sway), shows moods
// via ARKit blend shapes, and lip-syncs to voice.ts levels every frame.
import { useEffect, useRef, useState, type CSSProperties } from "react";
import * as THREE from "three";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/examples/jsm/libs/meshopt_decoder.module.js";
import { getMouthBands, getMouthLevel, isTutorSpeaking } from "../lib/voice";
import { LIPSYNC_TARGETS, createLipSyncState, stepLipSync, type LipSyncState } from "../lib/lipsync";

export type TutorMood = "neutral" | "happy" | "thinking" | "concerned" | "encouraging" | "listening";
export type TutorBackground = "cafe" | "classroom" | "none";

export interface TutorAvatarProps {
  /** Personality id (friendly | direct | playful | calm | business) or avatar id (sofia …). */
  personalityId: string;
  mood?: TutorMood;
  /** Container height in px (width fills the parent). */
  height?: number;
  background?: TutorBackground;
  /**
   * Omit to follow voice.ts automatically (talks while speakTutor() plays).
   * true = force talking (uses voice levels if playing, else a simulated mouth),
   * false = keep the mouth closed.
   */
  speaking?: boolean;
  className?: string;
  style?: CSSProperties;
}

const AVATAR_BY_PERSONALITY: Record<string, string> = {
  friendly: "sofia",
  direct: "george",
  playful: "kayla",
  calm: "claudia",
  business: "fred",
};
const AVATAR_IDS = new Set(Object.values(AVATAR_BY_PERSONALITY));
const EMOJI: Record<string, string> = { sofia: "😊", george: "🎯", kayla: "🎉", claudia: "🌿", fred: "💼" };

export function avatarIdFor(personalityId: string): string {
  if (AVATAR_IDS.has(personalityId)) return personalityId;
  return AVATAR_BY_PERSONALITY[personalityId] ?? "sofia";
}

// iOS updateExpression values.
const MOOD_WEIGHTS: Record<TutorMood, Record<string, number>> = {
  neutral: {},
  happy: { mouthSmileLeft: 0.5, mouthSmileRight: 0.5, cheekSquintLeft: 0.25, cheekSquintRight: 0.25, browInnerUp: 0.1 },
  thinking: { browInnerUp: 0.3, eyeLookUpLeft: 0.15, eyeLookUpRight: 0.15 },
  concerned: { browInnerUp: 0.35, mouthFrownLeft: 0.2, mouthFrownRight: 0.2 },
  encouraging: { mouthSmileLeft: 0.35, mouthSmileRight: 0.35, browInnerUp: 0.15 },
  listening: { browInnerUp: 0.12 },
};
const MOOD_TARGETS = Array.from(new Set(Object.values(MOOD_WEIGHTS).flatMap((m) => Object.keys(m))));

const FOCUS = new THREE.Vector3(0, 1.55, 0);
const srgb = (r: number, g: number, b: number) => new THREE.Color().setRGB(r, g, b, THREE.SRGBColorSpace);

const easeInOut = (x: number) => 0.5 - 0.5 * Math.cos(Math.PI * x);

// Shared loader (decoder is a module-level singleton in three).
let loader: GLTFLoader | null = null;
function getLoader() {
  if (!loader) {
    loader = new GLTFLoader();
    loader.setMeshoptDecoder(MeshoptDecoder);
  }
  return loader;
}

interface MorphMesh {
  mesh: THREE.Mesh;
  dict: Record<string, number>;
  infl: number[];
}

function setMorph(meshes: MorphMesh[], name: string, value: number) {
  for (const m of meshes) {
    const i = m.dict[name];
    if (i !== undefined) m.infl[i] = value;
  }
}

function disposeObject(root: THREE.Object3D) {
  root.traverse((o) => {
    const mesh = o as THREE.Mesh;
    if (mesh.geometry) mesh.geometry.dispose();
    const mats = mesh.material ? (Array.isArray(mesh.material) ? mesh.material : [mesh.material]) : [];
    for (const mat of mats) {
      for (const v of Object.values(mat)) if (v instanceof THREE.Texture) v.dispose();
      mat.dispose();
    }
    const skinned = o as THREE.SkinnedMesh;
    if (skinned.isSkinnedMesh) skinned.skeleton?.dispose();
  });
}

export default function TutorAvatar({ personalityId, mood = "neutral", height = 200, background = "cafe", speaking, className, style }: TutorAvatarProps) {
  const hostRef = useRef<HTMLDivElement>(null);
  const moodRef = useRef<TutorMood>(mood);
  const speakingRef = useRef<boolean | undefined>(speaking);
  const [status, setStatus] = useState<"loading" | "ready" | "error">("loading");
  const avatarId = avatarIdFor(personalityId);

  moodRef.current = mood;
  speakingRef.current = speaking;

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;
    setStatus("loading");
    let disposed = false;

    const reducedMotionMq = window.matchMedia?.("(prefers-reduced-motion: reduce)");
    let reducedMotion = !!reducedMotionMq?.matches;
    const onMotionChange = (e: MediaQueryListEvent) => (reducedMotion = e.matches);
    reducedMotionMq?.addEventListener?.("change", onMotionChange);

    // ---- Renderer / scene ----
    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true, powerPreference: "low-power" });
    } catch (e) {
      console.warn("[TutorAvatar] WebGL unavailable", e);
      setStatus("error");
      return () => reducedMotionMq?.removeEventListener?.("change", onMotionChange);
    }
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.outputColorSpace = THREE.SRGBColorSpace;
    renderer.toneMapping = THREE.ACESFilmicToneMapping;
    renderer.toneMappingExposure = 1.0;
    renderer.setClearColor(0x000000, 0);
    const canvas = renderer.domElement;
    canvas.style.cssText = "position:absolute;inset:0;width:100%;height:100%;display:block";
    host.appendChild(canvas);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(38, 1, 0.01, 100);
    camera.position.set(0, 1.6, 1.0);
    camera.lookAt(FOCUS);

    // Lights (iOS: key 760, fill 300, bounce 200, rim 95, ambient 92 — SceneKit lumens → three units).
    const addDir = (color: THREE.Color, intensity: number, x: number, y: number, z: number) => {
      const l = new THREE.DirectionalLight(color, intensity);
      l.position.set(x, y, z);
      l.target.position.copy(FOCUS);
      scene.add(l, l.target);
    };
    addDir(srgb(1.0, 0.95, 0.88), 2.2, -0.82, 2.12, 0.95); // key: warm window light, upper-left
    addDir(srgb(0.95, 0.96, 0.98), 0.9, 0.25, 1.62, 1.15); // fill: frontal
    addDir(srgb(0.99, 0.93, 0.86), 0.6, 0.65, 1.35, 0.72); // bounce: warm, low-right
    addDir(srgb(1.0, 0.86, 0.62), 0.35, 0.95, 1.86, -0.55); // rim: gold, behind-right
    scene.add(new THREE.AmbientLight(srgb(0.86, 0.84, 0.82), 0.35));

    // ---- Sizing ----
    const resize = () => {
      const w = Math.max(1, host.clientWidth);
      const h = Math.max(1, host.clientHeight);
      renderer.setSize(w, h, false);
      camera.aspect = w / h;
      camera.updateProjectionMatrix();
      needsRender = true;
    };
    let needsRender = true;
    const ro = new ResizeObserver(resize);
    ro.observe(host);

    // ---- Avatar state ----
    let root: THREE.Object3D | null = null;
    let baseY = 0;
    let head: THREE.Object3D | null = null;
    const headBase = new THREE.Euler();
    let morphMeshes: MorphMesh[] = [];
    let lip: LipSyncState = createLipSyncState();
    const moodCurrent: Record<string, number> = Object.fromEntries(MOOD_TARGETS.map((n) => [n, 0]));
    let nextBlink = performance.now() + 1500 + Math.random() * 2000;
    let blinkStart = -1;

    getLoader().load(
      `/avatars/${avatarId}.glb`,
      (gltf) => {
        if (disposed) {
          disposeObject(gltf.scene);
          return;
        }
        root = gltf.scene;
        root.position.y -= 0.085; // iOS portrait framing offset
        baseY = root.position.y;
        root.traverse((o) => {
          const mesh = o as THREE.Mesh;
          if (mesh.isMesh) {
            mesh.frustumCulled = false; // skinned bounds are unreliable when lowered/breathing
            if (mesh.morphTargetDictionary && mesh.morphTargetInfluences) {
              morphMeshes.push({ mesh, dict: mesh.morphTargetDictionary, infl: mesh.morphTargetInfluences });
            }
          }
          if (!head && o.name === "Head") head = o;
        });
        if (head) headBase.copy((head as THREE.Object3D).rotation);
        scene.add(root);
        needsRender = true;
        setStatus("ready");
      },
      undefined,
      (err) => {
        if (disposed) return;
        console.warn(`[TutorAvatar] failed to load ${avatarId}`, err);
        setStatus("error");
      },
    );

    // ---- Loop ----
    let raf = 0;
    let visible = true;
    let last = performance.now();
    const t0 = last;
    let fallbackTalkStart = 0;

    const frame = (now: number) => {
      raf = 0;
      if (disposed) return;
      const dt = Math.min(0.1, (now - last) / 1000);
      last = now;
      const t = (now - t0) / 1000;

      if (root) {
        const rm = reducedMotion;
        // Breathing: iOS moveBy ±0.004 over 3.4 s, easeInOut, rise then fall.
        if (!rm) {
          const p = (t % 6.8) / 3.4;
          root.position.y = baseY + 0.004 * (p < 1 ? easeInOut(p) : 1 - easeInOut(p - 1));
        } else root.position.y = baseY;

        // Subtle head sway.
        if (head) {
          const h = head as THREE.Object3D;
          if (!rm) {
            h.rotation.set(
              headBase.x + 0.018 * Math.sin(t * 0.61) + 0.01 * lip.level,
              headBase.y + 0.035 * Math.sin(t * 0.37 + 1.1),
              headBase.z + 0.012 * Math.sin(t * 0.29 + 0.4),
            );
          } else h.rotation.copy(headBase);
        }

        // Blink: close over 70 ms, open over 90 ms, every 2.5–5 s.
        let blink = 0;
        if (blinkStart < 0 && now >= nextBlink) blinkStart = now;
        if (blinkStart >= 0) {
          const e = now - blinkStart;
          if (e < 70) blink = e / 70;
          else if (e < 160) blink = 1 - (e - 70) / 90;
          else {
            blinkStart = -1;
            nextBlink = now + 2500 + Math.random() * 2500;
          }
        }

        // Mood (eased).
        const target = MOOD_WEIGHTS[moodRef.current] ?? MOOD_WEIGHTS.neutral;
        const mk = 1 - Math.pow(1 - 0.08, dt * 60);
        for (const n of MOOD_TARGETS) moodCurrent[n] += ((target[n] ?? 0) - moodCurrent[n]) * mk;

        // Lip-sync.
        const forced = speakingRef.current;
        let level = 0;
        let bands = null as ReturnType<typeof getMouthBands>;
        if (forced !== false) {
          level = getMouthLevel();
          bands = getMouthBands();
          if (forced === true && !isTutorSpeaking()) {
            // Talking without audio: simulate a speech rhythm.
            if (!fallbackTalkStart) fallbackTalkStart = now;
            const st = (now - fallbackTalkStart) / 1000;
            level = 0.15 + 0.6 * Math.pow(0.5 + 0.5 * Math.sin(Math.PI * 2 * 4.4 * st + 1.6 * Math.sin(Math.PI * 2 * 0.8 * st)), 1.3);
          } else fallbackTalkStart = 0;
        } else fallbackTalkStart = 0;
        lip = stepLipSync(lip, { level, bands, time: t, dt, intensity: rm ? 0.6 : 1 });

        // Apply (lip-sync smiles combine with mood so a happy tutor keeps smiling while talking).
        for (const n of LIPSYNC_TARGETS) setMorph(morphMeshes, n, lip.weights[n]);
        for (const n of MOOD_TARGETS) setMorph(morphMeshes, n, moodCurrent[n]);
        setMorph(morphMeshes, "eyeBlinkLeft", blink);
        setMorph(morphMeshes, "eyeBlinkRight", blink);
      }

      renderer.render(scene, camera);
      needsRender = false;
      schedule();
    };

    const schedule = () => {
      if (raf || disposed) return;
      if (!visible || document.hidden) {
        if (needsRender && !document.hidden) {
          renderer.render(scene, camera);
          needsRender = false;
        }
        return;
      }
      raf = requestAnimationFrame(frame);
    };
    const wake = () => {
      last = performance.now();
      schedule();
    };

    const io = new IntersectionObserver((entries) => {
      visible = entries.some((e) => e.isIntersecting);
      if (visible) wake();
    });
    io.observe(host);
    const onVis = () => {
      if (!document.hidden) wake();
    };
    document.addEventListener("visibilitychange", onVis);

    const onLost = (e: Event) => {
      e.preventDefault();
      setStatus("error");
    };
    canvas.addEventListener("webglcontextlost", onLost);

    resize();
    schedule();

    return () => {
      disposed = true;
      if (raf) cancelAnimationFrame(raf);
      io.disconnect();
      ro.disconnect();
      document.removeEventListener("visibilitychange", onVis);
      reducedMotionMq?.removeEventListener?.("change", onMotionChange);
      canvas.removeEventListener("webglcontextlost", onLost);
      if (root) disposeObject(root);
      morphMeshes = [];
      scene.clear();
      renderer.dispose();
      renderer.forceContextLoss();
      canvas.remove();
    };
  }, [avatarId]);

  const radius = 20;
  const bg: CSSProperties =
    background === "cafe"
      ? { backgroundImage: "url(/brand/cafe.jpg)", backgroundSize: "cover", backgroundPosition: "center 35%", filter: "blur(1.4px)", transform: "scale(1.04)" }
      : background === "classroom"
        ? { backgroundImage: "url(/avatars/classroom.jpg)", backgroundSize: "cover", backgroundPosition: "center 40%", filter: "blur(1.4px)", transform: "scale(1.04)" }
        : {};

  return (
    <div
      className={className}
      style={{
        position: "relative",
        width: "100%",
        height,
        borderRadius: radius,
        overflow: "hidden",
        isolation: "isolate",
        background: background === "none" ? "transparent" : "linear-gradient(180deg, #f3ede4 0%, #e6ddd0 100%)",
        ...style,
      }}
      role="img"
      aria-label="Tutor"
    >
      {background !== "none" && (
        <>
          <div aria-hidden style={{ position: "absolute", inset: 0, ...bg }} />
          <div
            aria-hidden
            style={{
              position: "absolute",
              inset: 0,
              background: "linear-gradient(180deg, rgba(20,14,10,0.40) 0%, rgba(20,14,10,0.55) 55%, rgba(20,14,10,0.70) 100%)",
            }}
          />
        </>
      )}
      <div ref={hostRef} style={{ position: "absolute", inset: 0 }} />
      {status === "loading" && (
        <div aria-hidden style={{ position: "absolute", inset: 0, display: "grid", placeItems: "center", pointerEvents: "none" }}>
          <div
            style={{
              width: Math.min(96, height * 0.45),
              height: Math.min(96, height * 0.45),
              borderRadius: "50%",
              background: "radial-gradient(circle, rgba(255,255,255,0.55), rgba(255,255,255,0.12))",
              animation: "tutorAvatarPulse 1.4s ease-in-out infinite",
            }}
          />
          <style>{"@keyframes tutorAvatarPulse{0%,100%{transform:scale(.88);opacity:.55}50%{transform:scale(1);opacity:.95}}@media (prefers-reduced-motion: reduce){[style*=tutorAvatarPulse]{animation:none!important}}"}</style>
        </div>
      )}
      {status === "error" && (
        <div style={{ position: "absolute", inset: 0, display: "grid", placeItems: "center", fontSize: Math.min(72, height * 0.4), lineHeight: 1 }}>
          <span role="img" aria-label="Tutor">{EMOJI[avatarId] ?? "🙂"}</span>
        </div>
      )}
    </div>
  );
}
