// LayRuna Logo Guide: olive #87702c + blue #044d68, logo type Ofelia Display
// Bold, tagline "LAYER. LEARN. REMEMBER." The artwork files are the iOS assets
// (LayRunaLogoFull, AppIcon); the mark is a vector trace of the icon.

/** Full lockup: mark + LAYRUNA + tagline (LayRunaFullLogo). */
export function LogoFull({ width = 200 }: { width?: number }) {
  return <img src="/brand/logo-full.png" alt="LayRuna — Layer. Learn. Remember." width={width} style={{ height: "auto", display: "block", margin: "0 auto" }} />;
}

/** LR monogram, full colour or one colour (logo guide mono variant). */
export function LogoMark({ size = 32, mono }: { size?: number; mono?: "white" | "black" }) {
  const olive = mono === "white" ? "#fff" : mono === "black" ? "#1e1c16" : "#87702c";
  const blue = mono === "white" ? "#fff" : mono === "black" ? "#1e1c16" : "#044d68";
  return (
    <svg width={size} height={size * 0.78} viewBox="70 80 885 690" role="img" aria-label="LayRuna">
      <path fill={olive} d="M80 378H224L461 614L559 517L631 589L461 760Z" />
      <path fill={blue} d="M290 378L517 152C600 70 760 80 822 190C872 280 852 362 800 420L738 483L942 688H797L594 485L722 356C762 316 757 247 717 216C677 186 621 190 591 218L362 450Z" />
    </svg>
  );
}

/** App-icon tile from the logo guide: white lockup on blue or olive. */
export function AppIcon({ size = 44, tone = "blue" }: { size?: number; tone?: "blue" | "olive" }) {
  return (
    <span className={`app-icon ${tone}`} style={{ width: size, height: size, borderRadius: size * 0.22 }} aria-hidden>
      <img src="/brand/icon.png" alt="" style={{ width: "78%", height: "78%" }} />
    </span>
  );
}

export function Tagline() {
  return <div className="tagline">LAYER. LEARN. REMEMBER.</div>;
}
