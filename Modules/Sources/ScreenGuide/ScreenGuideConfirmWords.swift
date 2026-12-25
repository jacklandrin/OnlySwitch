import Foundation

/// What people say to confirm the step that is shown. Spoken alone it stands for the button, so nobody else looks at it.
///
/// Only the words of the language that is being listened for count, and the English ones. No word may also be a refusal: "いいです"
/// and "可以了" often mean "that's enough".
struct ScreenGuideConfirmWords: Sendable {
    var language: String
    var yes: [String]
    /// Also after the user has done a step by themselves.
    var goOn: [String]
    /// Only after the user has done a step by themselves.
    var done: [String]

    /// `locale` is what the speech was recognised in.
    static func spoken(in locale: String) -> [Self] {
        // Cantonese is written with either set of characters, as Chinese is.
        func code(_ identifier: String) -> String? {
            let code = Locale.Language(identifier: identifier).languageCode?.identifier
            return code == "yue" ? "zh" : code == "tl" ? "fil" : code
        }
        let spoken = code(locale)
        return all.filter { $0.language == "en" || code($0.language) == spoken }
    }

    static let all: [Self] = [
        .init(language: "cs", yes: ["potvrdit", "potvrzuji", "potvrď", "ano", "souhlasím"], goOn: ["pokračovat", "pokračuj"], done: ["hotovo"]),
        .init(
            language: "de", yes: ["bestätigen", "bestätige", "bestätigt", "ja", "ja bitte", "ja bestätigen", "okay", "ok", "einverstanden", "mach das"],
            goOn: ["weiter", "fortfahren", "mach weiter"], done: ["fertig", "erledigt"]
        ),
        .init(
            language: "en", yes: ["confirm", "confirmed", "i confirm", "yes", "yes confirm", "yeah", "yep", "ok", "okay", "sure", "do it", "go ahead", "approve"],
            goOn: ["continue", "go on", "proceed"], done: ["done", "i'm done", "it's done"]
        ),
        .init(
            language: "es", yes: ["confirmar", "confirma", "confirmo", "sí", "vale", "de acuerdo", "adelante", "hazlo"],
            goOn: ["continuar", "continúa", "sigue"], done: ["listo", "hecho"]
        ),
        .init(language: "fil", yes: ["kumpirmahin", "oo", "opo", "sige"], goOn: ["magpatuloy", "ituloy"], done: ["tapos na"]),
        .init(
            language: "fr", yes: ["confirmer", "confirme", "confirmez", "je confirme", "oui", "d'accord", "vas-y", "allez-y"],
            goOn: ["continuer", "continue", "continuez"], done: ["c'est fait", "terminé"]
        ),
        .init(language: "hr", yes: ["potvrdi", "potvrđujem", "da", "u redu", "slažem se"], goOn: ["nastavi"], done: ["gotovo"]),
        .init(
            language: "it", yes: ["conferma", "confermo", "confermare", "sì", "va bene", "d'accordo", "procedi"],
            goOn: ["continua", "continuare"], done: ["fatto"]
        ),
        .init(
            language: "ja", yes: ["確認", "確認する", "確認します", "確定", "はい", "オーケー", "オッケー", "確認してください", "確認お願いします", "お願い", "お願いします", "実行", "実行して"],
            goOn: ["続ける", "続けて", "続行"], done: ["できた", "できました", "終わった", "終わりました", "完了"]
        ),
        .init(
            language: "ko", yes: ["확인", "확인해", "확인해 주세요", "네", "예", "응", "좋아", "좋아요", "그래", "해 줘", "해줘", "오케이"],
            goOn: ["계속", "계속해", "계속해 줘", "계속해줘"], done: ["됐어", "됐어요", "다 했어", "다했어", "완료"]
        ),
        .init(language: "nl", yes: ["bevestig", "bevestigen", "ja", "oké", "akkoord", "doe maar"], goOn: ["ga door", "doorgaan", "verder"], done: ["klaar", "gedaan"]),
        .init(language: "pl", yes: ["potwierdź", "potwierdzam", "tak", "dobrze", "zgoda"], goOn: ["kontynuuj", "dalej"], done: ["gotowe", "zrobione"]),
        .init(language: "pt-BR", yes: ["confirmar", "confirma", "confirmo", "sim", "pode", "pode fazer", "tudo bem"], goOn: ["continuar", "continue", "continua"], done: ["pronto", "feito"]),
        .init(
            language: "ru", yes: ["подтвердить", "подтверждаю", "подтверди", "да", "хорошо", "согласен", "согласна", "давай", "окей"],
            goOn: ["продолжить", "продолжай", "дальше"], done: ["готово", "сделано"]
        ),
        .init(language: "sk", yes: ["potvrdiť", "potvrdzujem", "potvrď", "áno", "súhlasím"], goOn: ["pokračovať", "pokračuj"], done: ["hotovo"]),
        .init(language: "so", yes: ["xaqiiji", "haa"], goOn: ["sii wad"], done: ["waan dhammeeyay"]),
        .init(language: "tr", yes: ["onayla", "onaylıyorum", "evet", "tamam", "olur"], goOn: ["devam", "devam et", "sürdür"], done: ["bitti", "yaptım"]),
        .init(language: "uk", yes: ["підтвердити", "підтверджую", "підтвердь", "так", "добре", "згоден", "згодна", "гаразд"], goOn: ["продовжити", "продовжуй", "далі"], done: ["готово", "зроблено"]),
        .init(
            language: "zh-Hans",
            yes: [
                "确认", "我确认", "确认一下", "确认吧", "确认执行", "确认删除", "确认擦除", "确定", "可以", "可以的", "好", "好的", "好吧", "好啊", "行", "行吧", "是", "是的",
                "对", "对的", "同意", "没问题", "执行", "执行吧",
            ],
            goOn: ["继续", "继续吧", "请继续"], done: ["好了", "可以了", "做好了", "做完了", "完成", "完成了", "弄好了"]
        ),
        .init(
            language: "zh-Hant",
            yes: [
                "確認", "我確認", "確認一下", "確認吧", "確認執行", "確認刪除", "確認擦除", "確定", "可以", "可以的", "好", "好的", "好吧", "好啊", "行", "行吧", "是", "是的",
                "對", "對的", "同意", "沒問題", "執行", "執行吧",
            ],
            goOn: ["繼續", "繼續吧", "請繼續"], done: ["好了", "可以了", "做好了", "做完了", "完成", "完成了", "弄好了"]
        ),
    ]
}
