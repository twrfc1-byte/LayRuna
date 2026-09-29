import { Navigate, Route, Routes } from "react-router-dom";
import { useStore } from "./lib/store";
import { useT } from "./lib/i18n";
import { LogoFull } from "./components/Brand";
import Shell from "./components/Shell";
import Auth, { ResetPassword } from "./screens/Auth";
import Onboarding from "./screens/Onboarding";
import Home from "./screens/Home";
import Decks from "./screens/Decks";
import LayerStudy, { CustomStudy, ReviewSession } from "./screens/LayerStudy";
import Classroom from "./screens/Classroom";
import Lesson from "./screens/Lesson";
import Cafe from "./screens/Cafe";
import StudyHub from "./screens/StudyHub";
import Profile from "./screens/Profile";
import Settings from "./screens/Settings";
import AboutMe from "./screens/AboutMe";
import FlashMatch from "./screens/games/FlashMatch";
import SpeedRound from "./screens/games/SpeedRound";
import ListenPick from "./screens/games/ListenPick";
import SentenceBuilder from "./screens/games/SentenceBuilder";
import SayIt from "./screens/games/SayIt";

/** AppRootView loading state: gold ambient + full logo + spinner. */
function Loading() {
  const t = useT();
  return (
    <div className="ambient theme-gold loading-screen">
      <div>
        <LogoFull width={200} />
        <div className="spinner" />
        <div className="caption">{t("home.preparing_session")}</div>
      </div>
    </div>
  );
}

// Mirrors AppRootView: signed out → auth, no placement → onboarding, else tabs.
export default function App() {
  const { state } = useStore();
  if (state.phase === "loading") return <Loading />;
  if (state.phase === "recovery") return <ResetPassword />;
  if (state.phase === "signedOut") return <Auth />;
  if (!state.onboarded) return <Onboarding />;

  return (
    <Routes>
      <Route path="/study/custom/:deckId" element={<CustomStudy />} />
      <Route path="/study/:code" element={<LayerStudy />} />
      <Route path="/review" element={<ReviewSession />} />
      <Route path="/lesson/:code" element={<Lesson />} />
      <Route path="/games/flash-match" element={<FlashMatch />} />
      <Route path="/games/speed-round" element={<SpeedRound />} />
      <Route path="/games/listen-pick" element={<ListenPick />} />
      <Route path="/games/sentence-builder" element={<SentenceBuilder />} />
      <Route path="/games/say-it" element={<SayIt />} />
      <Route element={<Shell />}>
        <Route path="/" element={<Home />} />
        <Route path="/classroom" element={<Classroom />} />
        <Route path="/decks" element={<Decks />} />
        <Route path="/cafe" element={<Cafe />} />
        <Route path="/hub" element={<StudyHub />} />
        <Route path="/profile" element={<Profile />} />
        <Route path="/settings" element={<Settings />} />
        <Route path="/about-me" element={<AboutMe />} />
      </Route>
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}
