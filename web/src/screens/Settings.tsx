import { useEffect, useState, type ReactNode } from "react";
import { PACES, TUTORS, type Pace } from "../data/content";
import { FALLBACK_PAIRS, LANGUAGES, regionsFor, uniqueLanguages, type Language } from "../data/languages";
import { TIER_LIMITS } from "../lib/rules";
import { loadPairs } from "../lib/supabase";
import { useT } from "../lib/i18n";
import { useStore } from "../lib/store";
import Paywall from "../components/Paywall";
import RedeemCode from "../components/RedeemCode";

// SettingsView: iOS grouped lists.
function Group({ title, children, footer }: { title: string; children: ReactNode; footer?: string }) {
  return (
    <section>
      <div className="list-head">{title}</div>
      <div className="list-card">{children}</div>
      {footer && <p className="caption" style={{ margin: "8px 16px 0" }}>{footer}</p>}
    </section>
  );
}
function Row({ label, hint, children }: { label: string; hint?: string; children?: ReactNode }) {
  return (
    <div className="list-row">
      <span style={{ minWidth: 0 }}><span style={{ display: "block" }}>{label}</span>{hint && <span className="caption">{hint}</span>}</span>
      <span className="row" style={{ gap: 10 }}>{children}</span>
    </div>
  );
}

const selectStyle = { width: "auto", minHeight: 40, padding: "6px 12px", fontSize: 16, border: 0, background: "#f2f2f7" };

export default function Settings() {
  const t = useT();
  const s = useStore();
  const { state } = s;
  const [paywall, setPaywall] = useState(false);
  const [pairs, setPairs] = useState(FALLBACK_PAIRS);
  useEffect(() => { loadPairs().then((p) => p && setPairs(p)); }, []);
  const limits = TIER_LIMITS[state.tier];
  const fmt = (n: number) => (Number.isFinite(n) ? String(n) : "∞");

  const pickBase = (code: string) => {
    const base = regionsFor(code).find((r) => r.tts === state.baseLang.tts) ?? regionsFor(code)[0];
    const targets = pairs[code] ?? [];
    const target = targets.includes(state.targetLang.code) ? state.targetLang : uniqueLanguages(targets)[0] ?? state.targetLang;
    s.setLanguages(base, target);
  };
  const pickTarget = (tts: string) => s.setLanguages(state.baseLang, LANGUAGES.find((l) => l.tts === tts) as Language);

  return (
    <div className="theme-system" style={{ maxWidth: 680 }}>
      <h1 className="large-title">{t("profile.settings_about")}</h1>

      <Group title={t("settings.account")}>
        <Row label={state.name || t("home.learner")} hint={state.email} />
        <Row label="">
          <button className="link-btn" style={{ color: "var(--error)" }} onClick={s.signOut}>{t("settings.sign_out")}</button>
        </Row>
      </Group>

      <Group title={t("subscription.title")}>
        <Row label={t(`subscription.${state.tier}`)}>
          <button className="link-btn" onClick={() => setPaywall(true)}>{t("paywall.choose_plan")}</button>
        </Row>
        <Row label={t("paywall.unlimited_decks")}><span className="subhead">{state.today.decks} / {fmt(limits.decks)}</span></Row>
        <Row label={t("games.games_played")}><span className="subhead">{state.today.games} / {fmt(limits.games)}</span></Row>
        <Row label={t("cafe.practice_cafe")}><span className="subhead">{fmt(limits.cafeMinutes)} {t("time.minutes")}</span></Row>
        <div style={{ padding: 16 }}><RedeemCode compact /></div>
      </Group>

      <Group title={t("settings.language_settings")}>
        <Row label={t("settings.i_speak")} hint={t("settings.native_language_hint")}>
          <select className="text-input" style={selectStyle} value={state.baseLang.code} onChange={(e) => pickBase(e.target.value)}>
            {uniqueLanguages(Object.keys(pairs)).map((l) => <option key={l.code} value={l.code}>{l.flag} {l.native.replace(/\s*\(.*\)/, "")}</option>)}
          </select>
        </Row>
        <Row label={t("settings.i_want_to_learn")}>
          <select className="text-input" style={selectStyle} value={state.targetLang.tts} onChange={(e) => pickTarget(e.target.value)}>
            {LANGUAGES.filter((l) => (pairs[state.baseLang.code] ?? []).includes(l.code)).map((l) => <option key={l.tts} value={l.tts}>{l.flag} {l.native}</option>)}
          </select>
        </Row>
        {regionsFor(state.baseLang.code).length > 1 && (
          <Row label={t("settings.region_section_base")}>
            <select className="text-input" style={selectStyle} value={state.baseLang.tts} onChange={(e) => s.setLanguages(LANGUAGES.find((l) => l.tts === e.target.value)!, state.targetLang)}>
              {regionsFor(state.baseLang.code).map((l) => <option key={l.tts} value={l.tts}>{l.flag} {l.native}</option>)}
            </select>
          </Row>
        )}
      </Group>

      <Group title={t("settings.study_preferences")} footer={t("settings.flip_explanation", { target: state.targetLang.native, base: state.baseLang.native })}>
        <Row label={t("goals.choose_pace")}>
          <select className="text-input" style={selectStyle} value={state.pace} onChange={(e) => s.setPace(e.target.value as Pace)}>
            {(Object.keys(PACES) as Pace[]).map((p) => <option key={p} value={p}>{t(`pace.${p}`)}</option>)}
          </select>
        </Row>
        <Row label={t("settings.current_tutor")}>
          <select className="text-input" style={selectStyle} value={state.tutorId} onChange={(e) => s.setTutor(e.target.value)}>
            {TUTORS.map((tu) => <option key={tu.id} value={tu.id}>{tu.name} · {t(tu.nameKey)}</option>)}
          </select>
        </Row>
        <Row label={`${t("settings.speech_speed")} · ${state.speechRate.toFixed(1)}×`}>
          <input type="range" min={0.5} max={1.2} step={0.1} value={state.speechRate} onChange={(e) => s.set({ speechRate: Number(e.target.value) })} aria-label={t("settings.speech_speed")} />
        </Row>
        <Row label={t("settings.flip_card_direction")}>
          <input type="checkbox" checked={state.showTargetFirst} onChange={(e) => s.set({ showTargetFirst: e.target.checked })} style={{ width: 22, height: 22, accentColor: "var(--success)" }} aria-label={t("settings.flip_card_direction")} />
        </Row>
      </Group>

      <Group title={t("settings.data_privacy")} footer={t("settings.data_explanation")}>
        <Row label="">
          <button className="link-btn" style={{ color: "var(--error)" }} onClick={() => confirm(t("settings.data_explanation")) && s.resetProgress()}>{t("settings.reset_all_progress")}</button>
        </Row>
      </Group>

      <Group title={t("settings.about")}>
        <Row label="LayRuna"><span className="tagline">LAYER. LEARN. REMEMBER.</span></Row>
        <Row label={t("settings.privacy_policy")}>
          <a href="https://LayRuna.app/privacy" target="_blank" rel="noreferrer">{t("subscription.privacy")}</a>
          <a href="https://LayRuna.app/terms" target="_blank" rel="noreferrer">{t("subscription.terms")}</a>
        </Row>
      </Group>
      {paywall && <Paywall onClose={() => setPaywall(false)} />}
    </div>
  );
}
