//
//  TutorPhrases.swift
//  LayRuna
//
//  Short, fixed tutor lines spoken/shown in the learner's TARGET language
//  (fallback replies, praise, completion announcements, voice previews).
//  UI strings live in strings_{lang}.json; these can't, because they follow the
//  language being learned, not the interface language. Mirrors TUTOR_LINES in
//  web/src/data/languages.ts. Unknown codes fall back to English.
//

import Foundation

struct TutorPhrases {
    let hello: String
    let praise: [String]
    let continueLine: String
    let goodbye: String
    /// "{code}" = layer code
    let complete: String
    let allDone: String
    /// "{name}" = tutor name
    let opening: String
    let letsLearn: String
    /// "{code}", "{name}" (layer name), "{words}"
    let recap: String
    let goodMorning: String
    let flag: String

    /// Phrases for a language code ("es", "es-ES", "pt-BR" …).
    static func forLanguage(_ code: String) -> TutorPhrases {
        let key = String(code.lowercased().prefix(2))
        return table[key] ?? table["en"]!
    }

    func completeLine(layerCode: String) -> String {
        complete.replacingOccurrences(of: "{code}", with: layerCode.uppercased())
    }

    /// "🎉 Excellent! You've used all of today's words! …"
    var celebrationLine: String {
        "🎉 \(praise.count > 1 ? praise[1] : praise[0]) \(allDone)"
    }

    func openingLine(name: String) -> String {
        opening.replacingOccurrences(of: "{name}", with: name)
    }

    func recapLine(layerCode: String, layerName: String, words: String) -> String {
        recap
            .replacingOccurrences(of: "{code}", with: layerCode.uppercased())
            .replacingOccurrences(of: "{name}", with: layerName)
            .replacingOccurrences(of: "{words}", with: words)
    }

    private static let table: [String: TutorPhrases] = [
        "en": TutorPhrases(
            hello: "Hi!", praise: ["Very good!", "Excellent!", "Great!", "Perfect!"],
            continueLine: "Let's continue", goodbye: "Goodbye",
            complete: "🎉 You've completed the vocabulary for layer {code}!",
            allDone: "You've used all of today's words! What else would you like to talk about?",
            opening: "Hi! I'm {name}.", letsLearn: "Let's learn together!",
            recap: "Perfect. Let's go over the {code} {name} lesson again.\nToday we're practising these words and structures: {words}.\nNow make a sentence using at least two of them, and I'll help you improve it.",
            goodMorning: "Good morning", flag: "🇬🇧"),
        "es": TutorPhrases(
            hello: "¡Hola!", praise: ["¡Muy bien!", "¡Excelente!", "¡Genial!", "¡Perfecto!"],
            continueLine: "Continuar", goodbye: "Adiós",
            complete: "🎉 ¡Has completado el vocabulario del nivel {code}!",
            allDone: "¡Ya usaste todas las palabras de hoy! ¿De qué más quieres hablar?",
            opening: "¡Hola! Soy {name}.", letsLearn: "¡Vamos a aprender juntos!",
            recap: "Perfecto. Repetimos la lección de {code} {name}.\nHoy practicamos estas palabras y estructuras: {words}.\nAhora crea una frase usando al menos dos de ellas, y luego te ayudo a mejorarla.",
            goodMorning: "Buenos días", flag: "🇪🇸"),
        "ca": TutorPhrases(
            hello: "Hola!", praise: ["Molt bé!", "Excel·lent!", "Genial!", "Perfecte!"],
            continueLine: "Continuem", goodbye: "Adéu",
            complete: "🎉 Has completat el vocabulari del nivell {code}!",
            allDone: "Ja has fet servir totes les paraules d'avui! De què més vols parlar?",
            opening: "Hola! Soc {name}.", letsLearn: "Aprenguem junts!",
            recap: "Perfecte. Repetim la lliçó de {code} {name}.\nAvui practiquem aquestes paraules i estructures: {words}.\nAra fes una frase amb almenys dues d'aquestes paraules, i després t'ajudo a millorar-la.",
            goodMorning: "Bon dia", flag: "💬"),
        "fr": TutorPhrases(
            hello: "Salut !", praise: ["Très bien !", "Excellent !", "Génial !", "Parfait !"],
            continueLine: "Continuons", goodbye: "Au revoir",
            complete: "🎉 Tu as terminé le vocabulaire du niveau {code} !",
            allDone: "Tu as utilisé tous les mots du jour ! De quoi veux-tu parler ?",
            opening: "Salut ! Je suis {name}.", letsLearn: "Apprenons ensemble !",
            recap: "Parfait. On reprend la leçon {code} {name}.\nAujourd'hui, on pratique ces mots et ces structures : {words}.\nMaintenant, fais une phrase avec au moins deux d'entre eux, puis je t'aide à l'améliorer.",
            goodMorning: "Bonjour", flag: "🇫🇷"),
        "de": TutorPhrases(
            hello: "Hallo!", praise: ["Sehr gut!", "Ausgezeichnet!", "Super!", "Perfekt!"],
            continueLine: "Weiter geht's", goodbye: "Tschüss",
            complete: "🎉 Du hast den Wortschatz von Stufe {code} geschafft!",
            allDone: "Du hast alle Wörter von heute benutzt! Worüber möchtest du noch sprechen?",
            opening: "Hallo! Ich bin {name}.", letsLearn: "Lass uns zusammen lernen!",
            recap: "Perfekt. Wir wiederholen die Lektion {code} {name}.\nHeute üben wir diese Wörter und Strukturen: {words}.\nBilde jetzt einen Satz mit mindestens zwei davon, dann helfe ich dir, ihn zu verbessern.",
            goodMorning: "Guten Morgen", flag: "🇩🇪"),
        "it": TutorPhrases(
            hello: "Ciao!", praise: ["Molto bene!", "Eccellente!", "Fantastico!", "Perfetto!"],
            continueLine: "Continuiamo", goodbye: "Arrivederci",
            complete: "🎉 Hai completato il vocabolario del livello {code}!",
            allDone: "Hai usato tutte le parole di oggi! Di cos'altro vuoi parlare?",
            opening: "Ciao! Sono {name}.", letsLearn: "Impariamo insieme!",
            recap: "Perfetto. Ripassiamo la lezione {code} {name}.\nOggi pratichiamo queste parole e strutture: {words}.\nOra crea una frase usandone almeno due, poi ti aiuto a migliorarla.",
            goodMorning: "Buongiorno", flag: "🇮🇹"),
        "pt": TutorPhrases(
            hello: "Olá!", praise: ["Muito bem!", "Excelente!", "Ótimo!", "Perfeito!"],
            continueLine: "Vamos continuar", goodbye: "Adeus",
            complete: "🎉 Completaste o vocabulário do nível {code}!",
            allDone: "Já usaste todas as palavras de hoje! Sobre o que mais queres falar?",
            opening: "Olá! Sou {name}.", letsLearn: "Vamos aprender juntos!",
            recap: "Perfeito. Vamos repetir a lição {code} {name}.\nHoje praticamos estas palavras e estruturas: {words}.\nAgora cria uma frase com pelo menos duas delas e depois ajudo-te a melhorá-la.",
            goodMorning: "Bom dia", flag: "🇵🇹"),
        "ja": TutorPhrases(
            hello: "こんにちは！", praise: ["とても良いです！", "素晴らしい！", "すごい！", "完璧！"],
            continueLine: "続けましょう", goodbye: "さようなら",
            complete: "🎉 レイヤー{code}の単語をクリアしました！",
            allDone: "今日の単語を全部使いました！ほかに何を話したいですか？",
            opening: "こんにちは！{name}です。", letsLearn: "一緒に学びましょう！",
            recap: "いいですね。{code}「{name}」のレッスンをもう一度やりましょう。\n今日練習する単語と表現はこちらです：{words}。\nこのうち少なくとも2つを使って文を作ってみてください。そのあと、もっと良くするお手伝いをします。",
            goodMorning: "おはようございます", flag: "🇯🇵"),
        "ko": TutorPhrases(
            hello: "안녕하세요!", praise: ["아주 좋아요!", "훌륭해요!", "멋져요!", "완벽해요!"],
            continueLine: "계속해요", goodbye: "안녕히 계세요",
            complete: "🎉 레이어 {code} 어휘를 완료했어요!",
            allDone: "오늘의 단어를 모두 썼어요! 또 무엇에 대해 이야기할까요?",
            opening: "안녕하세요! 저는 {name}이에요.", letsLearn: "함께 배워요!",
            recap: "좋아요. {code} {name} 수업을 다시 해 봐요.\n오늘 연습할 단어와 표현은 이거예요: {words}.\n이 중 적어도 두 개를 사용해서 문장을 만들어 보세요. 그다음에 더 좋게 다듬어 드릴게요.",
            goodMorning: "좋은 아침이에요", flag: "🇰🇷"),
        "zh": TutorPhrases(
            hello: "你好！", praise: ["很好！", "太棒了！", "真不错！", "完美！"],
            continueLine: "继续", goodbye: "再见",
            complete: "🎉 你完成了第{code}层的词汇！",
            allDone: "今天的词你都用过了！还想聊什么？",
            opening: "你好！我是{name}。", letsLearn: "我们一起学习吧！",
            recap: "好的。我们再复习一下 {code}「{name}」这一课。\n今天练习这些词和句型：{words}。\n现在请用其中至少两个造一个句子，然后我帮你改得更好。",
            goodMorning: "早上好", flag: "🇨🇳"),
        "ru": TutorPhrases(
            hello: "Привет!", praise: ["Очень хорошо!", "Отлично!", "Здорово!", "Идеально!"],
            continueLine: "Продолжим", goodbye: "До свидания",
            complete: "🎉 Ты освоил словарь уровня {code}!",
            allDone: "Ты использовал все слова на сегодня! О чём ещё поговорим?",
            opening: "Привет! Я {name}.", letsLearn: "Давай учиться вместе!",
            recap: "Отлично. Давай повторим урок {code} «{name}».\nСегодня мы тренируем эти слова и конструкции: {words}.\nТеперь составь предложение хотя бы с двумя из них, а я помогу его улучшить.",
            goodMorning: "Доброе утро", flag: "🇷🇺"),
        "ar": TutorPhrases(
            hello: "مرحبًا!", praise: ["أحسنت!", "ممتاز!", "رائع!", "مثالي!"],
            continueLine: "لنكمل", goodbye: "مع السلامة",
            complete: "🎉 أكملت مفردات المستوى {code}!",
            allDone: "استخدمت كل كلمات اليوم! عن ماذا تريد أن نتحدث أيضًا؟",
            opening: "مرحبًا! أنا {name}.", letsLearn: "لنتعلّم معًا!",
            recap: "ممتاز. لنُعِد درس {code} «{name}».\nاليوم نتدرّب على هذه الكلمات والتراكيب: {words}.\nالآن كوّن جملة تستخدم فيها اثنتين منها على الأقل، ثم سأساعدك على تحسينها.",
            goodMorning: "صباح الخير", flag: "🇸🇦"),
        "hi": TutorPhrases(
            hello: "नमस्ते!", praise: ["बहुत अच्छा!", "शानदार!", "बढ़िया!", "एकदम सही!"],
            continueLine: "आगे बढ़ते हैं", goodbye: "अलविदा",
            complete: "🎉 आपने स्तर {code} की शब्दावली पूरी कर ली!",
            allDone: "आपने आज के सारे शब्द इस्तेमाल कर लिए! और किस बारे में बात करें?",
            opening: "नमस्ते! मैं {name} हूँ।", letsLearn: "चलिए साथ मिलकर सीखते हैं!",
            recap: "बढ़िया। चलिए {code} “{name}” पाठ को दोहराते हैं।\nआज हम इन शब्दों और ढाँचों का अभ्यास कर रहे हैं: {words}।\nअब इनमें से कम से कम दो का इस्तेमाल करके एक वाक्य बनाइए, फिर हम मिलकर उसे बेहतर बनाएँगे।",
            goodMorning: "सुप्रभात", flag: "🇮🇳"),
        "nl": TutorPhrases(
            hello: "Hoi!", praise: ["Heel goed!", "Uitstekend!", "Geweldig!", "Perfect!"],
            continueLine: "We gaan verder", goodbye: "Doei",
            complete: "🎉 Je hebt de woordenschat van laag {code} voltooid!",
            allDone: "Je hebt alle woorden van vandaag gebruikt! Waar wil je nog over praten?",
            opening: "Hoi! Ik ben {name}.", letsLearn: "Laten we samen leren!",
            recap: "Perfect. We herhalen de les {code} {name}.\nVandaag oefenen we deze woorden en structuren: {words}.\nMaak nu een zin met minstens twee ervan, dan help ik je hem te verbeteren.",
            goodMorning: "Goedemorgen", flag: "🇳🇱"),
    ]
}
