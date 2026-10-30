// Shared pieces of the call screens (Classroom "call + whiteboard", Café "call + live captions"):
// the status line under the tutor, the learner's controls (hands-free mic / tap-to-talk / typing)
// and per-word pronunciation highlights.
import { useState, type FormEvent } from "react";
import { Keyboard, Loader2, Mic, MicOff, Send, Wifi } from "lucide-react";
import { useT } from "../lib/i18n";
import type { ConversationEngine, EngineSnapshot } from "../lib/conversation";
import { weakWords, type PronunciationScore } from "../lib/azureSpeech";

/** One short line saying what the call is doing (speaking / listening / thinking / reconnecting). */
export function CallStatus({ snap }: { snap: EngineSnapshot }) {
  const t = useT();
  const k = snap.phase.kind;
  if (k === "reconnecting") {
    return <div className="call-status warn" role="status"><Wifi size={15} /> {t(snap.notice ?? "voice.reconnecting")}</div>;
  }
  const label =
    k === "tutorSpeaking" ? t("cafe.speaking")
    : k === "learnerSpeaking" ? t("cafe.listening")
    : k === "thinking" ? t("conversation.thinking")
    : k === "listening" ? (snap.micOn ? t("conversation.your_turn") : t("conversation.mic_off_hint"))
    : "";
  if (!label) return <div className="call-status" aria-hidden>&nbsp;</div>;
  return (
    <div className={`call-status ${k === "listening" || k === "learnerSpeaking" ? "live" : ""}`} role="status" aria-live="polite">
      {k === "thinking" ? <Loader2 size={15} className="spin" /> : k === "listening" || k === "learnerSpeaking" ? <span className={`rec-dot ${snap.micOn ? "on" : ""}`} /> : null}
      {label}
    </div>
  );
}

/**
 * The learner's side of the call: the mic (hands-free status, or tap-to-talk), the mode switch
 * and a typing box. Typing always works while a turn is open.
 */
export function CallComposer({ engine, snap, lang, placeholder }: { engine: ConversationEngine; snap: EngineSnapshot; lang: string; placeholder?: string }) {
  const t = useT();
  const [typed, setTyped] = useState("");
  const [typing, setTyping] = useState(false);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (!typed.trim() || !snap.turnOpen) return;
    engine.submitTyped(typed);
    setTyped("");
  };
  const recording = snap.micOn && (snap.phase.kind === "learnerSpeaking" || !snap.handsFree);
  const micLabel = snap.speechOff ? t("conversation.speech_unavailable")
    : recording && !snap.handsFree ? t("conversation.tap_when_done")
    : snap.micOn ? t("conversation.your_turn")
    : snap.turnOpen ? t("conversation.tap_to_talk")
    : "";
  return (
    <div className="composer">
      {snap.notice && snap.phase.kind !== "reconnecting" && <div className="notice composer-notice" role="status">{t(snap.notice)}</div>}
      <div className="composer-row">
        <button
          type="button"
          className={`mic-btn ${snap.micOn ? "on" : ""} ${recording ? "rec" : ""}`}
          onClick={() => engine.tapToTalk()}
          disabled={!snap.turnOpen || snap.speechOff}
          aria-label={micLabel || t("conversation.tap_to_talk")}
          title={micLabel || undefined}
        >
          {snap.speechOff ? <MicOff size={26} /> : <Mic size={26} />}
        </button>
        <div className="composer-mid">
          <div className="composer-label">{micLabel || "\u00a0"}</div>
          <label className="mode-toggle">
            <input type="checkbox" checked={snap.handsFree} onChange={(e) => engine.setHandsFree(e.target.checked)} disabled={snap.speechOff} />
            <span className="track" aria-hidden><span className="thumb" /></span>
            <span>{t("conversation.hands_free")}</span>
          </label>
        </div>
        <button type="button" className={`icon-round ${typing ? "on" : ""}`} onClick={() => setTyping((v) => !v)} aria-label={t("conversation.type_answer")} aria-expanded={typing}>
          <Keyboard size={22} />
        </button>
      </div>
      {(typing || snap.speechOff) && (
        <form className="row composer-form" onSubmit={submit}>
          <input className="text-input" value={typed} onChange={(e) => setTyped(e.target.value)} lang={lang} placeholder={placeholder ?? t("conversation.type_answer")} aria-label={placeholder ?? t("conversation.type_answer")} autoFocus />
          <button className="btn btn-primary" type="submit" disabled={!typed.trim() || !snap.turnOpen} aria-label={t("conversation.send")}><Send size={20} /></button>
        </form>
      )}
    </div>
  );
}

/** "You said" with each word coloured by Azure's accuracy; words under 60 are highlighted. */
export function PronunciationWords({ score, fallback, lang }: { score?: PronunciationScore; fallback?: string; lang: string }) {
  const t = useT();
  if (!score || !score.words.length) return fallback ? <span lang={lang} className="target-text">{fallback}</span> : null;
  const weak = weakWords(score);
  return (
    <span className="pron">
      <span className="pron-words target-text" lang={lang}>
        {score.words.map((w, i) => (
          <span key={i} className={`w ${weak.includes(w) ? "weak" : ""} ${w.error === "Omission" ? "omit" : ""}`} title={`${Math.round(w.accuracy)}`}>{w.word}</span>
        ))}
      </span>
      <span className="pron-score" title={t("conversation.pronunciation")}>{Math.round(score.overall || score.accuracy)}</span>
    </span>
  );
}
