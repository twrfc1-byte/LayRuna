import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Brain, ChevronLeft, Gauge, Heart, Pencil, Sparkles, Target, Trash2, X } from "lucide-react";
import { tutorById } from "../data/content";
import { loadLearnerProfile, resetLearnerProfile, saveLearnerProfile, type Insight, type LearnerProfile } from "../lib/brain";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";

const KINDS: { kind: Insight["kind"]; key: string; Icon: typeof Brain }[] = [
  { kind: "style", key: "web.about.kind_style", Icon: Brain },
  { kind: "strength", key: "web.about.kind_strength", Icon: Sparkles },
  { kind: "struggle", key: "web.about.kind_struggle", Icon: Target },
  { kind: "pace", key: "web.about.kind_pace", Icon: Gauge },
  { kind: "interest", key: "web.about.kind_interest", Icon: Heart },
];

/** "What {tutor} knows about me": the learner profile the tutor brain keeps (learner_profiles). */
export default function AboutMe() {
  const t = useT();
  const { state } = useStore();
  const tutor = tutorById(state.tutorId);
  const [profile, setProfile] = useState<LearnerProfile | null>(null);
  const [editing, setEditing] = useState<string | null>(null);
  const [draft, setDraft] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!state.userId) return;
    loadLearnerProfile(state.userId).then(setProfile).catch(() => setProfile({}));
  }, [state.userId]);

  const save = async (next: LearnerProfile) => {
    setProfile(next);
    try { await saveLearnerProfile(state.userId!, next); setError(null); } catch { setError(t("web.sync_error")); }
  };
  const removeInsight = (id: string) => save({ ...profile, insights: (profile?.insights ?? []).filter((i) => i.id !== id) });
  const saveEdit = (id: string) => {
    save({ ...profile, insights: (profile?.insights ?? []).map((i) => (i.id === id ? { ...i, text: draft.trim(), edited: true } : i)) });
    setEditing(null);
  };
  const removeInterest = (x: string) => save({ ...profile, interests: (profile?.interests ?? []).filter((i) => i !== x) });
  const reset = async () => {
    if (!confirm(t("web.about.reset_confirm", { name: tutor.name }))) return;
    try { await resetLearnerProfile(state.userId!); setProfile({}); } catch { setError(t("web.sync_error")); }
  };

  const insights = profile?.insights ?? [];
  const empty = profile && !insights.length && !(profile.interests ?? []).length;

  return (
    <div className="stack" style={{ gap: 18, maxWidth: 680 }}>
      <Link to="/profile" className="link-btn row" style={{ gap: 4, textDecoration: "none" }}><ChevronLeft size={18} /> {t("profile.title")}</Link>
      <div>
        <h1 className="large-title">{t("web.about.title", { name: tutor.name })}</h1>
        <p className="subhead" style={{ fontSize: 17, margin: "6px 0 0" }}>{t("web.about.subtitle", { name: tutor.name })}</p>
      </div>
      {error && <div className="error-banner">{error}</div>}
      {!profile && <div className="card"><div className="spinner" /></div>}
      {empty && <div className="card subhead">{t("web.about.empty", { name: tutor.name })}</div>}

      {KINDS.map(({ kind, key, Icon }) => {
        const items = insights.filter((i) => i.kind === kind);
        if (!items.length) return null;
        return (
          <section key={kind}>
            <div className="list-head row" style={{ gap: 6, marginLeft: 4 }}><Icon size={15} /> {t(key)}</div>
            <div className="list-card">
              {items.map((i) => (
                <div key={i.id} className="list-row">
                  {editing === i.id ? (
                    <form className="row" style={{ flex: 1 }} onSubmit={(e) => { e.preventDefault(); if (draft.trim()) saveEdit(i.id); }}>
                      <input className="text-input" value={draft} onChange={(e) => setDraft(e.target.value)} autoFocus maxLength={120} aria-label={t("common.edit")} />
                      <button className="btn btn-primary" disabled={!draft.trim()}>{t("common.done")}</button>
                      <button type="button" className="close" onClick={() => setEditing(null)} aria-label={t("common.cancel")}><X size={18} /></button>
                    </form>
                  ) : (
                    <>
                      <span style={{ flex: 1 }} lang={i.lang}>{i.text}</span>
                      <span className="row" style={{ gap: 4 }}>
                        <button className="close" style={{ boxShadow: "none" }} onClick={() => { setEditing(i.id); setDraft(i.text); }} aria-label={t("common.edit")}><Pencil size={16} /></button>
                        <button className="close" style={{ boxShadow: "none", color: "var(--error)" }} onClick={() => removeInsight(i.id)} aria-label={t("common.delete")}><Trash2 size={16} /></button>
                      </span>
                    </>
                  )}
                </div>
              ))}
            </div>
          </section>
        );
      })}

      {(profile?.interests ?? []).length > 0 && (
        <section>
          <div className="list-head row" style={{ gap: 6, marginLeft: 4 }}><Heart size={15} /> {t("web.about.interests")}</div>
          <div className="card tight row wrap" style={{ gap: 8 }}>
            {profile!.interests!.map((x) => (
              <span key={x} className="chip">{x}<button onClick={() => removeInterest(x)} aria-label={t("common.delete")} style={{ background: "none", border: 0, padding: 0, color: "var(--muted)", display: "grid" }}><X size={14} /></button></span>
            ))}
          </div>
        </section>
      )}

      <p className="caption" style={{ margin: 0 }}>{t("web.about.privacy", { name: tutor.name })}</p>
      {profile && !empty && <button className="btn btn-ghost" style={{ color: "var(--error)" }} onClick={reset}>{t("web.about.reset", { name: tutor.name })}</button>}
    </div>
  );
}
