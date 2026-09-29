/** Renders **target** phrases from the tutor brain in bold olive, like the iOS lesson text. */
export default function Rich({ text, lang }: { text: string; lang: string }) {
  return <>{text.split(/\*\*(.+?)\*\*/g).map((part, k) => (k % 2 ? <strong key={k} lang={lang} style={{ color: "var(--olive)" }}>{part}</strong> : part))}</>;
}
