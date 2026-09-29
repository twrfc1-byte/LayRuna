import { useState, type ReactNode } from "react";
import { ChevronDown } from "lucide-react";
import ProgressRing from "./ProgressRing";

const storeKey = (page: string) => `layruna.collapsed.${page}`;
function readCollapsed(page: string): Record<string, boolean> {
  try { return JSON.parse(localStorage.getItem(storeKey(page)) ?? "{}"); } catch { return {}; }
}

/**
 * A curriculum group (LayerDeckListView section): progress ring, name, description,
 * "done/total" count, and a chevron to fold it away. Fold state is remembered per page.
 */
export default function GroupSection(p: {
  page: string; id: string; title: string; description: string; color: string;
  done: number; total: number; progress: number; defaultOpen?: boolean; children: ReactNode;
  /** Replaces the progress ring / count pill (e.g. for "Your decks"). */
  icon?: ReactNode; badge?: ReactNode; bodyClass?: string;
}) {
  const [open, setOpen] = useState(() => {
    const saved = readCollapsed(p.page)[p.id];
    return saved === undefined ? p.defaultOpen ?? true : !saved;
  });
  const toggle = () => {
    setOpen((o) => {
      try { localStorage.setItem(storeKey(p.page), JSON.stringify({ ...readCollapsed(p.page), [p.id]: o })); } catch { /* storage unavailable */ }
      return !o;
    });
  };
  const complete = p.total > 0 && p.done >= p.total;
  return (
    <section className="group-section">
      <button className="group-head" onClick={toggle} aria-expanded={open} aria-controls={`grp-${p.page}-${p.id}`}>
        {p.icon ?? <ProgressRing value={p.progress} size={46} color={p.color} />}
        <span className="group-text">
          <span className="headline" style={{ display: "block" }}>{p.title}</span>
          <span className="caption" style={{ display: "block" }}>{p.description}</span>
        </span>
        {p.badge ?? <span className={`pill ${complete ? "green" : "teal"}`} style={{ flexShrink: 0 }}>{p.done}/{p.total}</span>}
        <ChevronDown size={22} className="group-chevron" style={{ transform: open ? "rotate(180deg)" : "none" }} aria-hidden />
      </button>
      {open && <div id={`grp-${p.page}-${p.id}`} className={p.bodyClass ?? "grid grid-2 stack-sm"} style={{ gap: 10, marginTop: 10 }}>{p.children}</div>}
    </section>
  );
}

/** "Expand all / Collapse all": writes the fold state; bump `v` and use it in the sections' `key` to remount them. */
export function useCollapseAll(page: string, ids: string[]) {
  const [v, setV] = useState(0);
  const set = (collapsed: boolean) => {
    try { localStorage.setItem(storeKey(page), JSON.stringify(Object.fromEntries(ids.map((id) => [id, collapsed])))); } catch { /* ignore */ }
    setV((n) => n + 1);
  };
  return { collapseAll: () => set(true), expandAll: () => set(false), v };
}
