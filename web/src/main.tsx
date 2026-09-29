import React from "react";
import ReactDOM from "react-dom/client";
import { BrowserRouter } from "react-router-dom";
import App from "./App";
import { StoreProvider, useStore } from "./lib/store";
import { I18nProvider } from "./lib/i18n";
import "./styles.css";

/** UI language follows the learner's base language (LocalizationService.setLanguage). */
function Localized() {
  const { state } = useStore();
  return (
    <I18nProvider lang={state.baseLang.code}>
      <BrowserRouter>
        <App />
      </BrowserRouter>
    </I18nProvider>
  );
}

ReactDOM.createRoot(document.getElementById("root")!).render(
  <React.StrictMode>
    <StoreProvider>
      <Localized />
    </StoreProvider>
  </React.StrictMode>,
);
