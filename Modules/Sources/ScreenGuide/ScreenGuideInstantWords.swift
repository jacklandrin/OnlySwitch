/// The words of the instant commands, by language. `{}` stands for the app's name: a space beside it means a word of its
/// own, none means the name may follow or precede directly. Polite words and scroll phrases are whole.
struct ScreenGuideInstantWords: Sendable {
    var open: [String]
    var quit: [String]
    var down: [String]
    var up: [String]
    var polite: [String] = []
    /// Conjunctions, negations, conditions and question words. With one of these in the name, it is more than a command.
    var never: [String]
    /// Whole messages that end a run, in every form people use.
    var stop: [String] = []

    private static func each(_ endings: [String], _ verbs: [String]) -> [String] {
        endings.flatMap { ending in verbs.map { "{}\(ending) \($0)" } }
    }

    static let all: [Self] = [
        // cs
        .init(
            open: ["otevři {}", "spusť {}", "přepni na {}"], quit: ["ukonči {}"],
            down: ["posuň dolů", "posuň se dolů", "sroluj dolů"], up: ["posuň nahoru", "posuň se nahoru", "sroluj nahoru"],
            polite: ["prosím"], never: ["a", "nebo", "ne", "když", "pokud", "jak", "pak", "potom"],
            stop: ["zastav", "zastavit", "stop", "přestaň"]
        ),
        // de
        .init(
            open: ["öffne {}", "{} öffnen", "starte {}", "{} starten", "wechsle zu {}", "zu {} wechseln"],
            quit: ["beende {}", "{} beenden"],
            down: ["scrolle nach unten", "scroll nach unten", "nach unten scrollen", "scrolle runter"],
            up: ["scrolle nach oben", "scroll nach oben", "nach oben scrollen", "scrolle hoch"],
            polite: ["bitte"],
            never: ["und", "oder", "nicht", "nie", "kein", "wenn", "falls", "wie", "ich", "man", "kann", "dann", "warum"],
            stop: ["stopp", "stop", "halt", "anhalten", "stoppen", "abbrechen", "hör auf"]
        ),
        // en
        .init(
            open: ["open {}", "launch {}", "switch to {}"], quit: ["quit {}"],
            down: ["scroll down", "scroll the page", "scroll down the page", "scroll the page down", "start scrolling"],
            up: ["scroll up", "scroll up the page", "scroll the page up"],
            polite: ["please"],
            never: ["and", "or", "then", "not", "don't", "never", "if", "when", "unless", "how", "why", "after", "before"],
            stop: ["stop", "stop it", "halt"]
        ),
        // es
        .init(
            open: ["abre {}", "abrir {}", "cambia a {}"], quit: ["sal de {}", "salir de {}"],
            down: ["desplázate hacia abajo", "desplázate abajo"], up: ["desplázate hacia arriba", "desplázate arriba"],
            polite: ["por favor"], never: ["y", "e", "o", "no", "si", "cuando", "cómo", "luego", "después"],
            stop: ["para", "detente", "detén", "detener", "alto", "basta"]
        ),
        // fil
        .init(
            open: ["buksan ang {}", "pakibuksan ang {}", "paki-buksan ang {}", "lumipat sa {}"],
            quit: ["i-quit ang {}", "paki-quit ang {}"], down: ["mag-scroll pababa", "paki-scroll pababa"],
            up: ["mag-scroll pataas", "paki-scroll pataas"], never: ["at", "o", "huwag", "kung", "paano", "tapos", "pagkatapos"],
            stop: ["itigil", "tigil", "tumigil", "hinto"]
        ),
        // fr
        .init(
            open: ["ouvre {}", "ouvrez {}", "ouvrir {}", "lance {}", "passe à {}"], quit: ["quitte {}", "quittez {}", "quitter {}"],
            down: ["fais défiler vers le bas", "faites défiler vers le bas", "défile vers le bas"],
            up: ["fais défiler vers le haut", "faites défiler vers le haut", "défile vers le haut"],
            polite: ["s'il te plaît", "s'il vous plaît"],
            never: ["et", "ou", "ne", "pas", "si", "s'il", "quand", "comment", "puis", "ensuite"],
            stop: ["arrête", "arrêtez", "arrêter", "stop"]
        ),
        // hr
        .init(
            open: ["otvori {}", "pokreni {}", "prebaci se na {}"], quit: ["ugasi {}"], down: ["pomakni se dolje", "skrolaj dolje"],
            up: ["pomakni se gore", "skrolaj gore"], polite: ["molim te", "molim"],
            never: ["i", "ili", "ne", "nemoj", "ako", "kad", "kako", "zatim", "pa"],
            stop: ["stani", "zaustavi", "prekini", "stop"]
        ),
        // it
        .init(
            open: ["apri {}", "avvia {}", "passa a {}"], quit: ["esci da {}"],
            down: ["scorri verso il basso", "scorri in basso", "scorri giù"],
            up: ["scorri verso l'alto", "scorri in alto", "scorri su"], polite: ["per favore", "per piacere"],
            never: ["e", "ed", "o", "non", "se", "quando", "come", "poi"],
            stop: ["ferma", "fermati", "fermo", "basta", "stop"]
        ),
        // ja
        .init(
            open: ["{}を開いて", "{}を起動して", "{}に切り替えて"], quit: ["{}を終了して"],
            down: ["下にスクロールして", "下にスクロール"], up: ["上にスクロールして", "上にスクロール"],
            polite: ["ください", "下さい"], never: ["を", "して", "ない", "どうやって", "たら", "なら", "方"],
            stop: ["止めて", "やめて", "ストップ", "停止", "中止"]
        ),
        // ko: the object particle is optional.
        .init(
            open: each(["", "를", "을"], [
                "열어 줘", "열어줘", "열어 주세요", "열어주세요", "열어", "실행해 줘", "실행해줘", "실행해 주세요", "실행해주세요",
            ]) + each(["로", "으로"], ["전환해 줘", "전환해 주세요"]),
            quit: each(["", "를", "을"], ["종료해 줘", "종료해줘", "종료해 주세요", "종료해주세요", "종료해", "종료"]),
            down: ["아래로 스크롤해 줘", "아래로 스크롤해줘", "아래로 스크롤해 주세요", "아래로 스크롤"],
            up: ["위로 스크롤해 줘", "위로 스크롤해줘", "위로 스크롤해 주세요", "위로 스크롤"],
            never: ["하고", "열고", "있으면", "라면", "어떻게", "왜", "지 마", "종료", "열어", "그리고"],
            stop: ["멈춰", "멈춰 줘", "멈춰줘", "정지", "그만", "중지"]
        ),
        // nl: "stop" is left to the model, because in English "stop Music" means the playback.
        .init(
            open: ["open {}", "start {}", "schakel over naar {}"], quit: ["sluit {} af"],
            down: ["scroll naar beneden", "scroll omlaag"], up: ["scroll naar boven", "scroll omhoog"],
            polite: ["alsjeblieft", "alstublieft"], never: ["en", "of", "niet", "geen", "als", "dan", "hoe", "wanneer"],
            stop: ["stop", "stoppen"]
        ),
        // pl
        .init(
            open: ["otwórz {}", "uruchom {}", "przełącz na {}"], quit: ["zakończ {}"], down: ["przewiń w dół"], up: ["przewiń w górę"],
            polite: ["proszę"], never: ["i", "oraz", "lub", "nie", "jeśli", "gdy", "jak", "potem"],
            stop: ["stop", "zatrzymaj", "przestań"]
        ),
        // pt-BR: with and without the article.
        .init(
            open: ["abra", "abre", "abrir", "mude para"].flatMap { ["\($0) {}", "\($0) o {}", "\($0) a {}"] },
            quit: ["encerre", "encerrar"].flatMap { ["\($0) {}", "\($0) o {}", "\($0) a {}"] },
            down: ["role para baixo"], up: ["role para cima"], polite: ["por favor"],
            never: ["e", "ou", "não", "se", "quando", "como", "depois"],
            stop: ["pare", "parar", "para"]
        ),
        // ru
        .init(
            open: ["открой {}", "запусти {}", "переключись на {}"], quit: ["заверши {}", "выйди из {}"],
            down: ["прокрути вниз"], up: ["прокрути вверх"], polite: ["пожалуйста"],
            never: ["и", "или", "не", "если", "когда", "как", "потом", "затем"],
            stop: ["стоп", "остановись", "останови", "стой", "прекрати"]
        ),
        // sk
        .init(
            open: ["otvor {}", "spusti {}", "prepni na {}"], quit: ["ukonči {}"], down: ["posuň nadol"], up: ["posuň nahor"],
            polite: ["prosím"], never: ["a", "alebo", "nie", "ak", "keď", "ako", "potom"],
            stop: ["stop", "zastav", "prestaň"]
        ),
        // so
        .init(
            open: ["fur {}"], quit: ["ka bax {}"], down: ["hoos u wareeji"], up: ["kor u wareeji"], polite: ["fadlan"],
            never: ["oo", "iyo", "ama", "ha", "haddii", "sideen", "kadib"],
            stop: ["jooji", "joogso"]
        ),
        // tr: the case ending is written after an apostrophe.
        .init(
            open: ["'yi", "'yı", "'yu", "'yü", "'i", "'ı", "'u", "'ü", ""].map { "{}\($0) aç" }
                + ["'ye", "'ya", "'e", "'a"].map { "{}\($0) geç" },
            quit: ["'den", "'dan", "'ten", "'tan"].map { "{}\($0) çık" },
            down: ["aşağı kaydır"], up: ["yukarı kaydır"], polite: ["lütfen"],
            never: ["ve", "veya", "değil", "eğer", "nasıl", "sonra"],
            stop: ["dur", "durdur", "durun"]
        ),
        // uk
        .init(
            open: ["відкрий {}", "запусти {}", "перейди до {}"], quit: ["заверши {}", "вийди з {}"],
            down: ["прокрути вниз"], up: ["прокрути вгору"], polite: ["будь ласка"],
            never: ["і", "й", "та", "або", "не", "якщо", "коли", "як", "потім"],
            stop: ["стоп", "зупинись", "зупини", "стій"]
        ),
        // zh-Hans
        .init(
            open: ["打开{}", "切换到{}", "启动{}"], quit: ["退出{}"],
            down: [
                "向下滚动", "往下滚动", "向下滚", "往下滚", "向下滑", "往下滑", "向下滑动", "往下滑动", "往下翻", "开始滚动", "继续往下滚",
                "继续向下滚动", "继续往下滚动", "向下滚动网页", "向下滚动页面", "往下滚动网页", "往下滚动页面", "滚动网页", "滚动页面",
            ],
            up: ["向上滚动", "往上滚动", "向上滚", "往上滚", "往上翻", "向上滚动网页", "向上滚动页面"],
            polite: ["请", "帮我", "麻烦", "一下"], never: ["和", "并", "然后", "再", "不", "别", "如果", "怎么", "吗", "就"],
            stop: ["停", "停止", "停下", "停下来", "别做了"]
        ),
        // zh-Hant
        .init(
            open: ["打開{}", "開啟{}", "切換到{}", "啟動{}"], quit: ["結束{}", "退出{}"],
            down: ["向下捲動", "往下捲動", "往下捲", "向下滑", "往下滑", "往下翻", "開始捲動", "向下捲動網頁", "向下捲動頁面"],
            up: ["向上捲動", "往上捲動", "往上捲", "往上翻"], polite: ["請", "幫我", "麻煩", "一下"],
            never: ["和", "並", "然後", "再", "不", "別", "如果", "怎麼", "嗎", "就"],
            stop: ["停", "停止", "停下", "停下來", "別做了"]
        ),
    ]
}
