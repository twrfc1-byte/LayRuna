import { useEffect, useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { Loader2, PenLine, Plus, Sparkles, Trash2 } from "lucide-react";
import * as db from "../lib/supabase";
import { brain } from "../lib/brain";
import { placementNumber } from "../lib/rules";
import { useLang, useT } from "../lib/i18n";
import { langName } from "../data/languages";
import { useStore } from "../lib/store";
import GroupSection from "./GroupSection";

const TOPICS = ["admin.topic_coffee", "admin.topic_introducing", "admin.topic_restaurant", "admin.topic_smalltalk"];

/** Level sent to generate_deck, from placement (same buckets as iOS HomeDashboardView.userLevel). */
function levelFor(placement: string | null) {
  const n = placementNumber(placement);
  return n <= 0 ? "absolute_beginner" : n === 1 ? "beginner" : n <= 3 ? "elementary" : "intermediate";
}

/**
 * "Your decks": Custom Phrases (one deck of the member's own phrases, translated by the tutor)
 * and AI decks on any topic. Same tables as iOS, so both apps show the same decks.
 */
export default function CustomDecks() {
  const t = useT();
  const ui = useLang();
  const { state } = useStore();
  const uid = state.userId;
  const [phrases, setPhrases] = useState<db.CustomPhrase[] | null>(null);
  const [decks, setDecks] = useState<db.OwnDeck[] | null>(null);
  const [phrase, setPhrase] = useState("");
  const [adding, setAdding] = useState(false);
  const [note, setNote] = useState("");
  const [topic, setTopic] = useState("");
  const [generating, setGenerating] = useState(false);
  const [error, setError] = useState("");
  const [showAll, setShowAll] = useState(false);

  useEffect(() => {
    if (!uid) return;
    db.loadCustomPhrases(uid).then(setPhrases).catch(() => setPhrases([]));
    db.loadOwnDecks(uid).then(setDecks).catch(() => setDecks([]));
  }, [uid]);

  const addPhrase = async (e: FormEvent) => {
    e.preventDefault();
    const text = phrase.trim();
    if (!uid || !text || adding) return;
    setAdding(true); setError(""); setNote("");
    try {
      const r = await brain.translate({
        text, baseLang: state.baseLang.code, targetLang: state.targetLang.code,
        baseLanguageName: state.baseLang.name, targetLanguageName: state.targetLang.name,
      });
      if (phrases?.some((p) => p.front === r.front && p.back === r.back)) { setPhrase(""); return; }
      const row = await db.addCustomPhrase(uid, r.front, r.back);
      setPhrases((p) => [row, ...(p ?? [])]);
      setPhrase(""); setNote(r.note);
    } catch {
      setError(t("custom_phrases.load_error"));
    } finally { setAdding(false); }
  };

  const removePhrase = async (id: string) => {
    setPhrases((p) => p?.filter((x) => x.id !== id) ?? null);
    await db.deleteCustomPhrase(id).catch(() => { if (uid) db.loadCustomPhrases(uid).then(setPhrases); });
  };

  const generate = async (e?: FormEvent, preset?: string) => {
    e?.preventDefault();
    const tp = (preset ?? topic).trim();
    if (!uid || !tp || generating) return;
    setGenerating(true); setError("");
    try {
      const m = tp.match(/(?<!\d)(\d{1,3})(?!\d)/);
      await db.generateDeck({
        topic: tp, baseLang: state.baseLang.name, targetLang: state.targetLang.name,
        level: levelFor(state.placement), cardCount: m ? Math.min(Math.max(parseInt(m[1], 10), 5), 50) : 10, userId: uid,
      });
      setTopic("");
      setDecks(await db.loadOwnDecks(uid));
    } catch {
      setError(t("home.failed_to_generate_deck"));
    } finally { setGenerating(false); }
  };

  const removeDeck = async (id: string) => {
    if (!confirm(t("common.delete") + "?")) return;
    setDecks((d) => d?.filter((x) => x.id !== id) ?? null);
    await db.deleteOwnDeck(id).catch(() => { if (uid) db.loadOwnDecks(uid).then(setDecks); });
  };

  const count = (phrases?.length ? 1 : 0) + (decks?.length ?? 0);
  const shown = showAll ? phrases ?? [] : (phrases ?? []).slice(0, 6);

  return (
    <GroupSection page="decks" id="mine" title={t("decks.my_decks")} description={t("study_hub.custom_phrases_subtitle")}
      color="#87702c" done={count} total={count} progress={0} defaultOpen
      icon={<span className="group-icon"><PenLine size={22} /></span>}
      badge={<span className="pill olive" style={{ flexShrink: 0 }}>{count}</span>}>
      {/* Custom phrases */}
      <div className="card stack" style={{ gap: 12 }}>
        <div className="row" style={{ justifyContent: "space-between" }}>
          <h3 className="headline">{t("decks.custom_phrases")}</h3>
          <span className="caption">{t("decks.cards_count", { count: phrases?.length ?? 0 })}</span>
        </div>
        <p className="caption">{t("custom_phrases.enter_phrase")}</p>
        <form className="stack" style={{ gap: 8 }} onSubmit={addPhrase}>
          <input className="text-input" value={phrase} onChange={(e) => setPhrase(e.target.value)} placeholder={t("custom_phrases.phrase_placeholder")} aria-label={t("custom_phrases.enter_phrase")} maxLength={300} />
          <button className="btn btn-primary" disabled={!phrase.trim() || adding} aria-label={t("custom_phrases.add")}>
            {adding ? <Loader2 size={18} className="spin" /> : <Plus size={18} />}<span>{t("custom_phrases.add")}</span>
          </button>
        </form>
        {note && <div className="caption" style={{ color: "var(--olive)" }}>💡 {note}</div>}
        {phrases === null ? <div className="spinner" /> : phrases.length === 0 ? (
          <p className="caption">{t("custom_phrases.no_phrases_yet")}</p>
        ) : (
          <>
            <ul className="phrase-list">
              {shown.map((p) => (
                <li key={p.id}>
                  <span style={{ minWidth: 0 }}>
                    <span className="target-text" lang={state.targetLang.code} style={{ display: "block", fontWeight: 600 }}>{p.back}</span>
                    <span className="caption">{p.front}</span>
                  </span>
                  <button className="icon-btn" onClick={() => removePhrase(p.id)} aria-label={`${t("common.delete")}: ${p.front}`}><Trash2 size={16} /></button>
                </li>
              ))}
            </ul>
            {phrases.length > 6 && !showAll && <button className="link-btn" onClick={() => setShowAll(true)}>{t("custom_phrases.more_count", { count: phrases.length - 6 })}</button>}
            <Link className="btn btn-gold" to="/study/custom/phrases">{t("custom_phrases.study_deck")}</Link>
          </>
        )}
      </div>

      {/* AI decks on any topic */}
      <div className="card stack" style={{ gap: 12 }}>
        <div className="row" style={{ gap: 8 }}>
          <Sparkles size={20} color="var(--olive)" />
          <h3 className="headline">{t("home.generate_ai_deck")}</h3>
        </div>
        <p className="caption">{t("custom_phrases.personalized_deck_desc", { language: langName(state.targetLang.code, ui) })}</p>
        <form className="stack" style={{ gap: 8 }} onSubmit={generate}>
          <input className="text-input" value={topic} onChange={(e) => setTopic(e.target.value)} placeholder={t("admin.topic_placeholder")} aria-label={t("home.topic")} maxLength={120} disabled={generating} />
          <button className="btn btn-primary" disabled={!topic.trim() || generating}>
            {generating ? <Loader2 size={18} className="spin" /> : <Sparkles size={18} />}<span>{generating ? t("custom_phrases.generating") : t("home.generate_deck_button")}</span>
          </button>
        </form>
        <div className="row wrap" style={{ gap: 6 }}>
          <span className="caption">{t("custom_phrases.quick_topics")}:</span>
          {TOPICS.map((k) => (
            <button key={k} className="chip" disabled={generating} onClick={() => generate(undefined, t(k))}>{t(k)}</button>
          ))}
        </div>
        {decks && decks.length > 0 && (
          <ul className="phrase-list">
            {decks.map((dk) => (
              <li key={dk.id}>
                <Link to={`/study/custom/${dk.id}`} style={{ flex: 1, minWidth: 0, fontWeight: 600, color: "var(--text)" }}>{dk.title}</Link>
                <button className="icon-btn" onClick={() => removeDeck(dk.id)} aria-label={`${t("common.delete")}: ${dk.title}`}><Trash2 size={16} /></button>
              </li>
            ))}
          </ul>
        )}
      </div>
      {error && <div className="card" role="alert" style={{ color: "var(--danger, #b91c1c)" }}>{error}</div>}
    </GroupSection>
  );
}
