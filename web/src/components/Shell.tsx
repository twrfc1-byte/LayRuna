import { NavLink, Outlet } from "react-router-dom";
import { BookOpen, GraduationCap, Home, Layers, Coffee, Settings, UserRound } from "lucide-react";
import { useStore } from "../lib/store";
import { useT } from "../lib/i18n";
import { LogoMark } from "./Brand";
import { OfflineBanner } from "./InstallPrompt";

// LayRunaBar: Home · Classroom · Decks · Café · Study (SF Symbols → lucide equivalents).
export const TABS = [
  { to: "/", key: "tabs.home", Icon: Home },
  { to: "/classroom", key: "tabs.classroom", Icon: BookOpen },
  { to: "/decks", key: "tabs.decks", Icon: Layers },
  { to: "/cafe", key: "tabs.cafe", Icon: Coffee },
  { to: "/hub", key: "tabs.study", Icon: GraduationCap },
];

/** Friendly, non-technical sync notice (details go to the console). */
export function SyncBanner() {
  const { state, dismissError } = useStore();
  const t = useT();
  if (!state.syncError) return null;
  return (
    <div className="error-banner" role="alert">
      <span>{t("errors.network")}</span>
      <button className="link-btn" style={{ color: "inherit" }} onClick={dismissError}>{t("common.ok")}</button>
    </div>
  );
}

export default function Shell() {
  const { state } = useStore();
  const t = useT();
  return (
    <div className="ambient">
      <div className="shell">
        <aside className="sidebar">
          <div className="brand">
            <LogoMark size={34} />
            <span className="wordmark" style={{ fontSize: 18 }}>LAYRUNA</span>
          </div>
          {TABS.map(({ to, key, Icon }) => (
            <NavLink key={to} to={to} end={to === "/"} className={({ isActive }) => `nav-item${isActive ? " active" : ""}`}>
              <Icon size={20} strokeWidth={2} />
              {t(key)}
            </NavLink>
          ))}
          <div className="spacer" />
          <NavLink to="/profile" className={({ isActive }) => `nav-item${isActive ? " active" : ""}`}>
            <UserRound size={20} />
            <span style={{ flex: 1, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>{state.name || t("home.learner")}</span>
            <span className="tier-pill">{t(`subscription.${state.tier}`)}</span>
          </NavLink>
          <NavLink to="/settings" className={({ isActive }) => `nav-item${isActive ? " active" : ""}`}>
            <Settings size={20} />{t("profile.settings_about")}
          </NavLink>
        </aside>
        <main className="main">
          <OfflineBanner offlineText={t("web.pwa.offline")} />
          <SyncBanner />
          <Outlet />
        </main>
      </div>
      <nav className="bottombar">
        {TABS.map(({ to, key, Icon }) => (
          <NavLink key={to} to={to} end={to === "/"} className={({ isActive }) => (isActive ? "active" : "")}>
            {({ isActive }) => (<><Icon size={24} strokeWidth={isActive ? 2.4 : 1.8} />{t(key)}</>)}
          </NavLink>
        ))}
      </nav>
    </div>
  );
}
