# LayRuna Design — Accessibility & Typography (ADA / WCAG 2.1 AA)

Use this as the single reference for **consistent text** and **accessibility** across the app.

---

## Typography

- **Use design system typography only.** Prefer `LayRunaTheme.Typography` (in `LayRunaDesignSystemV2.swift`) for all text. Avoid raw `.font(.system(size: X))` so that Dynamic Type can scale text.
- **Minimum sizes (readability / ADA):**
  - **Body / secondary text:** 15pt minimum (e.g. `Typography.body(15)` or `Typography.body(16)`).
  - **Captions / tertiary:** 12pt minimum (e.g. `Typography.caption(12)`).
  - **Monospaced (stats, badges):** 12pt minimum (e.g. `Typography.mono(12)`).
- **Semantic roles:**
  - **Primary content:** `LayRunaTheme.Purple.textPrimary` (or Gold equivalent).
  - **Secondary:** `textSecondary`.
  - **Tertiary / hints:** `textMuted` (contrast is tuned for ≥4.5:1 on surface).

---

## Color & Contrast (WCAG 2.1 AA)

- **Normal text:** Contrast ratio ≥ **4.5:1** against the background.
- **Large text** (18pt+ or 14pt+ bold): ≥ **3:1**.
- Theme colors in `LayRunaTheme.Purple` and `LayRunaTheme.Gold` use `textPrimary`, `textSecondary`, and `textMuted` that meet these ratios on the defined surface colors. Use these semantic colors instead of ad‑hoc grays or `.secondary`.

---

## Accessibility (VoiceOver & Switch Control)

- **Every interactive element** (buttons, links, tabs, toggles) must have an **`accessibilityLabel`** that clearly describes the control (e.g. “Mark as hard”, “Stop recording”).
- **Optional but recommended:** Add **`accessibilityHint`** for non‑obvious actions (e.g. “This card will appear in Drills”).
- **Touch targets:** Minimum **44×44 pt**. Use `.minTouchTarget()` (in `LayRunaDesignSystemV2`) on icon‑only or small buttons.
- **Helper:** Use `layRunaAccessibility(label:hint:value:)` when setting both label and optional hint/value.

---

## Consistency checklist

- [ ] All user-facing text uses `LayRunaTheme.Typography.*` (or `LayRunaDesignSystem.*` where that system is still in use).
- [ ] No body or caption text below 12pt; body-style text at least 15pt.
- [ ] Text colors use `textPrimary` / `textSecondary` / `textMuted` (or theme equivalents), not arbitrary grays.
- [ ] Buttons and tappable elements have `accessibilityLabel` (and hint where helpful).
- [ ] Small or icon-only buttons use `minTouchTarget()` or an equivalent 44pt hit area.
