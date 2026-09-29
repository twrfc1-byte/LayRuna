import { useState } from "react";
import { Download, Share, WifiOff, X } from "lucide-react";
import { useInstallPrompt, useIsOffline } from "../lib/pwa";

const DISMISS_KEY = "layruna.installPrompt.dismissed";

function readDismissed(): boolean {
  try {
    return localStorage.getItem(DISMISS_KEY) === "1";
  } catch {
    return false;
  }
}

function writeDismissed() {
  try {
    localStorage.setItem(DISMISS_KEY, "1");
  } catch {
    /* storage unavailable — dismissal lasts for this session only */
  }
}

export interface InstallPromptProps {
  title?: string;
  body?: string;
  installLabel?: string;
  iosHint?: string;
  dismissLabel?: string;
  className?: string;
}

export function InstallPrompt({
  title = "Install LayRuna",
  body = "Add LayRuna to your home screen for quick access and offline decks.",
  installLabel = "Install",
  iosHint = "Tap Share, then Add to Home Screen",
  dismissLabel = "Dismiss",
  className,
}: InstallPromptProps) {
  const { canInstall, promptInstall, isStandalone, isIOS } = useInstallPrompt();
  const [dismissed, setDismissed] = useState<boolean>(readDismissed);

  const showIOS = isIOS && !canInstall;
  if (isStandalone || dismissed || (!canInstall && !showIOS)) return null;

  const dismiss = () => {
    writeDismissed();
    setDismissed(true);
  };

  const install = async () => {
    const outcome = await promptInstall();
    if (outcome === "accepted") setDismissed(true);
  };

  return (
    <div className={`card${className ? ` ${className}` : ""}`} role="region" aria-label={title}>
      <div className="row between" style={{ alignItems: "flex-start", gap: 12 }}>
        <div style={{ display: "flex", flexDirection: "column", gap: 4 }}>
          <div className="headline">{title}</div>
          <div className="subhead">{body}</div>
        </div>
        <button type="button" className="btn btn-ghost" onClick={dismiss} aria-label={dismissLabel} style={{ padding: 8 }}>
          <X size={18} />
        </button>
      </div>
      <div style={{ marginTop: 12 }}>
        {canInstall ? (
          <button type="button" className="btn btn-primary" onClick={install}>
            <Download size={18} /> {installLabel}
          </button>
        ) : (
          <div className="subhead row" style={{ gap: 8, alignItems: "center" }}>
            <Share size={18} aria-hidden="true" /> <span>{iosHint}</span>
          </div>
        )}
      </div>
    </div>
  );
}

export interface OfflineBannerProps {
  offlineText?: string;
  className?: string;
}

export function OfflineBanner({
  offlineText = "You're offline — decks you've opened are still available.",
  className,
}: OfflineBannerProps) {
  const offline = useIsOffline();
  if (!offline) return null;
  return (
    <div className={`notice${className ? ` ${className}` : ""}`} role="status" aria-live="polite" style={{ display: "flex", gap: 8, alignItems: "center" }}>
      <WifiOff size={16} aria-hidden="true" /> <span>{offlineText}</span>
    </div>
  );
}

export default InstallPrompt;
