// CircularProgressView: 3px round-capped ring with a soft glow and a mono % label.
export default function ProgressRing({ value, size = 48, stroke = 3, color = "var(--primary)", label }: { value: number; size?: number; stroke?: number; color?: string; label?: string }) {
  const r = (size - stroke) / 2 - 2;
  const c = 2 * Math.PI * r;
  const pct = Math.round(Math.min(value, 1) * 100);
  return (
    <svg width={size} height={size} viewBox={`0 0 ${size} ${size}`} role="img" aria-label={`${pct}%`}>
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="var(--muted)" strokeOpacity={0.3} strokeWidth={stroke} />
      <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeWidth={stroke} strokeLinecap="round"
        strokeDasharray={c} strokeDashoffset={c * (1 - Math.min(value, 1))} transform={`rotate(-90 ${size / 2} ${size / 2})`}
        style={{ transition: "stroke-dashoffset .5s", filter: `drop-shadow(0 0 3px ${color})` }} />
      <text x="50%" y="50%" dominantBaseline="central" textAnchor="middle" fontSize={Math.max(size * 0.22, 9)} fontWeight={700} fontFamily="var(--mono)" fill="var(--text)">
        {label ?? `${pct}%`}
      </text>
    </svg>
  );
}
