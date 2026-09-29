import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import { VitePWA } from "vite-plugin-pwa";

const SUPABASE = "https://hnbhnxbdxrkkprppfwks.supabase.co";
const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\/]/g, "\\$&");
const DAY = 60 * 60 * 24;

export default defineConfig({
  plugins: [
    react(),
    VitePWA({
      registerType: "autoUpdate",
      injectRegister: "auto",
      includeAssets: ["brand/favicon.png", "brand/apple-touch-icon.png", "pwa/apple-touch-icon-180.png"],
      manifest: {
        name: "LayRuna",
        short_name: "LayRuna",
        description: "Layer. Learn. Remember. Learn any language with your AI tutor.",
        theme_color: "#044d68",
        background_color: "#e8f4f8",
        display: "standalone",
        orientation: "portrait-primary",
        start_url: "/",
        scope: "/",
        icons: [
          { src: "/pwa/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
          { src: "/pwa/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
          { src: "/pwa/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
        ],
      },
      workbox: {
        globPatterns: ["**/*.{js,css,html,svg,png,jpg,webp,woff2}"],
        globIgnores: ["**/avatars/**", "**/*.glb"],
        maximumFileSizeToCacheInBytes: 4 * 1024 * 1024,
        navigateFallback: "/index.html",
        navigateFallbackDenylist: [/^\/auth\//, /^\/api\//],
        cleanupOutdatedCaches: true,
        runtimeCaching: [
          {
            // Avatar models: large, rarely change — cache on first use.
            urlPattern: ({ url, sameOrigin }) => sameOrigin && /^\/avatars\/.+\.glb$/.test(url.pathname),
            handler: "CacheFirst",
            options: {
              cacheName: "avatars",
              expiration: { maxEntries: 10, maxAgeSeconds: 30 * DAY },
              cacheableResponse: { statuses: [0, 200] },
            },
          },
          {
            // Deck/card content: shared, read-mostly — serve cached, refresh in background.
            urlPattern: new RegExp(`^${esc(SUPABASE)}/rest/v1/(decks|cards)(\\?.*|/.*)?$`),
            method: "GET",
            handler: "StaleWhileRevalidate",
            options: {
              cacheName: "layruna-decks",
              expiration: { maxEntries: 400, maxAgeSeconds: 30 * DAY },
              cacheableResponse: { statuses: [200] },
            },
          },
          // User-specific tables (profiles, progress) are deliberately NOT cached: cache keys are
          // URLs, not users, so a shared device could show one learner's data to another offline.
          {
            urlPattern: /^https:\/\/fonts\.googleapis\.com\/.*/i,
            handler: "CacheFirst",
            options: {
              cacheName: "google-fonts-css",
              expiration: { maxEntries: 10, maxAgeSeconds: 365 * DAY },
              cacheableResponse: { statuses: [0, 200] },
            },
          },
          {
            urlPattern: /^https:\/\/fonts\.gstatic\.com\/.*/i,
            handler: "CacheFirst",
            options: {
              cacheName: "google-fonts-files",
              expiration: { maxEntries: 30, maxAgeSeconds: 365 * DAY },
              cacheableResponse: { statuses: [0, 200] },
            },
          },
        ],
      },
      devOptions: { enabled: false },
    }),
  ],
  server: { port: 5173 },
});
