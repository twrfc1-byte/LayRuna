import { useEffect, useRef, useState } from "react";
import { getMouthLevel, onSpeaking } from "../lib/voice";
import { tutorById } from "../data/content";

/**
 * The tutor's portrait (end-game spec §1 #5): the same face as her live video, with a gentle
 * "breathing" lift and three level bars while she speaks. Replaces the retired 3D tutors.
 */
export default function TutorPortrait({ personalityId, style }: { personalityId: string; style?: React.CSSProperties }) {
  const [speaking, setSpeaking] = useState(false);
  const [level, setLevel] = useState(0);
  const raf = useRef(0);

  useEffect(() => onSpeaking(setSpeaking), []);
  useEffect(() => {
    if (!speaking) { setLevel(0); return; }
    const tick = () => { setLevel((l) => l * 0.5 + Math.min(1, getMouthLevel()) * 0.5); raf.current = requestAnimationFrame(tick); };
    raf.current = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf.current);
  }, [speaking]);

  const name = tutorById(personalityId).name;
  return (
    <div style={{ position: "absolute", inset: 0, overflow: "hidden", background: "var(--purple, #4b2a8c)", ...style }} aria-label={name} role="img">
      <img src={`/avatars/portraits/${personalityId}.jpg`} alt="" aria-hidden
        style={{
          width: "100%", height: "100%", objectFit: "cover", objectPosition: "center 25%",
          transform: `scale(${speaking ? 1.012 + level * 0.012 : 1})`,
          filter: `brightness(${1 + (speaking ? level * 0.03 : 0)})`,
          transition: "transform .12s ease-out, filter .12s ease-out",
        }} />
      <div aria-hidden style={{
        position: "absolute", left: 10, bottom: 10, display: "flex", alignItems: "flex-end", gap: 3, height: 26,
        padding: 8, borderRadius: 999, background: "rgba(0,0,0,.28)", opacity: speaking ? 1 : 0, transition: "opacity .2s",
      }}>
        {[14, 20, 11].map((k, i) => (
          <span key={i} style={{ width: 4, borderRadius: 2, background: "#fff", height: speaking ? 6 + level * k : 4, transition: "height .12s ease-out" }} />
        ))}
      </div>
    </div>
  );
}
