// AppLanguages.all from LayRunaOnboardingFlow.swift. `code` is the 2-letter DB
// code used by decks.language_code / decks.base_language; `tts` is the full
// locale stored in profiles.target_language and used for speech.

export interface Language {
  code: string;
  tts: string;
  name: string; // English name, as stored in profiles.*_language_name
  native: string; // endonym, shown in pickers so they read in any UI language
  flag: string;
  rtl?: boolean;
}

export const LANGUAGES: Language[] = [
  { code: "en", tts: "en-US", name: "English (US)", native: "English (US)", flag: "🇺🇸" },
  { code: "en", tts: "en-GB", name: "English (UK)", native: "English (UK)", flag: "🇬🇧" },
  { code: "es", tts: "es-ES", name: "Spanish (Spain)", native: "Español (España)", flag: "🇪🇸" },
  { code: "es", tts: "es-MX", name: "Spanish (Mexico)", native: "Español (México)", flag: "🇲🇽" },
  { code: "fr", tts: "fr-FR", name: "French", native: "Français", flag: "🇫🇷" },
  { code: "de", tts: "de-DE", name: "German", native: "Deutsch", flag: "🇩🇪" },
  { code: "it", tts: "it-IT", name: "Italian", native: "Italiano", flag: "🇮🇹" },
  { code: "pt", tts: "pt-PT", name: "Portuguese", native: "Português", flag: "🇵🇹" },
  { code: "ca", tts: "ca-ES", name: "Catalan", native: "Català", flag: "🏴" },
  { code: "ja", tts: "ja-JP", name: "Japanese", native: "日本語", flag: "🇯🇵" },
  { code: "ko", tts: "ko-KR", name: "Korean", native: "한국어", flag: "🇰🇷" },
  { code: "zh", tts: "zh-CN", name: "Mandarin", native: "中文 (普通话)", flag: "🇨🇳" },
  { code: "ru", tts: "ru-RU", name: "Russian", native: "Русский", flag: "🇷🇺" },
  { code: "ar", tts: "ar-SA", name: "Arabic", native: "العربية", flag: "🇸🇦", rtl: true },
  { code: "nl", tts: "nl-NL", name: "Dutch", native: "Nederlands", flag: "🇳🇱" },
  { code: "hi", tts: "hi-IN", name: "Hindi", native: "हिन्दी", flag: "🇮🇳" },
];

export const byTts = (tts: string) => LANGUAGES.find((l) => l.tts.toLowerCase() === tts.toLowerCase());
export const byCode = (code: string) => LANGUAGES.find((l) => l.code === code);
export const regionsFor = (code: string) => LANGUAGES.filter((l) => l.code === code);
/** One entry per language (first region wins), for pickers. */
export const uniqueLanguages = (codes?: string[]) =>
  LANGUAGES.filter((l, i, all) => all.findIndex((x) => x.code === l.code) === i && (!codes || codes.includes(l.code)));

/** Resolve profiles.target_language, which may be a full locale ("es-MX") or legacy 2-letter code. */
export function resolveLanguage(value: string | null | undefined, fallback: Language): Language {
  if (!value) return fallback;
  return byTts(value) ?? byCode(value.slice(0, 2).toLowerCase()) ?? fallback;
}

export const shortName = (l: Language) => l.native.replace(/\s*\(.*\)/, "");

/** Deck pairs in Supabase (base → targets) at the time of writing; refreshed live at runtime. */
export const FALLBACK_PAIRS: Record<string, string[]> = {
  en: ["ar", "ca", "de", "es", "fr", "hi", "it", "ja", "ko", "pt", "ru", "zh"],
  es: ["en"],
  ca: ["en", "es"],
  fr: ["en", "es"],
  de: ["en", "es"],
  it: ["en", "es"],
  pt: ["en", "es"],
};

// Target-language lines for the offline Café tutor (the iOS fallback replies
// are Spanish-only). {w} = a vocabulary word, {name} = tutor, {code} = layer.
export interface TutorLines { praise: string[]; used: string; model: string; elicit: string; tryTarget: string; allDone: string; opening: string; openingWord: string; complete: string; /** base-language gloss of tryTarget, {lang} = target name */ tryIn?: string }

export const TUTOR_LINES: Record<string, TutorLines> = {
  en: { tryIn: "Let's try that in {lang}!", praise: ["Very good!", "Excellent!", "Great!", "Perfect!"], used: "“{w}” — you used it perfectly!", model: "I say “{w}” all the time.", elicit: "And you? When would you say it?", tryTarget: "Let's try that in English!", allDone: "You've used all of today's words! What else would you like to talk about?", opening: "Hi! I'm {name}.", openingWord: "Today we're practising words like “{w}”.", complete: "🎉 You've completed the vocabulary for layer {code}!" },
  es: { tryIn: "¡Vamos a intentarlo en {lang}!", praise: ["¡Muy bien!", "¡Excelente!", "¡Genial!", "¡Perfecto!"], used: "«{w}»: ¡lo usaste perfecto!", model: "Yo digo «{w}» todo el tiempo.", elicit: "¿Y tú? ¿Cuándo lo dirías?", tryTarget: "¡Vamos a intentarlo en español!", allDone: "¡Ya usaste todas las palabras de hoy! ¿De qué más quieres hablar?", opening: "¡Hola! Soy {name}.", openingWord: "Hoy practicamos palabras como «{w}».", complete: "🎉 ¡Has completado el vocabulario del nivel {code}!" },
  ca: { tryIn: "Provem-ho en {lang}!", praise: ["Molt bé!", "Excel·lent!", "Genial!", "Perfecte!"], used: "«{w}»: l'has fet servir perfectament!", model: "Jo dic «{w}» tot el temps.", elicit: "I tu? Quan ho diries?", tryTarget: "Provem-ho en català!", allDone: "Ja has fet servir totes les paraules d'avui! De què més vols parlar?", opening: "Hola! Soc {name}.", openingWord: "Avui practiquem paraules com «{w}».", complete: "🎉 Has completat el vocabulari del nivell {code}!" },
  fr: { tryIn: "Essayons en {lang} !", praise: ["Très bien !", "Excellent !", "Génial !", "Parfait !"], used: "« {w} » : tu l'as parfaitement utilisé !", model: "Je dis « {w} » tout le temps.", elicit: "Et toi ? Quand le dirais-tu ?", tryTarget: "Essayons en français !", allDone: "Tu as utilisé tous les mots du jour ! De quoi veux-tu parler ?", opening: "Salut ! Je suis {name}.", openingWord: "Aujourd'hui, on pratique des mots comme « {w} ».", complete: "🎉 Tu as terminé le vocabulaire du niveau {code} !" },
  de: { tryIn: "Versuchen wir es auf {lang}!", praise: ["Sehr gut!", "Ausgezeichnet!", "Super!", "Perfekt!"], used: "„{w}“ – perfekt verwendet!", model: "Ich sage „{w}“ ständig.", elicit: "Und du? Wann würdest du es sagen?", tryTarget: "Versuchen wir es auf Deutsch!", allDone: "Du hast alle Wörter von heute benutzt! Worüber möchtest du noch sprechen?", opening: "Hallo! Ich bin {name}.", openingWord: "Heute üben wir Wörter wie „{w}“.", complete: "🎉 Du hast den Wortschatz von Stufe {code} geschafft!" },
  it: { tryIn: "Proviamo in {lang}!", praise: ["Molto bene!", "Eccellente!", "Fantastico!", "Perfetto!"], used: "«{w}»: l'hai usato perfettamente!", model: "Io dico «{w}» continuamente.", elicit: "E tu? Quando lo diresti?", tryTarget: "Proviamo in italiano!", allDone: "Hai usato tutte le parole di oggi! Di cos'altro vuoi parlare?", opening: "Ciao! Sono {name}.", openingWord: "Oggi pratichiamo parole come «{w}».", complete: "🎉 Hai completato il vocabolario del livello {code}!" },
  pt: { tryIn: "Vamos tentar em {lang}!", praise: ["Muito bem!", "Excelente!", "Ótimo!", "Perfeito!"], used: "«{w}»: usaste perfeitamente!", model: "Eu digo «{w}» o tempo todo.", elicit: "E tu? Quando dirias isso?", tryTarget: "Vamos tentar em português!", allDone: "Já usaste todas as palavras de hoje! Sobre o que mais queres falar?", opening: "Olá! Sou {name}.", openingWord: "Hoje praticamos palavras como «{w}».", complete: "🎉 Completaste o vocabulário do nível {code}!" },
  ja: { praise: ["とても良いです！", "素晴らしい！", "すごい！", "完璧！"], used: "「{w}」完璧に使えましたね！", model: "私はいつも「{w}」と言います。", elicit: "あなたはいつ言いますか？", tryTarget: "日本語で言ってみましょう！", allDone: "今日の単語を全部使いました！ほかに何を話したいですか？", opening: "こんにちは！{name}です。", openingWord: "今日は「{w}」のような言葉を練習します。", complete: "🎉 レイヤー{code}の単語をクリアしました！" },
  ko: { praise: ["아주 좋아요!", "훌륭해요!", "멋져요!", "완벽해요!"], used: "\"{w}\" 완벽하게 썼어요!", model: "저는 \"{w}\"라는 말을 자주 해요.", elicit: "당신은 언제 그 말을 하나요?", tryTarget: "한국어로 해 봐요!", allDone: "오늘의 단어를 모두 썼어요! 또 무엇에 대해 이야기할까요?", opening: "안녕하세요! 저는 {name}이에요.", openingWord: "오늘은 \"{w}\" 같은 단어를 연습해요.", complete: "🎉 레이어 {code} 어휘를 완료했어요!" },
  zh: { praise: ["很好！", "太棒了！", "真不错！", "完美！"], used: "“{w}”——你用得非常好！", model: "我经常说“{w}”。", elicit: "你呢？你什么时候会说？", tryTarget: "我们用中文试试吧！", allDone: "今天的词你都用过了！还想聊什么？", opening: "你好！我是{name}。", openingWord: "今天我们练习像“{w}”这样的词。", complete: "🎉 你完成了第{code}层的词汇！" },
  ru: { praise: ["Очень хорошо!", "Отлично!", "Здорово!", "Идеально!"], used: "«{w}» — ты использовал это идеально!", model: "Я постоянно говорю «{w}».", elicit: "А ты? Когда бы ты это сказал?", tryTarget: "Давай попробуем по-русски!", allDone: "Ты использовал все слова на сегодня! О чём ещё поговорим?", opening: "Привет! Я {name}.", openingWord: "Сегодня мы тренируем такие слова, как «{w}».", complete: "🎉 Ты освоил словарь уровня {code}!" },
  ar: { praise: ["أحسنت!", "ممتاز!", "رائع!", "مثالي!"], used: "«{w}» — استخدمتها بشكل مثالي!", model: "أقول «{w}» طوال الوقت.", elicit: "وأنت؟ متى تقولها؟", tryTarget: "لنجرب بالعربية!", allDone: "استخدمت كل كلمات اليوم! عن ماذا تريد أن نتحدث أيضًا؟", opening: "مرحبًا! أنا {name}.", openingWord: "اليوم نتدرب على كلمات مثل «{w}».", complete: "🎉 أكملت مفردات المستوى {code}!" },
  nl: { praise: ["Heel goed!", "Uitstekend!", "Geweldig!", "Perfect!"], used: "‘{w}’ — perfect gebruikt!", model: "Ik zeg ‘{w}’ de hele tijd.", elicit: "En jij? Wanneer zou je het zeggen?", tryTarget: "Laten we het in het Nederlands proberen!", allDone: "Je hebt alle woorden van vandaag gebruikt! Waar wil je nog over praten?", opening: "Hoi! Ik ben {name}.", openingWord: "Vandaag oefenen we woorden zoals ‘{w}’.", complete: "🎉 Je hebt de woordenschat van laag {code} voltooid!" },
  hi: { praise: ["बहुत अच्छा!", "शानदार!", "बढ़िया!", "एकदम सही!"], used: "“{w}” — आपने इसे बिल्कुल सही इस्तेमाल किया!", model: "मैं हमेशा “{w}” कहता हूँ।", elicit: "और आप? आप इसे कब कहेंगे?", tryTarget: "चलिए हिंदी में कोशिश करते हैं!", allDone: "आपने आज के सारे शब्द इस्तेमाल कर लिए! और किस बारे में बात करें?", opening: "नमस्ते! मैं {name} हूँ।", openingWord: "आज हम “{w}” जैसे शब्दों का अभ्यास करेंगे।", complete: "🎉 आपने स्तर {code} की शब्दावली पूरी कर ली!" },
};

/**
 * Language name in the UI language via Intl.DisplayNames, cased as that
 * language writes it mid-sentence ("castellà" in Catalan, "Spanisch" in German).
 */
export function langName(code: string, uiLang: string): string {
  try {
    const n = new Intl.DisplayNames([uiLang], { type: "language" }).of(code);
    if (n && n !== code) return n;
  } catch { /* older browsers */ }
  return byCode(code)?.native ?? code;
}
